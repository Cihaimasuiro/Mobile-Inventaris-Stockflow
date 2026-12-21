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
import 'package:stokflow/presentation/catalog/catalog_providers.dart';
import 'package:stokflow/presentation/shared/back_navigation.dart';

/// Layar 12 (Fase 3A): Stock Opname Terpandu dengan penghitungan selisih otomatis.
/// Penyesuaian selisih diterapkan sebagai transaksi standar `STOCK_IN` (+surplus) dan `STOCK_OUT` (-defisit)
/// agar menjaga integritas anti-stok-minus, `unit_cost_snapshot`, dan sinkronisasi cloud 100% utuh.
class StockOpnameScreen extends ConsumerStatefulWidget {
  const StockOpnameScreen({super.key});

  @override
  ConsumerState<StockOpnameScreen> createState() => _StockOpnameScreenState();
}

class _StockOpnameScreenState extends ConsumerState<StockOpnameScreen> {
  final _searchController = TextEditingController();
  final Map<String, TextEditingController> _qtyControllers = {};
  final Map<String, int> _countedPhysical = {};
  String _query = '';
  bool _applying = false;

  @override
  void dispose() {
    _searchController.dispose();
    for (final c in _qtyControllers.values) {
      c.dispose();
    }
    super.dispose();
  }

  TextEditingController _controllerFor(String productId) =>
      _qtyControllers.putIfAbsent(productId, () => TextEditingController());

  void _setPhysical(Product product, String raw) {
    final trimmed = raw.trim();
    setState(() {
      if (trimmed.isEmpty) {
        _countedPhysical.remove(product.id);
      } else {
        final parsed = int.tryParse(trimmed);
        if (parsed != null && parsed >= 0) {
          _countedPhysical[product.id] = parsed;
        }
      }
    });
  }

  void _markMatchesSystem(Product product) {
    final ctrl = _controllerFor(product.id);
    ctrl.text = '${product.currentStock}';
    setState(() => _countedPhysical[product.id] = product.currentStock);
  }

  void _showSnack(String message) {
    if (!mounted) return;
    ScaffoldMessenger.maybeOf(context)
      ?..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message), behavior: SnackBarBehavior.floating));
  }

  Future<void> _scanProduct() async {
    final scanned = await context.push<String>('${AppRoutes.scan}?mode=pick');
    if (!mounted || scanned == null || scanned.trim().isEmpty) return;
    final code = scanned.trim();
    _searchController.text = code;
    setState(() => _query = code);
  }

  Future<void> _confirmAndApply(List<Product> activeProducts) async {
    if (_applying) return;
    final surplus = <({Product product, int diff})>[];
    final deficit = <({Product product, int diff})>[];
    var verifiedCount = 0;

    for (final p in activeProducts) {
      final physical = _countedPhysical[p.id];
      if (physical == null) continue;
      verifiedCount++;
      final diff = physical - p.currentStock;
      if (diff > 0) {
        surplus.add((product: p, diff: diff));
      } else if (diff < 0) {
        deficit.add((product: p, diff: -diff));
      }
    }

    if (verifiedCount == 0) {
      _showSnack('Isi minimal satu stok fisik terlebih dahulu.');
      return;
    }

    final hasAdjustments = surplus.isNotEmpty || deficit.isNotEmpty;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        key: const Key('opname-confirm-dialog'),
        title: const Text('Terapkan Hasil Stock Opname?'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                hasAdjustments
                    ? '$verifiedCount produk diperiksa: ${surplus.length} selisih lebih (+Masuk) dan ${deficit.length} selisih kurang (-Keluar).'
                    : 'Seluruh $verifiedCount produk yang diperiksa sudah sesuai dengan stok sistem (0 selisih).',
                style: const TextStyle(fontSize: 13.5, color: AppColors.ink, height: 1.4),
              ),
              if (surplus.isNotEmpty) ...[
                const SizedBox(height: 10),
                const Text(
                  'Penyesuaian Masuk (+):',
                  style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: AppColors.primaryText),
                ),
                for (final e in surplus)
                  Text(
                    '• ${e.product.name}: +${e.diff} ${e.product.unit}',
                    style: const TextStyle(fontSize: 12, color: AppColors.muted),
                  ),
              ],
              if (deficit.isNotEmpty) ...[
                const SizedBox(height: 10),
                const Text(
                  'Penyesuaian Keluar (-):',
                  style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: AppColors.error),
                ),
                for (final e in deficit)
                  Text(
                    '• ${e.product.name}: -${e.diff} ${e.product.unit}',
                    style: const TextStyle(fontSize: 12, color: AppColors.muted),
                  ),
              ],
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(dialogContext).pop(false), child: const Text('Batal')),
          FilledButton(
            key: const Key('opname-confirm-yes'),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(hasAdjustments ? 'Terapkan Penyesuaian' : 'Catat Selesai'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    setState(() => _applying = true);
    try {
      final txRepo = ref.read(transactionRepositoryProvider);
      if (surplus.isNotEmpty) {
        await txRepo.createTransaction(
          NewTransaction(
            type: TransactionType.stockIn,
            notes: 'Stock Opname: penyesuaian lebih (${surplus.length} produk)',
            items: [for (final e in surplus) NewTransactionItem(productId: e.product.id, quantity: e.diff)],
          ),
        );
      }
      if (deficit.isNotEmpty) {
        await txRepo.createTransaction(
          NewTransaction(
            type: TransactionType.stockOut,
            notes: 'Stock Opname: penyesuaian kurang (${deficit.length} produk)',
            items: [for (final e in deficit) NewTransactionItem(productId: e.product.id, quantity: e.diff)],
          ),
        );
      }
      final session = ref.read(sessionProvider).value;
      await ref
          .read(auditLogRepositoryProvider)
          .record(
            action: AuditAction.stockOpnameRecorded,
            entityType: 'TRANSACTION',
            entityId: session?.businessId ?? 'opname',
            summary: 'Stock Opname $verifiedCount SKU (+${surplus.length} lebih, -${deficit.length} kurang)',
          );

      if (!mounted) return;
      for (final c in _qtyControllers.values) {
        c.clear();
      }
      setState(() => _countedPhysical.clear());
      _showSnack(
        hasAdjustments
            ? 'Stock Opname diterapkan (${surplus.length + deficit.length} penyesuaian stok).'
            : 'Stock Opname selesai ($verifiedCount produk sesuai).',
      );
    } on Object catch (e) {
      _showSnack(messageOf(e));
    } finally {
      if (mounted) setState(() => _applying = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final session = ref.watch(sessionProvider).value;
    if (session != null && !session.canRunStockOpname) {
      return Scaffold(
        backgroundColor: AppColors.canvas,
        appBar: AppBar(
          leading: BackButton(onPressed: () => popOrGo(context, AppRoutes.profile)),
          title: const Text('Stock Opname'),
        ),
        body: const Center(
          child: Padding(
            padding: EdgeInsets.all(24),
            child: Column(
              key: Key('opname-restricted'),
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
                  'Penyesuaian stok melalui Stock Opname hanya dapat dilakukan oleh Pemilik (Owner).',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 13, color: AppColors.muted),
                ),
              ],
            ),
          ),
        ),
      );
    }

    final productsAsync = ref.watch(productListProvider(''));

    return Scaffold(
      backgroundColor: AppColors.canvas,
      appBar: AppBar(
        leading: BackButton(onPressed: () => popOrGo(context, AppRoutes.profile)),
        title: const Text('Stock Opname'),
      ),
      body: productsAsync.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (error, _) => Center(child: Text(messageOf(error))),
        data: (activeProducts) {
          final q = _query.trim().toLowerCase();
          final visible = q.isEmpty
              ? activeProducts
              : activeProducts
                    .where(
                      (p) => p.name.toLowerCase().contains(q) || (p.skuBarcode?.toLowerCase().contains(q) ?? false),
                    )
                    .toList();

          var counted = 0;
          var discrepancyCount = 0;
          for (final p in activeProducts) {
            final physical = _countedPhysical[p.id];
            if (physical == null) continue;
            counted++;
            if (physical != p.currentStock) discrepancyCount++;
          }

          return Column(
            children: [
              Container(
                color: AppColors.white,
                padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: SizedBox(
                            height: kMinTouchTarget,
                            child: TextField(
                              key: const Key('opname-search'),
                              controller: _searchController,
                              onChanged: (v) => setState(() => _query = v),
                              style: const TextStyle(fontSize: 13.5, color: AppColors.ink),
                              decoration: InputDecoration(
                                hintText: 'Cari nama atau barcode produk...',
                                isDense: true,
                                contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                                prefixIcon: const Icon(Icons.search, size: 18, color: AppColors.muted),
                                suffixIcon: _query.isNotEmpty
                                    ? IconButton(
                                        onPressed: () {
                                          _searchController.clear();
                                          setState(() => _query = '');
                                        },
                                        icon: const Icon(Icons.close, size: 17, color: AppColors.muted),
                                      )
                                    : null,
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        IconButton.outlined(
                          key: const Key('opname-scan'),
                          tooltip: 'Scan barcode',
                          onPressed: _scanProduct,
                          constraints: const BoxConstraints(minWidth: kMinTouchTarget, minHeight: kMinTouchTarget),
                          icon: const Icon(Icons.qr_code_scanner, size: 20, color: AppColors.primaryText),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Text(
                      'Diperiksa: $counted / ${activeProducts.length} SKU · Selisih: $discrepancyCount produk',
                      key: const Key('opname-summary'),
                      style: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: AppColors.muted,
                        fontFeatures: [FontFeature.tabularFigures()],
                      ),
                    ),
                  ],
                ),
              ),
              const Divider(height: 1, color: AppColors.line),
              Expanded(
                child: visible.isEmpty
                    ? const Center(
                        child: Text(
                          'Tidak ada produk aktif untuk opname.',
                          style: TextStyle(fontSize: 13.5, color: AppColors.muted),
                        ),
                      )
                    : ListView.separated(
                        padding: const EdgeInsets.fromLTRB(16, 12, 16, 20),
                        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
                        itemCount: visible.length,
                        separatorBuilder: (_, _) => const SizedBox(height: 8),
                        itemBuilder: (_, index) {
                          final p = visible[index];
                          final physical = _countedPhysical[p.id];
                          final diff = physical == null ? null : physical - p.currentStock;
                          final diffLabel = diff == null
                              ? 'Belum dihitung'
                              : diff == 0
                              ? 'Sesuai'
                              : diff > 0
                              ? '+$diff ${p.unit}'
                              : '$diff ${p.unit}';
                          final diffColor = diff == null
                              ? AppColors.subtle
                              : diff == 0
                              ? AppColors.primaryText
                              : diff > 0
                              ? AppColors.primaryText
                              : AppColors.error;

                          return Container(
                            key: ValueKey('opname-row-${p.id}'),
                            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                            decoration: BoxDecoration(
                              color: AppColors.white,
                              borderRadius: BorderRadius.circular(kCardRadius),
                              border: Border.all(color: AppColors.line),
                            ),
                            child: Row(
                              children: [
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        p.name,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(
                                          fontSize: 14,
                                          fontWeight: FontWeight.w600,
                                          color: AppColors.ink,
                                        ),
                                      ),
                                      const SizedBox(height: 2),
                                      Text(
                                        'Sistem: ${p.currentStock} ${p.unit} · $diffLabel',
                                        key: Key('opname-diff-${p.id}'),
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          fontSize: 12,
                                          fontWeight: diff != null ? FontWeight.w600 : FontWeight.w400,
                                          color: diffColor,
                                          fontFeatures: const [FontFeature.tabularFigures()],
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                const SizedBox(width: 8),
                                SizedBox(
                                  width: 72,
                                  height: 40,
                                  child: TextField(
                                    key: Key('opname-qty-${p.id}'),
                                    controller: _controllerFor(p.id),
                                    keyboardType: TextInputType.number,
                                    textAlign: TextAlign.center,
                                    inputFormatters: [
                                      FilteringTextInputFormatter.digitsOnly,
                                      LengthLimitingTextInputFormatter(7),
                                    ],
                                    onChanged: (v) => _setPhysical(p, v),
                                    style: const TextStyle(
                                      fontSize: 14,
                                      fontWeight: FontWeight.w700,
                                      color: AppColors.ink,
                                      fontFeatures: [FontFeature.tabularFigures()],
                                    ),
                                    decoration: const InputDecoration(
                                      hintText: 'Fisik',
                                      isDense: true,
                                      contentPadding: EdgeInsets.symmetric(horizontal: 6, vertical: 8),
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 4),
                                IconButton(
                                  key: Key('opname-match-${p.id}'),
                                  tooltip: 'Tandai sesuai sistem',
                                  onPressed: () => _markMatchesSystem(p),
                                  constraints: const BoxConstraints(
                                    minWidth: kMinTouchTarget,
                                    minHeight: kMinTouchTarget,
                                  ),
                                  icon: Icon(
                                    diff == 0 ? Icons.check_circle : Icons.check_circle_outline,
                                    size: 20,
                                    color: diff == 0 ? AppColors.primary : AppColors.muted,
                                  ),
                                ),
                              ],
                            ),
                          );
                        },
                      ),
              ),
              SafeArea(
                top: false,
                child: Container(
                  width: double.infinity,
                  padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
                  decoration: const BoxDecoration(
                    color: AppColors.white,
                    border: Border(top: BorderSide(color: AppColors.line)),
                  ),
                  child: FilledButton(
                    key: const Key('opname-apply'),
                    style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(48)),
                    onPressed: (_applying || counted == 0) ? null : () => _confirmAndApply(activeProducts),
                    child: _applying
                        ? const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(strokeWidth: 2, color: AppColors.white),
                          )
                        : Text(
                            discrepancyCount > 0
                                ? 'Terapkan Penyesuaian ($discrepancyCount Selisih)'
                                : 'Selesaikan Opname ($counted SKU)',
                          ),
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}
