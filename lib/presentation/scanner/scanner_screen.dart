import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:stokflow/core/di/providers.dart';
import 'package:stokflow/core/errors/error_messages.dart';
import 'package:stokflow/core/router/app_router.dart';
import 'package:stokflow/core/theme/app_colors.dart';
import 'package:stokflow/core/theme/app_theme.dart';
import 'package:stokflow/core/utils/rupiah_formatter.dart';
import 'package:stokflow/domain/entities/product.dart';
import 'package:stokflow/domain/validation/product_input_validator.dart';
import 'package:stokflow/presentation/lock/app_lock_controller.dart';
import 'package:stokflow/presentation/shared/back_navigation.dart';
import 'package:stokflow/presentation/shared/motion.dart';

/// Builder opsional untuk mengganti preview kamera asli (berguna untuk widget test tanpa hardware kamera).
typedef ScannerViewBuilder = Widget Function(BuildContext context, void Function(String code) onDetectCode);

/// Provider DI opsional untuk menyuntikkan tampilan scanner palsu pada pengujian tanpa hardware kamera.
final scannerViewBuilderProvider = Provider<ScannerViewBuilder?>((ref) => null);

/// Layar 04: Scanner Kamera (FR-06, FR-11, Section 20).
///
/// Jika [pickOnly] bernilai `true`, layar langsung `pop(code)` saat barcode terdeteksi
/// (dipakai oleh form tambah/edit produk dan keranjang transaksi). Jika `false`, layar mencari
/// produk aktif di database lokal dan menampilkan kartu hasil di bagian bawah.
class ScannerScreen extends ConsumerStatefulWidget {
  const ScannerScreen({this.pickOnly = false, this.scannerBuilder, super.key});

  final bool pickOnly;
  final ScannerViewBuilder? scannerBuilder;

  @override
  ConsumerState<ScannerScreen> createState() => _ScannerScreenState();
}

class _ScannerScreenState extends ConsumerState<ScannerScreen> with WidgetsBindingObserver {
  MobileScannerController? _controller;
  bool _isProcessing = false;
  bool _hasCameraError = false;
  _ScanResult? _result;

  bool get _usesHardwareCamera => widget.scannerBuilder == null && ref.read(scannerViewBuilderProvider) == null;

  @override
  void initState() {
    super.initState();
    if (_usesHardwareCamera) {
      WidgetsBinding.instance.addObserver(this);
      final controller = MobileScannerController(autoStart: false);
      controller.addListener(_onControllerChanged);
      _controller = controller;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _result == null) {
          unawaited(_startCamera());
        }
      });
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final controller = _controller;
    if (controller == null) return;

    switch (state) {
      case AppLifecycleState.resumed:
        // Selalu coba nyalakan ulang kamera saat kembali ke aplikasi (termasuk setelah
        // pengguna mengaktifkan izin kamera di Pengaturan) selama kartu hasil tidak terbuka.
        if (_result == null && !_isProcessing) {
          unawaited(_startCamera());
        }
      case AppLifecycleState.inactive:
      case AppLifecycleState.paused:
        if (controller.value.isRunning) {
          unawaited(_stopCamera());
        }
      case AppLifecycleState.detached:
      case AppLifecycleState.hidden:
        break;
    }
  }

  @override
  void dispose() {
    final controller = _controller;
    if (controller != null) {
      WidgetsBinding.instance.removeObserver(this);
      controller.removeListener(_onControllerChanged);
      unawaited(_disposeController(controller));
    }
    super.dispose();
  }

  void _onControllerChanged() {
    final hasError = _controller?.value.error != null;
    if (hasError != _hasCameraError && mounted) {
      setState(() => _hasCameraError = hasError);
    }
  }

  Future<void> _disposeController(MobileScannerController controller) async {
    try {
      await controller.dispose();
    } on Object {
      // Abaikan error platform saat melepas kamera (mis. environment tanpa hardware).
    }
  }

  Future<void> _startCamera() async {
    final controller = _controller;
    if (controller == null || ref.read(appCoveredProvider)) return;
    if (controller.value.isRunning || controller.value.isStarting) return;
    try {
      await controller.start();
      if (!mounted) return;
      final hasError = controller.value.error != null;
      if (hasError != _hasCameraError) {
        setState(() => _hasCameraError = hasError);
      }
    } on MobileScannerException catch (error) {
      if (error.errorCode == MobileScannerErrorCode.controllerInitializing) return;
      if (mounted && !_hasCameraError) {
        setState(() => _hasCameraError = true);
      }
    } on Object {
      if (mounted && !_hasCameraError) {
        setState(() => _hasCameraError = true);
      }
    }
  }

  Future<void> _pauseCamera() async {
    final controller = _controller;
    if (controller == null || !controller.value.isRunning) return;
    try {
      await controller.pause();
    } on Object {
      await _stopCamera();
    }
  }

  Future<void> _stopCamera() async {
    final controller = _controller;
    if (controller == null) return;
    try {
      await controller.stop();
    } on Object {
      // Abaikan error saat menghentikan kamera di transisi lifecycle.
    }
  }

  /// Kamera mati selama layar kunci tampil dan menyala lagi setelah kunci dibuka. Bila aplikasi belum
  /// aktif sepenuhnya, [didChangeAppLifecycleState] yang menyalakannya saat `resumed`.
  void _onCoveredChanged(bool covered) {
    if (covered) {
      if (_controller?.value.isRunning ?? false) unawaited(_stopCamera());
      return;
    }
    final lifecycle = WidgetsBinding.instance.lifecycleState;
    final active = lifecycle == null || lifecycle == AppLifecycleState.resumed;
    if (active && _result == null && !_isProcessing) unawaited(_startCamera());
  }

  void _retryCamera() {
    if (_hasCameraError && mounted) {
      setState(() => _hasCameraError = false);
    }
    unawaited(_startCamera());
  }

  Future<void> _toggleFlash() async {
    final controller = _controller;
    if (controller == null) return;
    final state = controller.value;
    if (_hasCameraError ||
        state.error != null ||
        !state.isInitialized ||
        !state.isRunning ||
        state.torchState == TorchState.unavailable) {
      return;
    }
    try {
      await controller.toggleTorch();
    } on Object {
      // Torch tidak tersedia atau gagal diakses; jangan crash.
    }
  }

  void _onCameraDetect(BarcodeCapture capture) {
    for (final barcode in capture.barcodes) {
      final raw = barcode.rawValue ?? barcode.displayValue;
      if (raw != null && raw.trim().isNotEmpty) {
        unawaited(_handleDetectedCode(raw));
        return;
      }
    }
  }

  Future<void> _handleDetectedCode(String rawCode, {bool force = false}) async {
    final code = rawCode.trim();
    if (code.isEmpty) return;
    if (!mounted || _isProcessing || ref.read(appCoveredProvider)) return;
    if (!force && _result != null) return;

    unawaited(HapticFeedback.mediumImpact());

    if (widget.pickOnly) {
      _isProcessing = true;
      unawaited(_pauseCamera());
      if (mounted) {
        context.pop(code);
      }
      return;
    }

    setState(() {
      _isProcessing = true;
      if (force) _result = null;
    });
    unawaited(_pauseCamera());

    try {
      final product = await ref.read(productRepositoryProvider).findByBarcode(code);
      if (!mounted) return;
      setState(() {
        _result = _ScanResult(code: code, product: product);
        _isProcessing = false;
      });
    } on Object catch (error) {
      if (!mounted) return;
      setState(() => _isProcessing = false);
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(messageOf(error)), behavior: SnackBarBehavior.floating));
      if (_result == null) {
        unawaited(_startCamera());
      }
    }
  }

  void _rescan() {
    setState(() {
      _result = null;
      _isProcessing = false;
    });
    unawaited(_startCamera());
  }

  Future<void> _openManualInputDialog() async {
    final code = await showDialog<String>(
      context: context,
      builder: (_) => _ManualBarcodeDialog(pickOnly: widget.pickOnly),
    );
    if (!mounted || code == null) return;
    await _handleDetectedCode(code, force: true);
  }

  Widget _buildCameraLayer(ScannerViewBuilder? customBuilder) {
    if (customBuilder != null) {
      return customBuilder(context, (code) => unawaited(_handleDetectedCode(code)));
    }

    final controller = _controller;
    if (controller == null) {
      return const ColoredBox(color: AppColors.ink);
    }

    return MobileScanner(
      controller: controller,
      onDetect: _onCameraDetect,
      placeholderBuilder: (_) => const ColoredBox(color: AppColors.ink),
      errorBuilder: (_, _) => const ColoredBox(color: AppColors.ink),
    );
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(appCoveredProvider, (_, covered) => _onCoveredChanged(covered));
    final customBuilder = widget.scannerBuilder ?? ref.watch(scannerViewBuilderProvider);
    final result = _result;
    final showCameraError = customBuilder == null && (_hasCameraError || _controller?.value.error != null);

    return Scaffold(
      backgroundColor: AppColors.ink,
      body: Stack(
        fit: StackFit.expand,
        children: [
          Positioned.fill(child: _buildCameraLayer(customBuilder)),
          SafeArea(
            child: Column(
              children: [
                _TopOverlayBar(
                  controller: _controller,
                  hasCameraError: showCameraError,
                  onBack: () => popOrGo(context, AppRoutes.home),
                  onToggleFlash: _toggleFlash,
                ),
                Expanded(
                  child: showCameraError
                      ? (result != null
                            ? const SizedBox.shrink()
                            : _CameraErrorView(onManualInput: _openManualInputDialog, onRetry: _retryCamera))
                      : _ViewfinderOverlay(compact: result != null, onManualInput: _openManualInputDialog),
                ),
                AnimatedSize(
                  duration: AppMotion.duration(context, AppMotion.control),
                  curve: AppMotion.easeOut,
                  alignment: Alignment.bottomCenter,
                  child: result != null
                      ? _ScanResultSheet(
                          result: result,
                          onAddToCart: (product) =>
                              context.pushReplacement('${AppRoutes.newTransaction}?productId=${product.id}'),
                          onViewDetail: (product) => context.pushReplacement(AppRoutes.product(product.id)),
                          onCreateProduct: (code) =>
                              context.pushReplacement('${AppRoutes.newProduct}?barcode=${Uri.encodeComponent(code)}'),
                          onRescan: _rescan,
                        )
                      : const SizedBox.shrink(),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _ScanResult {
  const _ScanResult({required this.code, required this.product});

  final String code;
  final Product? product;
}

class _TopOverlayBar extends StatelessWidget {
  const _TopOverlayBar({
    required this.controller,
    required this.hasCameraError,
    required this.onBack,
    required this.onToggleFlash,
  });

  final MobileScannerController? controller;
  final bool hasCameraError;
  final VoidCallback onBack;
  final VoidCallback onToggleFlash;

  Widget _buildFlashButton(BuildContext context, {required bool torchOn, required bool enabled}) {
    final activeBg = torchOn ? AppColors.pending.withValues(alpha: 0.28) : Colors.black.withValues(alpha: 0.45);
    final disabledBg = Colors.black.withValues(alpha: 0.28);
    final fg = torchOn ? AppColors.pending : AppColors.white;
    final disabledFg = AppColors.white.withValues(alpha: 0.45);

    return Semantics(
      toggled: torchOn,
      label: enabled ? (torchOn ? 'Matikan flash' : 'Nyalakan flash') : 'Flash tidak tersedia',
      child: TextButton(
        key: const Key('scanner-flash'),
        style: TextButton.styleFrom(
          minimumSize: const Size(kMinTouchTarget, kMinTouchTarget),
          padding: const EdgeInsets.symmetric(horizontal: 14),
          backgroundColor: activeBg,
          disabledBackgroundColor: disabledBg,
          foregroundColor: fg,
          disabledForegroundColor: disabledFg,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(999),
            side: BorderSide(
              color: torchOn && enabled
                  ? AppColors.pending.withValues(alpha: 0.6)
                  : AppColors.white.withValues(alpha: 0.16),
            ),
          ),
        ),
        onPressed: enabled ? onToggleFlash : null,
        child: ExcludeSemantics(
          child: Row(
            mainAxisSize: MainAxisSize.min,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              AnimatedSwitcher(
                duration: AppMotion.duration(context, AppMotion.micro),
                transitionBuilder: (child, animation) => ScaleTransition(scale: animation, child: child),
                child: Icon(torchOn ? Icons.flash_on : Icons.bolt, key: ValueKey(torchOn), size: 16),
              ),
              const SizedBox(width: 4),
              const Text('Flash', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final currentController = controller;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      child: Row(
        children: [
          IconButton(
            key: const Key('scanner-back'),
            tooltip: 'Kembali',
            onPressed: onBack,
            style: IconButton.styleFrom(
              backgroundColor: Colors.black.withValues(alpha: 0.45),
              foregroundColor: AppColors.white,
              side: BorderSide(color: AppColors.white.withValues(alpha: 0.16)),
              minimumSize: const Size(kMinTouchTarget, kMinTouchTarget),
              fixedSize: const Size(kMinTouchTarget, kMinTouchTarget),
            ),
            icon: const Icon(Icons.arrow_back, size: 20),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Semantics(
              header: true,
              child: const Text(
                'Scan Barcode',
                textAlign: TextAlign.center,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(color: AppColors.white, fontSize: 16, fontWeight: FontWeight.w700),
              ),
            ),
          ),
          const SizedBox(width: 8),
          if (currentController != null)
            ValueListenableBuilder<MobileScannerState>(
              valueListenable: currentController,
              builder: (_, state, _) {
                final torchOn = state.torchState == TorchState.on;
                final enabled =
                    !hasCameraError &&
                    state.error == null &&
                    state.isInitialized &&
                    state.isRunning &&
                    state.torchState != TorchState.unavailable;
                return _buildFlashButton(context, torchOn: torchOn, enabled: enabled);
              },
            )
          else
            _buildFlashButton(context, torchOn: false, enabled: false),
        ],
      ),
    );
  }
}

class _ViewfinderOverlay extends StatelessWidget {
  const _ViewfinderOverlay({required this.compact, required this.onManualInput});

  final bool compact;
  final VoidCallback onManualInput;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final maxHeight = constraints.maxHeight;
        final isTight = compact || maxHeight < 260;
        final frameHeight = isTight ? (maxHeight * 0.42).clamp(64.0, 140.0) : (maxHeight * 0.46).clamp(110.0, 210.0);
        final frameWidth = (constraints.maxWidth - 64).clamp(180.0, 260.0);

        return Center(
          child: SingleChildScrollView(
            physics: const NeverScrollableScrollPhysics(),
            padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 8),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                IgnorePointer(
                  child: ExcludeSemantics(
                    child: SizedBox(
                      width: frameWidth,
                      height: frameHeight,
                      child: CustomPaint(
                        painter: const _ViewfinderPainter(),
                        child: const Center(
                          child: Padding(
                            padding: EdgeInsets.symmetric(horizontal: 14),
                            child: Divider(height: 2, thickness: 2, color: AppColors.primary),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
                if (!isTight) ...[
                  const SizedBox(height: 16),
                  const IgnorePointer(
                    child: Text(
                      'Arahkan ke barcode produk',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: AppColors.white, fontSize: 12.5, fontWeight: FontWeight.w500),
                    ),
                  ),
                ],
                SizedBox(height: isTight ? 12 : 10),
                TextButton.icon(
                  key: const Key('scanner-manual-input'),
                  style: TextButton.styleFrom(
                    minimumSize: const Size(kMinTouchTarget, kMinTouchTarget),
                    padding: const EdgeInsets.symmetric(horizontal: 18),
                    backgroundColor: Colors.black.withValues(alpha: 0.48),
                    foregroundColor: AppColors.white,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(999),
                      side: BorderSide(color: AppColors.white.withValues(alpha: 0.18)),
                    ),
                  ),
                  onPressed: onManualInput,
                  icon: const Icon(Icons.keyboard_outlined, size: 18),
                  label: const Text('Input Manual', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _ViewfinderPainter extends CustomPainter {
  const _ViewfinderPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = AppColors.primary
      ..strokeWidth = 3.2
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round;

    const cornerLength = 26.0;
    const radius = 14.0;
    final w = size.width;
    final h = size.height;

    final path = Path()
      // Kiri atas
      ..moveTo(0, cornerLength)
      ..lineTo(0, radius)
      ..arcToPoint(const Offset(radius, 0), radius: const Radius.circular(radius))
      ..lineTo(cornerLength, 0)
      // Kanan atas
      ..moveTo(w - cornerLength, 0)
      ..lineTo(w - radius, 0)
      ..arcToPoint(Offset(w, radius), radius: const Radius.circular(radius))
      ..lineTo(w, cornerLength)
      // Kanan bawah
      ..moveTo(w, h - cornerLength)
      ..lineTo(w, h - radius)
      ..arcToPoint(Offset(w - radius, h), radius: const Radius.circular(radius))
      ..lineTo(w - cornerLength, h)
      // Kiri bawah
      ..moveTo(cornerLength, h)
      ..lineTo(radius, h)
      ..arcToPoint(Offset(0, h - radius), radius: const Radius.circular(radius))
      ..lineTo(0, h - cornerLength);

    canvas.drawPath(path, paint);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

class _CameraErrorView extends StatelessWidget {
  const _CameraErrorView({required this.onManualInput, required this.onRetry});

  final VoidCallback onManualInput;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.videocam_off_outlined, color: AppColors.subtle, size: 44),
            const SizedBox(height: 12),
            const Text(
              'Kamera tidak dapat diakses. Periksa izin kamera atau gunakan Input Manual.',
              key: Key('scanner-camera-error'),
              textAlign: TextAlign.center,
              style: TextStyle(color: AppColors.white, fontSize: 14, height: 1.45),
            ),
            const SizedBox(height: 16),
            FilledButton.icon(
              key: const Key('scanner-error-manual-input'),
              style: FilledButton.styleFrom(
                minimumSize: const Size(180, kControlHeight),
                backgroundColor: AppColors.primaryDark,
                foregroundColor: AppColors.white,
              ),
              onPressed: onManualInput,
              icon: const Icon(Icons.keyboard_outlined, size: 18),
              label: const Text('Input Manual'),
            ),
            const SizedBox(height: 8),
            TextButton.icon(
              key: const Key('scanner-camera-retry'),
              style: TextButton.styleFrom(
                minimumSize: const Size(kMinTouchTarget, kMinTouchTarget),
                foregroundColor: AppColors.primaryLine,
              ),
              onPressed: onRetry,
              icon: const Icon(Icons.refresh, size: 18),
              label: const Text('Coba Lagi Kamera'),
            ),
          ],
        ),
      ),
    );
  }
}

class _ScanResultSheet extends StatelessWidget {
  const _ScanResultSheet({
    required this.result,
    required this.onAddToCart,
    required this.onViewDetail,
    required this.onCreateProduct,
    required this.onRescan,
  });

  final _ScanResult result;
  final void Function(Product product) onAddToCart;
  final void Function(Product product) onViewDetail;
  final void Function(String code) onCreateProduct;
  final VoidCallback onRescan;

  @override
  Widget build(BuildContext context) {
    final product = result.product;
    final found = product != null;
    final maxSheetHeight = MediaQuery.sizeOf(context).height * 0.58;

    return Semantics(
      liveRegion: true,
      child: Container(
        key: Key(found ? 'scanner-found-card' : 'scanner-not-found-card'),
        width: double.infinity,
        constraints: BoxConstraints(maxHeight: maxSheetHeight),
        decoration: const BoxDecoration(
          color: AppColors.white,
          borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
        ),
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Center(
                child: Container(
                  width: 36,
                  height: 4,
                  decoration: BoxDecoration(color: AppColors.lineStrong, borderRadius: BorderRadius.circular(999)),
                ),
              ),
              const SizedBox(height: 16),
              Row(
                children: [
                  Container(
                    width: 8,
                    height: 8,
                    decoration: BoxDecoration(
                      color: found ? AppColors.primary : AppColors.pending,
                      shape: BoxShape.circle,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      found ? 'Ditemukan · ${result.code}' : 'Tidak ditemukan · ${result.code}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: found ? AppColors.muted : AppColors.pendingText,
                        fontSize: 13,
                        fontWeight: found ? FontWeight.w500 : FontWeight.w600,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              if (found) ...[
                Text(
                  product.name,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: AppColors.ink,
                    fontSize: 20,
                    fontWeight: FontWeight.w800,
                    letterSpacing: -0.3,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  'Stok di rak: ${product.currentStock} ${product.unit} · ${formatRupiah(product.sellingPrice)}',
                  style: const TextStyle(
                    color: AppColors.muted,
                    fontSize: 13.5,
                    fontWeight: FontWeight.w500,
                    fontFeatures: [FontFeature.tabularFigures()],
                  ),
                ),
                const SizedBox(height: 18),
                FilledButton(
                  key: const Key('scanner-add-to-cart'),
                  style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(50)),
                  onPressed: () => onAddToCart(product),
                  child: const Text('+ Masuk Keranjang'),
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton(
                        key: const Key('scanner-view-detail'),
                        style: OutlinedButton.styleFrom(
                          minimumSize: const Size(0, 46),
                          side: const BorderSide(color: AppColors.line),
                        ),
                        onPressed: () => onViewDetail(product),
                        child: const Text('Lihat Detail', maxLines: 1, overflow: TextOverflow.ellipsis),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: TextButton(
                        key: const Key('scanner-rescan'),
                        style: TextButton.styleFrom(
                          minimumSize: const Size(0, 46),
                          backgroundColor: AppColors.surfaceAlt,
                          foregroundColor: AppColors.ink,
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(kRadius)),
                          textStyle: const TextStyle(fontSize: 14.5, fontWeight: FontWeight.w600),
                        ),
                        onPressed: onRescan,
                        child: const Text('Scan Lagi', maxLines: 1, overflow: TextOverflow.ellipsis),
                      ),
                    ),
                  ],
                ),
              ] else ...[
                const Text(
                  'Produk belum terdaftar',
                  style: TextStyle(
                    color: AppColors.ink,
                    fontSize: 19,
                    fontWeight: FontWeight.w800,
                    letterSpacing: -0.3,
                  ),
                ),
                const SizedBox(height: 4),
                const Text(
                  'Barcode tidak ditemukan di katalog aktif.',
                  style: TextStyle(color: AppColors.muted, fontSize: 13.5),
                ),
                const SizedBox(height: 18),
                FilledButton(
                  key: const Key('scanner-create-product'),
                  style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(50)),
                  onPressed: () => onCreateProduct(result.code),
                  child: const Text('+ Tambah Produk Baru'),
                ),
                const SizedBox(height: 10),
                SizedBox(
                  width: double.infinity,
                  child: TextButton(
                    key: const Key('scanner-rescan'),
                    style: TextButton.styleFrom(
                      minimumSize: const Size.fromHeight(46),
                      backgroundColor: AppColors.surfaceAlt,
                      foregroundColor: AppColors.ink,
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(kRadius)),
                      textStyle: const TextStyle(fontSize: 14.5, fontWeight: FontWeight.w600),
                    ),
                    onPressed: onRescan,
                    child: const Text('Scan Lagi'),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _ManualBarcodeDialog extends StatefulWidget {
  const _ManualBarcodeDialog({required this.pickOnly});

  final bool pickOnly;

  @override
  State<_ManualBarcodeDialog> createState() => _ManualBarcodeDialogState();
}

class _ManualBarcodeDialogState extends State<_ManualBarcodeDialog> {
  final TextEditingController _controller = TextEditingController();
  String? _error;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _submit() {
    final code = _controller.text.trim();
    if (code.isEmpty) {
      setState(() => _error = 'Kode barcode atau SKU wajib diisi.');
      return;
    }
    Navigator.of(context).pop(code);
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Input Barcode Manual', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
      content: TextField(
        key: const Key('scanner-manual-field'),
        controller: _controller,
        autofocus: true,
        maxLength: kMaxBarcodeLength,
        textInputAction: TextInputAction.search,
        onChanged: (_) {
          if (_error != null) setState(() => _error = null);
        },
        decoration: InputDecoration(
          labelText: 'Kode Barcode / SKU',
          hintText: 'Contoh: 8992761134011',
          helperText: 'Maksimal $kMaxBarcodeLength karakter',
          errorText: _error,
        ),
        onSubmitted: (_) => _submit(),
      ),
      actions: [
        TextButton(
          key: const Key('scanner-manual-cancel'),
          style: TextButton.styleFrom(minimumSize: const Size(kMinTouchTarget, kMinTouchTarget)),
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Batal'),
        ),
        FilledButton(
          key: const Key('scanner-manual-submit'),
          style: FilledButton.styleFrom(minimumSize: const Size(88, kMinTouchTarget)),
          onPressed: _submit,
          child: Text(widget.pickOnly ? 'Gunakan' : 'Cari'),
        ),
      ],
    );
  }
}
