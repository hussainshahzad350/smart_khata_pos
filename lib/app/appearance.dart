import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';

import 'design.dart';

/// Device preference, deliberately outside the ledger and its backup format.
class AppearanceStore {
  Future<File> get file async =>
      File('${(await getApplicationSupportDirectory()).path}/appearance.txt');
  Future<ThemeMode> read() async {
    try {
      final value = (await (await file).readAsString()).trim();
      return ThemeMode.values.firstWhere((mode) => mode.name == value);
    } catch (_) {
      return ThemeMode.light;
    }
  }

  Future<void> write(ThemeMode mode) async {
    final target = await file;
    await target.parent.create(recursive: true);
    await target.writeAsString(mode.name, flush: true);
  }
}

final appearanceStoreProvider = Provider((ref) => AppearanceStore());
final appearanceProvider = NotifierProvider<AppearanceController, ThemeMode>(
  AppearanceController.new,
);

class AppearanceController extends Notifier<ThemeMode> {
  int _revision = 0;
  @override
  ThemeMode build() {
    final store = ref.read(appearanceStoreProvider);
    final revision = _revision;
    store.read().then((value) {
      if (ref.mounted && revision == _revision) state = value;
    });
    return ThemeMode.light;
  }

  Future<void> choose(ThemeMode mode) async {
    // Persist before announcing success; rapid taps are disabled by the page.
    _revision++;
    await ref.read(appearanceStoreProvider).write(mode);
    if (ref.mounted) state = mode;
  }
}

class SettingsPage extends ConsumerStatefulWidget {
  const SettingsPage({super.key, required this.business, this.onRenameShop});
  final String business;
  final Future<void> Function(String name)? onRenameShop;
  @override
  ConsumerState<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends ConsumerState<SettingsPage> {
  bool saving = false;
  String? error;
  late String _business = widget.business;

  Future<void> choose(ThemeMode mode) async {
    if (saving) return;
    setState(() {
      saving = true;
      error = null;
    });
    try {
      await ref.read(appearanceProvider.notifier).choose(mode);
    } catch (_) {
      if (mounted) {
        setState(() => error = 'Could not save appearance. Please try again.');
      }
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }

  Future<void> _editShopName() async {
    final onRename = widget.onRenameShop;
    if (onRename == null || saving) return;
    final controller = TextEditingController(text: _business);
    String? dialogError;
    final saved = await showDialog<String>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: const Text('Shop name'),
          content: TextField(
            controller: controller,
            autofocus: true,
            textCapitalization: TextCapitalization.words,
            decoration: InputDecoration(
              labelText: 'Shop name',
              errorText: dialogError,
              border: const OutlineInputBorder(),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () {
                final trimmed = controller.text.trim();
                if (trimmed.isEmpty) {
                  setDialogState(() => dialogError = 'Enter a shop name.');
                  return;
                }
                Navigator.pop(ctx, trimmed);
              },
              child: const Text('Save'),
            ),
          ],
        ),
      ),
    );
    WidgetsBinding.instance.addPostFrameCallback((_) => controller.dispose());
    if (saved == null || !mounted) return;
    setState(() {
      saving = true;
      error = null;
    });
    try {
      await onRename(saved);
      if (mounted) setState(() => _business = saved);
    } catch (_) {
      if (mounted) {
        setState(() => error = 'Could not update shop name. Please try again.');
      }
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final mode = ref.watch(appearanceProvider);
    final isRtl = Directionality.of(context) == TextDirection.rtl;
    return KhataScaffold(
      title: 'Settings',
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          SurfaceCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Appearance',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                const SizedBox(height: 8),
                const SizedBox(height: 16),
                for (final option in ThemeMode.values)
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: Icon(switch (option) {
                      ThemeMode.system => Icons.brightness_auto_outlined,
                      ThemeMode.light => Icons.light_mode_outlined,
                      ThemeMode.dark => Icons.dark_mode_outlined,
                    }),
                    title: Text(switch (option) {
                      ThemeMode.system => 'System',
                      ThemeMode.light => 'Light',
                      ThemeMode.dark => 'Dark',
                    }),
                    subtitle: option == ThemeMode.system
                        ? const Text('Follow the phone setting')
                        : null,
                    trailing: mode == option
                        ? const Icon(Icons.check_circle_outline)
                        : null,
                    selected: mode == option,
                    enabled: !saving,
                    onTap: () => choose(option),
                  ),
                if (saving) const LinearProgressIndicator(),
                if (error != null) ...[
                  const SizedBox(height: AppTokens.compactGap),
                  InfoBanner(error!, error: true),
                ],
              ],
            ),
          ),
          const SizedBox(height: 16),
          SurfaceCard(
            child: Column(
              children: [
                ListTile(
                  title: const Text('Shop name'),
                  subtitle: Text(_business),
                  trailing: widget.onRenameShop == null
                      ? null
                      : Icon(isRtl ? Icons.chevron_left : Icons.chevron_right),
                  onTap: widget.onRenameShop == null ? null : _editShopName,
                ),
                const ListTile(title: Text('Currency'), subtitle: Text('PKR')),
                const ExpansionTile(
                  title: Text('Advanced'),
                  children: [
                    ListTile(
                      title: Text(AppStrings.timeZone),
                      subtitle: Text('Asia/Karachi'),
                    ),
                  ],
                ),
                const ListTile(
                  title: Text('Payment'),
                  subtitle: Text('Full cash payment'),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
