import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:stokflow/core/di/providers.dart';
import 'package:stokflow/core/errors/error_messages.dart';
import 'package:stokflow/core/router/app_router.dart';
import 'package:stokflow/core/theme/app_colors.dart';
import 'package:stokflow/core/theme/app_theme.dart';
import 'package:stokflow/core/utils/date_formatter.dart';
import 'package:stokflow/core/utils/rupiah_formatter.dart';
import 'package:stokflow/domain/entities/enums.dart';
import 'package:stokflow/domain/entities/product.dart';
import 'package:stokflow/domain/entities/purchase_order.dart';
import 'package:stokflow/domain/entities/supplier.dart';
import 'package:stokflow/presentation/shared/back_navigation.dart';
import 'package:stokflow/presentation/shared/form_error_banner.dart';

final _poListProvider = StreamProvider.autoDispose.family<List<PurchaseOrder>, PurchaseOrderStatus?>(
  (ref, status) => ref.watch(purchaseOrderRepositoryProvider).watchOrders(status: status),
);

final _activeSuppliersProvider = StreamProvider.autoDispose<List<Supplier>>(
  (ref) => ref.watch(supplierRepositoryProvider).watchSuppliers(includeArchived: false),
);

final _activeProductsForPoProvider = StreamProvider.autoDispose<List<Product>>(
  (ref) => ref.watch(productRepositoryProvider).watchProducts(includeArchived: false),
);

/// Layar Purchase Order (PO) ke Supplier dengan Terima Barang otomatis -> `STOCK_IN` (PRD Fase 3).
class PurchaseOrderScreen extends ConsumerStatefulWidget {
  const PurchaseOrderScreen({super.key});

  @override
  ConsumerState<PurchaseOrderScreen> createState() => _PurchaseOrderScreenState();
}

class _PurchaseOrderScreenState extends ConsumerState<PurchaseOrderScreen> {
  PurchaseOrderStatus? _filter;

  void _showSnack(String message) {
    if (!mounted) return;
    ScaffoldMessenger.maybeOf(context)
      ?..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message), behavior: SnackBarBehavior.floating));
  }

  Future<void> _openCreatePo() async {
    final suppliers = ref.read(_activeSuppliersProvider).value ?? const <Supplier>[];
    final products = ref.read(_activeProductsForPoProvider).value ?? const <Product>[];
    if (suppliers.isEmpty) {
      _showSnack('Tambahkan minimal 1 supplier aktif terlebih dahulu.');
      return;
    }
    if (products.isEmpty) {
      _showSnack('Tambahkan minimal 1 produk aktif terlebih dahulu.');
      return;
    }

    final created = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      useRootNavigator: true,
      backgroundColor: AppColors.white,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(18))),
      builder: (_) => _CreatePoSheet(
        suppliers: suppliers,
        products: products,
        onSubmit: ({required supplierId, required items, notes}) =>
            ref.read(purchaseOrderRepositoryProvider).createOrder(supplierId: supplierId, items: items, notes: notes),
      ),
    );
    if (created == true) {
      _showSnack('Purchase Order berhasil dibuat.');
    }
  }

  Future<void> _markOrdered(PurchaseOrder po) async {
    try {
      await ref.read(purchaseOrderRepositoryProvider).markOrdered(po.id);
      _showSnack('${po.orderNumber} ditandai Dipesan.');
    } on Object catch (e) {
      _showSnack(messageOf(e));
    }
  }

  Future<void> _receiveOrder(PurchaseOrder po) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        key: const Key('po-receive-dialog'),
        title: Text('Terima ${po.orderNumber}?'),
        content: Text(
          'Menerima PO ini akan menambah stok ${po.totalQuantity} unit dari ${po.items.length} produk secara otomatis sebagai transaksi Barang Masuk (STOCK_IN).',
          style: const TextStyle(fontSize: 13.5, color: AppColors.muted, height: 1.4),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(dialogContext).pop(false), child: const Text('Batal')),
          FilledButton(
            key: const Key('po-receive-confirm'),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Terima & Tambah Stok'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    try {
      final result = await ref.read(purchaseOrderRepositoryProvider).receiveOrder(po.id);
      _showSnack('${po.orderNumber} diterima · Transaksi #${result.transaction.number} dibuat.');
    } on Object catch (e) {
      _showSnack(messageOf(e));
    }
  }

  Future<void> _cancelOrder(PurchaseOrder po) async {
    try {
      await ref.read(purchaseOrderRepositoryProvider).cancelOrder(po.id);
      _showSnack('${po.orderNumber} dibatalkan.');
    } on Object catch (e) {
      _showSnack(messageOf(e));
    }
  }

  @override
  Widget build(BuildContext context) {
    final session = ref.watch(sessionProvider).value;
    if (session != null && !session.canManageSuppliers) {
      return Scaffold(
        backgroundColor: AppColors.canvas,
        appBar: AppBar(
          leading: BackButton(onPressed: () => popOrGo(context, AppRoutes.profile)),
          title: const Text('Purchase Order'),
        ),
        body: const Center(
          child: Padding(
            padding: EdgeInsets.all(24),
            child: Column(
              key: Key('po-restricted'),
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.lock_outline, size: 36, color: AppColors.muted),
                SizedBox(height: 10),
                Text(
                  'Akses Khusus Pemilik',
                  style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: AppColors.ink),
                ),
                SizedBox(height: 6),
                Text(
                  'Purchase Order hanya dapat dikelola oleh akun Pemilik (Owner).',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 13, color: AppColors.muted),
                ),
              ],
            ),
          ),
        ),
      );
    }

    // Pre-subscribe active suppliers & products so create sheet is instant.
    ref.watch(_activeSuppliersProvider);
    ref.watch(_activeProductsForPoProvider);
    final ordersAsync = ref.watch(_poListProvider(_filter));

    return Scaffold(
      backgroundColor: AppColors.canvas,
      appBar: AppBar(
        leading: BackButton(onPressed: () => popOrGo(context, AppRoutes.profile)),
        title: const Text('Purchase Order (PO)'),
      ),
      body: Column(
        children: [
          Container(
            width: double.infinity,
            color: AppColors.white,
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
            child: Wrap(
              spacing: 6,
              runSpacing: 4,
              children: [
                for (final item in [
                  (status: null, key: const Key('po-filter-all'), label: 'Semua'),
                  (status: PurchaseOrderStatus.draft, key: const Key('po-filter-draft'), label: 'Draft'),
                  (status: PurchaseOrderStatus.ordered, key: const Key('po-filter-ordered'), label: 'Dipesan'),
                  (status: PurchaseOrderStatus.received, key: const Key('po-filter-received'), label: 'Diterima'),
                  (status: PurchaseOrderStatus.cancelled, key: const Key('po-filter-cancelled'), label: 'Dibatalkan'),
                ])
                  ChoiceChip(
                    key: item.key,
                    label: Text(item.label),
                    selected: _filter == item.status,
                    showCheckmark: false,
                    visualDensity: VisualDensity.compact,
                    selectedColor: AppColors.primaryDark,
                    backgroundColor: AppColors.white,
                    side: BorderSide(color: _filter == item.status ? AppColors.primaryDark : AppColors.lineStrong),
                    shape: const StadiumBorder(),
                    labelStyle: TextStyle(
                      fontSize: 12,
                      fontWeight: _filter == item.status ? FontWeight.w700 : FontWeight.w600,
                      color: _filter == item.status ? AppColors.white : AppColors.inkSoft,
                    ),
                    onSelected: (_) => setState(() => _filter = item.status),
                  ),
              ],
            ),
          ),
          const Divider(height: 1, color: AppColors.line),
          Expanded(
            child: ordersAsync.when(
              loading: () => const Center(child: CircularProgressIndicator()),
              error: (e, _) => Center(child: Text(messageOf(e))),
              data: (orders) {
                if (orders.isEmpty) {
                  return ListView(
                    padding: const EdgeInsets.fromLTRB(16, 16, 16, 92),
                    children: [
                      Container(
                        key: const Key('po-empty'),
                        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 28),
                        decoration: BoxDecoration(
                          color: AppColors.white,
                          borderRadius: BorderRadius.circular(kCardRadius),
                          border: Border.all(color: AppColors.line),
                        ),
                        child: const Column(
                          children: [
                            Icon(Icons.receipt_long_outlined, size: 34, color: AppColors.subtle),
                            SizedBox(height: 8),
                            Text(
                              'Belum ada Purchase Order',
                              style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: AppColors.ink),
                            ),
                            SizedBox(height: 4),
                            Text(
                              'Buat PO ke supplier lalu terima barang untuk menambah stok otomatis.',
                              textAlign: TextAlign.center,
                              style: TextStyle(fontSize: 12.5, color: AppColors.muted),
                            ),
                          ],
                        ),
                      ),
                    ],
                  );
                }
                return ListView.separated(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 92),
                  itemCount: orders.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 10),
                  itemBuilder: (_, i) {
                    final po = orders[i];
                    return _PoCard(
                      po: po,
                      onMarkOrdered: po.status == PurchaseOrderStatus.draft ? () => _markOrdered(po) : null,
                      onReceive: (po.status == PurchaseOrderStatus.draft || po.status == PurchaseOrderStatus.ordered)
                          ? () => _receiveOrder(po)
                          : null,
                      onCancel: (po.status == PurchaseOrderStatus.draft || po.status == PurchaseOrderStatus.ordered)
                          ? () => _cancelOrder(po)
                          : null,
                    );
                  },
                );
              },
            ),
          ),
        ],
      ),
      bottomNavigationBar: SafeArea(
        top: false,
        child: Container(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 14),
          decoration: const BoxDecoration(
            color: AppColors.white,
            border: Border(top: BorderSide(color: AppColors.line)),
          ),
          child: FilledButton.icon(
            key: const Key('po-add-button'),
            style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(48)),
            onPressed: _openCreatePo,
            icon: const Icon(Icons.add, size: 18),
            label: const Text('Buat Purchase Order'),
          ),
        ),
      ),
    );
  }
}

class _PoCard extends StatelessWidget {
  const _PoCard({required this.po, this.onMarkOrdered, this.onReceive, this.onCancel});

  final PurchaseOrder po;
  final VoidCallback? onMarkOrdered;
  final VoidCallback? onReceive;
  final VoidCallback? onCancel;

  Color get _statusColor => switch (po.status) {
    PurchaseOrderStatus.received => AppColors.primaryText,
    PurchaseOrderStatus.ordered => AppColors.pendingText,
    PurchaseOrderStatus.cancelled => AppColors.error,
    PurchaseOrderStatus.draft => AppColors.muted,
  };

  @override
  Widget build(BuildContext context) {
    return Container(
      key: ValueKey('po-${po.id}'),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.white,
        borderRadius: BorderRadius.circular(kCardRadius),
        border: Border.all(color: AppColors.line),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  po.orderNumber,
                  style: const TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w700,
                    color: AppColors.ink,
                    fontFeatures: [FontFeature.tabularFigures()],
                  ),
                ),
              ),
              Text(
                po.status.label,
                style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: _statusColor),
              ),
            ],
          ),
          const SizedBox(height: 3),
          Text(
            '${po.supplierName} · ${po.items.length} produk (${po.totalQuantity} unit)',
            style: const TextStyle(fontSize: 12.5, color: AppColors.muted),
          ),
          const SizedBox(height: 4),
          Row(
            children: [
              Expanded(
                child: Text(
                  formatRupiah(po.totalCost),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w700,
                    color: AppColors.ink,
                    fontFeatures: [FontFeature.tabularFigures()],
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Flexible(
                child: Text(
                  formatFullDateTime(po.receivedAt ?? po.createdAt),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.end,
                  style: const TextStyle(fontSize: 11.5, color: AppColors.muted),
                ),
              ),
            ],
          ),
          if (onMarkOrdered != null || onReceive != null || onCancel != null) ...[
            const SizedBox(height: 10),
            const Divider(height: 1, color: AppColors.line),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: [
                if (onMarkOrdered != null)
                  OutlinedButton(
                    key: Key('po-order-${po.id}'),
                    style: OutlinedButton.styleFrom(
                      visualDensity: VisualDensity.compact,
                      minimumSize: const Size(0, 38),
                    ),
                    onPressed: onMarkOrdered,
                    child: const Text('Tandai Dipesan', style: TextStyle(fontSize: 12.5)),
                  ),
                if (onReceive != null)
                  FilledButton(
                    key: Key('po-receive-${po.id}'),
                    style: FilledButton.styleFrom(visualDensity: VisualDensity.compact, minimumSize: const Size(0, 38)),
                    onPressed: onReceive,
                    child: const Text('Terima Barang', style: TextStyle(fontSize: 12.5)),
                  ),
                if (onCancel != null)
                  TextButton(
                    key: Key('po-cancel-${po.id}'),
                    style: TextButton.styleFrom(
                      foregroundColor: AppColors.error,
                      visualDensity: VisualDensity.compact,
                      minimumSize: const Size(0, 38),
                    ),
                    onPressed: onCancel,
                    child: const Text('Batalkan', style: TextStyle(fontSize: 12.5)),
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

class _CreatePoSheet extends StatefulWidget {
  const _CreatePoSheet({required this.suppliers, required this.products, required this.onSubmit});

  final List<Supplier> suppliers;
  final List<Product> products;
  final Future<PurchaseOrder> Function({
    required String supplierId,
    required List<PurchaseOrderItemInput> items,
    String? notes,
  })
  onSubmit;

  @override
  State<_CreatePoSheet> createState() => _CreatePoSheetState();
}

class _CreatePoSheetState extends State<_CreatePoSheet> {
  late String _supplierId;
  late String _productId;
  final _qty = TextEditingController(text: '10');
  final _cost = TextEditingController();
  final _notes = TextEditingController();
  final List<PurchaseOrderItemInput> _items = [];
  bool _saving = false;
  String? _formError;

  @override
  void initState() {
    super.initState();
    _supplierId = widget.suppliers.first.id;
    _productId = widget.products.first.id;
    _cost.text = '${widget.products.first.costPrice}';
  }

  @override
  void dispose() {
    _qty.dispose();
    _cost.dispose();
    _notes.dispose();
    super.dispose();
  }

  Product _productById(String id) => widget.products.firstWhere((p) => p.id == id, orElse: () => widget.products.first);

  void _addLine() {
    final qty = int.tryParse(_qty.text.trim()) ?? 0;
    final cost = int.tryParse(_cost.text.trim()) ?? -1;
    if (qty < 1 || cost < 0) {
      setState(() => _formError = 'Jumlah minimal 1 dan harga beli tidak boleh negatif.');
      return;
    }
    setState(() {
      _formError = null;
      _items.add(PurchaseOrderItemInput(productId: _productId, quantity: qty, unitCost: cost));
    });
  }

  Future<void> _save() async {
    if (_saving) return;
    final itemsToSend = List<PurchaseOrderItemInput>.of(_items);
    if (itemsToSend.isEmpty) {
      final qty = int.tryParse(_qty.text.trim()) ?? 0;
      final cost = int.tryParse(_cost.text.trim()) ?? -1;
      if (qty < 1 || cost < 0) {
        setState(() => _formError = 'Jumlah minimal 1 dan harga beli valid wajib diisi.');
        return;
      }
      itemsToSend.add(PurchaseOrderItemInput(productId: _productId, quantity: qty, unitCost: cost));
    }

    setState(() {
      _saving = true;
      _formError = null;
    });
    try {
      await widget.onSubmit(supplierId: _supplierId, items: itemsToSend, notes: _notes.text);
      if (!mounted) return;
      Navigator.of(context).pop(true);
    } on Object catch (e) {
      if (!mounted) return;
      setState(() {
        _formError = messageOf(e);
        _saving = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final insetBottom = MediaQuery.viewInsetsOf(context).bottom;
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.fromLTRB(16, 12, 16, insetBottom + 16),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  const Expanded(
                    child: Text(
                      'Buat Purchase Order',
                      style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: AppColors.ink),
                    ),
                  ),
                  IconButton(
                    onPressed: _saving ? null : () => Navigator.of(context).pop(false),
                    icon: const Icon(Icons.close, size: 20, color: AppColors.muted),
                  ),
                ],
              ),
              if (_formError != null) ...[FormErrorBanner(message: _formError!), const SizedBox(height: 10)],
              DropdownButtonFormField<String>(
                key: const Key('po-supplier-dropdown'),
                initialValue: _supplierId,
                isExpanded: true,
                decoration: const InputDecoration(labelText: 'Supplier'),
                items: [
                  for (final s in widget.suppliers)
                    DropdownMenuItem(
                      value: s.id,
                      child: Text(s.name, maxLines: 1, overflow: TextOverflow.ellipsis),
                    ),
                ],
                onChanged: _saving ? null : (v) => setState(() => _supplierId = v ?? _supplierId),
              ),
              const SizedBox(height: 10),
              DropdownButtonFormField<String>(
                key: const Key('po-product-dropdown'),
                initialValue: _productId,
                isExpanded: true,
                decoration: const InputDecoration(labelText: 'Produk'),
                items: [
                  for (final p in widget.products)
                    DropdownMenuItem(
                      value: p.id,
                      child: Text('${p.name} (stok ${p.currentStock})', maxLines: 1, overflow: TextOverflow.ellipsis),
                    ),
                ],
                onChanged: _saving
                    ? null
                    : (v) {
                        if (v == null) return;
                        setState(() {
                          _productId = v;
                          _cost.text = '${_productById(v).costPrice}';
                        });
                      },
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      key: const Key('po-qty-input'),
                      controller: _qty,
                      keyboardType: TextInputType.number,
                      inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                      decoration: const InputDecoration(labelText: 'Jumlah'),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: TextField(
                      key: const Key('po-cost-input'),
                      controller: _cost,
                      keyboardType: TextInputType.number,
                      inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                      decoration: const InputDecoration(labelText: 'Harga Beli (Rp)'),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Align(
                alignment: Alignment.centerRight,
                child: TextButton.icon(
                  key: const Key('po-add-item-button'),
                  onPressed: _saving ? null : _addLine,
                  icon: const Icon(Icons.add, size: 16),
                  label: const Text('Tambah ke Daftar Item'),
                ),
              ),
              if (_items.isNotEmpty) ...[
                for (var i = 0; i < _items.length; i++)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 4),
                    child: Text(
                      '• ${_productById(_items[i].productId).name}: ${_items[i].quantity} × ${formatRupiah(_items[i].unitCost)}',
                      style: const TextStyle(fontSize: 12.5, color: AppColors.inkSoft),
                    ),
                  ),
                const SizedBox(height: 6),
              ],
              TextField(
                key: const Key('po-notes-input'),
                controller: _notes,
                decoration: const InputDecoration(labelText: 'Catatan PO (opsional)'),
              ),
              const SizedBox(height: 14),
              FilledButton(
                key: const Key('po-save-button'),
                style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(48)),
                onPressed: _saving ? null : _save,
                child: _saving
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2, color: AppColors.white),
                      )
                    : const Text('Simpan Purchase Order'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
