import 'package:material_ui/material_ui.dart';
import 'package:stokflow/core/theme/app_colors.dart';
import 'package:stokflow/core/theme/app_theme.dart';
import 'package:stokflow/core/utils/rupiah_formatter.dart';
import 'package:stokflow/domain/entities/product.dart';

const List<Color> _monogramColors = [AppColors.primary, Color(0xFF0284C7), AppColors.out, Color(0xFF475569)];

/// Monogram singkat (maksimal 4 karakter kapital) dari nama produk untuk badge katalog.
String productMonogram(String name) {
  final words = name.trim().split(RegExp(r'\s+'));
  for (final word in words) {
    final cleaned = word.replaceAll(RegExp('[^A-Za-z0-9]'), '').toUpperCase();
    if (cleaned.isNotEmpty) {
      return cleaned.length <= 4 ? cleaned : cleaned.substring(0, 4);
    }
  }
  return 'PRD';
}

Color _monogramColor(String seed) {
  var hash = 0;
  for (final unit in seed.codeUnits) {
    hash = (hash * 31 + unit) & 0x7fffffff;
  }
  return _monogramColors[hash % _monogramColors.length];
}

/// Kartu produk ringkas untuk Layar 02 (Beranda & Katalog).
class ProductTile extends StatelessWidget {
  const ProductTile({required this.product, required this.onTap, super.key});

  final Product product;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = product;
    final hasBarcode = p.skuBarcode != null && p.skuBarcode!.isNotEmpty;

    return Material(
      color: AppColors.white,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(kRadius),
        side: const BorderSide(color: AppColors.line),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(kRadius),
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 72),
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Row(
              children: [
                Container(
                  width: kMinTouchTarget,
                  height: kMinTouchTarget,
                  padding: const EdgeInsets.symmetric(horizontal: 4),
                  alignment: Alignment.center,
                  decoration: BoxDecoration(color: _monogramColor(p.name), borderRadius: BorderRadius.circular(10)),
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      productMonogram(p.name),
                      style: const TextStyle(
                        color: AppColors.white,
                        fontSize: 11,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 0.3,
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Text(
                        p.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: AppColors.ink),
                      ),
                      if (hasBarcode) ...[
                        const SizedBox(height: 2),
                        Text(
                          p.skuBarcode!,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontSize: 12, color: AppColors.muted),
                        ),
                      ],
                      const SizedBox(height: 4),
                      Text(
                        formatRupiah(p.sellingPrice),
                        style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: AppColors.primaryText),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 10),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                      decoration: BoxDecoration(color: AppColors.primaryTint, borderRadius: BorderRadius.circular(999)),
                      child: Text(
                        '${p.currentStock} ${p.unit}',
                        style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: AppColors.primaryText),
                      ),
                    ),
                    const SizedBox(height: 8),
                    const Text(
                      'Detail ›',
                      style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: AppColors.subtle),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
