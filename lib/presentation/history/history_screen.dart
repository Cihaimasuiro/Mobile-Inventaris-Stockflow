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
import 'package:stokflow/core/utils/date_formatter.dart';
import 'package:stokflow/core/utils/report_exporter.dart';
import 'package:stokflow/domain/entities/enums.dart';
import 'package:stokflow/domain/entities/stock_transaction.dart';
import 'package:stokflow/presentation/history/history_providers.dart';
import 'package:stokflow/presentation/history/transaction_tile.dart';
import 'package:stokflow/presentation/shared/motion.dart';
import 'package:stokflow/presentation/shared/sync_status_line.dart';

typedef _DateGroup = ({String label, List<StockTransaction> items});

enum _DatePreset { all, today, last7Days, last30Days, custom }

List<_DateGroup> _groupTransactionsByDate(List<StockTransaction> transactions) {
  final groups = <_DateGroup>[];
  for (final tx in transactions) {
    final label = formatDateGroupHeader(tx.transactionAt);
    if (groups.isNotEmpty && groups.last.label == label) {
      groups.last.items.add(tx);
    } else {
      groups.add((label: label, items: [tx]));
    }
  }
  return groups;
}

String _shortDayMonth(DateTime d) => '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}';

/// Layar 06: Riwayat dan Sync (FR-19 sampai FR-22). Dikelompokkan per tanggal, pencarian lokal,
/// filter jenis & rentang tanggal, tombol Sinkronkan, dan titik status sinkronisasi.
class HistoryScreen extends ConsumerStatefulWidget {
  const HistoryScreen({super.key});

  @override
  ConsumerState<HistoryScreen> createState() => _HistoryScreenState();
}

class _HistoryScreenState extends ConsumerState<HistoryScreen> {
  final _searchController = TextEditingController();

  /// `null` = ALL.
  TransactionType? _filter;
  String _query = '';
  _DatePreset _datePreset = _DatePreset.all;
  DateTime? _startDate;
  DateTime? _endDate;

  int _limit = kHistoryPageSize;
  int _loadedLimit = kHistoryPageSize;
  List<StockTransaction>? _cachedRawItems;

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  void _resetPagination() {
    _limit = kHistoryPageSize;
    _loadedLimit = kHistoryPageSize;
    _cachedRawItems = null;
  }

  void _onFilterChanged(TransactionType? type) {
    if (type == _filter) return;
    setState(() {
      _filter = type;
      _resetPagination();
    });
  }

  void _onQueryChanged(String value) {
    final trimmed = value.trim();
    if (trimmed == _query) return;
    setState(() {
      _query = trimmed;
      _resetPagination();
    });
  }

  void _applyDatePreset(_DatePreset preset, {DateTime? start, DateTime? end}) {
    final now = clock.now().toLocal();
    final today = DateTime(now.year, now.month, now.day);
    DateTime? nextStart;
    DateTime? nextEnd;

    switch (preset) {
      case _DatePreset.all:
        break;
      case _DatePreset.today:
        nextStart = today;
        nextEnd = today;
      case _DatePreset.last7Days:
        nextStart = today.subtract(const Duration(days: 6));
        nextEnd = today;
      case _DatePreset.last30Days:
        nextStart = today.subtract(const Duration(days: 29));
        nextEnd = today;
      case _DatePreset.custom:
        nextStart = start;
        nextEnd = end;
    }

    setState(() {
      _datePreset = preset;
      _startDate = nextStart;
      _endDate = nextEnd;
      _resetPagination();
    });
  }

  void _resetAllFilters() {
    _searchController.clear();
    setState(() {
      _filter = null;
      _query = '';
      _datePreset = _DatePreset.all;
      _startDate = null;
      _endDate = null;
      _resetPagination();
    });
  }

  String get _dateLabel => switch (_datePreset) {
    _DatePreset.all => 'Tanggal',
    _DatePreset.today => 'Hari Ini',
    _DatePreset.last7Days => '7 Hari',
    _DatePreset.last30Days => '30 Hari',
    _DatePreset.custom when _startDate != null && _endDate != null =>
      '${_shortDayMonth(_startDate!)}–${_shortDayMonth(_endDate!)}',
    _DatePreset.custom => 'Tanggal',
  };

  Future<void> _openDateFilterSheet() async {
    final choice = await showModalBottomSheet<_DatePreset>(
      context: context,
      useRootNavigator: true,
      backgroundColor: AppColors.white,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(18))),
      builder: (sheetContext) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text(
                'Filter Tanggal Transaksi',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: AppColors.ink),
              ),
              const SizedBox(height: 8),
              for (final option in [
                (preset: _DatePreset.all, key: const Key('date-preset-all'), label: 'Semua Tanggal'),
                (preset: _DatePreset.today, key: const Key('date-preset-today'), label: 'Hari Ini'),
                (preset: _DatePreset.last7Days, key: const Key('date-preset-7d'), label: '7 Hari Terakhir'),
                (preset: _DatePreset.last30Days, key: const Key('date-preset-30d'), label: '30 Hari Terakhir'),
                (preset: _DatePreset.custom, key: const Key('date-preset-custom'), label: 'Pilih Rentang Tanggal...'),
              ])
                ListTile(
                  key: option.key,
                  dense: true,
                  contentPadding: const EdgeInsets.symmetric(horizontal: 6),
                  title: Text(
                    option.label,
                    style: TextStyle(
                      fontSize: 14.5,
                      fontWeight: _datePreset == option.preset ? FontWeight.w700 : FontWeight.w500,
                      color: _datePreset == option.preset ? AppColors.primaryText : AppColors.ink,
                    ),
                  ),
                  trailing: _datePreset == option.preset
                      ? const Icon(Icons.check, size: 18, color: AppColors.primary)
                      : null,
                  onTap: () => Navigator.of(sheetContext).pop(option.preset),
                ),
            ],
          ),
        ),
      ),
    );

    if (choice == null || !mounted) return;
    if (choice != _DatePreset.custom) {
      _applyDatePreset(choice);
      return;
    }

    final now = clock.now().toLocal();
    final today = DateTime(now.year, now.month, now.day);
    final picked = await showDateRangePicker(
      context: context,
      firstDate: DateTime(2020),
      lastDate: today.add(const Duration(days: 1)),
      initialDateRange: _startDate != null && _endDate != null
          ? DateTimeRange(start: _startDate!, end: _endDate!)
          : DateTimeRange(start: today.subtract(const Duration(days: 6)), end: today),
      helpText: 'Pilih Rentang Tanggal',
      cancelText: 'Batal',
      confirmText: 'Terapkan',
      saveText: 'Terapkan',
    );
    if (picked == null || !mounted) return;
    _applyDatePreset(_DatePreset.custom, start: picked.start, end: picked.end);
  }

  void _loadMore() => setState(() => _limit += kHistoryPageSize);

  Future<void> _refreshSync() async {
    try {
      await ref.read(syncRepositoryProvider).syncNow();
    } on Object catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.maybeOf(context)
        ?..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(messageOf(e)), behavior: SnackBarBehavior.floating));
    }
  }

  Future<void> _openExportSheet() async {
    final mode = await showModalBottomSheet<String>(
      context: context,
      useRootNavigator: true,
      backgroundColor: AppColors.white,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(18))),
      builder: (sheetContext) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text(
                'Ekspor Riwayat Transaksi',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: AppColors.ink),
              ),
              const SizedBox(height: 4),
              const Text(
                'Mengikuti filter jenis, pencarian, dan rentang tanggal yang sedang aktif.',
                style: TextStyle(fontSize: 12.5, color: AppColors.muted),
              ),
              const SizedBox(height: 8),
              ListTile(
                key: const Key('history-export-excel'),
                dense: true,
                contentPadding: const EdgeInsets.symmetric(horizontal: 6),
                leading: const Icon(Icons.table_chart_outlined, color: AppColors.primaryText),
                title: const Text(
                  'Bagikan Excel (.xlsx)',
                  style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w600),
                ),
                onTap: () => Navigator.of(sheetContext).pop('excel'),
              ),
              ListTile(
                key: const Key('history-export-pdf'),
                dense: true,
                contentPadding: const EdgeInsets.symmetric(horizontal: 6),
                leading: const Icon(Icons.picture_as_pdf_outlined, color: AppColors.error),
                title: const Text('Bagikan PDF', style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w600)),
                onTap: () => Navigator.of(sheetContext).pop('pdf'),
              ),
              ListTile(
                key: const Key('history-export-share'),
                dense: true,
                contentPadding: const EdgeInsets.symmetric(horizontal: 6),
                leading: const Icon(Icons.ios_share_outlined, color: AppColors.inkSoft),
                title: const Text('Bagikan CSV', style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w600)),
                onTap: () => Navigator.of(sheetContext).pop('csv'),
              ),
              ListTile(
                key: const Key('history-export-copy'),
                dense: true,
                contentPadding: const EdgeInsets.symmetric(horizontal: 6),
                leading: const Icon(Icons.copy_outlined, color: AppColors.inkSoft),
                title: const Text(
                  'Salin CSV ke Clipboard',
                  style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w600),
                ),
                onTap: () => Navigator.of(sheetContext).pop('copy'),
              ),
            ],
          ),
        ),
      ),
    );
    if (mode == null || !mounted) return;
    try {
      final session = ref.read(sessionProvider).value;
      final includeCost = session?.canViewCostPrice ?? true;
      final cached = _cachedRawItems;
      final rows = (cached != null && cached.length <= _loadedLimit)
          ? cached
          : await ref
                .read(transactionRepositoryProvider)
                .watchTransactions(type: _filter, query: _query, startDate: _startDate, endDate: _endDate, limit: 10000)
                .first;
      final now = clock.now();
      if (mode == 'copy') {
        final csv = buildTransactionCsv(rows, includeCostPrice: includeCost);
        final filename = buildCsvFilename('transaksi', now);
        await Clipboard.setData(ClipboardData(text: csv));
        await ref
            .read(auditLogRepositoryProvider)
            .record(
              action: AuditAction.reportExported,
              entityType: 'REPORT',
              entityId: filename,
              summary: 'Salin CSV Riwayat (${rows.length} transaksi)',
            );
        if (!mounted) return;
        ScaffoldMessenger.maybeOf(context)
          ?..hideCurrentSnackBar()
          ..showSnackBar(
            SnackBar(
              content: Text('CSV riwayat (${rows.length} transaksi) disalin.'),
              behavior: SnackBarBehavior.floating,
            ),
          );
      } else {
        final format = switch (mode) {
          'excel' => ReportExportFormat.excel,
          'pdf' => ReportExportFormat.pdf,
          _ => ReportExportFormat.csv,
        };
        final periodLabel = _datePreset == _DatePreset.all ? 'Semua' : _dateLabel;
        final file = await buildTransactionReportFile(
          rows,
          format: format,
          generatedAt: now,
          businessName: session?.businessName ?? '',
          businessCode: session?.businessCode ?? '',
          periodLabel: periodLabel,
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
              summary: 'Bagikan ${format.shortLabel} Riwayat (${rows.length} transaksi)',
            );
        if (!mounted) return;
        ScaffoldMessenger.maybeOf(context)
          ?..hideCurrentSnackBar()
          ..showSnackBar(
            SnackBar(
              content: Text('Laporan riwayat (${format.shortLabel}) siap dibagikan.'),
              behavior: SnackBarBehavior.floating,
            ),
          );
      }
    } on Object catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.maybeOf(context)
        ?..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(messageOf(e)), behavior: SnackBarBehavior.floating));
    }
  }

  @override
  Widget build(BuildContext context) {
    final transactions = ref.watch(
      paginatedTransactionListProvider((
        type: _filter,
        query: _query,
        startDate: _startDate,
        endDate: _endDate,
        limit: _limit + 1,
      )),
    );
    final latestItems = transactions.value;
    if (latestItems != null) {
      _cachedRawItems = latestItems;
      _loadedLimit = _limit;
    }
    final rawItems = latestItems ?? _cachedRawItems;
    final effectiveLimit = latestItems != null ? _limit : _loadedLimit;
    final isLoadingMore = transactions.isLoading && rawItems != null;
    final hasSearchOrDate = _query.isNotEmpty || _datePreset != _DatePreset.all;

    Widget content;
    if (transactions.hasError) {
      content = Center(child: Text(messageOf(transactions.error!)));
    } else if (rawItems == null) {
      content = const HistorySkeletonList();
    } else if (rawItems.isEmpty) {
      content = RefreshIndicator(
        color: AppColors.primary,
        onRefresh: _refreshSync,
        child: CustomScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          slivers: [
            SliverFillRemaining(
              hasScrollBody: false,
              child: _EmptyHistory(
                filter: _filter,
                hasSearchOrDate: hasSearchOrDate,
                onReset: hasSearchOrDate ? _resetAllFilters : null,
              ),
            ),
          ],
        ),
      );
    } else {
      final hasMore = rawItems.length > effectiveLimit;
      final items = hasMore ? rawItems.sublist(0, effectiveLimit) : rawItems;
      final groups = _groupTransactionsByDate(items);

      content = RefreshIndicator(
        color: AppColors.primary,
        onRefresh: _refreshSync,
        child: ListView.builder(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 16),
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          itemCount: groups.length + (hasMore ? 1 : 0),
          itemBuilder: (context, index) {
            if (index == groups.length) {
              return Padding(
                padding: const EdgeInsets.only(top: 4),
                child: OutlinedButton(
                  key: const Key('history-load-more'),
                  style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(kMinTouchTarget)),
                  onPressed: isLoadingMore ? null : _loadMore,
                  child: isLoadingMore
                      ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                      : const Text('Muat lebih banyak'),
                ),
              );
            }

            final group = groups[index];
            return Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Padding(
                    padding: const EdgeInsets.only(left: 4, bottom: 6),
                    child: Text(
                      group.label,
                      style: const TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 0.7,
                        color: AppColors.muted,
                      ),
                    ),
                  ),
                  Container(
                    decoration: BoxDecoration(
                      color: AppColors.white,
                      borderRadius: BorderRadius.circular(kCardRadius),
                      border: Border.all(color: AppColors.line),
                    ),
                    child: Column(
                      children: [
                        for (var i = 0; i < group.items.length; i++) ...[
                          if (i > 0)
                            const Divider(height: 1, thickness: 1, indent: 14, endIndent: 14, color: AppColors.line),
                          TransactionTile(
                            key: ValueKey('tx-${group.items[i].id}'),
                            transaction: group.items[i],
                            grouped: true,
                            borderRadius: BorderRadius.vertical(
                              top: i == 0 ? const Radius.circular(kCardRadius) : Radius.zero,
                              bottom: i == group.items.length - 1 ? const Radius.circular(kCardRadius) : Radius.zero,
                            ),
                            onTap: () => context.push(AppRoutes.transaction(group.items[i].id)),
                          ),
                        ],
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

    return Scaffold(
      backgroundColor: AppColors.canvas,
      body: Column(
        children: [
          Container(
            color: AppColors.primary,
            padding: EdgeInsets.fromLTRB(16, MediaQuery.paddingOf(context).top + 6, 16, 8),
            child: Column(
              children: [
                Row(
                  children: [
                    const Expanded(
                      child: Text(
                        'Riwayat',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 20,
                          fontWeight: FontWeight.w800,
                          color: AppColors.white,
                          letterSpacing: -0.3,
                        ),
                      ),
                    ),
                    if (ref.watch(sessionProvider).value?.canExportReports ?? true) ...[
                      IconButton(
                        key: const Key('history-export-csv'),
                        tooltip: 'Ekspor Laporan',
                        onPressed: _openExportSheet,
                        constraints: const BoxConstraints(minWidth: kMinTouchTarget, minHeight: kMinTouchTarget),
                        icon: const Icon(Icons.download_outlined, color: AppColors.white, size: 20),
                      ),
                      const SizedBox(width: 2),
                    ],
                    const _SyncNowButton(),
                  ],
                ),
                const SizedBox(height: 6),
                TextField(
                  key: const Key('history-search'),
                  controller: _searchController,
                  onChanged: _onQueryChanged,
                  textInputAction: TextInputAction.search,
                  style: const TextStyle(fontSize: 13, color: AppColors.ink),
                  decoration: InputDecoration(
                    hintText: 'Cari nomor transaksi, produk, catatan...',
                    hintStyle: const TextStyle(fontSize: 13, color: AppColors.muted),
                    filled: true,
                    fillColor: AppColors.white,
                    isDense: true,
                    constraints: const BoxConstraints(maxHeight: 36),
                    contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
                    prefixIcon: const Icon(Icons.search, size: 18, color: AppColors.muted),
                    suffixIcon: AnimatedSwitcher(
                      duration: AppMotion.duration(context, AppMotion.micro),
                      transitionBuilder: (child, animation) => ScaleTransition(scale: animation, child: child),
                      child: _query.isEmpty
                          ? const SizedBox.shrink(key: ValueKey('history-search-empty'))
                          : IconButton(
                              key: const Key('history-search-clear'),
                              tooltip: 'Hapus pencarian',
                              icon: const Icon(Icons.close, size: 17, color: AppColors.muted),
                              onPressed: () {
                                _searchController.clear();
                                _onQueryChanged('');
                              },
                            ),
                    ),
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(999), borderSide: BorderSide.none),
                    enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(999),
                      borderSide: BorderSide.none,
                    ),
                    focusedBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(999),
                      borderSide: BorderSide.none,
                    ),
                  ),
                ),
              ],
            ),
          ),
          Container(
            color: AppColors.white,
            width: double.infinity,
            padding: const EdgeInsets.fromLTRB(16, 6, 16, 6),
            child: _FilterBar(
              selected: _filter,
              dateLabel: _dateLabel,
              hasDateFilter: _datePreset != _DatePreset.all,
              onChanged: _onFilterChanged,
              onDateTap: _openDateFilterSheet,
            ),
          ),
          const Divider(height: 1, thickness: 1, color: AppColors.line),
          const SyncStatusLine(),
          Expanded(child: content),
        ],
      ),
    );
  }
}

class _FilterBar extends StatelessWidget {
  const _FilterBar({
    required this.selected,
    required this.dateLabel,
    required this.hasDateFilter,
    required this.onChanged,
    required this.onDateTap,
  });

  final TransactionType? selected;
  final String dateLabel;
  final bool hasDateFilter;
  final ValueChanged<TransactionType?> onChanged;
  final VoidCallback onDateTap;

  @override
  Widget build(BuildContext context) {
    Widget pill(Key key, String label, TransactionType? value) {
      final isSelected = selected == value;
      return ChoiceChip(
        key: key,
        label: Text(label),
        selected: isSelected,
        showCheckmark: false,
        visualDensity: VisualDensity.compact,
        onSelected: (_) => onChanged(value),
        selectedColor: AppColors.primaryDark,
        backgroundColor: AppColors.white,
        side: BorderSide(color: isSelected ? AppColors.primaryDark : AppColors.lineStrong),
        shape: const StadiumBorder(),
        labelStyle: TextStyle(
          fontSize: 12.5,
          fontWeight: isSelected ? FontWeight.w700 : FontWeight.w600,
          color: isSelected ? AppColors.white : AppColors.inkSoft,
        ),
      );
    }

    return Wrap(
      spacing: 6,
      runSpacing: 4,
      children: [
        pill(const Key('filter-all'), 'Semua', null),
        pill(const Key('filter-in'), 'Masuk', TransactionType.stockIn),
        pill(const Key('filter-out'), 'Keluar', TransactionType.stockOut),
        ActionChip(
          key: const Key('history-date-filter'),
          visualDensity: VisualDensity.compact,
          avatar: Icon(
            Icons.calendar_today_outlined,
            size: 13.5,
            color: hasDateFilter ? AppColors.white : AppColors.inkSoft,
          ),
          label: Text(dateLabel),
          onPressed: onDateTap,
          backgroundColor: hasDateFilter ? AppColors.primaryDark : AppColors.white,
          side: BorderSide(color: hasDateFilter ? AppColors.primaryDark : AppColors.lineStrong),
          shape: const StadiumBorder(),
          labelStyle: TextStyle(
            fontSize: 12.5,
            fontWeight: hasDateFilter ? FontWeight.w700 : FontWeight.w600,
            color: hasDateFilter ? AppColors.white : AppColors.inkSoft,
          ),
        ),
      ],
    );
  }
}

class _SyncNowButton extends ConsumerWidget {
  const _SyncNowButton();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final syncing = ref.watch(syncSummaryProvider).value?.isSyncing ?? false;
    return Semantics(
      button: true,
      label: 'Sinkronkan data sekarang',
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          key: const Key('sync-now'),
          borderRadius: BorderRadius.circular(999),
          onTap: syncing
              ? null
              : () async {
                  try {
                    await ref.read(syncRepositoryProvider).syncNow();
                  } on Object catch (e) {
                    if (!context.mounted) return;
                    ScaffoldMessenger.maybeOf(context)
                      ?..hideCurrentSnackBar()
                      ..showSnackBar(SnackBar(content: Text(messageOf(e)), behavior: SnackBarBehavior.floating));
                  }
                },
          child: ConstrainedBox(
            constraints: const BoxConstraints(minWidth: kMinTouchTarget, minHeight: kMinTouchTarget),
            child: Center(
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
                decoration: BoxDecoration(color: AppColors.primaryDark, borderRadius: BorderRadius.circular(999)),
                child: AnimatedSwitcher(
                  duration: AppMotion.duration(context, AppMotion.micro),
                  child: syncing
                      ? const SizedBox(
                          key: ValueKey('history-syncing'),
                          width: 15,
                          height: 15,
                          child: CircularProgressIndicator(strokeWidth: 2, color: AppColors.white),
                        )
                      : const Row(
                          key: ValueKey('history-sync-idle'),
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(Icons.sync, size: 15, color: AppColors.white),
                            SizedBox(width: 6),
                            Text(
                              'Sinkronkan',
                              style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: AppColors.white),
                            ),
                          ],
                        ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _EmptyHistory extends StatelessWidget {
  const _EmptyHistory({required this.filter, required this.hasSearchOrDate, this.onReset});

  final TransactionType? filter;
  final bool hasSearchOrDate;
  final VoidCallback? onReset;

  String get _message {
    if (hasSearchOrDate) return 'Tidak ada transaksi yang cocok dengan pencarian atau tanggal.';
    return switch (filter) {
      TransactionType.stockIn => 'Belum ada transaksi masuk.',
      TransactionType.stockOut => 'Belum ada transaksi keluar.',
      null => 'Belum ada transaksi.',
    };
  }

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.receipt_long_outlined, size: 36, color: AppColors.subtle),
            const SizedBox(height: 10),
            Text(
              _message,
              key: const Key('history-empty'),
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: AppColors.muted),
            ),
            if (onReset != null) ...[
              const SizedBox(height: 12),
              OutlinedButton(
                key: const Key('history-reset-filter'),
                onPressed: onReset,
                child: const Text('Reset Filter'),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
