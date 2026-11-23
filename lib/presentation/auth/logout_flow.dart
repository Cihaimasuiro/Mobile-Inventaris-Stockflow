import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:stokflow/core/di/providers.dart';
import 'package:stokflow/core/errors/error_messages.dart';
import 'package:stokflow/core/theme/app_colors.dart';
import 'package:stokflow/core/theme/app_theme.dart';
import 'package:stokflow/domain/repositories/auth_repository.dart';

enum _LogoutChoice { cancel, syncFirst, logout }

void _showFeedback(BuildContext context, String message) {
  if (!context.mounted) return;
  ScaffoldMessenger.maybeOf(context)
    ?..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(message), behavior: SnackBarBehavior.floating));
}

Future<void> _performLogout(BuildContext context, AuthRepository authRepo) async {
  try {
    await authRepo.logout();
  } on Object catch (e) {
    if (context.mounted) _showFeedback(context, messageOf(e));
  }
}

/// Logout dengan konfirmasi dan peringatan data belum tersinkron (FR-02).
/// Dipanggil dari Profil Bisnis (`ProfileScreen`) dan Beranda (`HomeScreen`).
///
/// Jika semua data sudah tersinkron -> tampilkan dialog konfirmasi ringkas (mencegah logout tak sengaja).
/// Jika masih ada data PENDING/FAILED atau status belum diketahui -> tampilkan peringatan dengan opsi
/// batal, sinkronkan dulu, atau tetap keluar. Data lokal TIDAK dihapus saat logout; ia tetap tersimpan
/// di HP dan terkirim kembali saat login dengan akun yang sama.
Future<void> confirmAndLogout(BuildContext context, WidgetRef ref) async {
  final authRepo = ref.read(authRepositoryProvider);
  final syncRepo = ref.read(syncRepositoryProvider);
  // Nilai terbaru yang sudah dipancarkan stream. `ProfileScreen` dan `HomeScreen` mengamati `syncSummaryProvider`;
  // jika nilainya belum diketahui, anggap BELUM aman dan tetap beri peringatan (fail-safe).
  final summary = ref.read(syncSummaryProvider).value;
  if (!context.mounted) return;

  if (summary != null && !summary.hasUnsynced) {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        key: const Key('logout-synced-confirm'),
        title: const Text('Keluar dari toko?'),
        content: const Text(
          'Semua data sudah tersinkron ke server. Anda bisa masuk kembali kapan saja dengan akun ini.',
        ),
        actions: [
          TextButton(
            key: const Key('logout-cancel'),
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Batal'),
          ),
          FilledButton(
            key: const Key('logout-confirm'),
            style: FilledButton.styleFrom(minimumSize: const Size(88, kMinTouchTarget)),
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Keluar'),
          ),
        ],
      ),
    );
    if (confirmed == true && context.mounted) {
      await _performLogout(context, authRepo);
    }
    return;
  }

  final String status;
  if (summary == null) {
    status = 'Status sinkronisasi belum diketahui.';
  } else if (summary.pendingCount > 0 && summary.failedCount > 0) {
    status = '${summary.pendingCount} menunggu sinkron dan ${summary.failedCount} gagal.';
  } else if (summary.pendingCount > 0) {
    status = '${summary.pendingCount} menunggu sinkron.';
  } else {
    status = '${summary.failedCount} gagal sinkron.';
  }

  final choice = await showDialog<_LogoutChoice>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      key: const Key('logout-warning'),
      title: const Text('Ada data belum tersinkron'),
      content: Text(
        '$status\n\n'
        'Data tetap tersimpan di HP dan akan terkirim saat Anda login lagi dengan akun yang sama. '
        'Jika HP rusak atau hilang sebelum itu, data ini ikut hilang.',
      ),
      actions: [
        TextButton(
          key: const Key('logout-cancel'),
          onPressed: () => Navigator.pop(dialogContext, _LogoutChoice.cancel),
          child: const Text('Batal'),
        ),
        TextButton(
          key: const Key('logout-sync'),
          onPressed: () => Navigator.pop(dialogContext, _LogoutChoice.syncFirst),
          child: const Text('Sinkronkan dulu'),
        ),
        TextButton(
          key: const Key('logout-confirm'),
          style: TextButton.styleFrom(foregroundColor: AppColors.error),
          onPressed: () => Navigator.pop(dialogContext, _LogoutChoice.logout),
          child: const Text('Tetap keluar'),
        ),
      ],
    ),
  );

  switch (choice) {
    case _LogoutChoice.syncFirst:
      try {
        await syncRepo.syncNow();
      } on Object catch (e) {
        if (context.mounted) _showFeedback(context, messageOf(e));
        return;
      }
      // Beri satu putaran microtask agar stream `syncSummaryProvider` menerima hasil terbaru.
      await Future<void>.microtask(() {});
      if (!context.mounted) return;
      final after = ref.read(syncSummaryProvider).value;
      if (after != null && !after.hasUnsynced) {
        _showFeedback(context, 'Semua data berhasil tersinkron.');
        await _performLogout(context, authRepo);
      } else if (after != null && after.isOffline) {
        _showFeedback(context, 'Perangkat sedang offline. Sinkronisasi belum bisa dilakukan.');
      } else if (after != null && after.failedCount > 0) {
        _showFeedback(
          context,
          'Sinkronisasi selesai, masih ada ${after.failedCount} data gagal. Periksa Riwayat terlebih dahulu.',
        );
      } else {
        _showFeedback(context, 'Masih ada data yang belum tersinkron. Coba lagi nanti.');
      }
    case _LogoutChoice.logout:
      if (context.mounted) await _performLogout(context, authRepo);
    case _LogoutChoice.cancel || null:
      break;
  }
}
