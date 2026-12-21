import 'package:material_ui/material_ui.dart';
import 'package:stokflow/core/theme/app_colors.dart';
import 'package:stokflow/core/theme/app_theme.dart';
import 'package:stokflow/core/utils/rupiah_formatter.dart';
import 'package:stokflow/domain/entities/product.dart';
import 'package:stokflow/presentation/shared/motion.dart';
import 'package:stokflow/presentation/shared/product_monogram.dart';

/// Baris produk ringkas untuk Layar 02 (Beranda & Katalog) bergaya Calm Editorial Utility.
class ProductTile extends StatelessWidget {
  const ProductTile({required this.product, required this.onTap, this.grouped = false, this.borderRadius, super.key});

  final Product product;
  final VoidCallback onTap;

  /// Jika `true`, tampil sebagai baris flat di dalam kontainer kartu grup berpemisah hairline.
  final bool grouped;

  /// Radius khusus untuk baris pertama/terakhir di dalam kontainer grup.
  final BorderRadius? borderRadius;

  @override
  Widget build(BuildContext context) {
    final p = product;
    final isArchived = !p.isActive;
    final hasBarcode = p.skuBarcode != null && p.skuBarcode!.isNotEmpty;
    final metaLine = hasBarcode ? '${p.skuBarcode!} · ${formatRupiah(p.sellingPrice)}' : formatRupiah(p.sellingPrice);
    final effectiveRadius = borderRadius ?? BorderRadius.circular(kRadius);

    final content = InkWell(
      borderRadius: effectiveRadius,
      onTap: onTap,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 68),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          child: Row(
            children: [
              ProductMonogram(
                name: p.name,
                size: 42,
                borderRadius: 10,
                backgroundColor: isArchived ? AppColors.surfaceAlt : AppColors.primaryTint,
                foregroundColor: isArchived ? AppColors.muted : AppColors.primaryText,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Row(
                      children: [
                        Flexible(
                          child: Text(
                            p.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 14.5,
                              fontWeight: FontWeight.w600,
                              color: isArchived ? AppColors.muted : AppColors.ink,
                            ),
                          ),
                        ),
                        if (isArchived) ...[
                          const SizedBox(width: 6),
                          Container(
                            key: Key('product-archived-badge-${p.id}'),
                            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                            decoration: BoxDecoration(
                              color: AppColors.surfaceAlt,
                              borderRadius: BorderRadius.circular(6),
                              border: Border.all(color: AppColors.line),
                            ),
                            child: const Text(
                              'ARSIP',
                              style: TextStyle(
                                fontSize: 9.5,
                                fontWeight: FontWeight.w700,
                                letterSpacing: 0.3,
                                color: AppColors.muted,
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                    const SizedBox(height: 3),
                    Row(
                      children: [
                        Flexible(
                          child: Text(
                            metaLine,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 12.5,
                              color: AppColors.muted,
                              fontFeatures: [FontFeature.tabularFigures()],
                            ),
                          ),
                        ),
                        if (p.category != null && p.category!.trim().isNotEmpty) ...[
                          const Text(' · ', style: TextStyle(fontSize: 11.5, color: AppColors.subtle)),
                          ConstrainedBox(
                            constraints: const BoxConstraints(maxWidth: 88),
                            child: Text(
                              p.category!.trim(),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontSize: 11.5,
                                fontWeight: FontWeight.w500,
                                color: AppColors.subtle,
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 88),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    RollingIntText(
                      value: p.currentStock,
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w800,
                        color: isArchived
                            ? AppColors.muted
                            : p.isLowStock
                            ? (p.currentStock == 0 ? AppColors.error : AppColors.pendingText)
                            : AppColors.primaryText,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                    const SizedBox(height: 1),
                    Text(
                      p.isLowStock ? '${p.unit} · Min ${p.minStock}' : p.unit,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: p.isLowStock ? 11 : 12,
                        fontWeight: p.isLowStock ? FontWeight.w600 : FontWeight.w400,
                        color: p.isLowStock
                            ? (p.currentStock == 0 ? AppColors.error : AppColors.pendingText)
                            : AppColors.muted,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );

    if (grouped) {
      return Material(type: MaterialType.transparency, child: content);
    }

    return Material(
      color: AppColors.white,
      shape: RoundedRectangleBorder(
        borderRadius: effectiveRadius,
        side: const BorderSide(color: AppColors.line),
      ),
      child: content,
    );
  }
}
