import 'package:clock/clock.dart';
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
import 'package:stokflow/core/utils/transaction_number.dart';
import 'package:stokflow/domain/entities/enums.dart';
import 'package:stokflow/domain/entities/inputs.dart';
import 'package:stokflow/domain/entities/product.dart';
import 'package:stokflow/domain/entities/stock_transaction.dart';
import 'package:stokflow/domain/validation/new_transaction_validator.dart';
import 'package:stokflow/presentation/shared/status_chip.dart';
import 'package:stokflow/presentation/transactions/product_picker_sheet.dart';

final _txPreviewListProvider = StreamProvider.autoDispose<List<StockTransaction>>(
  (ref) => ref.watch(transactionRepositoryProvider).watchTransactions(limit: 1000),
);

final _activeProductsProvider = StreamProvider.autoDispose<List<Product>>(
  (ref) => ref.watch(productRepositoryProvider).watchProducts(),
);

final _productByIdProvider = StreamProvider.autoDispose.family<Product?, String>(
  (ref, id) => ref.watch(productRepositoryProvider).watchProduct(id),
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
        _productByIdProvider(initialId),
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

  void _addProductToCart(Product product) {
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
    final picked = await showProductPickerSheet(context);
    if (!mounted || picked == null) return;
    _addProductToCart(picked);
  }

  Future<void> _scanBarcode() async {
    final code = await context.push<String>('${AppRoutes.scan}?mode=pick');
    if (!mounted || code == null || code.trim().isEmpty) return;

    final product = await ref.read(productRepositoryProvider).findByBarcode(code.trim());
    if (!mounted) return;
    if (product == null) {
      _showSnackBar('Barcode tidak ditemukan.');
      return;
    }
    _addProductToCart(product);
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
    } on AppException catch (e) {
      if (mounted) setState(() => _formError = messageOf(e));
    } catch (e) {
      if (mounted) setState(() => _formError = messageOf(e));
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  void _back(BuildContext context) => context.canPop() ? context.pop() : context.go(AppRoutes.home);

  @override
  Widget build(BuildContext context) {
    final session = ref.watch(sessionProvider).value;
    final transactions = ref.watch(_txPreviewListProvider).value ?? const <StockTransaction>[];
    final activeProducts = ref.watch(_activeProductsProvider).value ?? const <Product>[];
    final liveMap = {for (final p in activeProducts) p.id: p};

    String? previewNumber;
    final businessCode = session?.businessCode;
    if (businessCode != null && businessCode.isNotEmpty) {
      final year = clock.now().year;
      final prefix = transactionNumberPrefix(businessCode, year);
      final nextSeq = maxSequence(prefix, transactions.map((t) => t.number)) + 1;
      previewNumber = '#${formatTransactionNumber(businessCode, year, nextSeq)}';
    }

    final itemCount = _cart.length;
    final submitBase = _type == TransactionType.stockIn ? 'Simpan Barang Masuk' : 'Simpan Barang Keluar';
    final submitLabel = itemCount > 0 ? '$submitBase ($itemCount Item)' : submitBase;

    return Scaffold(
      appBar: AppBar(
        leading: BackButton(onPressed: () => _back(context)),
        title: const Text('Catat Transaksi'),
        actions: [
          if (previewNumber != null)
            Padding(
              padding: const EdgeInsets.only(right: 16),
              child: Center(
                child: Container(
                  key: const Key('tx-number-preview'),
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                  decoration: BoxDecoration(
                    color: AppColors.surfaceAlt,
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: AppColors.line),
                  ),
                  child: Text(
                    previewNumber,
                    style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: AppColors.inkSoft),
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
                      child: InkWell(
                        key: const Key('tx-add-item'),
                        borderRadius: BorderRadius.circular(kRadius),
                        onTap: _openPicker,
                        child: Container(
                          constraints: const BoxConstraints(minHeight: kControlHeight),
                          padding: const EdgeInsets.symmetric(horizontal: 14),
                          alignment: Alignment.centerLeft,
                          decoration: BoxDecoration(
                            color: AppColors.white,
                            borderRadius: BorderRadius.circular(kRadius),
                            border: Border.all(color: AppColors.line),
                          ),
                          child: const Text(
                            '+ Tambah barang lain...',
                            style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: AppColors.inkSoft),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Material(
                      color: _type.color,
                      borderRadius: BorderRadius.circular(kRadius),
                      child: InkWell(
                        key: const Key('tx-scan-item'),
                        borderRadius: BorderRadius.circular(kRadius),
                        onTap: _scanBarcode,
                        child: const SizedBox(
                          width: kControlHeight,
                          height: kControlHeight,
                          child: Icon(Icons.qr_code_scanner, color: AppColors.white, size: 22),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                if (_formError != null) ...[
                  Container(
                    key: const Key('tx-form-error'),
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(color: AppColors.errorTint, borderRadius: BorderRadius.circular(kRadius)),
                    child: Text(
                      _formError!,
                      style: const TextStyle(color: AppColors.error, fontSize: 13, fontWeight: FontWeight.w600),
                    ),
                  ),
                  const SizedBox(height: 12),
                ],
                if (_cart.isEmpty)
                  Container(
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: AppColors.white,
                      borderRadius: BorderRadius.circular(kRadius),
                      border: Border.all(color: AppColors.line),
                    ),
                    child: const Text(
                      'Belum ada barang di keranjang. Tekan "+ Tambah barang lain..." atau scan barcode.',
                      style: TextStyle(fontSize: 13, color: AppColors.muted),
                    ),
                  )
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
                const SizedBox(height: 6),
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
                  maxLengthEnforcement: MaxLengthEnforcement.none,
                  decoration: const InputDecoration(hintText: 'Contoh: Penjualan harian toko tunai'),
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
                    : Text(submitLabel),
              ),
            ),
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
        child: InkWell(
          key: key,
          borderRadius: BorderRadius.circular(10),
          onTap: () => onChanged(value),
          child: Container(
            alignment: Alignment.center,
            constraints: const BoxConstraints(minHeight: kMinTouchTarget),
            decoration: BoxDecoration(color: active ? value.color : null, borderRadius: BorderRadius.circular(10)),
            child: Text(
              label,
              style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w700,
                color: active ? AppColors.white : AppColors.inkSoft,
              ),
            ),
          ),
        ),
      );
    }

    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(color: AppColors.surfaceAlt, borderRadius: BorderRadius.circular(kRadius)),
      child: Row(
        children: [
          tab(const Key('tx-type-in'), 'Barang Masuk', TransactionType.stockIn),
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

  static String _initials(String name) {
    final words = name.trim().split(RegExp(r'\s+')).where((w) => w.isNotEmpty).toList();
    if (words.isEmpty) return '?';
    return words.take(2).map((w) => w[0].toUpperCase()).join();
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
        style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: AppColors.primaryText),
      );
    } else if (!insufficient) {
      projectedLine = Text(
        'Sisa stok: ${product.currentStock - quantity} ${product.unit}',
        style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: AppColors.outText),
      );
    } else {
      projectedLine = Text(
        'Stok tidak mencukupi (tersisa ${product.currentStock})',
        key: Key('cart-stock-error-${product.id}'),
        style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: AppColors.error),
      );
    }

    return Container(
      padding: const EdgeInsets.fromLTRB(12, 10, 4, 10),
      decoration: BoxDecoration(
        color: AppColors.white,
        borderRadius: BorderRadius.circular(kRadius),
        border: Border.all(color: insufficient ? AppColors.error : AppColors.line),
      ),
      child: Row(
        children: [
          Container(
            width: 40,
            height: 40,
            alignment: Alignment.center,
            decoration: BoxDecoration(color: badgeBg, borderRadius: BorderRadius.circular(10)),
            child: Text(
              _initials(product.name),
              style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: badgeFg),
            ),
          ),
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
                  style: const TextStyle(fontSize: 12, color: AppColors.muted),
                ),
                const SizedBox(height: 2),
                projectedLine,
              ],
            ),
          ),
          const SizedBox(width: 4),
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              InkWell(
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
              InkWell(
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
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              InkWell(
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
            ],
          ),
        ],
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
          Text(helper, style: const TextStyle(fontSize: 12, color: AppColors.muted)),
          const SizedBox(height: 10),
          TextField(
            key: const Key('qty-dialog-input'),
            controller: _controller,
            autofocus: true,
            keyboardType: TextInputType.number,
            inputFormatters: [FilteringTextInputFormatter.digitsOnly],
            textInputAction: TextInputAction.done,
            onSubmitted: (_) => _confirm(),
            decoration: InputDecoration(labelText: 'Jumlah (${p.unit})', errorText: _error),
          ),
        ],
      ),
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Batal')),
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
