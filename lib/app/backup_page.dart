import '../core/display_dates.dart';
import 'design.dart';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import '../core/finance.dart';
import '../data/backup_service.dart';
import '../data/shop_database.dart';

/// Android's document picker grants access only to a file the user selects.
class BackupDocuments {
  static const _channel = MethodChannel('smart_khata/backup_documents');
  Future<bool> save(File file) async =>
      await _channel.invokeMethod<bool>('export', {'path': file.path}) ?? false;

  /// Returns chooser-opened only; a share choice is not a confirmed export.
  Future<bool> share(File file) async =>
      await _channel.invokeMethod<bool>('share', {'path': file.path}) ?? false;
  Future<File?> pick() async {
    final path = await _channel.invokeMethod<String>('import');
    return path == null ? null : File(path);
  }
}

/// Manual export, staged restore review and access to retained safety copies.
class BackupPage extends StatefulWidget {
  const BackupPage({
    super.key,
    required this.db,
    required this.onReopen,
    this.documents,
    this.target,
  });
  final ShopDatabase db;
  final VoidCallback onReopen;
  final BackupDocuments? documents;
  final File? target;
  @override
  State<BackupPage> createState() => _BackupPageState();
}

class _BackupPageState extends State<BackupPage> {
  bool busy = false;
  String? message;
  DateTime? lastExport;
  late final documents = widget.documents ?? BackupDocuments();
  @override
  void initState() {
    super.initState();
    loadDate();
  }

  Future<void> loadDate() async {
    final date = await widget.db.lastBackupAt();
    if (mounted) setState(() => lastExport = date);
  }

  Future<BackupService> service() async {
    final target =
        widget.target ??
        File(
          '${(await getApplicationDocumentsDirectory()).path}/smart_khata.sqlite',
        );
    return BackupService(widget.db, target);
  }

  Future<void> export() async {
    setState(() {
      busy = true;
      message = 'Preparing and checking backup…';
    });
    BackupArtifact? artifact;
    try {
      final manager = await service();
      artifact = await manager.createBackup();
      if (await documents.save(artifact.file)) {
        await manager.recordSuccessfulExport(DateTime.now().toUtc());
        await loadDate();
        // The date is based on the successful document write above, never on
        // opening Android's share chooser or cancelling it.
        try {
          await documents.share(artifact.file);
        } catch (_) {
          /* Saved copy remains valid. */
        }
        if (mounted) {
          setState(
            () => message =
                'Backup exported. Keep a trusted copy away from this phone.',
          );
        }
      } else {
        if (mounted) {
          setState(
            () => message =
                'Export cancelled. Last successful export is unchanged.',
          );
        }
      }
    } catch (_) {
      if (mounted) {
        setState(
          () => message =
              'Backup could not be exported. Check free space and try again. Current records are unchanged.',
        );
      }
    } finally {
      if (artifact != null && await artifact.file.exists()) {
        await artifact.file.delete();
      }
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> restore() async {
    setState(() {
      busy = true;
      message =
          'Choose a Smart Khata backup. Current records stay in place during validation.';
    });
    File? imported;
    RestorePreview? preview;
    BackupService? manager;
    try {
      imported = await documents.pick();
      if (imported == null) {
        if (mounted) setState(() => message = 'Restore cancelled.');
        return;
      }
      manager = await service();
      preview = await manager.inspect(imported);
      final reviewed = preview;
      final safety = await manager.restore(preview, (safetyFile) async {
        if (!mounted) return false;
        return await Navigator.push<bool>(
              context,
              MaterialPageRoute(
                builder: (_) => RestoreReviewPage(preview: reviewed),
              ),
            ) ??
            false;
      });
      if (safety != null) {
        widget.onReopen();
        if (mounted) {
          final messenger = ScaffoldMessenger.of(context);
          Navigator.pop(context);
          messenger.showSnackBar(
            const SnackBar(
              content: Text(
                'Backup restored and checked. Previous records are kept in a safety backup.',
              ),
            ),
          );
        }
      } else {
        if (mounted) {
          setState(
            () => message = 'Restore cancelled. Current records are unchanged.',
          );
        }
      }
    } catch (_) {
      if (manager?.connectionClosed == true) {
        widget.onReopen();
        if (mounted) {
          final messenger = ScaffoldMessenger.of(context);
          Navigator.pop(context);
          messenger.showSnackBar(
            const SnackBar(
              content: Text(
                'Restore failed. Recovery will reopen the previous records.',
              ),
            ),
          );
        }
      } else {
        if (mounted) {
          setState(
            () => message =
                'Restore stopped: the file is unsupported, damaged or cannot be safely restored. Current records are unchanged.',
          );
        }
      }
    } finally {
      if (imported != null && await imported.exists()) await imported.delete();
      if (preview != null && await preview.file.exists()) {
        await preview.file.delete();
      }
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> safetyCopies() async {
    final root = (await service()).backupDirectory;
    await root.create(recursive: true);
    final files = await root
        .list()
        .where((f) => f is File && f.path.endsWith('.safety.zip'))
        .cast<File>()
        .toList();
    files.sort((a, b) => b.path.compareTo(a.path));
    if (!mounted) return;
    final chosen = await showDialog<File>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Safety backups'),
        content: SizedBox(
          width: 400,
          height: 300,
          child: ListView(
            children: [
              if (files.isEmpty)
                const Text('No pre-restore safety backups yet.'),
              for (final file in files)
                ListTile(
                  title: Text(
                    'Before restore · ${readableTimestamp(file.lastModifiedSync())}',
                  ),
                  onTap: () => Navigator.pop(c, file),
                ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c),
            child: const Text('Close'),
          ),
        ],
      ),
    );
    if (chosen == null || !mounted) return;
    setState(() {
      busy = true;
      message = null;
    });
    try {
      final manager = await service();
      final checked = await manager.inspect(chosen);
      await checked.file.delete();
      final saved = await documents.save(chosen);
      if (mounted) {
        setState(
          () => message = saved
              ? 'Safety backup exported.'
              : 'Safety export cancelled.',
        );
      }
    } catch (_) {
      if (mounted) {
        setState(
          () => message =
              'Safety backup could not be exported. It remains on this phone.',
        );
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !busy,
    child: KhataScaffold(
      title: 'Backup and restore',
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          SurfaceCard(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Icon(Icons.save_alt),
                const SizedBox(width: 16),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Last backup',
                        style: TextStyle(color: context.khata.grey),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        lastExport == null
                            ? 'Not yet'
                            : readableTimestamp(lastExport!),
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          if (busy)
            const Padding(
              padding: EdgeInsets.all(16),
              child: LinearProgressIndicator(),
            ),
          if (message != null) ...[
            const SizedBox(height: 16),
            InfoBanner(
              message!,
              error:
                  message!.contains('could not') ||
                  message!.contains('stopped') ||
                  message!.contains('failed'),
            ),
          ],
          const SizedBox(height: 16),
          PrimaryButton.icon(
            onPressed: busy ? null : export,
            icon: const Icon(Icons.save_alt),
            label: const Text('Create backup'),
          ),
          const SizedBox(height: 12),
          OutlinedButton.icon(
            onPressed: busy ? null : restore,
            icon: const Icon(Icons.restore),
            label: const Text('Restore backup'),
          ),
          TextButton(
            onPressed: busy ? null : safetyCopies,
            child: const Text('Safety backups'),
          ),
          const SizedBox(height: 16),
          const InfoBanner(
            'Backups contain business records. Keep a trusted copy away from this phone.',
            warning: true,
          ),
          if (lastExport == null ||
              DateTime.now().toUtc().difference(lastExport!).inDays >= 7)
            const Padding(
              padding: EdgeInsets.only(top: AppTokens.innerGap),
              child: Text(
                'Backup due: save a copy now, then at least every seven days.',
              ),
            ),
          const ExpansionTile(
            title: Text('Details'),
            children: [
              Padding(
                padding: EdgeInsets.all(AppTokens.gap),
                child: Text(
                  'Create backup verifies your records and asks where to save the file. A completed save updates the last backup date. Android then offers sharing to Drive, WhatsApp or another app. Opening or cancelling sharing does not claim another completed export.\n\nBackups are unencrypted ZIP files, limited to 100 MB. A checksum detects damage, not authenticity. Restore validates the complete file and preserves a safety copy before replacement.',
                ),
              ),
            ],
          ),
        ],
      ),
    ),
  );
}

/// Reached only after staging validation and a verified safety copy succeed.
class RestoreReviewPage extends StatelessWidget {
  const RestoreReviewPage({super.key, required this.preview});
  final RestorePreview preview;
  @override
  Widget build(BuildContext context) => KhataScaffold(
    title: 'Replace records',
    footer: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        SizedBox(
          width: double.infinity,
          child: PrimaryButton(
            style: FilledButton.styleFrom(
              backgroundColor: KhataTokens.error,
              foregroundColor: Colors.white,
            ),
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Restore and replace'),
          ),
        ),
        TextButton(
          onPressed: () => Navigator.pop(context, false),
          child: const Text('Keep current records'),
        ),
      ],
    ),
    body: ListView(
      padding: const EdgeInsets.all(16),
      children: [
        SurfaceCard(
          child: Column(
            children: [
              CircleAvatar(
                radius: 46,
                backgroundColor: context.khata.amberTint,
                child: Icon(
                  Icons.warning_amber_rounded,
                  size: 48,
                  color: context.khata.amber,
                ),
              ),
              const SizedBox(height: 24),
              Text(
                'Replace current shop records?',
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.titleLarge,
              ),
              const SizedBox(height: 16),
              Text(
                'Backup: ${preview.business}\nCreated: ${readableTimestamp(DateTime.parse(preview.createdAt))}\nEntries: ${preview.entries}\nCash: ${money(preview.cash)}\nStock value: ${money(preview.stock)}',
                textAlign: TextAlign.center,
              ),
              const Divider(height: 32),
              const Text('File check · Passed\nSafety copy · Created'),
              const SizedBox(height: 16),
              const Text(
                'All current products, history, settings and balances will be replaced. Your current records have a verified safety backup. Export it from Safety backups.',
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        const InfoBanner(
          'If replacement fails, recovery retains the previous records. Success opens Home.',
          warning: true,
        ),
      ],
    ),
  );
}
