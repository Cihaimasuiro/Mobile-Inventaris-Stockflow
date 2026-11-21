import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:stokflow/core/di/providers.dart';
import 'package:stokflow/core/errors/app_exception.dart';
import 'package:stokflow/core/errors/error_messages.dart';
import 'package:stokflow/core/router/app_router.dart';
import 'package:stokflow/core/theme/app_colors.dart';
import 'package:stokflow/core/theme/app_theme.dart';
import 'package:stokflow/core/utils/date_formatter.dart';
import 'package:stokflow/domain/entities/enums.dart';
import 'package:stokflow/domain/entities/inputs.dart';
import 'package:stokflow/domain/entities/product.dart';
import 'package:stokflow/domain/validation/product_input_validator.dart';
import 'package:stokflow/presentation/catalog/product_form_fields.dart';
import 'package:stokflow/presentation/shared/status_chip.dart';

/// Stream lokal untuk satu produk agar Layar 07 berdiri sendiri tanpa bergantung pada provider lain.
final _productDetailProvider = StreamProvider.autoDispose.family<Product?, String>(
  (ref, id) => ref.watch(productRepositoryProvider).watchProduct(id),
);

/// Layar 07: Detail, Edit & Arsip Produk (FR-08).
/// Stok hanya baca di layar ini (perubahan stok hanya melalui transaksi masuk/keluar).
class ProductDetailScreen extends ConsumerStatefulWidget {
  const ProductDetailScreen({required this.productId, super.key});

  final String productId;

  @override
  ConsumerState<ProductDetailScreen> createState() => _ProductDetailScreenState();
}

class _ProductDetailScreenState extends ConsumerState<ProductDetailScreen> {
  final _name = TextEditingController();
  final _barcode = TextEditingController();
  final _costPrice = TextEditingController();
  final _sellingPrice = TextEditingController();

  String _unit = kProductUnits.first;
  bool _initialized = false;
  bool _submitting = false;
  Map<String, String> _fieldErrors = const {};
  String? _formError;

  @override
  void didUpdateWidget(covariant ProductDetailScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.productId != widget.productId) {
      _initialized = false;
      _fieldErrors = const {};
      _formError = null;
    }
  }

  @override
  void dispose() {
    for (final c in [_name, _barcode, _costPrice, _sellingPrice]) {
      c.dispose();
    }
    super.dispose();
  }

  void _initFromProduct(Product product) {
    if (_initialized) return;
    _initialized = true;
    _name.text = product.name;
    _barcode.text = product.skuBarcode ?? '';
    _unit = product.unit;
    _costPrice.text = product.costPrice > 0 ? formatRupiahInput(product.costPrice) : '';
    _sellingPrice.text = formatRupiahInput(product.sellingPrice);
  }

  void _back(BuildContext context) => context.canPop() ? context.pop() : context.go(AppRoutes.home);

  void _clearFieldError(String field) {
    if (!_fieldErrors.containsKey(field) && _formError == null) return;
    setState(() {
      _fieldErrors = Map<String, String>.of(_fieldErrors)..remove(field);
      _formError = null;
    });
  }

  Future<void> _scanBarcode() async {
    final scanned = await context.push<String>('${AppRoutes.scan}?mode=pick');
    if (!mounted || scanned == null || scanned.trim().isEmpty) return;
    setState(() {
      _barcode.text = scanned.trim();
      _fieldErrors = Map<String, String>.of(_fieldErrors)..remove('skuBarcode');
      _formError = null;
    });
  }

  Future<void> _update() async {
    final costText = _costPrice.text.trim();
    final parsedCost = costText.isEmpty ? 0 : parseRupiahInput(costText);
    final sellText = _sellingPrice.text.trim();
    final parsedSell = parseRupiahInput(sellText);

    final input = ProductInput(
      name: _name.text,
      unit: _unit,
      sellingPrice: parsedSell ?? 0,
      costPrice: parsedCost ?? 0,
      skuBarcode: _barcode.text,
    );

    final errors = validateProductInput(input);
    if (costText.isNotEmpty && parsedCost == null) {
      errors['costPrice'] = 'Harga modal harus berupa angka.';
    }
    if (sellText.isEmpty || parsedSell == null) {
      errors['sellingPrice'] = 'Harga jual wajib diisi.';
    }

    if (errors.isNotEmpty) {
      setState(() {
        _fieldErrors = errors;
        _formError = null;
      });
      return;
    }

    setState(() {
      _submitting = true;
      _fieldErrors = const {};
      _formError = null;
    });

    try {
      final updated = await ref.read(productRepositoryProvider).update(widget.productId, input);
      if (!mounted) return;
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(const SnackBar(content: Text('Perubahan produk disimpan.')));
      if (context.canPop()) context.pop(updated);
    } on ValidationException catch (e) {
      if (mounted) {
        setState(() {
          _fieldErrors = e.fieldErrors;
          _formError = messageOf(e);
        });
      }
    } on AppException catch (e) {
      if (mounted) {
        setState(() => _formError = messageOf(e));
      }
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  Future<void> _confirmAndArchive(Product product) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        key: const Key('archive-confirm-dialog'),
        title: const Text('Arsipkan Produk?'),
        content: Text(
          'Produk "${product.name}" akan diarsipkan dan disembunyikan dari katalog aktif. '
          'Riwayat transaksi tetap terjaga dan tidak dihapus.',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(dialogContext).pop(false), child: const Text('Batal')),
          FilledButton(
            key: const Key('archive-confirm-yes'),
            style: FilledButton.styleFrom(
              backgroundColor: AppColors.error,
              minimumSize: const Size(kMinTouchTarget, kMinTouchTarget),
            ),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Ya, Arsipkan'),
          ),
        ],
      ),
    );

    if (confirmed != true || !mounted) return;

    setState(() {
      _submitting = true;
      _formError = null;
    });

    try {
      await ref.read(productRepositoryProvider).archive(widget.productId);
      if (!mounted) return;
      if (context.canPop()) context.pop();
    } on AppException catch (e) {
      if (mounted) {
        setState(() => _formError = messageOf(e));
      }
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final asyncProduct = ref.watch(_productDetailProvider(widget.productId));

    return Scaffold(
      appBar: AppBar(
        leading: BackButton(onPressed: () => _back(context)),
        title: const Text('Detail Produk'),
        actions: const [
          Padding(
            padding: EdgeInsets.only(right: 16),
            child: Center(child: ProductAppBarBadge(label: 'Mode Edit')),
          ),
        ],
      ),
      body: asyncProduct.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (error, _) => Center(child: Text(messageOf(error))),
        data: (product) {
          if (product == null) {
            return Center(
              child: Text(
                'Produk tidak ditemukan.',
                key: const Key('product-not-found'),
                style: Theme.of(context).textTheme.bodySmall,
              ),
            );
          }

          _initFromProduct(product);
          final isArchived = product.status == ProductStatus.archived;
          final editable = !isArchived && !_submitting;

          return ListView(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
            children: [
              _ProductSummaryCard(product: product),
              if (isArchived) ...[
                const SizedBox(height: 12),
                Container(
                  key: const Key('product-archived-notice'),
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(color: AppColors.pendingTint, borderRadius: BorderRadius.circular(kRadius)),
                  child: const Text(
                    'Produk sudah diarsipkan (hanya baca).',
                    style: TextStyle(color: AppColors.pendingText, fontSize: 13, fontWeight: FontWeight.w600),
                  ),
                ),
              ],
              if (_formError != null) ...[const SizedBox(height: 12), ProductFormErrorBanner(message: _formError!)],
              const SizedBox(height: 12),
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: AppColors.white,
                  borderRadius: BorderRadius.circular(kRadius),
                  border: Border.all(color: AppColors.line),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    ProductTextField(
                      fieldKey: const Key('product-name'),
                      label: 'Nama Produk *',
                      controller: _name,
                      error: _fieldErrors['name'],
                      enabled: editable,
                      textInputAction: TextInputAction.next,
                      onChanged: (_) => _clearFieldError('name'),
                    ),
                    const SizedBox(height: 14),
                    ProductBarcodeField(
                      label: 'Kode Barcode / SKU',
                      controller: _barcode,
                      error: _fieldErrors['skuBarcode'],
                      enabled: editable,
                      onScan: _scanBarcode,
                      onChanged: (_) => _clearFieldError('skuBarcode'),
                    ),
                    const SizedBox(height: 14),
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: ProductUnitDropdown(
                            label: 'Satuan',
                            value: _unit,
                            error: _fieldErrors['unit'],
                            enabled: editable,
                            onChanged: (value) {
                              if (value == null) return;
                              setState(() {
                                _unit = value;
                                _fieldErrors = Map<String, String>.of(_fieldErrors)..remove('unit');
                                _formError = null;
                              });
                            },
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: ProductTextField(
                            fieldKey: const Key('product-cost-price'),
                            label: 'Harga Modal',
                            controller: _costPrice,
                            hint: '0',
                            prefixText: 'Rp ',
                            error: _fieldErrors['costPrice'],
                            enabled: editable,
                            keyboardType: TextInputType.number,
                            textInputAction: TextInputAction.next,
                            inputFormatters: const [RupiahInputFormatter()],
                            onChanged: (_) => _clearFieldError('costPrice'),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 14),
                    ProductTextField(
                      fieldKey: const Key('product-selling-price'),
                      label: 'Harga Jual *',
                      controller: _sellingPrice,
                      hint: '0',
                      prefixText: 'Rp ',
                      error: _fieldErrors['sellingPrice'],
                      enabled: editable,
                      highlight: true,
                      keyboardType: TextInputType.number,
                      textInputAction: TextInputAction.done,
                      inputFormatters: const [RupiahInputFormatter()],
                      onChanged: (_) => _clearFieldError('sellingPrice'),
                      onSubmitted: editable ? (_) => _update() : null,
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),
              FilledButton(
                key: const Key('product-update'),
                onPressed: editable ? _update : null,
                child: _submitting
                    ? const SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(strokeWidth: 2, color: AppColors.white),
                      )
                    : const Text('Simpan Perubahan'),
              ),
              const SizedBox(height: 10),
              FilledButton(
                key: const Key('product-archive'),
                style: FilledButton.styleFrom(
                  backgroundColor: AppColors.errorTint,
                  foregroundColor: AppColors.error,
                  disabledBackgroundColor: AppColors.surfaceAlt,
                  disabledForegroundColor: AppColors.subtle,
                  minimumSize: const Size.fromHeight(kControlHeight),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(kRadius)),
                ),
                onPressed: editable ? () => _confirmAndArchive(product) : null,
                child: const Text('Arsipkan Produk'),
              ),
            ],
          );
        },
      ),
    );
  }
}

class _ProductSummaryCard extends StatelessWidget {
  const _ProductSummaryCard({required this.product});

  final Product product;

  @override
  Widget build(BuildContext context) {
    final isArchived = product.status == ProductStatus.archived;

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.white,
        borderRadius: BorderRadius.circular(kRadius),
        border: Border.all(color: AppColors.line),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 44,
                height: 44,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: isArchived ? AppColors.muted : AppColors.primary,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(
                  productMonogram(product.name),
                  style: const TextStyle(color: AppColors.white, fontSize: 13, fontWeight: FontWeight.w800),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      product.name,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: AppColors.ink),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'SKU: ${product.skuBarcode ?? '-'}',
                      style: const TextStyle(fontSize: 12, color: AppColors.muted),
                    ),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 6,
                      runSpacing: 4,
                      children: [
                        SyncStatusChip(status: product.syncStatus),
                        if (isArchived) const _ArchivedChip(),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 10),
              Container(
                key: const Key('product-stock-card'),
                constraints: const BoxConstraints(minWidth: 64),
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                decoration: BoxDecoration(
                  color: isArchived ? AppColors.surfaceAlt : AppColors.primarySoft,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: isArchived ? AppColors.line : AppColors.primaryLine),
                ),
                child: Column(
                  children: [
                    Text(
                      'STOK',
                      style: TextStyle(
                        fontSize: 10,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 0.4,
                        color: isArchived ? AppColors.muted : AppColors.primaryText,
                      ),
                    ),
                    Text(
                      '${product.currentStock}',
                      key: const Key('product-current-stock'),
                      style: TextStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.w800,
                        color: isArchived ? AppColors.inkSoft : AppColors.primaryText,
                      ),
                    ),
                    Text(
                      product.unit,
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                        color: isArchived ? AppColors.muted : AppColors.primaryText,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 10),
            child: Divider(height: 1, color: AppColors.line),
          ),
          Text(
            'Diperbarui: ${formatFullDateTime(product.updatedAt)}',
            style: const TextStyle(fontSize: 12, color: AppColors.muted),
          ),
        ],
      ),
    );
  }
}

class _ArchivedChip extends StatelessWidget {
  const _ArchivedChip();

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(color: AppColors.surfaceAlt, borderRadius: BorderRadius.circular(6)),
      child: const Text(
        'ARCHIVED',
        style: TextStyle(color: AppColors.muted, fontSize: 10, fontWeight: FontWeight.w800, letterSpacing: 0.3),
      ),
    );
  }
}
