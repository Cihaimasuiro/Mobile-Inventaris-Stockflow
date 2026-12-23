import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:stokflow/core/security/device_authenticator.dart';
import 'package:stokflow/core/theme/app_colors.dart';
import 'package:stokflow/core/theme/app_theme.dart';
import 'package:stokflow/presentation/lock/app_lock_controller.dart';

/// Sakelar "Kunci aplikasi" di Profil Bisnis.
class AppLockTile extends ConsumerWidget {
  const AppLockTile({required this.onMessage, super.key});

  final ValueChanged<String> onMessage;

  Future<void> _change(WidgetRef ref, bool enabled) async {
    try {
      final result = await ref.read(appLockProvider.notifier).setEnabled(enabled);
      switch (result) {
        case DeviceAuthResult.success:
          onMessage(enabled ? 'Kunci aplikasi aktif.' : 'Kunci aplikasi dimatikan.');
        case DeviceAuthResult.canceled:
          break;
        case DeviceAuthResult.lockedOut || DeviceAuthResult.unavailable || DeviceAuthResult.failed:
          onMessage(appLockMessage(result));
      }
    } on Object {
      onMessage('Pengaturan kunci gagal disimpan. Coba lagi.');
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final lock = ref.watch(appLockProvider);
    return Material(
      color: AppColors.white,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(kCardRadius),
        side: const BorderSide(color: AppColors.line),
      ),
      child: SwitchListTile(
        key: const Key('profile-app-lock'),
        value: lock.enabled,
        onChanged: lock.loaded && !lock.authenticating ? (value) => _change(ref, value) : null,
        activeTrackColor: AppColors.primaryDark,
        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 2),
        title: const Text(
          'Kunci aplikasi',
          style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: AppColors.ink),
        ),
        subtitle: const Text(
          'Buka StokFlow dengan sidik jari, wajah, atau PIN HP.',
          style: TextStyle(fontSize: 12.5, color: AppColors.muted, height: 1.35),
        ),
      ),
    );
  }
}
