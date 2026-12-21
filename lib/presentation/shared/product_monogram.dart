import 'package:material_ui/material_ui.dart';
import 'package:stokflow/core/theme/app_colors.dart';
import 'package:stokflow/core/theme/app_theme.dart';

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

/// 2 inisial tenang untuk avatar pemilik / toko (mis. `Budi Santoso` -> `BS`, `Toko Maju` -> `TM`).
String shortInitials(String name, {String fallback = 'SF'}) {
  final words = name
      .trim()
      .split(RegExp(r'\s+'))
      .map((w) => w.replaceAll(RegExp('[^A-Za-z0-9]'), '').toUpperCase())
      .where((w) => w.isNotEmpty)
      .toList();
  if (words.isEmpty) return fallback;
  if (words.length >= 2) return '${words[0][0]}${words[1][0]}';
  final first = words.first;
  return first.length >= 2 ? first.substring(0, 2) : first;
}

/// Lencana monogram netral abu hangat (`#EFEFED` + teks `#111315`) bergaya Calm Editorial Utility.
/// Menggunakan `ExcludeSemantics` karena nama produk/toko selalu tampil tepat di sebelahnya.
class ProductMonogram extends StatelessWidget {
  const ProductMonogram({
    required this.name,
    this.size = kMinTouchTarget,
    this.borderRadius = 10,
    this.backgroundColor,
    this.foregroundColor,
    this.soft = false,
    this.twoLetter = false,
    super.key,
  });

  final String name;
  final double size;
  final double borderRadius;
  final Color? backgroundColor;
  final Color? foregroundColor;

  /// Dipertahankan untuk kompatibilitas pemanggil; default memakai abu hangat yang tenang.
  final bool soft;

  /// Jika `true`, selalu tampilkan 2 inisial (mis. `Toko Maju Jaya` -> `TM`).
  final bool twoLetter;

  @override
  Widget build(BuildContext context) {
    final bg = backgroundColor ?? AppColors.primaryTint;
    final fg = foregroundColor ?? (backgroundColor != null ? AppColors.white : AppColors.primaryText);
    final label = twoLetter ? shortInitials(name, fallback: 'PR') : productMonogramText(name);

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
            label,
            style: TextStyle(
              color: fg,
              fontSize: size <= 40 ? 11 : 12,
              fontWeight: FontWeight.w700,
              letterSpacing: 0.2,
            ),
          ),
        ),
      ),
    );
  }
}
