import 'dart:async';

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

/// Builder opsional untuk mengganti preview kamera asli (berguna untuk widget test tanpa hardware kamera).
typedef ScannerViewBuilder = Widget Function(BuildContext context, void Function(String code) onDetectCode);

/// Layar 04: Scanner Kamera (FR-06, FR-11, Section 20).
///
/// Jika [pickOnly] bernilai `true`, layar langsung `pop(code)` saat barcode terdeteksi
/// (dipakai oleh form tambah/edit produk). Jika `false`, layar mencari produk aktif di
/// database lokal dan menampilkan kartu hasil di bagian bawah.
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

  bool get _isWidgetTest => WidgetsBinding.instance.runtimeType.toString().contains('TestWidgetsFlutterBinding');

  bool get _usesHardwareCamera => widget.scannerBuilder == null && !_isWidgetTest;

  @override
  void initState() {
    super.initState();
    if (_usesHardwareCamera) {
      WidgetsBinding.instance.addObserver(this);
      final controller = MobileScannerController(autoStart: false);
      controller.addListener(_onControllerChanged);
      _controller = controller;
      unawaited(_startCamera());
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final controller = _controller;
    if (controller == null || !controller.value.hasCameraPermission) return;

    switch (state) {
      case AppLifecycleState.resumed:
        unawaited(_startCamera());
      case AppLifecycleState.inactive:
        unawaited(_stopCamera());
      case AppLifecycleState.detached:
      case AppLifecycleState.hidden:
      case AppLifecycleState.paused:
        break;
    }
  }

  @override
  void dispose() {
    final controller = _controller;
    if (controller != null) {
      WidgetsBinding.instance.removeObserver(this);
      controller.removeListener(_onControllerChanged);
      unawaited(controller.dispose());
    }
    super.dispose();
  }

  void _onControllerChanged() {
    final hasError = _controller?.value.error != null;
    if (hasError != _hasCameraError && mounted) {
      setState(() => _hasCameraError = hasError);
    }
  }

  Future<void> _startCamera() async {
    final controller = _controller;
    if (controller == null) return;
    try {
      await controller.start();
    } on Object {
      if (mounted && !_hasCameraError) {
        setState(() => _hasCameraError = true);
      }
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

  void _onBack() {
    if (context.canPop()) {
      context.pop();
    } else {
      context.go(AppRoutes.home);
    }
  }

  Future<void> _toggleFlash() async {
    final controller = _controller;
    if (controller == null) return;
    final state = controller.value;
    if (!state.isInitialized || !state.isRunning || state.torchState == TorchState.unavailable) {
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
    if (_isProcessing) return;
    if (!force && _result != null) return;

    if (widget.pickOnly) {
      _isProcessing = true;
      if (mounted) {
        context.pop(code);
      }
      return;
    }

    setState(() {
      _isProcessing = true;
      if (force) _result = null;
    });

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
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(messageOf(error))));
    }
  }

  void _rescan() {
    setState(() {
      _result = null;
      _isProcessing = false;
    });
  }

  Future<void> _openManualInputDialog() async {
    final code = await showDialog<String>(context: context, builder: (_) => const _ManualBarcodeDialog());
    if (!mounted || code == null) return;
    await _handleDetectedCode(code, force: true);
  }

  Widget _buildCameraLayer() {
    final customBuilder = widget.scannerBuilder;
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
      errorBuilder: (_, _) => _CameraErrorView(onManualInput: _openManualInputDialog),
    );
  }

  @override
  Widget build(BuildContext context) {
    final result = _result;
    final showCameraError = _hasCameraError && widget.scannerBuilder == null;

    return Scaffold(
      backgroundColor: AppColors.ink,
      body: Stack(
        fit: StackFit.expand,
        children: [
          Positioned.fill(child: _buildCameraLayer()),
          if (showCameraError && _controller?.value.error == null)
            Positioned.fill(child: _CameraErrorView(onManualInput: _openManualInputDialog)),
          SafeArea(
            child: Column(
              children: [
                _TopOverlayBar(controller: _controller, onBack: _onBack, onToggleFlash: _toggleFlash),
                Expanded(
                  child: showCameraError
                      ? const SizedBox.shrink()
                      : _ViewfinderOverlay(compact: result != null, onManualInput: _openManualInputDialog),
                ),
                if (result != null)
                  _ScanResultSheet(
                    result: result,
                    onAddToCart: (product) =>
                        context.pushReplacement('${AppRoutes.newTransaction}?productId=${product.id}'),
                    onViewDetail: (product) => context.pushReplacement(AppRoutes.product(product.id)),
                    onCreateProduct: (code) =>
                        context.pushReplacement('${AppRoutes.newProduct}?barcode=${Uri.encodeComponent(code)}'),
                    onRescan: _rescan,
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
  const _TopOverlayBar({required this.controller, required this.onBack, required this.onToggleFlash});

  final MobileScannerController? controller;
  final VoidCallback onBack;
  final VoidCallback onToggleFlash;

  Widget _buildFlashButton(bool torchOn) {
    return Material(
      color: torchOn ? AppColors.pending.withValues(alpha: 0.25) : AppColors.white.withValues(alpha: 0.14),
      borderRadius: BorderRadius.circular(22),
      child: InkWell(
        key: const Key('scanner-flash'),
        borderRadius: BorderRadius.circular(22),
        onTap: onToggleFlash,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minWidth: kMinTouchTarget, minHeight: kMinTouchTarget),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(torchOn ? Icons.flash_on : Icons.flash_off, size: 16, color: AppColors.pending),
                const SizedBox(width: 4),
                const Text(
                  'Flash',
                  style: TextStyle(color: AppColors.pending, fontSize: 13, fontWeight: FontWeight.w700),
                ),
              ],
            ),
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
          Material(
            color: AppColors.white.withValues(alpha: 0.14),
            shape: const CircleBorder(),
            child: InkWell(
              key: const Key('scanner-back'),
              customBorder: const CircleBorder(),
              onTap: onBack,
              child: const SizedBox(
                width: kMinTouchTarget,
                height: kMinTouchTarget,
                child: Icon(Icons.arrow_back, color: AppColors.white, size: 20),
              ),
            ),
          ),
          const Expanded(
            child: Text(
              'Scan Barcode',
              textAlign: TextAlign.center,
              style: TextStyle(color: AppColors.white, fontSize: 16, fontWeight: FontWeight.w700),
            ),
          ),
          if (currentController != null)
            ValueListenableBuilder<MobileScannerState>(
              valueListenable: currentController,
              builder: (_, state, _) => _buildFlashButton(state.torchState == TorchState.on),
            )
          else
            _buildFlashButton(false),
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
                SizedBox(height: isTight ? 10 : 18),
                IgnorePointer(
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
                    decoration: BoxDecoration(
                      color: AppColors.ink.withValues(alpha: 0.78),
                      borderRadius: BorderRadius.circular(20),
                      border: Border.all(color: AppColors.white.withValues(alpha: 0.12)),
                    ),
                    child: const Text(
                      'Arahkan ke barcode produk',
                      style: TextStyle(color: AppColors.white, fontSize: 12, fontWeight: FontWeight.w600),
                    ),
                  ),
                ),
                SizedBox(height: isTight ? 6 : 12),
                Material(
                  color: AppColors.white.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(22),
                  child: InkWell(
                    key: const Key('scanner-manual-input'),
                    borderRadius: BorderRadius.circular(22),
                    onTap: onManualInput,
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(minWidth: kMinTouchTarget, minHeight: kMinTouchTarget),
                      child: const Padding(
                        padding: EdgeInsets.symmetric(horizontal: 16),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Icon(Icons.keyboard_outlined, color: AppColors.white, size: 18),
                            SizedBox(width: 6),
                            Text(
                              'Input Manual',
                              style: TextStyle(color: AppColors.white, fontSize: 13, fontWeight: FontWeight.w700),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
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
      ..strokeWidth = 4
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
  const _CameraErrorView({required this.onManualInput});

  final VoidCallback onManualInput;

  @override
  Widget build(BuildContext context) {
    return ColoredBox(
      color: AppColors.ink,
      child: Center(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 28),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.videocam_off_outlined, color: AppColors.subtle, size: 44),
              const SizedBox(height: 12),
              const Text(
                'Kamera tidak dapat diakses. Periksa izin kamera atau gunakan Input Manual.',
                key: Key('scanner-camera-error'),
                textAlign: TextAlign.center,
                style: TextStyle(color: AppColors.white, fontSize: 14, height: 1.4),
              ),
              const SizedBox(height: 16),
              FilledButton.icon(
                key: const Key('scanner-error-manual-input'),
                style: FilledButton.styleFrom(
                  minimumSize: const Size(180, kMinTouchTarget),
                  backgroundColor: AppColors.primary,
                ),
                onPressed: onManualInput,
                icon: const Icon(Icons.keyboard_outlined, size: 18),
                label: const Text('Input Manual'),
              ),
            ],
          ),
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

    return Container(
      key: Key(found ? 'scanner-found-card' : 'scanner-not-found-card'),
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(20, 18, 20, 20),
      decoration: const BoxDecoration(
        color: AppColors.white,
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
            decoration: BoxDecoration(
              color: found ? AppColors.primaryTint : AppColors.pendingTint,
              borderRadius: BorderRadius.circular(20),
            ),
            child: Text(
              found ? 'KETEMU • ${result.code}' : 'TIDAK DITEMUKAN • ${result.code}',
              style: TextStyle(
                color: found ? AppColors.primaryText : AppColors.pendingText,
                fontSize: 11,
                fontWeight: FontWeight.w800,
                letterSpacing: 0.2,
              ),
            ),
          ),
          const SizedBox(height: 10),
          if (found) ...[
            Text(
              product.name,
              style: const TextStyle(color: AppColors.ink, fontSize: 18, fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 4),
            Text(
              'Stok di rak: ${product.currentStock} ${product.unit} • ${formatRupiah(product.sellingPrice)}',
              style: const TextStyle(color: AppColors.muted, fontSize: 13, fontWeight: FontWeight.w500),
            ),
            const SizedBox(height: 16),
            FilledButton(
              key: const Key('scanner-add-to-cart'),
              onPressed: () => onAddToCart(product),
              child: const Text('+ Masuk Keranjang Transaksi'),
            ),
            const SizedBox(height: 8),
            OutlinedButton(
              key: const Key('scanner-view-detail'),
              style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(kMinTouchTarget)),
              onPressed: () => onViewDetail(product),
              child: const Text('Lihat Detail Produk'),
            ),
          ] else ...[
            const Text(
              'Produk belum terdaftar',
              style: TextStyle(color: AppColors.ink, fontSize: 18, fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 4),
            const Text(
              'Barcode tidak ditemukan di katalog aktif.',
              style: TextStyle(color: AppColors.muted, fontSize: 13),
            ),
            const SizedBox(height: 16),
            FilledButton(
              key: const Key('scanner-create-product'),
              onPressed: () => onCreateProduct(result.code),
              child: const Text('+ Tambah Produk Baru'),
            ),
          ],
          const SizedBox(height: 8),
          SizedBox(
            width: double.infinity,
            child: TextButton(
              key: const Key('scanner-rescan'),
              style: TextButton.styleFrom(
                minimumSize: const Size.fromHeight(kMinTouchTarget),
                backgroundColor: AppColors.surfaceAlt,
                foregroundColor: AppColors.inkSoft,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(kRadius)),
              ),
              onPressed: onRescan,
              child: const Text('Scan Barang Lain'),
            ),
          ),
        ],
      ),
    );
  }
}

class _ManualBarcodeDialog extends StatefulWidget {
  const _ManualBarcodeDialog();

  @override
  State<_ManualBarcodeDialog> createState() => _ManualBarcodeDialogState();
}

class _ManualBarcodeDialogState extends State<_ManualBarcodeDialog> {
  final TextEditingController _controller = TextEditingController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _submit() {
    final code = _controller.text.trim();
    if (code.isEmpty) return;
    Navigator.of(context).pop(code);
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Input Barcode Manual'),
      content: TextField(
        key: const Key('scanner-manual-field'),
        controller: _controller,
        autofocus: true,
        textInputAction: TextInputAction.search,
        decoration: const InputDecoration(hintText: 'Masukkan kode barcode / SKU'),
        onSubmitted: (_) => _submit(),
      ),
      actions: [
        TextButton(
          key: const Key('scanner-manual-cancel'),
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Batal'),
        ),
        FilledButton(
          key: const Key('scanner-manual-submit'),
          style: FilledButton.styleFrom(minimumSize: const Size(88, kMinTouchTarget)),
          onPressed: _submit,
          child: const Text('Cari'),
        ),
      ],
    );
  }
}
