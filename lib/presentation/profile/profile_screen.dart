import 'package:flutter_riverpod/flutter_riverpod.dart';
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
/// Menampilkan identitas toko & pemilik, status sinkronisasi offline-first, dan tombol keluar akun.
class ProfileScreen extends ConsumerWidget {
  const ProfileScreen({super.key});

  Future<void> _runSyncAction(BuildContext context, Future<void> Function() action) async {
    try {
      await action();
    } on Object catch (e) {
      if (!context.mounted) return;
      ScaffoldMessenger.maybeOf(context)
        ?..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(messageOf(e)), behavior: SnackBarBehavior.floating));
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final sessionAsync = ref.watch(sessionProvider);
    final summary = ref.watch(syncSummaryProvider).value;

    return Scaffold(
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
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _StoreIdentityCard(session: session, isInactive: summary?.issue == SyncIssue.businessInactive),
                const SizedBox(height: 12),
                _SyncStatusCard(
                  summary: summary,
                  onSyncNow: () => _runSyncAction(context, () => ref.read(syncRepositoryProvider).syncNow()),
                  onRetryFailed: () => _runSyncAction(context, () => ref.read(syncRepositoryProvider).retryFailed()),
                ),
                const SizedBox(height: 12),
                _AccountSessionCard(onLogout: () => confirmAndLogout(context, ref)),
              ],
            ),
          );
        },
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
    return Container(
      key: const Key('profile-store-card'),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.white,
        borderRadius: BorderRadius.circular(kRadius),
        border: Border.all(color: AppColors.line),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ProductMonogram(name: session.businessName),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: Text(
                        session.businessName,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: AppColors.ink),
                      ),
                    ),
                    const SizedBox(width: 8),
                    _StatusPill(
                      key: const Key('profile-business-status'),
                      label: isInactive ? 'Nonaktif' : 'Aktif',
                      background: isInactive ? AppColors.errorTint : AppColors.primaryTint,
                      foreground: isInactive ? AppColors.error : AppColors.primaryText,
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                Text(
                  'Kode Toko: ${session.businessCode}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: AppColors.inkSoft,
                    fontFeatures: [FontFeature.tabularFigures()],
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  'Pemilik: ${session.userName} (Owner)',
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 13, color: AppColors.muted),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _SyncStatusCard extends StatelessWidget {
  const _SyncStatusCard({required this.summary, required this.onSyncNow, required this.onRetryFailed});

  final SyncSummary? summary;
  final VoidCallback onSyncNow;
  final VoidCallback onRetryFailed;

  ({String label, IconData icon, Color bg, Color fg}) _resolveStatus(SyncSummary? s) {
    if (s == null) {
      return (label: 'Memuat', icon: Icons.sync, bg: AppColors.surfaceAlt, fg: AppColors.inkSoft);
    }
    if (s.issue == SyncIssue.authRequired) {
      return (label: 'Sesi berakhir', icon: Icons.lock_outline, bg: AppColors.errorTint, fg: AppColors.error);
    }
    if (s.issue == SyncIssue.businessInactive) {
      return (label: 'Toko nonaktif', icon: Icons.block, bg: AppColors.errorTint, fg: AppColors.error);
    }
    if (s.isSyncing) {
      return (label: 'Menyinkronkan', icon: Icons.sync, bg: AppColors.primarySoft, fg: AppColors.primaryText);
    }
    if (s.isOffline) {
      return (label: 'Offline', icon: Icons.cloud_off_outlined, bg: AppColors.pendingTint, fg: AppColors.pendingText);
    }
    if (s.failedCount > 0) {
      return (label: 'Gagal sinkron', icon: Icons.error_outline, bg: AppColors.errorTint, fg: AppColors.error);
    }
    if (s.pendingCount > 0) {
      return (label: 'Menunggu sinkron', icon: Icons.schedule, bg: AppColors.pendingTint, fg: AppColors.pendingText);
    }
    return (label: 'Tersinkron', icon: Icons.cloud_done_outlined, bg: AppColors.primaryTint, fg: AppColors.primaryText);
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

    return Container(
      key: const Key('profile-sync-card'),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.white,
        borderRadius: BorderRadius.circular(kRadius),
        border: Border.all(color: AppColors.line),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(
            liveRegion: true,
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    'Sinkronisasi Data',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                ),
                const SizedBox(width: 8),
                _StatusPill(
                  key: const Key('profile-sync-state'),
                  label: status.label,
                  icon: status.icon,
                  background: status.bg,
                  foreground: status.fg,
                ),
              ],
            ),
          ),
          if (issueMessage != null) ...[
            const SizedBox(height: 10),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              decoration: BoxDecoration(
                color: AppColors.errorTint,
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: AppColors.error.withValues(alpha: 0.24)),
              ),
              child: Text(
                issueMessage,
                style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: AppColors.error, height: 1.3),
              ),
            ),
          ],
          const SizedBox(height: 12),
          const Divider(height: 1, color: AppColors.line),
          _InfoRow(label: 'Sinkronisasi Terakhir', value: lastSyncedText, valueKey: const Key('profile-last-synced')),
          const Divider(height: 1, color: AppColors.line),
          _InfoRow(
            label: 'Menunggu Sinkron',
            value: '$pendingCount data',
            valueKey: const Key('profile-pending-count'),
            valueColor: pendingCount > 0 ? AppColors.pendingText : AppColors.ink,
          ),
          const Divider(height: 1, color: AppColors.line),
          _InfoRow(
            label: 'Gagal Sinkron',
            value: '$failedCount data',
            valueKey: const Key('profile-failed-count'),
            valueColor: failedCount > 0 ? AppColors.error : AppColors.ink,
          ),
          const SizedBox(height: 12),
          FilledButton(
            key: const Key('profile-sync-now'),
            style: FilledButton.styleFrom(
              minimumSize: const Size.fromHeight(kControlHeight),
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
      ),
    );
  }
}

class _AccountSessionCard extends StatelessWidget {
  const _AccountSessionCard({required this.onLogout});

  final VoidCallback onLogout;

  @override
  Widget build(BuildContext context) {
    return Container(
      key: const Key('profile-account-card'),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.white,
        borderRadius: BorderRadius.circular(kRadius),
        border: Border.all(color: AppColors.line),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('Akun & Sesi', style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 10),
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: AppColors.primarySoft,
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: AppColors.primaryLine),
            ),
            child: const Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: EdgeInsets.only(top: 1),
                  child: Icon(Icons.offline_pin_outlined, color: AppColors.primaryText, size: 18),
                ),
                SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Semua data tersimpan aman di HP dan tersinkron otomatis saat koneksi tersedia.',
                    style: TextStyle(fontSize: 12, color: AppColors.primaryText, height: 1.35),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          OutlinedButton.icon(
            key: const Key('profile-logout'),
            style: OutlinedButton.styleFrom(
              minimumSize: const Size.fromHeight(kControlHeight),
              backgroundColor: AppColors.errorTint,
              foregroundColor: AppColors.error,
              side: BorderSide(color: AppColors.error.withValues(alpha: 0.35)),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(kRadius)),
            ),
            onPressed: onLogout,
            icon: const Icon(Icons.logout, size: 18),
            label: const Text('Keluar dari Akun'),
          ),
        ],
      ),
    );
  }
}

class _InfoRow extends StatelessWidget {
  const _InfoRow({required this.label, required this.value, this.valueKey, this.valueColor});

  final String label;
  final String value;
  final Key? valueKey;
  final Color? valueColor;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            flex: 5,
            child: Text(label, style: const TextStyle(fontSize: 12, color: AppColors.muted)),
          ),
          const SizedBox(width: 8),
          Expanded(
            flex: 5,
            child: Text(
              value,
              key: valueKey,
              textAlign: TextAlign.end,
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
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

class _StatusPill extends StatelessWidget {
  const _StatusPill({required this.label, required this.background, required this.foreground, this.icon, super.key});

  final String label;
  final Color background;
  final Color foreground;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(color: background, borderRadius: BorderRadius.circular(6)),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[Icon(icon, size: 13, color: foreground), const SizedBox(width: 4)],
          Text(
            label,
            style: TextStyle(color: foreground, fontSize: 11, fontWeight: FontWeight.w700),
          ),
        ],
      ),
    );
  }
}
