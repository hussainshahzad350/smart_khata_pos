import 'package:flutter/material.dart';

import '../core/app_info.dart';
import '../core/display_dates.dart';
import 'backup_page.dart';
import 'design.dart';
import 'info_page.dart';

class MoreTab extends StatelessWidget {
  const MoreTab({
    super.key,
    required this.lastBackup,
    required this.onBackup,
    required this.onReports,
    required this.onSettings,
    required this.onAbout,
    this.clockWarning,
  });

  static const InfoPage aboutPage = InfoPage(
    title: 'About Smart Khata',
    rows: {
      'Version': AppInfo.fullVersion,
      'Records': 'Offline shop ledger on this device',
      'Backup': 'Manual verified ZIP export',
    },
  );

  final DateTime? lastBackup;
  final VoidCallback onBackup;
  final VoidCallback onReports;
  final VoidCallback onSettings;
  final VoidCallback onAbout;
  final String? clockWarning;

  @override
  Widget build(BuildContext context) {
    final due = isBackupDue(lastBackup);
    return ListView(
      padding: const EdgeInsetsDirectional.fromSTEB(
        AppTokens.gap,
        AppTokens.gap,
        AppTokens.gap,
        88,
      ),
      children: [
        if (clockWarning != null) InfoBanner(clockWarning!, warning: true),
        SurfaceCard(
          padding: EdgeInsetsDirectional.zero,
          child: Column(
            children: [
              ListTile(
                leading: const Icon(Icons.save_alt),
                title: Wrap(
                  spacing: AppTokens.innerGap,
                  runSpacing: AppTokens.fieldInset,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(
                      'Backup${lastBackup == null ? ' · Not yet' : ''}',
                      style: const TextStyle(
                        fontWeight: AppTokens.weightMedium,
                      ),
                    ),
                    if (due)
                      const StatusChip(
                        label: 'Backup due',
                        icon: Icons.warning_amber_rounded,
                        tone: StatusTone.caution,
                      ),
                  ],
                ),
                subtitle: Text(
                  lastBackup == null
                      ? 'No saved backup'
                      : 'Last saved ${readableTimestamp(lastBackup!)}',
                ),
                trailing: const Icon(Icons.chevron_right),
                onTap: onBackup,
              ),
            ],
          ),
        ),
        const SizedBox(height: AppTokens.gap),
        SurfaceCard(
          padding: EdgeInsetsDirectional.zero,
          child: Column(
            children: [
              ActionRow(
                icon: Icons.bar_chart_rounded,
                title: 'Reports',
                subtitle: 'Sales, costs and profit',
                onTap: onReports,
              ),
              const Padding(
                padding: EdgeInsetsDirectional.only(start: AppTokens.appBar),
                child: Divider(height: 1),
              ),
              ActionRow(
                icon: Icons.tune,
                title: 'Settings',
                subtitle: 'Appearance and shop info',
                onTap: onSettings,
              ),
              const Padding(
                padding: EdgeInsetsDirectional.only(start: AppTokens.appBar),
                child: Divider(height: 1),
              ),
              ActionRow(
                icon: Icons.info_outline,
                title: 'About Smart Khata',
                subtitle: 'Version and app information',
                onTap: onAbout,
              ),
            ],
          ),
        ),
        const SizedBox(height: AppTokens.sectionGap),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const Icon(Icons.lock_outline, size: AppTokens.gap),
            const SizedBox(width: AppTokens.innerGap),
            Flexible(
              child: Text(
                'Your records stay on this device.',
                style: Theme.of(
                  context,
                ).textTheme.bodySmall?.copyWith(color: context.khata.grey),
              ),
            ),
          ],
        ),
      ],
    );
  }
}
