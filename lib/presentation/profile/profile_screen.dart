import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:stokflow/core/di/providers.dart';
import 'package:stokflow/core/errors/error_messages.dart';
import 'package:stokflow/core/router/app_router.dart';
import 'package:stokflow/core/theme/app_colors.dart';
import 'package:stokflow/core/theme/app_theme.dart';
import 'package:stokflow/core/utils/date_formatter.dart';
import 'package:stokflow/domain/entities/auth_session.dart';
import 'package:stokflow/domain/entities/enums.dart';
import 'package:stokflow/domain/entities/sync_summary.dart';
import 'package:stokflow/presentation/auth/logout_flow.dart';
import 'package:stokflow/presentation/shared/back_navigation.dart';
import 'package:stokflow/presentation/shared/product_monogram.dart';
import 'package:stokflow/presentation/shared/sync_status_line.dart';

/// Layar Profil Bisnis & Pengaturan Akun (PRD Sec 10.2 & 15, FR-02, FR-03, FR-19, FR-20).
/// Menampilkan identitas toko & pemilik, status sinkronisasi offline-first, cek pembaruan,
/// dan tombol keluar akun.
class ProfileScreen extends ConsumerStatefulWidget {
  const ProfileScreen({super.key});

  @override
  ConsumerState<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends ConsumerState<ProfileScreen> {
  bool _checkingUpdate = false;

  Future<void> _runSyncAction(Future<void> Function() action) async {
    try {
      await action();
    } on Object catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.maybeOf(context)
        ?..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(messageOf(e)), behavior: SnackBarBehavior.floating));
    }
  }

  Future<void> _checkForUpdate() async {
    if (_checkingUpdate) return;
    setState(() => _checkingUpdate = true);
    try {
      final result = await ref.read(appUpdateCheckerProvider).checkForUpdate();
      if (!mounted) return;
      setState(() => _checkingUpdate = false);
      if (!result.hasUpdate || result.latest == null) {
        ScaffoldMessenger.maybeOf(context)
          ?..hideCurrentSnackBar()
          ..showSnackBar(
            const SnackBar(
              content: Text('Aplikasi sudah menggunakan versi terbaru.'),
              behavior: SnackBarBehavior.floating,
            ),
          );
        return;
      }

      final info = result.latest!;
      final isIos = defaultTargetPlatform == TargetPlatform.iOS;
      final preferredUrl = (isIos ? info.iosDownloadUrl : info.androidDownloadUrl) ?? info.releaseUrl;
      final notesPreview = info.notesMarkdown.length > 260
          ? '${info.notesMarkdown.substring(0, 259).trimRight()}…'
          : info.notesMarkdown;

      await showDialog<void>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          key: const Key('update-available-dialog'),
          title: Text('Pembaruan ${info.tag} Tersedia'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Versi ${info.version} (Build ${info.buildNumber}) sudah tersedia.',
                  style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600, color: AppColors.ink),
                ),
                if (notesPreview.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  Text(notesPreview, style: const TextStyle(fontSize: 12.5, color: AppColors.muted, height: 1.4)),
                ],
                if (preferredUrl.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  Text(preferredUrl, style: const TextStyle(fontSize: 11.5, color: AppColors.primaryText)),
                ],
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.of(dialogContext).pop(), child: const Text('Tutup')),
            if (preferredUrl.isNotEmpty)
              FilledButton(
                key: const Key('update-copy-link'),
                onPressed: () async {
                  await Clipboard.setData(ClipboardData(text: preferredUrl));
                  if (!dialogContext.mounted) return;
                  Navigator.of(dialogContext).pop();
                  if (!mounted) return;
                  ScaffoldMessenger.maybeOf(context)
                    ?..hideCurrentSnackBar()
                    ..showSnackBar(
                      const SnackBar(
                        content: Text('Tautan unduhan pembaruan disalin.'),
                        behavior: SnackBarBehavior.floating,
                      ),
                    );
                },
                child: const Text('Salin Tautan'),
              ),
          ],
        ),
      );
    } on Object catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.maybeOf(context)
        ?..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(messageOf(e)), behavior: SnackBarBehavior.floating));
    } finally {
      if (mounted && _checkingUpdate) setState(() => _checkingUpdate = false);
    }
  }

  Future<void> _openDiagnosticsDialog() async {
    final reporter = ref.read(errorReporterProvider);
    final updateChecker = ref.read(appUpdateCheckerProvider);
    final summaryText = reporter.formatDiagnosticSummary(
      appVersion: updateChecker.currentVersion,
      buildNumber: updateChecker.currentBuildNumber,
    );

    await showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        key: const Key('diagnostics-dialog'),
        title: const Text('Diagnostik Aplikasi'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Catatan error ter-sanitasi (bebas token JWT, password, email, maupun nomor HP) untuk keperluan UAT.',
                style: TextStyle(fontSize: 12.5, color: AppColors.muted, height: 1.35),
              ),
              const SizedBox(height: 10),
              SelectableText(
                summaryText,
                key: const Key('diagnostics-summary-text'),
                style: const TextStyle(
                  fontSize: 11.5,
                  color: AppColors.ink,
                  height: 1.35,
                  fontFeatures: [FontFeature.tabularFigures()],
                ),
              ),
            ],
          ),
        ),
        actions: [
          if (reporter.count > 0)
            TextButton(
              key: const Key('diagnostics-clear'),
              onPressed: () {
                reporter.clear();
                Navigator.of(dialogContext).pop();
                if (mounted) setState(() {});
              },
              child: const Text('Bersihkan'),
            ),
          TextButton(onPressed: () => Navigator.of(dialogContext).pop(), child: const Text('Tutup')),
          FilledButton(
            key: const Key('diagnostics-copy'),
            onPressed: () async {
              await Clipboard.setData(ClipboardData(text: summaryText));
              if (!dialogContext.mounted) return;
              Navigator.of(dialogContext).pop();
              if (!mounted) return;
              ScaffoldMessenger.maybeOf(context)
                ?..hideCurrentSnackBar()
                ..showSnackBar(
                  const SnackBar(content: Text('Ringkasan diagnostik disalin.'), behavior: SnackBarBehavior.floating),
                );
            },
            child: const Text('Salin'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final sessionAsync = ref.watch(sessionProvider);
    final summary = ref.watch(syncSummaryProvider).value;
    final updateChecker = ref.watch(appUpdateCheckerProvider);
    final errorReporter = ref.watch(errorReporterProvider);

    return Scaffold(
      backgroundColor: AppColors.canvas,
      appBar: AppBar(
        leading: BackButton(onPressed: () => popOrGo(context, AppRoutes.home)),
        title: const Text('Profil Bisnis'),
      ),
      body: sessionAsync.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (error, _) => Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Text(messageOf(error), textAlign: TextAlign.center),
          ),
        ),
        data: (session) {
          if (session == null) {
            return Center(
              child: Text(
                'Sesi tidak tersedia.',
                key: const Key('profile-no-session'),
                style: Theme.of(context).textTheme.bodySmall,
              ),
            );
          }

          return SingleChildScrollView(
            padding: const EdgeInsets.only(bottom: 28),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                DecoratedBox(
                  decoration: const BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      stops: [0.0, 0.52, 0.52, 1.0],
                      colors: [AppColors.primary, AppColors.primary, AppColors.canvas, AppColors.canvas],
                    ),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(16, 6, 16, 0),
                    child: _StoreIdentityCard(
                      session: session,
                      isInactive: summary?.issue == SyncIssue.businessInactive,
                    ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 22, 16, 0),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const _SectionHeading('SINKRONISASI'),
                      const SizedBox(height: 8),
                      _SyncStatusSection(
                        summary: summary,
                        onSyncNow: () => _runSyncAction(() => ref.read(syncRepositoryProvider).syncNow()),
                        onRetryFailed: () => _runSyncAction(() => ref.read(syncRepositoryProvider).retryFailed()),
                      ),
                      if (session.canExportReports || session.canViewAuditLogs) ...[
                        const SizedBox(height: 24),
                        const _SectionHeading('OPERASIONAL & LAPORAN'),
                        const SizedBox(height: 8),
                        _OperationsSection(
                          onOpenReports: session.canExportReports ? () => context.push(AppRoutes.reports) : null,
                          onOpenAuditLogs: session.canViewAuditLogs ? () => context.push(AppRoutes.auditLogs) : null,
                        ),
                      ],
                      const SizedBox(height: 24),
                      const _SectionHeading('APLIKASI'),
                      const SizedBox(height: 8),
                      _AppUpdateSection(
                        versionLabel: 'v${updateChecker.currentVersion} (${updateChecker.currentBuildNumber})',
                        checking: _checkingUpdate,
                        diagnosticsCount: errorReporter.count,
                        onCheckUpdate: _checkForUpdate,
                        onOpenDiagnostics: _openDiagnosticsDialog,
                      ),
                      const SizedBox(height: 24),
                      const _SectionHeading('SESI AKUN'),
                      const SizedBox(height: 8),
                      _AccountSessionRow(onLogout: () => confirmAndLogout(context, ref)),
                    ],
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}

class _SectionHeading extends StatelessWidget {
  const _SectionHeading(this.title);

  final String title;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(left: 4),
      child: Text(
        title,
        style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, letterSpacing: 0.7, color: AppColors.muted),
      ),
    );
  }
}

class _StoreIdentityCard extends StatelessWidget {
  const _StoreIdentityCard({required this.session, required this.isInactive});

  final AuthSession session;
  final bool isInactive;

  @override
  Widget build(BuildContext context) {
    final dotColor = isInactive ? AppColors.error : AppColors.primary;
    final statusColor = isInactive ? AppColors.error : AppColors.primaryText;

    return Container(
      key: const Key('profile-store-card'),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.white,
        borderRadius: BorderRadius.circular(kCardRadius),
        border: Border.all(color: AppColors.line),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          ProductMonogram(name: session.businessName, size: 52, borderRadius: 14, twoLetter: true),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  session.businessName,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w700,
                    color: AppColors.ink,
                    letterSpacing: -0.2,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  'Kode ${session.businessCode} · ${session.userName} (${session.role.label})',
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 13,
                    color: AppColors.muted,
                    fontFeatures: [FontFeature.tabularFigures()],
                  ),
                ),
                const SizedBox(height: 6),
                Row(
                  key: const Key('profile-business-status'),
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 7,
                      height: 7,
                      decoration: BoxDecoration(color: dotColor, shape: BoxShape.circle),
                    ),
                    const SizedBox(width: 6),
                    Text(
                      isInactive ? 'Nonaktif' : 'Aktif',
                      style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: statusColor),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _SyncStatusSection extends StatelessWidget {
  const _SyncStatusSection({required this.summary, required this.onSyncNow, required this.onRetryFailed});

  final SyncSummary? summary;
  final VoidCallback onSyncNow;
  final VoidCallback onRetryFailed;

  ({String label, Color dot, Color text}) _resolveStatus(SyncSummary? s) {
    if (s == null) {
      return (label: 'Memuat', dot: AppColors.subtle, text: AppColors.muted);
    }
    if (s.issue == SyncIssue.authRequired) {
      return (label: 'Sesi berakhir', dot: AppColors.error, text: AppColors.error);
    }
    if (s.issue == SyncIssue.businessInactive) {
      return (label: 'Toko nonaktif', dot: AppColors.error, text: AppColors.error);
    }
    if (s.isSyncing) {
      return (label: 'Menyinkronkan', dot: AppColors.primary, text: AppColors.primaryText);
    }
    if (s.isOffline) {
      return (label: 'Offline', dot: AppColors.pending, text: AppColors.pendingText);
    }
    if (s.failedCount > 0) {
      return (label: 'Gagal sinkron', dot: AppColors.error, text: AppColors.error);
    }
    if (s.pendingCount > 0) {
      return (label: 'Menunggu sinkron', dot: AppColors.pending, text: AppColors.ink);
    }
    return (label: 'Tersinkron', dot: AppColors.primary, text: AppColors.primaryText);
  }

  @override
  Widget build(BuildContext context) {
    final s = summary;
    final status = _resolveStatus(s);
    final isSyncing = s?.isSyncing ?? false;
    final pendingCount = s?.pendingCount ?? 0;
    final failedCount = s?.failedCount ?? 0;
    final lastSyncedText = s?.lastSyncedAt != null ? formatFullDateTime(s!.lastSyncedAt!) : 'Belum pernah';
    final issueMessage = s?.issue != null ? syncStatusMessage(s!) : null;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          key: const Key('profile-sync-card'),
          padding: const EdgeInsets.symmetric(horizontal: 16),
          decoration: BoxDecoration(
            color: AppColors.white,
            borderRadius: BorderRadius.circular(kCardRadius),
            border: Border.all(color: AppColors.line),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Semantics(
                liveRegion: true,
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  child: Row(
                    children: [
                      const Text('Status', style: TextStyle(fontSize: 13.5, color: AppColors.muted)),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Align(
                          alignment: Alignment.centerRight,
                          child: Row(
                            key: const Key('profile-sync-state'),
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Container(
                                width: 7,
                                height: 7,
                                decoration: BoxDecoration(color: status.dot, shape: BoxShape.circle),
                              ),
                              const SizedBox(width: 6),
                              Flexible(
                                child: Text(
                                  status.label,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600, color: status.text),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const Divider(height: 1, color: AppColors.line),
              _InfoRow(label: 'Sinkron terakhir', value: lastSyncedText, valueKey: const Key('profile-last-synced')),
              const Divider(height: 1, color: AppColors.line),
              _InfoRow(
                label: 'Antrean lokal',
                value: '$pendingCount data',
                valueKey: const Key('profile-pending-count'),
                valueWeight: pendingCount > 0 ? FontWeight.w700 : FontWeight.w500,
                valueColor: pendingCount > 0 ? AppColors.ink : AppColors.muted,
              ),
              const Divider(height: 1, color: AppColors.line),
              _InfoRow(
                label: 'Gagal sinkron',
                value: '$failedCount data',
                valueKey: const Key('profile-failed-count'),
                valueWeight: failedCount > 0 ? FontWeight.w700 : FontWeight.w500,
                valueColor: failedCount > 0 ? AppColors.error : AppColors.muted,
              ),
            ],
          ),
        ),
        if (issueMessage != null) ...[
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(
              color: AppColors.errorTint,
              borderRadius: BorderRadius.circular(kRadius),
              border: Border.all(color: AppColors.error.withValues(alpha: 0.24)),
            ),
            child: Text(
              issueMessage,
              style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: AppColors.error, height: 1.35),
            ),
          ),
        ],
        const SizedBox(height: 14),
        FilledButton(
          key: const Key('profile-sync-now'),
          style: FilledButton.styleFrom(
            minimumSize: const Size.fromHeight(50),
            disabledBackgroundColor: AppColors.primary.withValues(alpha: 0.6),
            disabledForegroundColor: AppColors.white,
          ),
          onPressed: isSyncing ? null : onSyncNow,
          child: isSyncing
              ? const Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2, color: AppColors.white),
                    ),
                    SizedBox(width: 8),
                    Flexible(child: Text('Menyinkronkan...', maxLines: 1, overflow: TextOverflow.ellipsis)),
                  ],
                )
              : const Text('Sinkronkan Sekarang'),
        ),
        if (failedCount > 0) ...[
          const SizedBox(height: 10),
          FilledButton(
            key: const Key('profile-retry-failed'),
            style: FilledButton.styleFrom(
              minimumSize: const Size.fromHeight(kControlHeight),
              backgroundColor: AppColors.error,
              foregroundColor: AppColors.white,
              disabledBackgroundColor: AppColors.error.withValues(alpha: 0.5),
              disabledForegroundColor: AppColors.white,
            ),
            onPressed: isSyncing ? null : onRetryFailed,
            child: const Text('Coba Lagi Data Gagal'),
          ),
        ],
      ],
    );
  }
}

class _OperationsSection extends StatelessWidget {
  const _OperationsSection({this.onOpenReports, this.onOpenAuditLogs});

  final VoidCallback? onOpenReports;
  final VoidCallback? onOpenAuditLogs;

  @override
  Widget build(BuildContext context) {
    return Container(
      key: const Key('profile-operations-card'),
      decoration: BoxDecoration(
        color: AppColors.white,
        borderRadius: BorderRadius.circular(kCardRadius),
        border: Border.all(color: AppColors.line),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (onOpenReports != null)
            _ActionRow(
              rowKey: const Key('profile-open-reports'),
              icon: Icons.assessment_outlined,
              label: 'Laporan & Nilai Aset',
              subtitle: 'Ringkasan modal aset & ekspor CSV',
              borderRadius: BorderRadius.vertical(
                top: const Radius.circular(kCardRadius),
                bottom: onOpenAuditLogs == null ? const Radius.circular(kCardRadius) : Radius.zero,
              ),
              onTap: onOpenReports!,
            ),
          if (onOpenReports != null && onOpenAuditLogs != null)
            const Divider(height: 1, indent: 16, endIndent: 16, color: AppColors.line),
          if (onOpenAuditLogs != null)
            _ActionRow(
              rowKey: const Key('profile-open-audit'),
              icon: Icons.history_outlined,
              label: 'Jejak Audit Aktivitas',
              subtitle: 'Riwayat perubahan produk & transaksi',
              borderRadius: BorderRadius.vertical(
                top: onOpenReports == null ? const Radius.circular(kCardRadius) : Radius.zero,
                bottom: const Radius.circular(kCardRadius),
              ),
              onTap: onOpenAuditLogs!,
            ),
        ],
      ),
    );
  }
}

class _ActionRow extends StatelessWidget {
  const _ActionRow({
    required this.rowKey,
    required this.icon,
    required this.label,
    required this.subtitle,
    required this.borderRadius,
    required this.onTap,
  });

  final Key rowKey;
  final IconData icon;
  final String label;
  final String subtitle;
  final BorderRadius borderRadius;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      type: MaterialType.transparency,
      child: InkWell(
        key: rowKey,
        borderRadius: borderRadius,
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 54),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 11),
            child: Row(
              children: [
                Icon(icon, size: 19, color: AppColors.primaryText),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: AppColors.ink),
                      ),
                      const SizedBox(height: 1),
                      Text(
                        subtitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 12, color: AppColors.muted),
                      ),
                    ],
                  ),
                ),
                const Icon(Icons.chevron_right, size: 19, color: AppColors.subtle),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _AppUpdateSection extends StatelessWidget {
  const _AppUpdateSection({
    required this.versionLabel,
    required this.checking,
    required this.diagnosticsCount,
    required this.onCheckUpdate,
    required this.onOpenDiagnostics,
  });

  final String versionLabel;
  final bool checking;
  final int diagnosticsCount;
  final VoidCallback onCheckUpdate;
  final VoidCallback onOpenDiagnostics;

  @override
  Widget build(BuildContext context) {
    return Container(
      key: const Key('profile-app-card'),
      decoration: BoxDecoration(
        color: AppColors.white,
        borderRadius: BorderRadius.circular(kCardRadius),
        border: Border.all(color: AppColors.line),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: _InfoRow(label: 'Versi aplikasi', value: versionLabel, valueKey: const Key('profile-app-version')),
          ),
          const Divider(height: 1, indent: 16, endIndent: 16, color: AppColors.line),
          Material(
            type: MaterialType.transparency,
            child: InkWell(
              key: const Key('profile-check-update'),
              onTap: checking ? null : onCheckUpdate,
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 50),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 13),
                  child: Row(
                    children: [
                      const Icon(Icons.system_update_outlined, size: 19, color: AppColors.primaryText),
                      const SizedBox(width: 10),
                      const Expanded(
                        child: Text(
                          'Cek Pembaruan',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: AppColors.primaryText),
                        ),
                      ),
                      if (checking)
                        const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(strokeWidth: 2, color: AppColors.primary),
                        )
                      else
                        const Icon(Icons.chevron_right, size: 19, color: AppColors.subtle),
                    ],
                  ),
                ),
              ),
            ),
          ),
          const Divider(height: 1, indent: 16, endIndent: 16, color: AppColors.line),
          Material(
            type: MaterialType.transparency,
            child: InkWell(
              key: const Key('profile-diagnostics'),
              borderRadius: const BorderRadius.vertical(bottom: Radius.circular(kCardRadius)),
              onTap: onOpenDiagnostics,
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 50),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 13),
                  child: Row(
                    children: [
                      const Icon(Icons.monitor_heart_outlined, size: 19, color: AppColors.inkSoft),
                      const SizedBox(width: 10),
                      const Expanded(
                        child: Text(
                          'Diagnostik Aplikasi',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: AppColors.ink),
                        ),
                      ),
                      Text(
                        '$diagnosticsCount catatan',
                        style: const TextStyle(
                          fontSize: 12.5,
                          color: AppColors.muted,
                          fontFeatures: [FontFeature.tabularFigures()],
                        ),
                      ),
                      const SizedBox(width: 4),
                      const Icon(Icons.chevron_right, size: 19, color: AppColors.subtle),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _AccountSessionRow extends StatelessWidget {
  const _AccountSessionRow({required this.onLogout});

  final VoidCallback onLogout;

  @override
  Widget build(BuildContext context) {
    return Material(
      key: const Key('profile-account-card'),
      color: AppColors.white,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(kCardRadius),
        side: const BorderSide(color: AppColors.line),
      ),
      child: InkWell(
        key: const Key('profile-logout'),
        borderRadius: BorderRadius.circular(kCardRadius),
        onTap: onLogout,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 52),
          child: const Padding(
            padding: EdgeInsets.symmetric(horizontal: 16, vertical: 14),
            child: Row(
              children: [
                Icon(Icons.logout, size: 19, color: AppColors.error),
                SizedBox(width: 10),
                Expanded(
                  child: Text(
                    'Keluar dari Akun',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w600, color: AppColors.error),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _InfoRow extends StatelessWidget {
  const _InfoRow({
    required this.label,
    required this.value,
    this.valueKey,
    this.valueColor,
    this.valueWeight = FontWeight.w500,
  });

  final String label;
  final String value;
  final Key? valueKey;
  final Color? valueColor;
  final FontWeight valueWeight;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 14),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            flex: 5,
            child: Text(label, style: const TextStyle(fontSize: 13.5, color: AppColors.muted)),
          ),
          const SizedBox(width: 8),
          Expanded(
            flex: 5,
            child: Text(
              value,
              key: valueKey,
              textAlign: TextAlign.end,
              style: TextStyle(
                fontSize: 13.5,
                fontWeight: valueWeight,
                color: valueColor ?? AppColors.ink,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
