import '../core/display_dates.dart';
import 'design.dart';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import '../data/backup_service.dart';
import '../data/shop_database.dart';

/// Minimum days before a saved backup is considered overdue.
const backupOverdueDays = 3;

/// Returns true when no backup exists or the last backup is at least 3 days old.
bool isBackupDue(DateTime? lastBackup, {DateTime? now}) =>
    lastBackup == null ||
    (now ?? DateTime.now().toUtc()).difference(lastBackup.toUtc()).inDays >=
        backupOverdueDays;

/// Snapshot of the current phone's records shown alongside a restore candidate.
class CurrentShopSummary {
  const CurrentShopSummary({
    required this.open,
    required this.business,
    required this.entries,
    required this.cash,
    required this.stock,
    this.latestEntryAt,
  });
  final bool open;
  final String business;
  final int entries;
  final int cash;
  final int stock;
  final DateTime? latestEntryAt;
}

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
  bool loadingDate = true;
  String? message;
  bool messageIsError = false;
  DateTime? lastExport;
  late final documents = widget.documents ?? BackupDocuments();
  @override
  void initState() {
    super.initState();
    loadDate();
  }

  Future<void> loadDate() async {
    final date = await widget.db.lastBackupAt();
    if (mounted) {
      setState(() {
        lastExport = date;
        loadingDate = false;
      });
    }
  }

  Future<CurrentShopSummary> _loadCurrentSummary() async {
    final open = await widget.db.isOpen();
    if (!open) {
      return const CurrentShopSummary(
        open: false,
        business: 'Not set up yet',
        entries: 0,
        cash: 0,
        stock: 0,
      );
    }
    final settings = await widget.db
        .customSelect('SELECT business_name FROM settings')
        .getSingleOrNull();
    final txSummary = await widget.db
        .customSelect(
          'SELECT COUNT(*) AS count, '
          '(SELECT posted_at_utc FROM transactions ORDER BY sequence DESC LIMIT 1) AS latest '
          'FROM transactions',
        )
        .getSingle();
    final latestRaw = txSummary.readNullable<String>('latest');
    return CurrentShopSummary(
      open: true,
      business: settings?.read<String>('business_name') ?? 'Smart Khata',
      entries: txSummary.read<int>('count'),
      cash: await widget.db.cash(),
      stock: await widget.db.stock(),
      latestEntryAt: latestRaw == null ? null : DateTime.tryParse(latestRaw),
    );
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
      messageIsError = false;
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
          setState(() {
            messageIsError = false;
            message =
                'Backup exported. Keep a trusted copy away from this phone.';
          });
        }
      } else {
        if (mounted) {
          setState(() {
            messageIsError = false;
            message = 'Export cancelled. Last successful export is unchanged.';
          });
        }
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          messageIsError = true;
          message =
              'Backup could not be exported. Check free space and try again. Current records are unchanged.';
        });
      }
    } finally {
      if (artifact != null && await artifact.file.exists()) {
        await artifact.file.delete();
      }
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> shareBackup() async {
    setState(() {
      busy = true;
      message = 'Preparing and checking backup…';
      messageIsError = false;
    });
    BackupArtifact? artifact;
    try {
      final manager = await service();
      artifact = await manager.createBackup();
      final opened = await documents.share(artifact.file);
      if (mounted) {
        setState(() {
          messageIsError = false;
          message = opened
              ? 'Android share chooser opened. Last backup date updates only when you save a copy with Create backup.'
              : 'Share chooser did not open. Use Create backup to save a copy to this phone.';
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          messageIsError = true;
          message =
              'Backup could not be shared. Check free space and try again. Current records are unchanged.';
        });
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
      messageIsError = false;
    });
    File? imported;
    RestorePreview? preview;
    BackupService? manager;
    try {
      imported = await documents.pick();
      if (imported == null) {
        if (mounted) {
          setState(() {
            messageIsError = false;
            message = 'Restore cancelled.';
          });
        }
        return;
      }
      manager = await service();
      preview = await manager.inspect(imported);
      final current = await _loadCurrentSummary();
      final reviewed = preview;
      final safety = await manager.restore(preview, (safetyFile) async {
        if (!mounted) return false;
        return await Navigator.push<bool>(
              context,
              MaterialPageRoute(
                builder: (_) =>
                    RestoreReviewPage(preview: reviewed, current: current),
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
          setState(() {
            messageIsError = false;
            message = 'Restore cancelled. Current records are unchanged.';
          });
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
          setState(() {
            messageIsError = true;
            message =
                'Restore stopped: the file is unsupported, damaged or cannot be safely restored. Current records are unchanged.';
          });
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
    if (busy) return;
    setState(() => busy = true);
    List<({File file, DateTime modified})> entries = const [];
    try {
      final root = (await service()).backupDirectory;
      await root.create(recursive: true);
      final files = await root
          .list()
          .where((f) => f is File && f.path.endsWith('.safety.zip'))
          .cast<File>()
          .toList();
      files.sort((a, b) => b.path.compareTo(a.path));
      entries = [
        for (final file in files)
          (file: file, modified: await file.lastModified()),
      ];
    } catch (_) {
      if (mounted) {
        setState(() {
          busy = false;
          messageIsError = true;
          message = 'Could not read safety backups.';
        });
      }
      return;
    }
    if (!mounted) return;
    setState(() => busy = false);
    final chosen = await showDialog<File>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Safety backups'),
        content: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 400, maxHeight: 360),
          child: SizedBox(
            width: double.maxFinite,
            child: entries.isEmpty
                ? const Text('No pre-restore safety backups yet.')
                : ListView.builder(
                    shrinkWrap: true,
                    itemCount: entries.length,
                    itemBuilder: (context, index) {
                      final entry = entries[index];
                      return ListTile(
                        title: Text(
                          'Before restore · ${readableTimestamp(entry.modified)}',
                        ),
                        onTap: () => Navigator.pop(c, entry.file),
                      );
                    },
                  ),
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
      messageIsError = false;
    });
    try {
      final manager = await service();
      final checked = await manager.inspect(chosen);
      await checked.file.delete();
      final saved = await documents.save(chosen);
      if (mounted) {
        setState(() {
          messageIsError = false;
          message = saved
              ? 'Safety backup exported.'
              : 'Safety export cancelled.';
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          messageIsError = true;
          message =
              'Safety backup could not be exported. It remains on this phone.';
        });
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
                        loadingDate
                            ? 'Checking…'
                            : lastExport == null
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
            InfoBanner(message!, error: messageIsError),
          ],
          const SizedBox(height: 16),
          PrimaryButton.icon(
            onPressed: busy ? null : export,
            icon: const Icon(Icons.save_alt),
            label: const Text('Create backup'),
          ),
          const SizedBox(height: 12),
          OutlinedButton.icon(
            onPressed: busy ? null : shareBackup,
            icon: const Icon(Icons.share_outlined),
            label: const Text('Share backup'),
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
          if (!loadingDate && isBackupDue(lastExport))
            const Padding(
              padding: EdgeInsetsDirectional.only(top: AppTokens.innerGap),
              child: Text(
                'Backup due: save a copy now, then at least every 3 days.',
              ),
            ),
          const ExpansionTile(
            title: Text('Details'),
            children: [
              Padding(
                padding: EdgeInsets.all(AppTokens.gap),
                child: Text(
                  'Create backup verifies your records and asks where to save the file. A completed save updates the last backup date, and Android then offers sharing to Drive, WhatsApp or another app. Share backup verifies your records and opens Android\'s share chooser directly without changing the last saved backup date.\n\nBackups are unencrypted ZIP files, limited to 100 MB. A checksum detects damage, not authenticity. Restore validates the complete file and preserves a safety copy before replacement.',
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
  const RestoreReviewPage({super.key, required this.preview, this.current});
  final RestorePreview preview;
  final CurrentShopSummary? current;

  String? _overwriteWarning() {
    final phone = current;
    if (phone == null || !phone.open) return null;
    final backupCreatedAt = DateTime.tryParse(preview.createdAt)?.toUtc();
    final hasFewerEntries = preview.entries < phone.entries;
    final isOlderThanLatest =
        backupCreatedAt != null &&
        phone.latestEntryAt != null &&
        backupCreatedAt.isBefore(phone.latestEntryAt!.toUtc());
    if (hasFewerEntries && isOlderThanLatest) {
      return 'This backup is older than the latest entry on this phone and has fewer entries (${preview.entries} vs ${phone.entries}). Restoring it will replace newer records on this phone.';
    }
    if (hasFewerEntries) {
      return 'This backup has fewer entries than this phone (${preview.entries} vs ${phone.entries}). Check carefully before replacing current records.';
    }
    if (isOlderThanLatest) {
      return 'This backup was created before the latest entry on this phone. Restoring it will replace newer records on this phone.';
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final overwriteWarning = _overwriteWarning();
    final phone = current;
    final destructiveForeground = context.khata.dark
        ? AppTokens.ink
        : VisualTokens.onHero;
    return KhataScaffold(
      title: 'Replace records',
      footer: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          SizedBox(
            width: double.infinity,
            child: PrimaryButton(
              style: FilledButton.styleFrom(
                backgroundColor: context.khata.error,
                foregroundColor: destructiveForeground,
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
          Center(
            child: CircleAvatar(
              radius: 36,
              backgroundColor: context.khata.amberTint,
              child: Icon(
                Icons.warning_amber_rounded,
                size: 40,
                color: context.khata.amber,
              ),
            ),
          ),
          const SizedBox(height: 16),
          Text(
            'Replace current shop records?',
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.titleLarge,
          ),
          if (overwriteWarning != null) ...[
            const SizedBox(height: 16),
            InfoBanner(overwriteWarning, warning: true),
          ],
          const SizedBox(height: 16),
          SectionCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'Selected backup',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                const SizedBox(height: AppTokens.innerGap),
                _CompareRow(label: 'Shop', value: preview.business),
                _CompareRow(
                  label: 'Created',
                  value: switch (DateTime.tryParse(preview.createdAt)) {
                    final parsed? => readableTimestamp(parsed),
                    null => preview.createdAt,
                  },
                ),
                _CompareRow(label: 'Entries', value: '${preview.entries}'),
                MoneyRow(label: 'Cash', amount: preview.cash),
                MoneyRow(label: AppStrings.stockValue, amount: preview.stock),
              ],
            ),
          ),
          if (phone != null) ...[
            const SizedBox(height: 12),
            SectionCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    'Current records on this phone',
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  const SizedBox(height: AppTokens.innerGap),
                  if (!phone.open) ...[
                    const _CompareRow(
                      label: 'Status',
                      value: 'Shop not set up yet',
                    ),
                    const _CompareRow(label: 'Entries', value: '0'),
                  ] else ...[
                    _CompareRow(label: 'Shop', value: phone.business),
                    _CompareRow(
                      label: 'Latest entry',
                      value: phone.latestEntryAt == null
                          ? 'None'
                          : readableTimestamp(phone.latestEntryAt!),
                    ),
                    _CompareRow(label: 'Entries', value: '${phone.entries}'),
                    MoneyRow(label: 'Cash', amount: phone.cash),
                    MoneyRow(label: AppStrings.stockValue, amount: phone.stock),
                  ],
                ],
              ),
            ),
          ],
          const SizedBox(height: 12),
          SectionCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: const [
                Text('File check · Passed'),
                SizedBox(height: 4),
                Text('Safety copy · Created'),
                Divider(height: 24),
                Text(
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
}

class _CompareRow extends StatelessWidget {
  const _CompareRow({required this.label, required this.value});
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, bounds) {
      final valueStyle = TextStyle(
        color: context.khata.ink,
        fontWeight: AppTokens.weightMedium,
      );
      return Padding(
        padding: const EdgeInsetsDirectional.symmetric(vertical: 4),
        child:
            MediaQuery.textScalerOf(context).scale(1) > 1.3 ||
                bounds.maxWidth < 280
            ? Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(label, style: TextStyle(color: context.khata.grey)),
                  Text(value, style: valueStyle),
                ],
              )
            : Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    flex: 3,
                    child: Text(
                      label,
                      style: TextStyle(color: context.khata.grey),
                    ),
                  ),
                  const SizedBox(width: AppTokens.innerGap),
                  Expanded(
                    flex: 2,
                    child: Text(
                      value,
                      textAlign: TextAlign.end,
                      style: valueStyle,
                    ),
                  ),
                ],
              ),
      );
    },
  );
}
