import 'package:clock/clock.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:stokflow/core/di/providers.dart';
import 'package:stokflow/core/errors/error_messages.dart';
import 'package:stokflow/core/router/app_router.dart';
import 'package:stokflow/core/theme/app_colors.dart';
import 'package:stokflow/core/theme/app_theme.dart';
import 'package:stokflow/core/utils/csv_exporter.dart';
import 'package:stokflow/core/utils/report_exporter.dart';
import 'package:stokflow/core/utils/rupiah_formatter.dart';
import 'package:stokflow/domain/entities/enums.dart';
import 'package:stokflow/domain/entities/inventory_summary.dart';
import 'package:stokflow/domain/entities/product.dart';
import 'package:stokflow/domain/entities/product_batch.dart';
import 'package:stokflow/domain/entities/stock_transaction.dart';
import 'package:stokflow/presentation/catalog/catalog_providers.dart';
import 'package:stokflow/presentation/history/history_providers.dart';
import 'package:stokflow/presentation/shared/back_navigation.dart';

final _reportsBatchesProvider = StreamProvider.autoDispose<List<ProductBatch>>(
  (ref) => ref.watch(batchRepositoryProvider).watchBatches(onlyPositive: true),
);

enum _ExportRange { all, today, last7Days, last30Days }

/// Layar 09 (Fase 2): Ringkasan Aset & Stok + Ekspor Laporan CSV, Excel (.xlsx), & PDF (PRD Bagian 21).
/// Khusus Pemilik (`OWNER`); peran `STAFF` ditolak agar harga modal & valuasi aset tetap terlindungi.
class ReportsScreen extends ConsumerStatefulWidget {
  const ReportsScreen({super.key});

  @override
  ConsumerState<ReportsScreen> createState() => _ReportsScreenState();
}

class _ReportsScreenState extends ConsumerState<ReportsScreen> {
  _ExportRange _txRange = _ExportRange.last30Days;
  ReportExportFormat _exportFormat = ReportExportFormat.csv;
  bool _exporting = false;

  (DateTime?, DateTime?) _resolveRange() {
    final now = clock.now().toLocal();
    final today = DateTime(now.year, now.month, now.day);
    return switch (_txRange) {
      _ExportRange.all => (null, null),
      _ExportRange.today => (today, today),
      _ExportRange.last7Days => (today.subtract(const Duration(days: 6)), today),
      _ExportRange.last30Days => (today.subtract(const Duration(days: 29)), today),
    };
  }

  String _rangeLabel(_ExportRange r) => switch (r) {
    _ExportRange.all => 'Semua',
    _ExportRange.today => 'Hari Ini',
    _ExportRange.last7Days => '7 Hari',
    _ExportRange.last30Days => '30 Hari',
  };

  void _showMessage(String text) {
    if (!mounted) return;
    ScaffoldMessenger.maybeOf(context)
      ?..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(text), behavior: SnackBarBehavior.floating));
  }

  Future<void> _exportStock(List<Product> products, {required bool copyOnly}) async {
    if (_exporting) return;
    setState(() => _exporting = true);
    try {
      final session = ref.read(sessionProvider).value;
      final includeCost = session?.canViewCostPrice ?? true;
      final now = clock.now();

      if (copyOnly) {
        final csv = buildStockCsv(products, includeCostPrice: includeCost);
        final filename = buildCsvFilename('stok', now);
        await Clipboard.setData(ClipboardData(text: csv));
        await ref
            .read(auditLogRepositoryProvider)
            .record(
              action: AuditAction.reportExported,
              entityType: 'REPORT',
              entityId: filename,
              summary: 'Salin CSV Posisi Stok (${products.length} produk)',
            );
        _showMessage('CSV posisi stok (${products.length} produk) disalin ke clipboard.');
      } else {
        final file = await buildStockReportFile(
          products,
          format: _exportFormat,
          generatedAt: now,
          businessName: session?.businessName ?? '',
          businessCode: session?.businessCode ?? '',
          includeCostPrice: includeCost,
        );
        await ref
            .read(reportSharerProvider)
            .shareFile(
              filename: file.filename,
              bytes: file.bytes,
              mimeType: file.mimeType,
              subject: 'Laporan Posisi Stok - ${session?.businessName ?? ''}',
            );
        await ref
            .read(auditLogRepositoryProvider)
            .record(
              action: AuditAction.reportExported,
              entityType: 'REPORT',
              entityId: file.filename,
              summary: 'Bagikan ${_exportFormat.shortLabel} Posisi Stok (${products.length} produk)',
            );
        _showMessage('Laporan posisi stok (${_exportFormat.shortLabel}) siap dibagikan.');
      }
    } on Object catch (e) {
      _showMessage(messageOf(e));
    } finally {
      if (mounted) setState(() => _exporting = false);
    }
  }

  Future<void> _exportTransactions(List<StockTransaction>? loaded, {required bool copyOnly}) async {
    if (_exporting) return;
    setState(() => _exporting = true);
    try {
      final session = ref.read(sessionProvider).value;
      final includeCost = session?.canViewCostPrice ?? true;
      final (start, end) = _resolveRange();
      final transactions =
          loaded ??
          await ref
              .read(transactionRepositoryProvider)
              .watchTransactions(startDate: start, endDate: end, limit: 10000)
              .first;
      final now = clock.now();
      final period = _rangeLabel(_txRange);

      if (copyOnly) {
        final csv = buildTransactionCsv(transactions, includeCostPrice: includeCost);
        final filename = buildCsvFilename('transaksi', now);
        await Clipboard.setData(ClipboardData(text: csv));
        await ref
            .read(auditLogRepositoryProvider)
            .record(
              action: AuditAction.reportExported,
              entityType: 'REPORT',
              entityId: filename,
              summary: 'Salin CSV Riwayat Transaksi (${transactions.length} transaksi, $period)',
            );
        _showMessage('CSV riwayat (${transactions.length} transaksi) disalin ke clipboard.');
      } else {
        final file = await buildTransactionReportFile(
          transactions,
          format: _exportFormat,
          generatedAt: now,
          businessName: session?.businessName ?? '',
          businessCode: session?.businessCode ?? '',
          periodLabel: period,
          includeCostPrice: includeCost,
        );
        await ref
            .read(reportSharerProvider)
            .shareFile(
              filename: file.filename,
              bytes: file.bytes,
              mimeType: file.mimeType,
              subject: 'Laporan Riwayat Transaksi - ${session?.businessName ?? ''}',
            );
        await ref
            .read(auditLogRepositoryProvider)
            .record(
              action: AuditAction.reportExported,
              entityType: 'REPORT',
              entityId: file.filename,
              summary:
                  'Bagikan ${_exportFormat.shortLabel} Riwayat Transaksi (${transactions.length} transaksi, $period)',
            );
        _showMessage('Laporan riwayat transaksi (${_exportFormat.shortLabel}) siap dibagikan.');
      }
    } on Object catch (e) {
      _showMessage(messageOf(e));
    } finally {
      if (mounted) setState(() => _exporting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final session = ref.watch(sessionProvider).value;
    final isRestricted = session != null && !session.canExportReports;

    if (isRestricted) {
      return Scaffold(
        backgroundColor: AppColors.canvas,
        appBar: AppBar(
          leading: BackButton(onPressed: () => popOrGo(context, AppRoutes.home)),
          title: const Text('Laporan & Aset'),
        ),
        body: const Center(
          child: Padding(
            padding: EdgeInsets.all(24),
            child: Column(
              key: Key('reports-restricted'),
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
                  'Ringkasan nilai modal aset dan ekspor laporan hanya dapat diakses oleh akun Pemilik (Owner).',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 13, color: AppColors.muted),
                ),
              ],
            ),
          ),
        ),
      );
    }

    final productsAsync = ref.watch(productCatalogProvider((query: '', includeArchived: true)));
    final (start, end) = _resolveRange();
    final txPreviewAsync = ref.watch(
      paginatedTransactionListProvider((type: null, query: '', startDate: start, endDate: end, limit: 10000)),
    );
    final loadedTx = txPreviewAsync.value;
    final txCount = loadedTx?.length ?? 0;
    final batches = ref.watch(_reportsBatchesProvider).value ?? const <ProductBatch>[];
    final now = clock.now();
    final expiredBatchCount = batches.where((b) => b.isExpired(now)).length;
    final soonBatchCount = batches.where((b) => b.isExpiringSoon(now)).length;

    return Scaffold(
      backgroundColor: AppColors.canvas,
      appBar: AppBar(
        leading: BackButton(onPressed: () => popOrGo(context, AppRoutes.home)),
        title: const Text('Laporan & Aset'),
      ),
      body: productsAsync.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (error, _) => Center(child: Text(messageOf(error))),
        data: (products) {
          final summary = InventorySummary.fromProducts(products);
          return SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 72),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _AssetValuationCard(summary: summary),
                const SizedBox(height: 12),
                _StockCompositionCard(summary: summary),
                if (summary.lowStockSkuCount > 0) ...[
                  const SizedBox(height: 10),
                  Container(
                    key: const Key('reports-low-stock-alert'),
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                    decoration: BoxDecoration(
                      color: AppColors.pendingTint,
                      borderRadius: BorderRadius.circular(kCardRadius),
                      border: Border.all(color: AppColors.pending.withValues(alpha: 0.4)),
                    ),
                    child: Row(
                      children: [
                        const Icon(Icons.warning_amber_rounded, size: 18, color: AppColors.pendingText),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            '${summary.lowStockSkuCount} produk mencapai batas stok minimum.',
                            style: const TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w600,
                              color: AppColors.pendingText,
                            ),
                          ),
                        ),
                        TextButton(
                          key: const Key('reports-open-opname'),
                          style: TextButton.styleFrom(
                            visualDensity: VisualDensity.compact,
                            padding: const EdgeInsets.symmetric(horizontal: 8),
                            foregroundColor: AppColors.pendingText,
                          ),
                          onPressed: () => context.push(AppRoutes.stockOpname),
                          child: const Text('Opname', style: TextStyle(fontWeight: FontWeight.w700)),
                        ),
                      ],
                    ),
                  ),
                ],
                if (expiredBatchCount > 0 || soonBatchCount > 0) ...[
                  const SizedBox(height: 10),
                  Container(
                    key: const Key('reports-batch-expiry-alert'),
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                    decoration: BoxDecoration(
                      color: expiredBatchCount > 0 ? AppColors.errorTint : AppColors.pendingTint,
                      borderRadius: BorderRadius.circular(kCardRadius),
                      border: Border.all(
                        color: (expiredBatchCount > 0 ? AppColors.error : AppColors.pending).withValues(alpha: 0.4),
                      ),
                    ),
                    child: Row(
                      children: [
                        Icon(
                          Icons.event_busy_outlined,
                          size: 18,
                          color: expiredBatchCount > 0 ? AppColors.error : AppColors.pendingText,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            '$expiredBatchCount batch kedaluwarsa · $soonBatchCount segera <=30 hari.',
                            style: TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w600,
                              color: expiredBatchCount > 0 ? AppColors.error : AppColors.pendingText,
                            ),
                          ),
                        ),
                        TextButton(
                          key: const Key('reports-open-batches'),
                          style: TextButton.styleFrom(
                            visualDensity: VisualDensity.compact,
                            padding: const EdgeInsets.symmetric(horizontal: 8),
                            foregroundColor: expiredBatchCount > 0 ? AppColors.error : AppColors.pendingText,
                          ),
                          onPressed: () => context.push(AppRoutes.batches),
                          child: const Text('FEFO', style: TextStyle(fontWeight: FontWeight.w700)),
                        ),
                      ],
                    ),
                  ),
                ],
                if (summary.categories.isNotEmpty) ...[
                  const SizedBox(height: 20),
                  const _SectionLabel('RINGKASAN PER KATEGORI'),
                  const SizedBox(height: 8),
                  _CategoryBreakdownCard(categories: summary.categories),
                ],
                const SizedBox(height: 20),
                const _SectionLabel('EKSPOR LAPORAN (CSV / EXCEL / PDF)'),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 6,
                  runSpacing: 4,
                  children: [
                    for (final fmt in ReportExportFormat.values)
                      ChoiceChip(
                        key: Key('reports-format-${fmt.name}'),
                        label: Text(fmt.label),
                        selected: _exportFormat == fmt,
                        showCheckmark: false,
                        visualDensity: VisualDensity.compact,
                        selectedColor: AppColors.primaryDark,
                        backgroundColor: AppColors.white,
                        side: BorderSide(color: _exportFormat == fmt ? AppColors.primaryDark : AppColors.lineStrong),
                        shape: const StadiumBorder(),
                        labelStyle: TextStyle(
                          fontSize: 12,
                          fontWeight: _exportFormat == fmt ? FontWeight.w700 : FontWeight.w600,
                          color: _exportFormat == fmt ? AppColors.white : AppColors.inkSoft,
                        ),
                        onSelected: (_) => setState(() => _exportFormat = fmt),
                      ),
                  ],
                ),
                const SizedBox(height: 10),
                _ExportCard(
                  title: 'Laporan Posisi Stok',
                  subtitle: '${products.length} produk terdaftar · Format ${_exportFormat.label}',
                  shareLabel: 'Bagikan ${_exportFormat.shortLabel}',
                  exporting: _exporting,
                  shareKey: const Key('reports-export-stock-share'),
                  copyKey: const Key('reports-export-stock-copy'),
                  onShare: () => _exportStock(products, copyOnly: false),
                  onCopy: () => _exportStock(products, copyOnly: true),
                ),
                const SizedBox(height: 10),
                _ExportCard(
                  title: 'Laporan Riwayat Transaksi',
                  subtitle: '$txCount transaksi (${_rangeLabel(_txRange)}) · Format ${_exportFormat.label}',
                  shareLabel: 'Bagikan ${_exportFormat.shortLabel}',
                  exporting: _exporting,
                  shareKey: const Key('reports-export-tx-share'),
                  copyKey: const Key('reports-export-tx-copy'),
                  onShare: () => _exportTransactions(loadedTx, copyOnly: false),
                  onCopy: () => _exportTransactions(loadedTx, copyOnly: true),
                  headerExtra: Wrap(
                    spacing: 6,
                    runSpacing: 4,
                    children: [
                      for (final preset in _ExportRange.values)
                        ChoiceChip(
                          key: Key('reports-tx-range-${preset.name}'),
                          label: Text(_rangeLabel(preset)),
                          selected: _txRange == preset,
                          showCheckmark: false,
                          visualDensity: VisualDensity.compact,
                          selectedColor: AppColors.primaryDark,
                          backgroundColor: AppColors.white,
                          side: BorderSide(color: _txRange == preset ? AppColors.primaryDark : AppColors.lineStrong),
                          shape: const StadiumBorder(),
                          labelStyle: TextStyle(
                            fontSize: 12,
                            fontWeight: _txRange == preset ? FontWeight.w700 : FontWeight.w600,
                            color: _txRange == preset ? AppColors.white : AppColors.inkSoft,
                          ),
                          onSelected: (_) => setState(() => _txRange = preset),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}

class _SectionLabel extends StatelessWidget {
  const _SectionLabel(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(left: 4),
      child: Text(
        text,
        style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, letterSpacing: 0.7, color: AppColors.muted),
      ),
    );
  }
}

class _AssetValuationCard extends StatelessWidget {
  const _AssetValuationCard({required this.summary});

  final InventorySummary summary;

  @override
  Widget build(BuildContext context) {
    return Container(
      key: const Key('reports-asset-card'),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.white,
        borderRadius: BorderRadius.circular(kCardRadius),
        border: Border.all(color: AppColors.line),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Total Nilai Modal Aset',
            style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: AppColors.muted),
          ),
          const SizedBox(height: 4),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              formatRupiah(summary.totalCostValue),
              key: const Key('reports-total-cost'),
              style: const TextStyle(
                fontSize: 24,
                fontWeight: FontWeight.w800,
                color: AppColors.primaryText,
                letterSpacing: -0.4,
                fontFeatures: [FontFeature.tabularFigures()],
              ),
            ),
          ),
          const SizedBox(height: 12),
          const Divider(height: 1, color: AppColors.line),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text('Potensi Nilai Jual', style: TextStyle(fontSize: 11.5, color: AppColors.muted)),
                    const SizedBox(height: 2),
                    Text(
                      formatRupiah(summary.totalSellingValue),
                      key: const Key('reports-total-selling'),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                        color: AppColors.ink,
                        fontFeatures: [FontFeature.tabularFigures()],
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text('Estimasi Margin', style: TextStyle(fontSize: 11.5, color: AppColors.muted)),
                    const SizedBox(height: 2),
                    Text(
                      formatRupiah(summary.potentialMargin),
                      key: const Key('reports-potential-margin'),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                        color: summary.potentialMargin >= 0 ? AppColors.primaryText : AppColors.error,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          if (summary.productsMissingCostCount > 0) ...[
            const SizedBox(height: 10),
            Text(
              'Catatan: ${summary.productsMissingCostCount} produk berstok belum memiliki harga modal.',
              style: const TextStyle(fontSize: 11.5, color: AppColors.muted),
            ),
          ],
        ],
      ),
    );
  }
}

class _StockCompositionCard extends StatelessWidget {
  const _StockCompositionCard({required this.summary});

  final InventorySummary summary;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: AppColors.white,
        borderRadius: BorderRadius.circular(kCardRadius),
        border: Border.all(color: AppColors.line),
      ),
      child: Row(
        children: [
          _CompactStat(
            label: 'SKU Aktif',
            value: '${summary.activeSkuCount}',
            valueKey: const Key('reports-active-sku'),
          ),
          _VerticalHairline(),
          _CompactStat(label: 'Total Unit', value: '${summary.totalUnits}', valueKey: const Key('reports-total-units')),
          _VerticalHairline(),
          _CompactStat(label: 'Tersedia', value: '${summary.inStockSkuCount}', valueKey: const Key('reports-in-stock')),
          _VerticalHairline(),
          _CompactStat(
            label: 'Habis',
            value: '${summary.outOfStockSkuCount}',
            valueKey: const Key('reports-out-of-stock'),
            valueColor: summary.outOfStockSkuCount > 0 ? AppColors.error : AppColors.ink,
          ),
        ],
      ),
    );
  }
}

class _VerticalHairline extends StatelessWidget {
  @override
  Widget build(BuildContext context) => Container(width: 1, height: 30, color: AppColors.line);
}

class _CompactStat extends StatelessWidget {
  const _CompactStat({required this.label, required this.value, this.valueKey, this.valueColor});

  final String label;
  final String value;
  final Key? valueKey;
  final Color? valueColor;

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: Column(
        children: [
          Text(
            value,
            key: valueKey,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.w800,
              color: valueColor ?? AppColors.ink,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
          const SizedBox(height: 2),
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: 11, color: AppColors.muted),
          ),
        ],
      ),
    );
  }
}

class _CategoryBreakdownCard extends StatelessWidget {
  const _CategoryBreakdownCard({required this.categories});

  final List<CategoryValuation> categories;

  @override
  Widget build(BuildContext context) {
    return Container(
      key: const Key('reports-category-breakdown'),
      decoration: BoxDecoration(
        color: AppColors.white,
        borderRadius: BorderRadius.circular(kCardRadius),
        border: Border.all(color: AppColors.line),
      ),
      child: Column(
        children: [
          for (var i = 0; i < categories.length; i++) ...[
            if (i > 0) const Divider(height: 1, indent: 14, endIndent: 14, color: AppColors.line),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          categories[i].categoryName,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600, color: AppColors.ink),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          '${categories[i].skuCount} SKU · ${categories[i].totalUnits} unit',
                          style: const TextStyle(
                            fontSize: 12,
                            color: AppColors.muted,
                            fontFeatures: [FontFeature.tabularFigures()],
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    formatRupiah(categories[i].totalCostValue),
                    style: const TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w700,
                      color: AppColors.ink,
                      fontFeatures: [FontFeature.tabularFigures()],
                    ),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _ExportCard extends StatelessWidget {
  const _ExportCard({
    required this.title,
    required this.subtitle,
    required this.shareLabel,
    required this.exporting,
    required this.shareKey,
    required this.copyKey,
    required this.onShare,
    required this.onCopy,
    this.headerExtra,
  });

  final String title;
  final String subtitle;
  final String shareLabel;
  final bool exporting;
  final Key shareKey;
  final Key copyKey;
  final VoidCallback onShare;
  final VoidCallback onCopy;
  final Widget? headerExtra;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.white,
        borderRadius: BorderRadius.circular(kCardRadius),
        border: Border.all(color: AppColors.line),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            title,
            style: const TextStyle(fontSize: 14.5, fontWeight: FontWeight.w700, color: AppColors.ink),
          ),
          const SizedBox(height: 2),
          Text(subtitle, style: const TextStyle(fontSize: 12, color: AppColors.muted)),
          if (headerExtra != null) ...[const SizedBox(height: 8), headerExtra!],
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: FilledButton.icon(
                  key: shareKey,
                  style: FilledButton.styleFrom(minimumSize: const Size(0, kMinTouchTarget)),
                  onPressed: exporting ? null : onShare,
                  icon: const Icon(Icons.ios_share_outlined, size: 17),
                  label: Text(shareLabel, maxLines: 1, overflow: TextOverflow.ellipsis),
                ),
              ),
              const SizedBox(width: 8),
              OutlinedButton.icon(
                key: copyKey,
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size(kMinTouchTarget, kMinTouchTarget),
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                ),
                onPressed: exporting ? null : onCopy,
                icon: const Icon(Icons.copy_outlined, size: 16),
                label: const Text('Salin CSV'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
