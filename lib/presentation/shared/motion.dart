import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:stokflow/core/theme/app_colors.dart';
import 'package:stokflow/core/theme/app_theme.dart';

/// Konstanta timing & easing gerak native Flutter untuk StokFlow.
/// Seluruh durasi otomatis menciut ke `Duration.zero` saat OS mengaktifkan *Reduce Motion*
/// (`MediaQuery.disableAnimationsOf(context)`).
abstract final class AppMotion {
  /// Umpan balik mikro (press scale, toggle, morph ikon): 140 ms.
  static const Duration micro = Duration(milliseconds: 140);

  /// Transisi kontrol (sliding pill, rolling counter, reveal banner): 200 ms.
  static const Duration control = Duration(milliseconds: 200);

  /// Transisi penekanan/error (horizontal error shake): 260 ms.
  static const Duration transition = Duration(milliseconds: 260);

  /// Siklus denyut skeleton loader saat memuat data awal: 1100 ms.
  static const Duration skeleton = Duration(milliseconds: 1100);

  static const Curve easeOut = Curves.easeOutCubic;

  static bool reduced(BuildContext context) => MediaQuery.disableAnimationsOf(context);

  static Duration duration(BuildContext context, Duration normal) => reduced(context) ? Duration.zero : normal;
}

/// Memberi efek tekan taktil (*press scale*) ringan tanpa mengganggu gesture `InkWell` / ripple.
class TactileTap extends StatefulWidget {
  const TactileTap({required this.child, this.pressedScale = 0.965, this.enabled = true, super.key});

  final Widget child;
  final double pressedScale;
  final bool enabled;

  @override
  State<TactileTap> createState() => _TactileTapState();
}

class _TactileTapState extends State<TactileTap> {
  bool _pressed = false;

  void _setPressed(bool next) {
    if (!widget.enabled && next) return;
    if (_pressed == next) return;
    setState(() => _pressed = next);
  }

  @override
  Widget build(BuildContext context) {
    return Listener(
      behavior: HitTestBehavior.translucent,
      onPointerDown: (_) => _setPressed(true),
      onPointerUp: (_) => _setPressed(false),
      onPointerCancel: (_) => _setPressed(false),
      child: AnimatedScale(
        scale: _pressed ? widget.pressedScale : 1.0,
        duration: AppMotion.duration(context, AppMotion.micro),
        curve: AppMotion.easeOut,
        child: widget.child,
      ),
    );
  }
}

/// Goyangan horizontal singkat (*error shake*, 260 ms) saat validasi gagal atau pesan error berubah.
/// Berjalan terbatas satu siklus dan berhenti otomatis (aman untuk `pumpAndSettle`).
class MotionShake extends StatefulWidget {
  const MotionShake({required this.trigger, required this.child, this.amplitude = 6.0, super.key});

  final Object? trigger;
  final Widget child;
  final double amplitude;

  @override
  State<MotionShake> createState() => _MotionShakeState();
}

class _MotionShakeState extends State<MotionShake> with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(vsync: this, duration: AppMotion.transition);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_controller.status == AnimationStatus.dismissed && !_controller.isAnimating && !AppMotion.reduced(context)) {
      unawaited(_controller.forward(from: 0));
    }
  }

  @override
  void didUpdateWidget(covariant MotionShake oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.trigger != widget.trigger && !AppMotion.reduced(context)) {
      unawaited(_controller.forward(from: 0));
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (AppMotion.reduced(context)) return widget.child;
    return AnimatedBuilder(
      animation: _controller,
      child: widget.child,
      builder: (context, child) {
        final t = _controller.value;
        final dx = math.sin(t * math.pi * 3) * (1 - t) * widget.amplitude;
        return Transform.translate(offset: Offset(dx, 0), child: child);
      },
    );
  }
}

/// Angka bulat yang berputar/menghitung halus (`TweenAnimationBuilder`, 200 ms) saat nilai berubah.
class RollingIntText extends StatelessWidget {
  const RollingIntText({
    required this.value,
    this.textKey,
    this.prefix = '',
    this.suffix = '',
    this.style,
    this.maxLines = 1,
    this.overflow = TextOverflow.ellipsis,
    super.key,
  });

  final int value;
  final Key? textKey;
  final String prefix;
  final String suffix;
  final TextStyle? style;
  final int maxLines;
  final TextOverflow overflow;

  @override
  Widget build(BuildContext context) {
    final duration = AppMotion.duration(context, AppMotion.control);
    if (duration == Duration.zero) {
      return Text('$prefix$value$suffix', key: textKey, maxLines: maxLines, overflow: overflow, style: style);
    }
    return TweenAnimationBuilder<double>(
      tween: Tween<double>(end: value.toDouble()),
      duration: duration,
      curve: AppMotion.easeOut,
      builder: (context, animated, _) =>
          Text('$prefix${animated.round()}$suffix', key: textKey, maxLines: maxLines, overflow: overflow, style: style),
    );
  }
}

/// Morph halus antara label tombol dan spinner saat tombol aksi utama sedang memproses.
class MorphingButtonContent extends StatelessWidget {
  const MorphingButtonContent({
    required this.loading,
    required this.label,
    this.spinnerColor = AppColors.white,
    this.spinnerSize = 20,
    super.key,
  });

  final bool loading;
  final String label;
  final Color spinnerColor;
  final double spinnerSize;

  @override
  Widget build(BuildContext context) {
    return AnimatedSwitcher(
      duration: AppMotion.duration(context, AppMotion.micro),
      switchInCurve: AppMotion.easeOut,
      switchOutCurve: AppMotion.easeOut,
      transitionBuilder: (child, animation) => FadeTransition(
        opacity: animation,
        child: ScaleTransition(scale: Tween<double>(begin: 0.94, end: 1.0).animate(animation), child: child),
      ),
      child: loading
          ? SizedBox(
              key: const ValueKey('button-spinner'),
              width: spinnerSize,
              height: spinnerSize,
              child: CircularProgressIndicator(strokeWidth: 2, color: spinnerColor),
            )
          : Text(label, key: ValueKey('button-label-$label'), maxLines: 1, overflow: TextOverflow.ellipsis),
    );
  }
}

/// Tombol salin ringkas yang berubah ikon (`copy` -> centang hijau) selama 1,5 detik setelah diketuk.
class CopyableIconButton extends StatefulWidget {
  const CopyableIconButton({
    required this.value,
    this.tooltip = 'Salin',
    this.copiedMessage = 'Disalin ke clipboard.',
    super.key,
  });

  final String value;
  final String tooltip;
  final String copiedMessage;

  @override
  State<CopyableIconButton> createState() => _CopyableIconButtonState();
}

class _CopyableIconButtonState extends State<CopyableIconButton> {
  bool _copied = false;
  Timer? _resetTimer;

  @override
  void dispose() {
    _resetTimer?.cancel();
    super.dispose();
  }

  Future<void> _copy() async {
    await Clipboard.setData(ClipboardData(text: widget.value));
    if (!mounted) return;
    _resetTimer?.cancel();
    setState(() => _copied = true);
    ScaffoldMessenger.maybeOf(context)
      ?..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(widget.copiedMessage), behavior: SnackBarBehavior.floating));
    _resetTimer = Timer(const Duration(milliseconds: 1500), () {
      if (mounted) setState(() => _copied = false);
    });
  }

  @override
  Widget build(BuildContext context) {
    return IconButton(
      tooltip: _copied ? 'Tersalin' : widget.tooltip,
      onPressed: _copy,
      visualDensity: VisualDensity.compact,
      padding: EdgeInsets.zero,
      constraints: const BoxConstraints(minWidth: kMinTouchTarget, minHeight: kMinTouchTarget),
      icon: AnimatedSwitcher(
        duration: AppMotion.duration(context, AppMotion.micro),
        transitionBuilder: (child, animation) => ScaleTransition(scale: animation, child: child),
        child: _copied
            ? const Icon(Icons.check, key: ValueKey('copied'), size: 17, color: AppColors.primary)
            : const Icon(Icons.copy_outlined, key: ValueKey('copy'), size: 16, color: AppColors.muted),
      ),
    );
  }
}

/// Kotak placeholder abu-abu dengan denyut opasitas halus untuk state loading awal.
class SkeletonPulseBox extends StatefulWidget {
  const SkeletonPulseBox({required this.width, required this.height, this.borderRadius = 8, super.key});

  final double width;
  final double height;
  final double borderRadius;

  @override
  State<SkeletonPulseBox> createState() => _SkeletonPulseBoxState();
}

class _SkeletonPulseBoxState extends State<SkeletonPulseBox> with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(vsync: this, duration: AppMotion.skeleton);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (AppMotion.reduced(context)) {
      _controller.stop();
    } else if (!_controller.isAnimating) {
      unawaited(_controller.repeat(reverse: true));
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final box = Container(
      width: widget.width,
      height: widget.height,
      decoration: BoxDecoration(color: AppColors.line, borderRadius: BorderRadius.circular(widget.borderRadius)),
    );
    if (AppMotion.reduced(context)) {
      return Opacity(opacity: 0.65, child: box);
    }
    return FadeTransition(
      opacity: Tween<double>(
        begin: 0.42,
        end: 0.88,
      ).animate(CurvedAnimation(parent: _controller, curve: Curves.easeInOut)),
      child: box,
    );
  }
}

/// Skeleton berbentuk kartu katalog produk (menyamai `ProductTile`) saat memuat data awal.
class CatalogSkeletonList extends StatelessWidget {
  const CatalogSkeletonList({this.itemCount = 5, super.key});

  final int itemCount;

  @override
  Widget build(BuildContext context) {
    return ListView(
      key: const Key('catalog-skeleton'),
      physics: const NeverScrollableScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(16, 2, 16, 20),
      children: [
        Container(
          decoration: BoxDecoration(
            color: AppColors.white,
            borderRadius: BorderRadius.circular(kCardRadius),
            border: Border.all(color: AppColors.line),
          ),
          child: Column(
            children: [
              for (var i = 0; i < itemCount; i++) ...[
                if (i > 0) const Divider(height: 1, thickness: 1, indent: 14, endIndent: 14, color: AppColors.line),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
                  child: Row(
                    children: [
                      const SkeletonPulseBox(width: 42, height: 42, borderRadius: 10),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            SkeletonPulseBox(width: i.isEven ? 150 : 120, height: 13),
                            const SizedBox(height: 8),
                            const SkeletonPulseBox(width: 96, height: 11),
                          ],
                        ),
                      ),
                      const SizedBox(width: 12),
                      const Column(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          SkeletonPulseBox(width: 34, height: 15),
                          SizedBox(height: 6),
                          SkeletonPulseBox(width: 24, height: 10),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }
}

/// Skeleton berbentuk kartu riwayat transaksi (menyamai `TransactionTile`) saat memuat data awal.
class HistorySkeletonList extends StatelessWidget {
  const HistorySkeletonList({this.itemCount = 5, super.key});

  final int itemCount;

  @override
  Widget build(BuildContext context) {
    return ListView(
      key: const Key('history-skeleton'),
      physics: const NeverScrollableScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
      children: [
        const Padding(
          padding: EdgeInsets.only(left: 4, bottom: 8),
          child: Align(alignment: Alignment.centerLeft, child: SkeletonPulseBox(width: 72, height: 11)),
        ),
        Container(
          decoration: BoxDecoration(
            color: AppColors.white,
            borderRadius: BorderRadius.circular(kCardRadius),
            border: Border.all(color: AppColors.line),
          ),
          child: Column(
            children: [
              for (var i = 0; i < itemCount; i++) ...[
                if (i > 0) const Divider(height: 1, thickness: 1, indent: 14, endIndent: 14, color: AppColors.line),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
                  child: Row(
                    children: [
                      const SkeletonPulseBox(width: 38, height: 38, borderRadius: 19),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            SkeletonPulseBox(width: i.isEven ? 140 : 115, height: 13),
                            const SizedBox(height: 8),
                            const SkeletonPulseBox(width: 160, height: 11),
                          ],
                        ),
                      ),
                      const SizedBox(width: 12),
                      const SkeletonPulseBox(width: 48, height: 15),
                    ],
                  ),
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }
}
