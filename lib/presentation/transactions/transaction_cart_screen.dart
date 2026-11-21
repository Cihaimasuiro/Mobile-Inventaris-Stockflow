import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:stokflow/core/di/providers.dart';
import 'package:stokflow/core/errors/error_messages.dart';
import 'package:stokflow/core/router/app_router.dart';
import 'package:stokflow/core/theme/app_colors.dart';
import 'package:stokflow/core/theme/app_theme.dart';
import 'package:stokflow/domain/entities/enums.dart';
import 'package:stokflow/domain/entities/inputs.dart';
import 'package:stokflow/domain/entities/product.dart';
import 'package:stokflow/domain/validation/new_transaction_validator.dart';
import 'package:stokflow/presentation/catalog/catalog_providers.dart';
import 'package:stokflow/presentation/shared/back_navigation.dart';
import 'package:stokflow/presentation/shared/form_error_banner.dart';
import 'package:stokflow/presentation/shared/product_monogram.dart';
import 'package:stokflow/presentation/shared/status_chip.dart';
import 'package:stokflow/presentation/transactions/product_picker_sheet.dart';

final _nextTransactionNumberProvider = StreamProvider.autoDispose<String>(
  (ref) => ref.watch(transactionRepositoryProvider).watchNextTransactionNumber(),
);

/// Layar 05: Keranjang Transaksi (FR-12 sampai FR-17).
/// Mendukung barang masuk/keluar multi-item, validasi stok tidak minus, dan pratinjau nomor transaksi.
class TransactionCartScreen extends ConsumerStatefulWidget {
  const TransactionCartScreen({this.initialType = TransactionType.stockOut, this.initialProductId, super.key});

  final TransactionType initialType;
  final String? initialProductId;

  @override
  ConsumerState<TransactionCartScreen> createState() => _TransactionCartScreenState();
}

class _TransactionCartScreenState extends ConsumerState<TransactionCartScreen> {
  final _notesController = TextEditingController();
  final Map<String, int> _cart = {};
  final Map<String, Product> _cachedProducts = {};

  late TransactionType _type;
  bool _submitting = false;
  bool _initialProductApplied = false;
  bool _inInitState = true;
  String? _formError;
  ProviderSubscription<AsyncValue<Product?>>? _initialProductSub;

  @override
  void initState() {
    super.initState();
    _type = widget.initialType;
    final initialId = widget.initialProductId;
    if (initialId != null && initialId.isNotEmpty) {
      _initialProductSub = ref.listenManual<AsyncValue<Product?>>(
        productDetailProvider(initialId),
        (_, next) => _applyInitialProduct(next.value),
        fireImmediately: true,
      );
    }
    _inInitState = false;
  }

  @override
  void dispose() {
    _initialProductSub?.close();
    _notesController.dispose();
    super.dispose();
  }

  void _applyInitialProduct(Product? product) {
    if (_initialProductApplied || product == null) return;
    _initialProductApplied = true;
    if (!product.isActive) return;

    if (_type == TransactionType.stockOut && product.currentStock <= 0) {
      final message = 'Stok ${product.name} kosong, tidak dapat dicatat keluar.';
      if (_inInitState) {
        _formError = message;
      } else if (mounted) {
        setState(() => _formError = message);
      }
      return;
    }

    void addInitial() {
      _cachedProducts[product.id] = product;
      _cart.putIfAbsent(product.id, () => 1);
    }

    if (_inInitState) {
      addInitial();
    } else if (mounted) {
      setState(addInitial);
    }
  }

  Product? _resolveProduct(String productId, Map<String, Product> liveMap) =>
      liveMap[productId] ?? _cachedProducts[productId];

  void _showSnackBar(String message) {
    if (!mounted) return;
    final messenger = ScaffoldMessenger.maybeOf(context);
    if (messenger == null) return;
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message), behavior: SnackBarBehavior.floating));
  }

  void _switchType(TransactionType next) {
    if (_type == next) return;
    setState(() {
      _type = next;
      _formError = null;
    });
  }

  void _addOrIncrementProduct(Product product) {
    if (_type == TransactionType.stockOut && product.currentStock <= 0) {
      _showSnackBar('Stok ${product.name} kosong, tidak dapat dicatat keluar.');
      return;
    }
    final currentQty = _cart[product.id];
    if (currentQty != null && _type == TransactionType.stockOut && currentQty >= product.currentStock) {
      _showSnackBar('Stok tidak mencukupi untuk transaksi keluar.');
      return;
    }
    setState(() {
      _cachedProducts[product.id] = product;
      _cart[product.id] = (currentQty ?? 0) + 1;
      _formError = null;
    });
  }

  Future<void> _openPicker() async {
    final picked = await showProductPickerSheet(context, type: _type);
    if (!mounted || picked == null) return;
    _addOrIncrementProduct(picked);
  }

  Future<void> _scanAndAdd() async {
    final code = await context.push<String>('${AppRoutes.scan}?mode=pick');
    if (!mounted || code == null || code.trim().isEmpty) return;

    try {
      final product = await ref.read(productRepositoryProvider).findByBarcode(code.trim());
      if (!mounted) return;
      if (product == null) {
        _showSnackBar('Barcode tidak ditemukan.');
        return;
      }
      _addOrIncrementProduct(product);
    } on Object catch (error) {
      if (!mounted) return;
      _showSnackBar(messageOf(error));
    }
  }

  void _decrement(String productId) {
    final current = _cart[productId];
    if (current == null) return;
    setState(() {
      if (current <= 1) {
        _cart.remove(productId);
      } else {
        _cart[productId] = current - 1;
      }
      _formError = null;
    });
  }

  void _increment(Product product) {
    final current = _cart[product.id] ?? 0;
    if (_type == TransactionType.stockOut && current >= product.currentStock) {
      _showSnackBar('Stok tidak mencukupi untuk transaksi keluar.');
      return;
    }
    setState(() {
      _cachedProducts[product.id] = product;
      _cart[product.id] = current + 1;
      _formError = null;
    });
  }

  Future<void> _editQuantity(Product product, int currentQty) async {
    final result = await showDialog<int>(
      context: context,
      builder: (_) => _QuantityInputDialog(product: product, initialQuantity: currentQty, type: _type),
    );
    if (!mounted || result == null) return;
    setState(() {
      _cachedProducts[product.id] = product;
      _cart[product.id] = result;
      _formError = null;
    });
  }

  Future<void> _submit(Map<String, Product> liveMap) async {
    final items = [for (final entry in _cart.entries) NewTransactionItem(productId: entry.key, quantity: entry.value)];
    final trimmedNotes = _notesController.text.trim();
    final input = NewTransaction(type: _type, items: items, notes: trimmedNotes.isEmpty ? null : trimmedNotes);

    final validationErrors = validateNewTransaction(input);
    if (validationErrors.isNotEmpty) {
      setState(() => _formError = validationErrors.values.first);
      return;
    }

    if (_type == TransactionType.stockOut) {
      for (final item in items) {
        final product = _resolveProduct(item.productId, liveMap);
        if (product != null && item.quantity > product.currentStock) {
          setState(
            () => _formError =
                'Stok ${product.name} tidak mencukupi (tersisa ${product.currentStock}, diminta ${item.quantity}).',
          );
          return;
        }
      }
    }

    setState(() {
      _submitting = true;
      _formError = null;
    });

    try {
      final tx = await ref.read(transactionRepositoryProvider).createTransaction(input);
      if (!mounted) return;
      _showSnackBar('Transaksi ${tx.number} tersimpan.');
      context.pushReplacement(AppRoutes.transaction(tx.id));
    } on Object catch (e) {
      if (mounted) setState(() => _formError = messageOf(e));
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final nextNumber = ref.watch(_nextTransactionNumberProvider).value;
    final activeProducts = ref.watch(productListProvider('')).value ?? const <Product>[];
    final liveMap = {for (final p in activeProducts) p.id: p};
    final previewNumber = nextNumber == null ? null : '#$nextNumber';

    final itemCount = _cart.length;
    final submitBase = _type == TransactionType.stockIn ? 'Simpan Barang Masuk' : 'Simpan Barang Keluar';
    final submitLabel = itemCount > 0 ? '$submitBase ($itemCount Item)' : submitBase;

    return Scaffold(
      appBar: AppBar(
        leading: BackButton(onPressed: () => popOrGo(context, AppRoutes.home)),
        titleSpacing: 0,
        title: const Text('Catat Transaksi', maxLines: 1, overflow: TextOverflow.ellipsis),
        actions: [
          if (previewNumber != null)
            Padding(
              padding: const EdgeInsets.only(right: 12, left: 6),
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 152),
                  child: Container(
                    key: const Key('tx-number-preview'),
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
                    decoration: BoxDecoration(
                      color: AppColors.surfaceAlt,
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: AppColors.line),
                    ),
                    child: Text(
                      previewNumber,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        color: AppColors.inkSoft,
                        fontFeatures: [FontFeature.tabularFigures()],
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
      body: Column(
        children: [
          Expanded(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 20),
              keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
              children: [
                _TypeSegmentedToggle(selected: _type, onChanged: _switchType),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: Semantics(
                        button: true,
                        label: 'Tambah barang ke keranjang',
                        child: Material(
                          color: AppColors.white,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(kRadius),
                            side: const BorderSide(color: AppColors.line),
                          ),
                          clipBehavior: Clip.antiAlias,
                          child: InkWell(
                            key: const Key('tx-add-item'),
                            onTap: _openPicker,
                            child: ConstrainedBox(
                              constraints: const BoxConstraints(minHeight: kControlHeight),
                              child: const Padding(
                                padding: EdgeInsets.symmetric(horizontal: 14),
                                child: Align(
                                  alignment: Alignment.centerLeft,
                                  child: Text(
                                    '+ Tambah barang lain...',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 14,
                                      fontWeight: FontWeight.w600,
                                      color: AppColors.inkSoft,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Tooltip(
                      message: 'Scan barcode barang',
                      child: Semantics(
                        button: true,
                        label: 'Scan barcode barang',
                        child: Material(
                          color: _type.color,
                          borderRadius: BorderRadius.circular(kRadius),
                          clipBehavior: Clip.antiAlias,
                          child: InkWell(
                            key: const Key('tx-scan-item'),
                            onTap: _scanAndAdd,
                            child: const SizedBox(
                              width: kControlHeight,
                              height: kControlHeight,
                              child: Icon(Icons.qr_code_scanner, color: AppColors.white, size: 22),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                if (_formError != null) ...[
                  FormErrorBanner(key: const Key('tx-form-error'), message: _formError!),
                  const SizedBox(height: 12),
                ],
                if (_cart.isEmpty)
                  _EmptyCartCard(onPickProduct: _openPicker, onScanProduct: _scanAndAdd)
                else
                  for (final entry in _cart.entries) ...[
                    if (_resolveProduct(entry.key, liveMap) case final product?) ...[
                      _CartItemCard(
                        key: Key('cart-item-${product.id}'),
                        product: product,
                        quantity: entry.value,
                        type: _type,
                        onDecrement: () => _decrement(product.id),
                        onIncrement: () => _increment(product),
                        onEditQuantity: () => _editQuantity(product, entry.value),
                      ),
                      const SizedBox(height: 10),
                    ],
                  ],
                const SizedBox(height: 10),
                const Text(
                  'Catatan Transaksi (Opsional)',
                  style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: AppColors.inkSoft),
                ),
                const SizedBox(height: 6),
                TextField(
                  key: const Key('tx-notes'),
                  controller: _notesController,
                  minLines: 2,
                  maxLines: 3,
                  maxLength: kMaxNotesLength,
                  decoration: const InputDecoration(
                    hintText: 'Contoh: Penjualan harian toko tunai',
                    counterStyle: TextStyle(fontSize: 11, color: AppColors.muted),
                  ),
                ),
              ],
            ),
          ),
          Container(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
            decoration: const BoxDecoration(
              color: AppColors.white,
              border: Border(top: BorderSide(color: AppColors.line)),
            ),
            child: SafeArea(
              top: false,
              child: FilledButton(
                key: const Key('tx-submit'),
                style: FilledButton.styleFrom(backgroundColor: _type.color, foregroundColor: AppColors.white),
                onPressed: _submitting ? null : () => _submit(liveMap),
                child: _submitting
                    ? const SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(strokeWidth: 2, color: AppColors.white),
                      )
                    : Text(submitLabel, maxLines: 1, overflow: TextOverflow.ellipsis),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _EmptyCartCard extends StatelessWidget {
  const _EmptyCartCard({required this.onPickProduct, required this.onScanProduct});

  final VoidCallback onPickProduct;
  final VoidCallback onScanProduct;

  @override
  Widget build(BuildContext context) {
    return Container(
      key: const Key('cart-empty'),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.white,
        borderRadius: BorderRadius.circular(kRadius),
        border: Border.all(color: AppColors.line),
      ),
      child: Column(
        children: [
          const Icon(Icons.inventory_2_outlined, size: 28, color: AppColors.muted),
          const SizedBox(height: 8),
          const Text(
            'Belum ada barang di keranjang',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: AppColors.ink),
          ),
          const SizedBox(height: 4),
          const Text(
            'Pilih dari daftar produk atau scan barcode untuk mulai mencatat.',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 12, color: AppColors.muted, height: 1.35),
          ),
          const SizedBox(height: 12),
          Wrap(
            alignment: WrapAlignment.center,
            spacing: 8,
            runSpacing: 8,
            children: [
              OutlinedButton.icon(
                key: const Key('cart-empty-add'),
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size(0, kMinTouchTarget),
                  padding: const EdgeInsets.symmetric(horizontal: 14),
                  foregroundColor: AppColors.ink,
                ),
                onPressed: onPickProduct,
                icon: const Icon(Icons.add, size: 18),
                label: const Text('Tambah barang'),
              ),
              OutlinedButton.icon(
                key: const Key('cart-empty-scan'),
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size(0, kMinTouchTarget),
                  padding: const EdgeInsets.symmetric(horizontal: 14),
                  foregroundColor: AppColors.ink,
                ),
                onPressed: onScanProduct,
                icon: const Icon(Icons.qr_code_scanner, size: 18),
                label: const Text('Scan'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _TypeSegmentedToggle extends StatelessWidget {
  const _TypeSegmentedToggle({required this.selected, required this.onChanged});

  final TransactionType selected;
  final ValueChanged<TransactionType> onChanged;

  @override
  Widget build(BuildContext context) {
    Widget tab(Key key, String label, TransactionType value) {
      final active = selected == value;
      return Expanded(
        child: Semantics(
          button: true,
          selected: active,
          label: label,
          child: Material(
            color: active ? value.color : AppColors.surfaceAlt,
            borderRadius: BorderRadius.circular(10),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              key: key,
              onTap: () => onChanged(value),
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: kMinTouchTarget),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  child: Center(
                    child: Text(
                      label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                        color: active ? AppColors.white : AppColors.inkSoft,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
    }

    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: AppColors.surfaceAlt,
        borderRadius: BorderRadius.circular(kRadius),
        border: Border.all(color: AppColors.line),
      ),
      child: Row(
        children: [
          tab(const Key('tx-type-in'), 'Barang Masuk', TransactionType.stockIn),
          const SizedBox(width: 4),
          tab(const Key('tx-type-out'), 'Barang Keluar', TransactionType.stockOut),
        ],
      ),
    );
  }
}

class _CartItemCard extends StatelessWidget {
  const _CartItemCard({
    required this.product,
    required this.quantity,
    required this.type,
    required this.onDecrement,
    required this.onIncrement,
    required this.onEditQuantity,
    super.key,
  });

  final Product product;
  final int quantity;
  final TransactionType type;
  final VoidCallback onDecrement;
  final VoidCallback onIncrement;
  final VoidCallback onEditQuantity;

  Widget _buildStepper({required bool insufficient, required bool atOutLimit}) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Semantics(
          button: true,
          label: 'Kurangi jumlah ${product.name}',
          child: InkWell(
            key: Key('cart-dec-${product.id}'),
            borderRadius: BorderRadius.circular(22),
            onTap: onDecrement,
            child: SizedBox(
              width: kMinTouchTarget,
              height: kMinTouchTarget,
              child: Center(
                child: Container(
                  width: 28,
                  height: 28,
                  decoration: const BoxDecoration(color: AppColors.surfaceAlt, shape: BoxShape.circle),
                  child: const Icon(Icons.remove, size: 16, color: AppColors.inkSoft),
                ),
              ),
            ),
          ),
        ),
        Semantics(
          button: true,
          label: 'Ubah jumlah ${product.name}, saat ini $quantity ${product.unit}',
          child: InkWell(
            key: Key('cart-qty-${product.id}'),
            borderRadius: BorderRadius.circular(8),
            onTap: onEditQuantity,
            child: ConstrainedBox(
              constraints: const BoxConstraints(minWidth: kMinTouchTarget, minHeight: kMinTouchTarget),
              child: Center(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 4),
                  child: Text(
                    '$quantity',
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w800,
                      color: insufficient ? AppColors.error : AppColors.ink,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
        Semantics(
          button: true,
          label: 'Tambah jumlah ${product.name}',
          child: InkWell(
            key: Key('cart-inc-${product.id}'),
            borderRadius: BorderRadius.circular(22),
            onTap: onIncrement,
            child: SizedBox(
              width: kMinTouchTarget,
              height: kMinTouchTarget,
              child: Center(
                child: Container(
                  width: 28,
                  height: 28,
                  decoration: BoxDecoration(
                    color: atOutLimit ? AppColors.lineStrong : type.color,
                    shape: BoxShape.circle,
                  ),
                  child: const Icon(Icons.add, size: 16, color: AppColors.white),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final insufficient = type == TransactionType.stockOut && quantity > product.currentStock;
    final atOutLimit = type == TransactionType.stockOut && quantity >= product.currentStock;

    final badgeBg = insufficient ? AppColors.errorTint : type.tint;
    final badgeFg = insufficient ? AppColors.error : type.textColor;

    final Widget projectedLine;
    if (type == TransactionType.stockIn) {
      projectedLine = Text(
        'Stok akhir: ${product.currentStock + quantity} ${product.unit}',
        style: const TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w700,
          color: AppColors.primaryText,
          fontFeatures: [FontFeature.tabularFigures()],
        ),
      );
    } else if (!insufficient) {
      projectedLine = Text(
        'Sisa stok: ${product.currentStock - quantity} ${product.unit}',
        style: const TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w700,
          color: AppColors.outText,
          fontFeatures: [FontFeature.tabularFigures()],
        ),
      );
    } else {
      projectedLine = Text(
        'Stok tidak mencukupi (tersisa ${product.currentStock})',
        key: Key('cart-stock-error-${product.id}'),
        style: const TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w700,
          color: AppColors.error,
          fontFeatures: [FontFeature.tabularFigures()],
        ),
      );
    }

    final monogram = ProductMonogram(name: product.name, size: 40, backgroundColor: badgeBg, foregroundColor: badgeFg);

    final stepper = _buildStepper(insufficient: insufficient, atOutLimit: atOutLimit);

    return Material(
      color: AppColors.white,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(kRadius),
        side: BorderSide(color: insufficient ? AppColors.error : AppColors.line),
      ),
      clipBehavior: Clip.antiAlias,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final isCompactWidth = constraints.maxWidth < 332 || quantity >= 1000;

          if (isCompactWidth) {
            return Padding(
              padding: const EdgeInsets.fromLTRB(12, 10, 8, 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      monogram,
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              product.name,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: AppColors.ink),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              'Stok awal: ${product.currentStock} ${product.unit}',
                              style: const TextStyle(
                                fontSize: 12,
                                color: AppColors.muted,
                                fontFeatures: [FontFeature.tabularFigures()],
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Row(
                    children: [
                      Expanded(child: projectedLine),
                      const SizedBox(width: 4),
                      stepper,
                    ],
                  ),
                ],
              ),
            );
          }

          return Padding(
            padding: const EdgeInsets.fromLTRB(12, 10, 4, 10),
            child: Row(
              children: [
                monogram,
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        product.name,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: AppColors.ink),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        'Stok awal: ${product.currentStock} ${product.unit}',
                        style: const TextStyle(
                          fontSize: 12,
                          color: AppColors.muted,
                          fontFeatures: [FontFeature.tabularFigures()],
                        ),
                      ),
                      const SizedBox(height: 2),
                      projectedLine,
                    ],
                  ),
                ),
                const SizedBox(width: 4),
                stepper,
              ],
            ),
          );
        },
      ),
    );
  }
}

class _QuantityInputDialog extends StatefulWidget {
  const _QuantityInputDialog({required this.product, required this.initialQuantity, required this.type});

  final Product product;
  final int initialQuantity;
  final TransactionType type;

  @override
  State<_QuantityInputDialog> createState() => _QuantityInputDialogState();
}

class _QuantityInputDialogState extends State<_QuantityInputDialog> {
  late final TextEditingController _controller;
  String? _error;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: '${widget.initialQuantity}');
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _confirm() {
    final parsed = int.tryParse(_controller.text.trim());
    if (parsed == null || parsed < 1) {
      setState(() => _error = 'Jumlah minimal 1.');
      return;
    }
    if (widget.type == TransactionType.stockOut && parsed > widget.product.currentStock) {
      setState(() => _error = 'Stok tidak mencukupi (tersisa ${widget.product.currentStock}).');
      return;
    }
    Navigator.of(context).pop(parsed);
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.product;
    final helper = widget.type == TransactionType.stockOut
        ? 'Stok tersedia: ${p.currentStock} ${p.unit}'
        : 'Stok saat ini: ${p.currentStock} ${p.unit}';

    return AlertDialog(
      title: Text(p.name, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            helper,
            style: const TextStyle(fontSize: 12, color: AppColors.muted, fontFeatures: [FontFeature.tabularFigures()]),
          ),
          const SizedBox(height: 10),
          TextField(
            key: const Key('qty-dialog-input'),
            controller: _controller,
            autofocus: true,
            keyboardType: TextInputType.number,
            inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(9)],
            textInputAction: TextInputAction.done,
            onChanged: (_) {
              if (_error != null) setState(() => _error = null);
            },
            onSubmitted: (_) => _confirm(),
            decoration: InputDecoration(labelText: 'Jumlah (${p.unit})', errorText: _error),
          ),
        ],
      ),
      actions: [
        TextButton(
          style: TextButton.styleFrom(minimumSize: const Size(kMinTouchTarget, kMinTouchTarget)),
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Batal'),
        ),
        FilledButton(
          key: const Key('qty-dialog-save'),
          style: FilledButton.styleFrom(
            minimumSize: const Size(88, kMinTouchTarget),
            backgroundColor: widget.type.color,
          ),
          onPressed: _confirm,
          child: const Text('Simpan'),
        ),
      ],
    );
  }
}
