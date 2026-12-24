import 'package:flutter/services.dart';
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
import 'package:stokflow/core/utils/thermal_print_generator.dart';
import 'package:stokflow/domain/entities/enums.dart';
import 'package:stokflow/domain/entities/inputs.dart';
import 'package:stokflow/domain/entities/product.dart';
import 'package:stokflow/domain/validation/product_input_validator.dart';
import 'package:stokflow/presentation/catalog/catalog_providers.dart';
import 'package:stokflow/presentation/catalog/product_form_fields.dart';
import 'package:stokflow/presentation/shared/back_navigation.dart';
import 'package:stokflow/presentation/shared/form_error_banner.dart';
import 'package:stokflow/presentation/shared/motion.dart';
import 'package:stokflow/presentation/shared/status_chip.dart';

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
  final _category = TextEditingController();
  final _minStock = TextEditingController();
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
    for (final c in [_name, _category, _minStock, _barcode, _costPrice, _sellingPrice]) {
      c.dispose();
    }
    super.dispose();
  }

  void _initFromProduct(Product product) {
    if (_initialized) return;
    _initialized = true;
    _name.text = product.name;
    _category.text = product.category ?? '';
    _minStock.text = product.minStock > 0 ? '${product.minStock}' : '';
    _barcode.text = product.skuBarcode ?? '';
    _unit = product.unit;
    _costPrice.text = product.costPrice > 0 ? formatRupiahInput(product.costPrice) : '';
    _sellingPrice.text = formatRupiahInput(product.sellingPrice);
  }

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

  Future<void> _retryFailedSync() async {
    try {
      await ref.read(syncRepositoryProvider).retryFailed();
    } on Object catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.maybeOf(context)
        ?..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(messageOf(e)), behavior: SnackBarBehavior.floating));
    }
  }

  Future<void> _update() async {
    final costText = _costPrice.text.trim();
    final parsedCost = costText.isEmpty ? 0 : parseRupiahInput(costText);
    final sellText = _sellingPrice.text.trim();
    final parsedSell = parseRupiahInput(sellText);
    final minStockText = _minStock.text.trim();
    final parsedMinStock = minStockText.isEmpty ? 0 : parseStockInput(minStockText);

    final input = ProductInput(
      name: _name.text,
      unit: _unit,
      sellingPrice: parsedSell ?? 0,
      costPrice: parsedCost ?? 0,
      minStock: parsedMinStock ?? 0,
      skuBarcode: _barcode.text,
      category: _category.text,
    );

    final errors = validateProductInput(input);
    if (minStockText.isNotEmpty && parsedMinStock == null) {
      errors['minStock'] = 'Stok minimum harus berupa angka.';
    }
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
      ScaffoldMessenger.maybeOf(context)
        ?..hideCurrentSnackBar()
        ..showSnackBar(
          const SnackBar(content: Text('Perubahan produk disimpan.'), behavior: SnackBarBehavior.floating),
        );
      if (context.canPop()) context.pop(updated);
    } on DuplicateBarcodeException catch (e) {
      if (mounted) {
        final message = messageOf(e);
        setState(() {
          _fieldErrors = {'skuBarcode': message};
          _formError = message;
        });
      }
    } on ValidationException catch (e) {
      if (mounted) {
        setState(() {
          _fieldErrors = e.fieldErrors;
          _formError = e.fieldErrors.isEmpty ? messageOf(e) : null;
        });
      }
    } on AppException catch (e) {
      if (mounted) {
        setState(() => _formError = messageOf(e));
      }
    } on Object catch (e) {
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
    } on Object catch (e) {
      if (mounted) {
        setState(() => _formError = messageOf(e));
      }
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  Future<void> _confirmAndUnarchive(Product product) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        key: const Key('unarchive-confirm-dialog'),
        title: const Text('Aktifkan Kembali Produk?'),
        content: Text(
          'Produk "${product.name}" akan kembali muncul di katalog aktif dan dapat dipakai pada transaksi stok.',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(dialogContext).pop(false), child: const Text('Batal')),
          FilledButton(
            key: const Key('unarchive-confirm-yes'),
            style: FilledButton.styleFrom(minimumSize: const Size(kMinTouchTarget, kMinTouchTarget)),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Ya, Aktifkan'),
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
      await ref.read(productRepositoryProvider).unarchive(widget.productId);
      if (!mounted) return;
      ScaffoldMessenger.maybeOf(context)
        ?..hideCurrentSnackBar()
        ..showSnackBar(
          const SnackBar(content: Text('Produk diaktifkan kembali.'), behavior: SnackBarBehavior.floating),
        );
    } on DuplicateBarcodeException catch (e) {
      if (mounted) {
        final message = messageOf(e);
        setState(() {
          _fieldErrors = {'skuBarcode': message};
          _formError = message;
        });
      }
    } on AppException catch (e) {
      if (mounted) {
        setState(() => _formError = messageOf(e));
      }
    } on Object catch (e) {
      if (mounted) {
        setState(() => _formError = messageOf(e));
      }
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  Future<void> _printBarcodeLabel(Product product) async {
    final session = ref.read(sessionProvider).value;
    if (session == null) return;
    final copies = await showModalBottomSheet<int>(
      context: context,
      useRootNavigator: true,
      backgroundColor: AppColors.white,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(18))),
      builder: (sheetContext) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 12),
          child: Column(
            key: const Key('barcode-label-sheet'),
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'Cetak Label Barcode (${product.skuBarcode})',
                style: const TextStyle(fontSize: 15.5, fontWeight: FontWeight.w700, color: AppColors.ink),
              ),
              const SizedBox(height: 6),
              const Text(
                'Ukuran stiker thermal 50×30mm (nama produk, harga jual, dan barcode).',
                style: TextStyle(fontSize: 12, color: AppColors.muted),
              ),
              const SizedBox(height: 10),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final count in [1, 4, 8, 12])
                    OutlinedButton(
                      key: Key('barcode-copies-$count'),
                      onPressed: () => Navigator.of(sheetContext).pop(count),
                      child: Text('$count Label'),
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
    if (copies == null || !mounted) return;
    try {
      final bytes = await ThermalPrintGenerator.buildBarcodeLabelPdf(
        product: product,
        session: session,
        copies: copies,
      );
      final safeCode = (product.skuBarcode ?? product.id).replaceAll(RegExp(r'[^A-Za-z0-9_-]'), '_');
      await ref
          .read(reportSharerProvider)
          .shareFile(
            filename: 'label_${safeCode}_${copies}x.pdf',
            bytes: bytes,
            mimeType: 'application/pdf',
            subject: 'Label Barcode ${product.name}',
          );
      if (!mounted) return;
      ScaffoldMessenger.maybeOf(context)
        ?..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(content: Text('$copies label barcode siap dicetak.'), behavior: SnackBarBehavior.floating),
        );
    } on Object catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.maybeOf(context)
        ?..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(messageOf(e)), behavior: SnackBarBehavior.floating));
    }
  }

  @override
  Widget build(BuildContext context) {
    final asyncProduct = ref.watch(productDetailProvider(widget.productId));
    final loadedProduct = asyncProduct.value;
    final headerArchived = loadedProduct?.status == ProductStatus.archived;
    final hasBarcode = loadedProduct != null && (loadedProduct.skuBarcode ?? '').trim().isNotEmpty;

    return Scaffold(
      backgroundColor: AppColors.canvas,
      appBar: AppBar(
        leading: BackButton(onPressed: () => popOrGo(context, AppRoutes.home)),
        title: const Text('Detail Produk'),
        actions: [
          if (hasBarcode)
            IconButton(
              key: const Key('product-print-label'),
              tooltip: 'Cetak label barcode',
              onPressed: () => _printBarcodeLabel(loadedProduct),
              icon: const Icon(Icons.qr_code_2_outlined, size: 21),
            ),
          if (headerArchived)
            const Padding(
              padding: EdgeInsets.only(right: 16),
              child: Center(child: ProductAppBarBadge(label: 'Diarsipkan', muted: true)),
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
          final session = ref.watch(sessionProvider).value;
          final canManage = session?.canManageProducts ?? true;
          final canViewCost = session?.canViewCostPrice ?? true;
          final isArchived = product.status == ProductStatus.archived;
          final editable = canManage && !isArchived && !_submitting;

          return SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 72),
            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _ProductSummaryCard(product: product),
                if (!canManage) ...[
                  const SizedBox(height: 10),
                  Container(
                    key: const Key('product-staff-readonly-notice'),
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                    decoration: BoxDecoration(
                      color: AppColors.surfaceAlt,
                      borderRadius: BorderRadius.circular(kRadius),
                      border: Border.all(color: AppColors.line),
                    ),
                    child: const Row(
                      children: [
                        Icon(Icons.lock_outline, color: AppColors.muted, size: 17),
                        SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            'Mode Staf (hanya baca). Perubahan produk & harga modal khusus Pemilik.',
                            style: TextStyle(color: AppColors.inkSoft, fontSize: 12.5, fontWeight: FontWeight.w600),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
                if (product.syncStatus == SyncStatus.failed) ...[
                  const SizedBox(height: 10),
                  _ProductSyncErrorCard(errorCode: product.syncErrorCode, onRetry: _retryFailedSync),
                ],
                if (isArchived) ...[
                  const SizedBox(height: 10),
                  Container(
                    key: const Key('product-archived-notice'),
                    padding: const EdgeInsets.fromLTRB(12, 6, 8, 6),
                    decoration: BoxDecoration(
                      color: AppColors.pendingTint,
                      borderRadius: BorderRadius.circular(kRadius),
                      border: Border.all(color: AppColors.pending.withValues(alpha: 0.35)),
                    ),
                    child: Row(
                      children: [
                        const Icon(Icons.inventory_2_outlined, color: AppColors.pendingText, size: 18),
                        const SizedBox(width: 8),
                        const Expanded(
                          child: Text(
                            'Produk sudah diarsipkan (hanya baca).',
                            style: TextStyle(color: AppColors.pendingText, fontSize: 13, fontWeight: FontWeight.w600),
                          ),
                        ),
                        if (canManage) ...[
                          const SizedBox(width: 6),
                          TextButton(
                            key: const Key('product-unarchive'),
                            style: TextButton.styleFrom(
                              foregroundColor: AppColors.primaryText,
                              padding: const EdgeInsets.symmetric(horizontal: 10),
                              minimumSize: const Size(kMinTouchTarget, kMinTouchTarget),
                              textStyle: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
                            ),
                            onPressed: _submitting ? null : () => _confirmAndUnarchive(product),
                            child: const Text('Aktifkan'),
                          ),
                        ],
                      ],
                    ),
                  ),
                ],
                if (_formError != null) ...[
                  const SizedBox(height: 10),
                  FormErrorBanner(key: const Key('product-form-error'), message: _formError!),
                ],
                const SizedBox(height: 14),
                ProductTextField(
                  fieldKey: const Key('product-name'),
                  label: 'Nama Produk *',
                  controller: _name,
                  error: _fieldErrors['name'],
                  enabled: editable,
                  textInputAction: TextInputAction.next,
                  onChanged: (_) => _clearFieldError('name'),
                ),
                const SizedBox(height: 12),
                ProductBarcodeField(
                  label: 'Kode Barcode / SKU',
                  controller: _barcode,
                  error: _fieldErrors['skuBarcode'],
                  enabled: editable,
                  onScan: _scanBarcode,
                  onChanged: (_) => _clearFieldError('skuBarcode'),
                ),
                const SizedBox(height: 12),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      flex: 4,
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
                      flex: 6,
                      child: ProductCategoryField(
                        label: 'Kategori (Opsional)',
                        controller: _category,
                        error: _fieldErrors['category'],
                        enabled: editable,
                        onChanged: (_) => setState(() => _clearFieldError('category')),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                if (canViewCost)
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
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
                      const SizedBox(width: 12),
                      Expanded(
                        child: ProductTextField(
                          fieldKey: const Key('product-selling-price'),
                          label: 'Harga Jual *',
                          controller: _sellingPrice,
                          hint: '0',
                          prefixText: 'Rp ',
                          error: _fieldErrors['sellingPrice'],
                          enabled: editable,
                          boldValue: true,
                          keyboardType: TextInputType.number,
                          textInputAction: TextInputAction.done,
                          inputFormatters: const [RupiahInputFormatter()],
                          onChanged: (_) => _clearFieldError('sellingPrice'),
                          onSubmitted: editable ? (_) => _update() : null,
                        ),
                      ),
                    ],
                  )
                else
                  ProductTextField(
                    fieldKey: const Key('product-selling-price'),
                    label: 'Harga Jual *',
                    controller: _sellingPrice,
                    hint: '0',
                    prefixText: 'Rp ',
                    error: _fieldErrors['sellingPrice'],
                    enabled: editable,
                    boldValue: true,
                    keyboardType: TextInputType.number,
                    textInputAction: TextInputAction.done,
                    inputFormatters: const [RupiahInputFormatter()],
                    onChanged: (_) => _clearFieldError('sellingPrice'),
                    onSubmitted: editable ? (_) => _update() : null,
                  ),
                const SizedBox(height: 12),
                ProductTextField(
                  fieldKey: const Key('product-min-stock'),
                  label: 'Batas Stok Minimum (Opsional)',
                  controller: _minStock,
                  hint: '0 (nonaktif)',
                  error: _fieldErrors['minStock'],
                  enabled: editable,
                  keyboardType: TextInputType.number,
                  textInputAction: TextInputAction.done,
                  inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(7)],
                  onChanged: (_) => _clearFieldError('minStock'),
                ),
                if (canManage) ...[
                  const SizedBox(height: 16),
                  const Divider(height: 1, color: AppColors.line),
                  const SizedBox(height: 12),
                  FilledButton(
                    key: const Key('product-update'),
                    style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(50)),
                    onPressed: editable ? _update : null,
                    child: MorphingButtonContent(loading: _submitting, label: 'Simpan Perubahan'),
                  ),
                  const SizedBox(height: 6),
                  Center(
                    child: TextButton(
                      key: const Key('product-archive'),
                      style: TextButton.styleFrom(
                        foregroundColor: AppColors.error,
                        disabledForegroundColor: AppColors.subtle,
                        minimumSize: const Size(double.infinity, kControlHeight),
                        textStyle: const TextStyle(fontSize: 14.5, fontWeight: FontWeight.w600),
                      ),
                      onPressed: editable ? () => _confirmAndArchive(product) : null,
                      child: const Text('Arsipkan Produk'),
                    ),
                  ),
                ],
              ],
            ),
          );
        },
      ),
    );
  }
}

class _ProductSyncErrorCard extends StatelessWidget {
  const _ProductSyncErrorCard({required this.errorCode, required this.onRetry});

  final String? errorCode;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      liveRegion: true,
      child: Container(
        key: const Key('product-sync-error'),
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: AppColors.errorTint,
          borderRadius: BorderRadius.circular(kRadius),
          border: Border.all(color: AppColors.error.withValues(alpha: 0.28)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Padding(
                  padding: EdgeInsets.only(top: 1),
                  child: Icon(Icons.error_outline, color: AppColors.error, size: 18),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Ditolak server: ${syncErrorMessage(errorCode)}',
                    style: const TextStyle(
                      color: AppColors.error,
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      height: 1.35,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            FilledButton(
              key: const Key('product-sync-retry'),
              style: FilledButton.styleFrom(
                minimumSize: const Size.fromHeight(kMinTouchTarget),
                backgroundColor: AppColors.error,
                foregroundColor: AppColors.white,
              ),
              onPressed: onRetry,
              child: const Text('Coba lagi'),
            ),
          ],
        ),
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
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.white,
        borderRadius: BorderRadius.circular(kCardRadius),
        border: Border.all(color: AppColors.line),
      ),
      child: IntrinsicHeight(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Text(
                    product.name,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                      color: AppColors.ink,
                      letterSpacing: -0.2,
                    ),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    'SKU ${product.skuBarcode ?? '-'}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 12.5,
                      color: AppColors.muted,
                      fontFeatures: [FontFeature.tabularFigures()],
                    ),
                  ),
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 6,
                    runSpacing: 4,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      SyncStatusChip(status: product.syncStatus),
                      Text(
                        '· ${formatFullDateTime(product.updatedAt)}',
                        style: const TextStyle(
                          fontSize: 11.5,
                          color: AppColors.muted,
                          fontFeatures: [FontFeature.tabularFigures()],
                        ),
                      ),
                      if (isArchived) const _ArchivedChip(),
                    ],
                  ),
                ],
              ),
            ),
            Container(width: 1, margin: const EdgeInsets.symmetric(horizontal: 12), color: AppColors.line),
            ConstrainedBox(
              key: const Key('product-stock-card'),
              constraints: const BoxConstraints(minWidth: 68, maxWidth: 98),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerRight,
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.baseline,
                      textBaseline: TextBaseline.alphabetic,
                      children: [
                        RollingIntText(
                          value: product.currentStock,
                          textKey: const Key('product-current-stock'),
                          style: TextStyle(
                            fontSize: 24,
                            fontWeight: FontWeight.w800,
                            fontFeatures: const [FontFeature.tabularFigures()],
                            color: isArchived ? AppColors.muted : AppColors.primaryText,
                          ),
                        ),
                        const SizedBox(width: 4),
                        Text(
                          product.unit,
                          style: TextStyle(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w600,
                            color: isArchived ? AppColors.muted : AppColors.primaryText,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 2),
                  const Text(
                    'Stok saat ini',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 11.5, color: AppColors.muted),
                  ),
                ],
              ),
            ),
          ],
        ),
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
