import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:stokflow/core/di/providers.dart';
import 'package:stokflow/core/errors/error_messages.dart';
import 'package:stokflow/core/theme/app_colors.dart';
import 'package:stokflow/core/theme/app_theme.dart';
import 'package:stokflow/domain/entities/enums.dart';
import 'package:stokflow/domain/entities/sync_summary.dart';
import 'package:stokflow/presentation/shared/motion.dart';

/// Teks ringkas status sinkronisasi, atau `null` jika semua aman (tidak ada yang ditampilkan).
String? syncStatusMessage(SyncSummary s) {
  if (s.issue == SyncIssue.authRequired) return 'Sesi berakhir. Login ulang untuk melanjutkan sinkronisasi.';
  if (s.issue == SyncIssue.businessInactive) return 'Layanan toko tidak aktif. Sinkronisasi dihentikan.';
  if (s.isOffline && s.pendingCount > 0) return 'Offline. ${s.pendingCount} data akan dikirim saat online.';
  if (s.isOffline) return 'Offline. Data tetap tersimpan di HP.';
  if (_isWaitingForServer(s)) return 'Server belum menerima ${s.pendingCount} data. Data tetap aman di HP.';
  final parts = [
    if (s.pendingCount > 0) '${s.pendingCount} menunggu sinkron',
    if (s.failedCount > 0) '${s.failedCount} gagal',
  ];
  return parts.isEmpty ? null : parts.join(' • ');
}

/// Server menolak semua kiriman dan tidak ada baris `FAILED` (yang punya pesan dan aksinya sendiri).
bool _isWaitingForServer(SyncSummary s) =>
    s.serverRejecting && !s.isOffline && s.pendingCount > 0 && s.failedCount == 0;

/// Indikator Sync/Pending (FR-19): baris kecil di bawah header. Hilang saat semua tersinkron.
/// Menampilkan aksi "Login ulang" saat `authRequired`, atau "Coba lagi" saat ada baris `FAILED`
/// atau server menolak semua kiriman.
class SyncStatusLine extends ConsumerWidget {
  const SyncStatusLine({super.key});

  Future<void> _relogin(BuildContext context, WidgetRef ref) async {
    try {
      await ref.read(authRepositoryProvider).logout();
    } on Object catch (e) {
      if (!context.mounted) return;
      ScaffoldMessenger.maybeOf(context)
        ?..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(messageOf(e)), behavior: SnackBarBehavior.floating));
    }
  }

  Future<void> _retry(BuildContext context, WidgetRef ref, {required bool hasFailed}) async {
    try {
      final sync = ref.read(syncRepositoryProvider);
      await (hasFailed ? sync.retryFailed() : sync.syncNow());
    } on Object catch (e) {
      if (!context.mounted) return;
      ScaffoldMessenger.maybeOf(context)
        ?..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(messageOf(e)), behavior: SnackBarBehavior.floating));
    }
  }

  IconData _statusIcon(SyncSummary s) {
    if (s.issue == SyncIssue.authRequired) return Icons.lock_outline;
    if (s.issue == SyncIssue.businessInactive) return Icons.block;
    if (s.isOffline) return Icons.cloud_off_outlined;
    if (s.failedCount > 0) return Icons.error_outline;
    return Icons.sync;
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final summary = ref.watch(syncSummaryProvider).value;
    final message = summary == null ? null : syncStatusMessage(summary);
    final duration = AppMotion.duration(context, AppMotion.control);

    Widget banner = const SizedBox.shrink(key: ValueKey('sync-line-hidden'));
    if (summary != null && message != null) {
      final problem = summary.failedCount > 0 || summary.issue != null;
      final color = problem ? AppColors.error : AppColors.pendingText;
      final background = problem ? AppColors.errorTint : AppColors.pendingTint;

      banner = Semantics(
        key: ValueKey('sync-line-$message'),
        liveRegion: true,
        child: Container(
          key: const Key('sync-status-line'),
          width: double.infinity,
          decoration: BoxDecoration(
            color: background,
            border: Border(bottom: BorderSide(color: color.withValues(alpha: 0.18))),
          ),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
          constraints: const BoxConstraints(minHeight: kMinTouchTarget),
          child: Row(
            children: [
              Icon(_statusIcon(summary), color: color, size: 16),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  message,
                  style: TextStyle(color: color, fontSize: 12, fontWeight: FontWeight.w600, height: 1.3),
                ),
              ),
              if (summary.issue == SyncIssue.authRequired)
                TextButton(
                  key: const Key('sync-relogin'),
                  style: TextButton.styleFrom(
                    foregroundColor: AppColors.error,
                    minimumSize: const Size(kMinTouchTarget, kMinTouchTarget),
                    padding: const EdgeInsets.symmetric(horizontal: 10),
                  ),
                  onPressed: () => _relogin(context, ref),
                  child: const Text('Login ulang'),
                )
              else if (summary.issue == null && (summary.failedCount > 0 || _isWaitingForServer(summary)))
                TextButton(
                  key: const Key('sync-retry'),
                  style: TextButton.styleFrom(
                    foregroundColor: color,
                    minimumSize: const Size(kMinTouchTarget, kMinTouchTarget),
                    padding: const EdgeInsets.symmetric(horizontal: 10),
                  ),
                  onPressed: summary.isSyncing ? null : () => _retry(context, ref, hasFailed: summary.failedCount > 0),
                  child: Text(summary.isSyncing ? 'Mencoba...' : 'Coba lagi'),
                ),
            ],
          ),
        ),
      );
    }

    return AnimatedSize(
      duration: duration,
      curve: AppMotion.easeOut,
      alignment: Alignment.topCenter,
      child: AnimatedSwitcher(duration: duration, switchInCurve: AppMotion.easeOut, child: banner),
    );
  }
}
