import 'package:clock/clock.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:stokflow/core/di/providers.dart';
import 'package:stokflow/core/errors/error_messages.dart';
import 'package:stokflow/core/router/app_router.dart';
import 'package:stokflow/core/theme/app_colors.dart';
import 'package:stokflow/core/theme/app_theme.dart';
import 'package:stokflow/core/utils/date_formatter.dart';
import 'package:stokflow/domain/entities/product.dart';
import 'package:stokflow/domain/entities/product_batch.dart';
import 'package:stokflow/presentation/shared/back_navigation.dart';
import 'package:stokflow/presentation/shared/form_error_banner.dart';

enum _BatchFilter { all, expired, soon, safe }

final _batchesListProvider = StreamProvider.autoDispose<List<ProductBatch>>(
  (ref) => ref.watch(batchRepositoryProvider).watchBatches(onlyPositive: true),
);

final _activeProductsForBatchProvider = StreamProvider.autoDispose<List<Product>>(
  (ref) => ref.watch(productRepositoryProvider).watchProducts(includeArchived: false),
);

/// Layar Pelacakan Batch & Tanggal Kedaluwarsa urut FEFO (PRD Fase 3).
/// Pemilik dapat mencatat batch baru; Staf dapat melihat urutan FEFO (read-only).
class BatchExpiryScreen extends ConsumerStatefulWidget {
  const BatchExpiryScreen({super.key});

  @override
  ConsumerState<BatchExpiryScreen> createState() => _BatchExpiryScreenState();
}

class _BatchExpiryScreenState extends ConsumerState<BatchExpiryScreen> {
  _BatchFilter _filter = _BatchFilter.all;

  void _showSnack(String message) {
    if (!mounted) return;
    ScaffoldMessenger.maybeOf(context)
      ?..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message), behavior: SnackBarBehavior.floating));
  }

  Future<void> _openAddBatch() async {
    final products = ref.read(_activeProductsForBatchProvider).value ?? const <Product>[];
    if (products.isEmpty) {
      _showSnack('Tambahkan minimal 1 produk aktif terlebih dahulu.');
      return;
    }
    final saved = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      useRootNavigator: true,
      backgroundColor: AppColors.white,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(18))),
      builder: (_) => _AddBatchSheet(
        products: products,
        onSubmit:
            ({required productId, required batchCode, required expiryDate, required quantity, required stockIn}) => ref
                .read(batchRepositoryProvider)
                .addBatch(
                  productId: productId,
                  batchCode: batchCode,
                  expiryDate: expiryDate,
                  quantity: quantity,
                  recordStockIn: stockIn,
                ),
      ),
    );
    if (saved == true) {
      _showSnack('Batch produk berhasil dicatat.');
    }
  }

  @override
  Widget build(BuildContext context) {
    final session = ref.watch(sessionProvider).value;
    final canManage = session?.canManageBatches ?? false;
    ref.watch(_activeProductsForBatchProvider);
    final batchesAsync = ref.watch(_batchesListProvider);
    final now = clock.now();

    return Scaffold(
      backgroundColor: AppColors.canvas,
      appBar: AppBar(
        leading: BackButton(onPressed: () => popOrGo(context, AppRoutes.profile)),
        title: const Text('Batch & Kedaluwarsa (FEFO)'),
      ),
      body: batchesAsync.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => Center(child: Text(messageOf(e))),
        data: (allBatches) {
          final expiredCount = allBatches.where((b) => b.isExpired(now)).length;
          final soonCount = allBatches.where((b) => b.isExpiringSoon(now)).length;
          final filtered = allBatches.where((b) {
            return switch (_filter) {
              _BatchFilter.all => true,
              _BatchFilter.expired => b.isExpired(now),
              _BatchFilter.soon => b.isExpiringSoon(now),
              _BatchFilter.safe => !b.isExpired(now) && !b.isExpiringSoon(now),
            };
          }).toList();

          return Column(
            children: [
              Container(
                width: double.infinity,
                color: AppColors.white,
                padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Urutan FEFO (Kedaluwarsa Terdekat di Atas) · $expiredCount kedaluwarsa · $soonCount segera <=30h',
                      key: const Key('batch-fefo-summary'),
                      style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: AppColors.muted),
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 6,
                      runSpacing: 4,
                      children: [
                        for (final item in [
                          (f: _BatchFilter.all, key: const Key('batch-filter-all'), label: 'Semua'),
                          (
                            f: _BatchFilter.expired,
                            key: const Key('batch-filter-expired'),
                            label: 'Kedaluwarsa ($expiredCount)',
                          ),
                          (f: _BatchFilter.soon, key: const Key('batch-filter-soon'), label: 'Segera ($soonCount)'),
                          (f: _BatchFilter.safe, key: const Key('batch-filter-safe'), label: 'Aman'),
                        ])
                          ChoiceChip(
                            key: item.key,
                            label: Text(item.label),
                            selected: _filter == item.f,
                            showCheckmark: false,
                            visualDensity: VisualDensity.compact,
                            selectedColor: AppColors.primaryDark,
                            backgroundColor: AppColors.white,
                            side: BorderSide(color: _filter == item.f ? AppColors.primaryDark : AppColors.lineStrong),
                            shape: const StadiumBorder(),
                            labelStyle: TextStyle(
                              fontSize: 12,
                              fontWeight: _filter == item.f ? FontWeight.w700 : FontWeight.w600,
                              color: _filter == item.f ? AppColors.white : AppColors.inkSoft,
                            ),
                            onSelected: (_) => setState(() => _filter = item.f),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
              const Divider(height: 1, color: AppColors.line),
              Expanded(
                child: filtered.isEmpty
                    ? ListView(
                        padding: const EdgeInsets.fromLTRB(16, 16, 16, 92),
                        children: [
                          Container(
                            key: const Key('batch-empty'),
                            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 28),
                            decoration: BoxDecoration(
                              color: AppColors.white,
                              borderRadius: BorderRadius.circular(kCardRadius),
                              border: Border.all(color: AppColors.line),
                            ),
                            child: const Column(
                              children: [
                                Icon(Icons.event_available_outlined, size: 34, color: AppColors.subtle),
                                SizedBox(height: 8),
                                Text(
                                  'Belum ada batch pada filter ini',
                                  style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: AppColors.ink),
                                ),
                                SizedBox(height: 4),
                                Text(
                                  'Catat kode batch & tanggal kedaluwarsa agar stok keluar otomatis mengikuti FEFO.',
                                  textAlign: TextAlign.center,
                                  style: TextStyle(fontSize: 12.5, color: AppColors.muted),
                                ),
                              ],
                            ),
                          ),
                        ],
                      )
                    : ListView(
                        padding: const EdgeInsets.fromLTRB(16, 12, 16, 92),
                        children: [
                          Container(
                            decoration: BoxDecoration(
                              color: AppColors.white,
                              borderRadius: BorderRadius.circular(kCardRadius),
                              border: Border.all(color: AppColors.line),
                            ),
                            child: Column(
                              children: [
                                for (var i = 0; i < filtered.length; i++) ...[
                                  if (i > 0) const Divider(height: 1, indent: 14, endIndent: 14, color: AppColors.line),
                                  _BatchRow(batch: filtered[i], now: now),
                                ],
                              ],
                            ),
                          ),
                        ],
                      ),
              ),
            ],
          );
        },
      ),
      bottomNavigationBar: canManage
          ? SafeArea(
              top: false,
              child: Container(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 14),
                decoration: const BoxDecoration(
                  color: AppColors.white,
                  border: Border(top: BorderSide(color: AppColors.line)),
                ),
                child: FilledButton.icon(
                  key: const Key('batch-add-button'),
                  style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(48)),
                  onPressed: _openAddBatch,
                  icon: const Icon(Icons.add, size: 18),
                  label: const Text('Catat Batch Baru'),
                ),
              ),
            )
          : null,
    );
  }
}

class _BatchRow extends StatelessWidget {
  const _BatchRow({required this.batch, required this.now});

  final ProductBatch batch;
  final DateTime now;

  @override
  Widget build(BuildContext context) {
    final days = batch.daysUntilExpiry(now);
    final expired = days < 0;
    final soon = !expired && days <= 30;
    final statusColor = expired
        ? AppColors.error
        : soon
        ? AppColors.pendingText
        : AppColors.primaryText;
    final statusLabel = expired
        ? 'Kedaluwarsa ${days.abs()} hari lalu'
        : days == 0
        ? 'Kedaluwarsa hari ini'
        : 'Sisa $days hari';

    return Padding(
      key: ValueKey('batch-${batch.id}'),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  batch.productName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: AppColors.ink),
                ),
                const SizedBox(height: 2),
                Text(
                  'Batch ${batch.batchCode} · Exp ${formatShortDate(batch.expiryDate)}',
                  style: const TextStyle(fontSize: 12, color: AppColors.muted),
                ),
                const SizedBox(height: 2),
                Text(
                  statusLabel,
                  style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: statusColor),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Text(
            '${batch.quantity} ${batch.unit}',
            style: const TextStyle(
              fontSize: 13.5,
              fontWeight: FontWeight.w700,
              color: AppColors.ink,
              fontFeatures: [FontFeature.tabularFigures()],
            ),
          ),
        ],
      ),
    );
  }
}

class _AddBatchSheet extends StatefulWidget {
  const _AddBatchSheet({required this.products, required this.onSubmit});

  final List<Product> products;
  final Future<ProductBatch> Function({
    required String productId,
    required String batchCode,
    required DateTime expiryDate,
    required int quantity,
    required bool stockIn,
  })
  onSubmit;

  @override
  State<_AddBatchSheet> createState() => _AddBatchSheetState();
}

class _AddBatchSheetState extends State<_AddBatchSheet> {
  late String _productId;
  final _code = TextEditingController();
  final _qty = TextEditingController(text: '10');
  late DateTime _expiryDate;
  bool _recordStockIn = false;
  bool _saving = false;
  String? _formError;

  @override
  void initState() {
    super.initState();
    _productId = widget.products.first.id;
    _expiryDate = clock.now().add(const Duration(days: 30));
  }

  @override
  void dispose() {
    _code.dispose();
    _qty.dispose();
    super.dispose();
  }

  Future<void> _pickDate() async {
    final now = clock.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: _expiryDate,
      firstDate: DateTime(now.year - 2),
      lastDate: DateTime(now.year + 10),
    );
    if (picked != null && mounted) {
      setState(() => _expiryDate = picked);
    }
  }

  Future<void> _save() async {
    if (_saving) return;
    final qty = int.tryParse(_qty.text.trim()) ?? 0;
    if (_code.text.trim().isEmpty || qty < 1) {
      setState(() => _formError = 'Kode batch dan jumlah (minimal 1) wajib diisi.');
      return;
    }
    setState(() {
      _saving = true;
      _formError = null;
    });
    try {
      await widget.onSubmit(
        productId: _productId,
        batchCode: _code.text,
        expiryDate: _expiryDate,
        quantity: qty,
        stockIn: _recordStockIn,
      );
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
                      'Catat Batch & Kedaluwarsa',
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
                key: const Key('batch-product-dropdown'),
                initialValue: _productId,
                isExpanded: true,
                decoration: const InputDecoration(labelText: 'Produk'),
                items: [for (final p in widget.products) DropdownMenuItem(value: p.id, child: Text(p.name))],
                onChanged: _saving ? null : (v) => setState(() => _productId = v ?? _productId),
              ),
              const SizedBox(height: 10),
              TextField(
                key: const Key('batch-code-input'),
                controller: _code,
                textInputAction: TextInputAction.next,
                decoration: const InputDecoration(labelText: 'Kode Batch / Lot', hintText: 'Contoh: LOT-2026A'),
              ),
              const SizedBox(height: 10),
              TextField(
                key: const Key('batch-qty-input'),
                controller: _qty,
                keyboardType: TextInputType.number,
                inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                decoration: const InputDecoration(labelText: 'Jumlah Unit'),
              ),
              const SizedBox(height: 10),
              OutlinedButton.icon(
                key: const Key('batch-expiry-button'),
                style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(46)),
                onPressed: _saving ? null : _pickDate,
                icon: const Icon(Icons.calendar_today_outlined, size: 17),
                label: Text('Tanggal Kedaluwarsa: ${formatShortDate(_expiryDate)}'),
              ),
              const SizedBox(height: 8),
              SwitchListTile.adaptive(
                key: const Key('batch-stockin-toggle'),
                contentPadding: EdgeInsets.zero,
                dense: true,
                activeTrackColor: AppColors.primary,
                value: _recordStockIn,
                onChanged: _saving ? null : (v) => setState(() => _recordStockIn = v),
                title: const Text(
                  'Sekaligus catat Barang Masuk (STOCK_IN)',
                  style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: AppColors.ink),
                ),
              ),
              const SizedBox(height: 12),
              FilledButton(
                key: const Key('batch-save-button'),
                style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(48)),
                onPressed: _saving ? null : _save,
                child: _saving
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2, color: AppColors.white),
                      )
                    : const Text('Simpan Batch'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
