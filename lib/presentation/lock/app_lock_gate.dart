import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:stokflow/core/theme/app_colors.dart';
import 'package:stokflow/presentation/lock/app_lock_controller.dart';
import 'package:stokflow/presentation/lock/app_lock_screen.dart';

/// Menutup seluruh aplikasi dengan layar kunci tanpa membuang isinya, sehingga keranjang atau
/// formulir yang belum disimpan tetap ada setelah kunci dibuka.
class AppLockGate extends ConsumerStatefulWidget {
  const AppLockGate({required this.child, super.key});

  final Widget child;

  @override
  ConsumerState<AppLockGate> createState() => _AppLockGateState();
}

class _AppLockGateState extends ConsumerState<AppLockGate> with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    // Terdaftar sebelum Router (anak widget ini), jadi [didPopRoute] di sini diperiksa lebih dulu.
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final controller = ref.read(appLockProvider.notifier);
    switch (state) {
      case AppLifecycleState.hidden || AppLifecycleState.paused:
        controller.onBackground();
      case AppLifecycleState.resumed:
        controller.onResume();
      case AppLifecycleState.inactive || AppLifecycleState.detached:
        break;
    }
  }

  /// Selama terkunci, tombol kembali Android tidak boleh menutup layar di baliknya.
  @override
  Future<bool> didPopRoute() async => ref.read(appCoveredProvider);

  @override
  Widget build(BuildContext context) {
    final covered = ref.watch(appCoveredProvider);
    final loaded = ref.watch(appLockProvider.select((lock) => lock.loaded));

    return Stack(
      fit: StackFit.expand,
      children: [
        ExcludeSemantics(
          excluding: covered,
          child: ExcludeFocus(
            excluding: covered,
            child: AbsorbPointer(absorbing: covered, child: widget.child),
          ),
        ),
        if (covered) loaded ? const AppLockScreen() : const ColoredBox(color: AppColors.canvas),
      ],
    );
  }
}
