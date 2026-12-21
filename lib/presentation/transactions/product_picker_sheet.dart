import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:stokflow/core/errors/error_messages.dart';
import 'package:stokflow/core/theme/app_colors.dart';
import 'package:stokflow/core/theme/app_theme.dart';
import 'package:stokflow/domain/entities/enums.dart';
import 'package:stokflow/domain/entities/product.dart';
import 'package:stokflow/presentation/catalog/catalog_providers.dart';
import 'package:stokflow/presentation/shared/form_error_banner.dart';
import 'package:stokflow/presentation/shared/product_monogram.dart';

/// Menampilkan modal bottom sheet untuk memilih produk aktif (pencarian lokal instan).
///
/// Jika [type] bernilai [TransactionType.stockOut], produk dengan stok 0 ditandai "Stok habis"
/// dan menampilkan umpan balik saat diketuk agar tidak masuk keranjang keluar dengan qty tidak valid.
Future<Product?> showProductPickerSheet(BuildContext context, {TransactionType? type}) {
  return showModalBottomSheet<Product>(
    context: context,
    isScrollControlled: true,
    backgroundColor: AppColors.white,
    shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
    builder: (_) => ProductPickerSheet(type: type),
  );
}

/// Modal pemilih produk untuk Layar 05 (Keranjang Transaksi).
/// Hanya menampilkan produk ACTIVE; produk ARCHIVED tidak ikut tampil.
class ProductPickerSheet extends ConsumerStatefulWidget {
  const ProductPickerSheet({this.type, super.key});

  final TransactionType? type;

  @override
  ConsumerState<ProductPickerSheet> createState() => _ProductPickerSheetState();
}

class _ProductPickerSheetState extends ConsumerState<ProductPickerSheet> {
  final _searchController = TextEditingController();
  String _query = '';
  String? _blockedNotice;

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  void _onTapProduct(Product product, {required bool isOutOfStockBlocked}) {
    if (isOutOfStockBlocked) {
      setState(() => _blockedNotice = 'Stok ${product.name} kosong, tidak dapat dicatat keluar.');
      return;
    }
    Navigator.of(context).pop(product);
  }

  @override
  Widget build(BuildContext context) {
    final products = ref.watch(productListProvider(_query));
    final bottomInset = MediaQuery.viewInsetsOf(context).bottom;
    final maxHeight = MediaQuery.sizeOf(context).height * 0.78;
    final isStockOut = widget.type == TransactionType.stockOut;

    return Padding(
      padding: EdgeInsets.only(bottom: bottomInset),
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: maxHeight),
        child: SafeArea(
          top: false,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Padding(
                padding: const EdgeInsets.only(top: 10),
                child: Container(
                  width: 36,
                  height: 4,
                  decoration: BoxDecoration(color: AppColors.lineStrong, borderRadius: BorderRadius.circular(999)),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 8, 8),
                child: Row(
                  children: [
                    Expanded(
                      child: Semantics(
                        header: true,
                        child: const Text(
                          'Pilih Produk',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: AppColors.ink),
                        ),
                      ),
                    ),
                    IconButton(
                      key: const Key('picker-close'),
                      tooltip: 'Tutup',
                      constraints: const BoxConstraints(minWidth: kMinTouchTarget, minHeight: kMinTouchTarget),
                      onPressed: () => Navigator.of(context).pop(),
                      icon: const Icon(Icons.close, color: AppColors.inkSoft),
                    ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                child: TextField(
                  key: const Key('picker-search'),
                  controller: _searchController,
                  onChanged: (value) => setState(() {
                    _query = value;
                    _blockedNotice = null;
                  }),
                  textInputAction: TextInputAction.search,
                  decoration: InputDecoration(
                    filled: true,
                    fillColor: AppColors.surfaceAlt,
                    hintText: 'Cari nama produk atau barcode...',
                    prefixIcon: const Icon(Icons.search, color: AppColors.muted, size: 19),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(kRadius),
                      borderSide: BorderSide.none,
                    ),
                    enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(kRadius),
                      borderSide: BorderSide.none,
                    ),
                    focusedBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(kRadius),
                      borderSide: const BorderSide(color: AppColors.lineStrong),
                    ),
                    suffixIcon: _query.isNotEmpty
                        ? IconButton(
                            key: const Key('picker-clear-search'),
                            tooltip: 'Hapus pencarian',
                            constraints: const BoxConstraints(minWidth: kMinTouchTarget, minHeight: kMinTouchTarget),
                            onPressed: () {
                              _searchController.clear();
                              setState(() {
                                _query = '';
                                _blockedNotice = null;
                              });
                            },
                            icon: const Icon(Icons.clear, size: 18, color: AppColors.muted),
                          )
                        : null,
                  ),
                ),
              ),
              if (_blockedNotice != null)
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
                  child: FormErrorBanner(key: const Key('picker-out-of-stock-notice'), message: _blockedNotice!),
                ),
              const Divider(height: 1, color: AppColors.line),
              Flexible(
                child: products.when(
                  loading: () => const Padding(
                    padding: EdgeInsets.all(32),
                    child: Center(child: CircularProgressIndicator()),
                  ),
                  error: (error, _) => Padding(
                    padding: const EdgeInsets.all(24),
                    child: Center(
                      child: Text(
                        messageOf(error),
                        textAlign: TextAlign.center,
                        style: const TextStyle(color: AppColors.error, fontSize: 13),
                      ),
                    ),
                  ),
                  data: (items) {
                    if (items.isEmpty) {
                      return Padding(
                        padding: const EdgeInsets.all(32),
                        child: Center(
                          child: Text(
                            _query.trim().isEmpty ? 'Belum ada produk aktif.' : 'Produk tidak ditemukan.',
                            key: const Key('picker-empty'),
                            textAlign: TextAlign.center,
                            style: const TextStyle(color: AppColors.muted, fontSize: 13),
                          ),
                        ),
                      );
                    }
                    return ListView.separated(
                      shrinkWrap: true,
                      padding: const EdgeInsets.symmetric(vertical: 6),
                      itemCount: items.length,
                      separatorBuilder: (_, _) => const Divider(height: 1, indent: 68, color: AppColors.line),
                      itemBuilder: (context, index) {
                        final product = items[index];
                        final sku = product.skuBarcode;
                        final isOutOfStockBlocked = isStockOut && product.currentStock <= 0;
                        final hasStock = product.currentStock > 0;

                        return Semantics(
                          button: true,
                          label: isOutOfStockBlocked
                              ? '${product.name}, stok habis, tidak dapat dicatat keluar'
                              : '${product.name}, stok ${product.currentStock} ${product.unit}',
                          child: InkWell(
                            key: Key('picker-product-${product.id}'),
                            onTap: () => _onTapProduct(product, isOutOfStockBlocked: isOutOfStockBlocked),
                            child: ConstrainedBox(
                              constraints: const BoxConstraints(minHeight: 56),
                              child: Padding(
                                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                                child: Row(
                                  children: [
                                    ProductMonogram(
                                      name: product.name,
                                      size: 40,
                                      backgroundColor: isOutOfStockBlocked
                                          ? AppColors.surfaceAlt
                                          : AppColors.primaryTint,
                                      foregroundColor: isOutOfStockBlocked ? AppColors.muted : AppColors.primaryText,
                                    ),
                                    const SizedBox(width: 12),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment: CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            product.name,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: TextStyle(
                                              fontSize: 14.5,
                                              fontWeight: FontWeight.w600,
                                              color: isOutOfStockBlocked ? AppColors.muted : AppColors.ink,
                                            ),
                                          ),
                                          if (sku != null && sku.isNotEmpty) ...[
                                            const SizedBox(height: 2),
                                            Text(
                                              sku,
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: const TextStyle(
                                                fontSize: 12,
                                                color: AppColors.muted,
                                                fontFeatures: [FontFeature.tabularFigures()],
                                              ),
                                            ),
                                          ],
                                        ],
                                      ),
                                    ),
                                    const SizedBox(width: 10),
                                    if (isOutOfStockBlocked)
                                      const Text(
                                        'Stok habis',
                                        style: TextStyle(
                                          fontSize: 12,
                                          fontWeight: FontWeight.w600,
                                          color: AppColors.error,
                                        ),
                                      )
                                    else
                                      Text(
                                        '${product.currentStock} ${product.unit}',
                                        style: TextStyle(
                                          fontSize: 13.5,
                                          fontWeight: FontWeight.w700,
                                          color: hasStock ? AppColors.ink : AppColors.muted,
                                          fontFeatures: const [FontFeature.tabularFigures()],
                                        ),
                                      ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        );
                      },
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
