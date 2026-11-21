import 'package:material_ui/material_ui.dart';
import 'package:stokflow/core/theme/app_colors.dart';
import 'package:stokflow/core/theme/app_theme.dart';

const List<(Color, Color)> _solidPalette = [
  (AppColors.primary, AppColors.white),
  (AppColors.primaryDark, AppColors.white),
  (AppColors.out, AppColors.white),
  (AppColors.inkSoft, AppColors.white),
];

const List<(Color, Color)> _softPalette = [
  (AppColors.primarySoft, AppColors.primaryText),
  (AppColors.outTint, AppColors.outText),
  (AppColors.pendingTint, AppColors.pendingText),
  (AppColors.surfaceAlt, AppColors.inkSoft),
];

/// Monogram ringkas untuk lencana produk:
/// - Kata pertama <= 4 karakter alfanumerik -> pakai kata itu (mis. `Kopi Kapal Api` -> `KOPI`).
/// - Jika kata pertama > 4 karakter dan ada >= 2 kata -> 2 inisial (mis. `Beras Pandan` -> `BP`).
/// - Jika satu kata > 4 karakter -> 4 karakter pertama.
/// - Jika tidak ada huruf/angka -> `PRD`.
String productMonogramText(String name) {
  final words = name
      .trim()
      .split(RegExp(r'\s+'))
      .map((w) => w.replaceAll(RegExp('[^A-Za-z0-9]'), '').toUpperCase())
      .where((w) => w.isNotEmpty)
      .toList();
  if (words.isEmpty) return 'PRD';
  final first = words.first;
  if (first.length <= 4) return first;
  if (words.length >= 2) return '${first[0]}${words[1][0]}';
  return first.substring(0, 4);
}

int _colorIndex(String seed, int length) {
  var hash = 0;
  for (final unit in seed.codeUnits) {
    hash = (hash * 31 + unit) & 0x7fffffff;
  }
  return hash % length;
}

/// Lencana monogram produk terpadu (Layar 02, 05, 07, 08) menggunakan token `AppColors`.
/// Menggunakan `ExcludeSemantics` karena nama produk selalu tampil tepat di sebelahnya.
class ProductMonogram extends StatelessWidget {
  const ProductMonogram({
    required this.name,
    this.size = kMinTouchTarget,
    this.borderRadius = 10,
    this.backgroundColor,
    this.foregroundColor,
    this.soft = false,
    super.key,
  });

  final String name;
  final double size;
  final double borderRadius;
  final Color? backgroundColor;
  final Color? foregroundColor;

  /// Jika `true`, memakai latar pastel lembut (seperti Layar 08 & picker).
  final bool soft;

  @override
  Widget build(BuildContext context) {
    final palette = soft ? _softPalette : _solidPalette;
    final (defaultBg, defaultFg) = palette[_colorIndex(name, palette.length)];
    final bg = backgroundColor ?? defaultBg;
    final fg = foregroundColor ?? (backgroundColor != null ? AppColors.white : defaultFg);

    return ExcludeSemantics(
      child: Container(
        width: size,
        height: size,
        padding: const EdgeInsets.symmetric(horizontal: 4),
        alignment: Alignment.center,
        decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(borderRadius)),
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(
            productMonogramText(name),
            style: TextStyle(
              color: fg,
              fontSize: size <= 40 ? 11 : 12,
              fontWeight: FontWeight.w800,
              letterSpacing: 0.3,
            ),
          ),
        ),
      ),
    );
  }
}
