import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:stokflow/core/di/providers.dart';
import 'package:stokflow/core/errors/error_messages.dart';
import 'package:stokflow/core/theme/app_colors.dart';
import 'package:stokflow/core/theme/app_theme.dart';
import 'package:stokflow/domain/entities/sync_summary.dart';
import 'package:stokflow/presentation/lock/app_lock_controller.dart';

/// Layar kunci. Berada di atas Navigator, jadi konfirmasi keluar tampil di tempat, bukan sebagai dialog.
class AppLockScreen extends ConsumerStatefulWidget {
  const AppLockScreen({super.key});

  @override
  ConsumerState<AppLockScreen> createState() => _AppLockScreenState();
}

class _AppLockScreenState extends ConsumerState<AppLockScreen> {
  bool _confirmingLogout = false;
  bool _loggingOut = false;
  String? _logoutError;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(ref.read(appLockProvider.notifier).unlock());
    });
  }

  Future<void> _logOut() async {
    setState(() {
      _loggingOut = true;
      _logoutError = null;
    });
    try {
      await ref.read(appLockProvider.notifier).logOut();
    } on Object catch (e) {
      if (mounted) setState(() => _logoutError = messageOf(e));
    } finally {
      if (mounted) setState(() => _loggingOut = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Material(
      key: const Key('app-lock-screen'),
      color: AppColors.canvas,
      child: SafeArea(
        child: LayoutBuilder(
          builder: (_, constraints) => SingleChildScrollView(
            child: ConstrainedBox(
              constraints: BoxConstraints(minHeight: constraints.maxHeight),
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 420),
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: _confirmingLogout ? _logoutContent() : _lockContent(),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  List<Widget> _lockContent() {
    final lock = ref.watch(appLockProvider);
    final storeName = ref.watch(sessionProvider).value?.businessName ?? '';
    final result = lock.lastResult;
    return [
      const Center(
        child: CircleAvatar(
          radius: 36,
          backgroundColor: AppColors.primaryTint,
          child: Icon(Icons.lock_outline, size: 34, color: AppColors.primaryText),
        ),
      ),
      const SizedBox(height: 18),
      const _LockTitle('StokFlow terkunci'),
      const SizedBox(height: 4),
      _LockText(storeName),
      if (result != null) ...[
        const SizedBox(height: 16),
        Semantics(liveRegion: true, child: _LockText(appLockMessage(result), color: AppColors.inkSoft)),
      ],
      const SizedBox(height: 24),
      FilledButton(
        key: const Key('app-lock-unlock'),
        onPressed: lock.authenticating ? null : () => ref.read(appLockProvider.notifier).unlock(),
        child: const Text('Buka Kunci'),
      ),
      const SizedBox(height: 8),
      TextButton(
        key: const Key('app-lock-use-password'),
        onPressed: lock.authenticating ? null : () => setState(() => _confirmingLogout = true),
        child: const Text('Masuk dengan password', textAlign: TextAlign.center),
      ),
    ];
  }

  List<Widget> _logoutContent() {
    final error = _logoutError;
    return [
      const _LockTitle('Masuk dengan password?'),
      const SizedBox(height: 10),
      _LockText(
        'Anda akan keluar dari akun, lalu masuk lagi dengan password. Perlu internet.\n\n'
        '${_unsyncedNote(ref.watch(syncSummaryProvider).value)}',
        color: AppColors.inkSoft,
      ),
      if (error != null) ...[const SizedBox(height: 12), _LockText(error, color: AppColors.error)],
      const SizedBox(height: 24),
      FilledButton(
        key: const Key('app-lock-logout-confirm'),
        style: FilledButton.styleFrom(
          backgroundColor: AppColors.error,
          minimumSize: const Size(kMinTouchTarget, kMinTouchTarget),
        ),
        onPressed: _loggingOut ? null : _logOut,
        child: const Text('Keluar & Masuk Lagi', textAlign: TextAlign.center),
      ),
      const SizedBox(height: 8),
      TextButton(
        key: const Key('app-lock-logout-cancel'),
        onPressed: _loggingOut ? null : () => setState(() => _confirmingLogout = false),
        child: const Text('Batal'),
      ),
    ];
  }

  /// Peringatan yang sama dengan logout biasa (FR-02): data lokal tidak dihapus.
  String _unsyncedNote(SyncSummary? summary) {
    if (summary != null && !summary.hasUnsynced) return 'Semua data sudah tersinkron.';
    final count = summary == null
        ? 'Mungkin ada data yang belum tersinkron.'
        : '${summary.pendingCount + summary.failedCount} data belum tersinkron.';
    return '$count Data tetap tersimpan di HP ini dan terkirim setelah Anda masuk dengan akun yang sama.';
  }
}

class _LockTitle extends StatelessWidget {
  const _LockTitle(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Text(
    text,
    textAlign: TextAlign.center,
    style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w700, color: AppColors.ink),
  );
}

class _LockText extends StatelessWidget {
  const _LockText(this.text, {this.color = AppColors.muted});

  final String text;
  final Color color;

  @override
  Widget build(BuildContext context) => Text(
    text,
    textAlign: TextAlign.center,
    style: TextStyle(fontSize: 14, height: 1.4, color: color),
  );
}
