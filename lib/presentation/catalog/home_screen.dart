import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:stokflow/core/di/providers.dart';
import 'package:stokflow/core/errors/error_messages.dart';
import 'package:stokflow/core/router/app_router.dart';
import 'package:stokflow/core/theme/app_colors.dart';
import 'package:stokflow/core/theme/app_theme.dart';
import 'package:stokflow/domain/entities/auth_session.dart';
import 'package:stokflow/domain/entities/enums.dart';
import 'package:stokflow/domain/entities/product.dart';
import 'package:stokflow/domain/entities/sync_summary.dart';
import 'package:stokflow/presentation/catalog/catalog_providers.dart';
import 'package:stokflow/presentation/catalog/product_tile.dart';
import 'package:stokflow/presentation/shared/motion.dart';
import 'package:stokflow/presentation/shared/store_avatar.dart';
import 'package:stokflow/presentation/shared/sync_status_line.dart';

/// Layar 02: Beranda & Katalog + pencarian lokal instan (FR-09, FR-10, FR-11, FR-20).
class HomeScreen extends ConsumerStatefulWidget {
  const HomeScreen({super.key});

  @override
  ConsumerState<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends ConsumerState<HomeScreen> {
  final TextEditingController _searchController = TextEditingController();
  String _query = '';
  bool _showArchived = false;
  String? _selectedCategory;
  ProductStockFilter _stockFilter = ProductStockFilter.all;

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  void _clearSearch() {
    _searchController.clear();
    setState(() => _query = '');
  }

  void _resetFilters() {
    _searchController.clear();
    setState(() {
      _query = '';
      _selectedCategory = null;
      _stockFilter = ProductStockFilter.all;
    });
  }

  Future<void> _openCategoryPicker(List<String> categories) async {
    final chosen = await showModalBottomSheet<String>(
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
                'Filter Kategori Produk',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: AppColors.ink),
              ),
              const SizedBox(height: 8),
              Flexible(
                child: ListView(
                  shrinkWrap: true,
                  children: [
                    ListTile(
                      key: const Key('category-option-all'),
                      dense: true,
                      contentPadding: const EdgeInsets.symmetric(horizontal: 6),
                      title: Text(
                        'Semua Kategori',
                        style: TextStyle(
                          fontSize: 14.5,
                          fontWeight: _selectedCategory == null ? FontWeight.w700 : FontWeight.w500,
                          color: _selectedCategory == null ? AppColors.primaryText : AppColors.ink,
                        ),
                      ),
                      trailing: _selectedCategory == null
                          ? const Icon(Icons.check, size: 18, color: AppColors.primary)
                          : null,
                      onTap: () => Navigator.of(sheetContext).pop(''),
                    ),
                    for (final cat in categories)
                      ListTile(
                        key: Key('category-option-${cat.toLowerCase().replaceAll(' ', '-')}'),
                        dense: true,
                        contentPadding: const EdgeInsets.symmetric(horizontal: 6),
                        title: Text(
                          cat,
                          style: TextStyle(
                            fontSize: 14.5,
                            fontWeight: _selectedCategory == cat ? FontWeight.w700 : FontWeight.w500,
                            color: _selectedCategory == cat ? AppColors.primaryText : AppColors.ink,
                          ),
                        ),
                        trailing: _selectedCategory == cat
                            ? const Icon(Icons.check, size: 18, color: AppColors.primary)
                            : null,
                        onTap: () => Navigator.of(sheetContext).pop(cat),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
    if (chosen == null || !mounted) return;
    setState(() => _selectedCategory = chosen.isEmpty ? null : chosen);
  }

  Future<void> _triggerSync() async {
    try {
      await ref.read(syncRepositoryProvider).syncNow();
    } on Object catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.maybeOf(context)
        ?..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(messageOf(e)), behavior: SnackBarBehavior.floating));
    }
  }

  @override
  Widget build(BuildContext context) {
    final session = ref.watch(sessionProvider).value;
    final syncSummary = ref.watch(syncSummaryProvider).value;
    final allProducts = ref.watch(productListProvider('')).value ?? const <Product>[];
    final categories = ref.watch(productCategoriesProvider).value ?? const <String>[];
    final filteredProducts = ref.watch(
      filteredProductCatalogProvider((
        query: _query,
        includeArchived: _showArchived,
        category: _selectedCategory,
        stockFilter: _stockFilter,
      )),
    );

    final canManageProducts = session?.canManageProducts ?? true;
    final canExportReports = session?.canExportReports ?? true;
    final hasExtraFilter = _selectedCategory != null || _stockFilter != ProductStockFilter.all;

    final productCount = allProducts.length;
    final totalUnits = allProducts.fold<int>(0, (sum, p) => sum + p.currentStock);
    final lowStockCount = allProducts.where((p) => p.isLowStock).length;

    return Scaffold(
      backgroundColor: AppColors.canvas,
      body: Column(
        children: [
          _HomeHeader(
            session: session,
            syncSummary: syncSummary,
            productCount: productCount,
            totalUnits: totalUnits,
            searchController: _searchController,
            query: _query,
            onQueryChanged: (value) => setState(() => _query = value),
            onClearSearch: _clearSearch,
            onScanTap: () => context.push(AppRoutes.scan),
            onSyncTap: _triggerSync,
            onProfileTap: () => context.push(AppRoutes.profile),
          ),
          _QuickActionsBar(
            onStockIn: () => context.push('${AppRoutes.newTransaction}?type=STOCK_IN'),
            onStockOut: () => context.push('${AppRoutes.newTransaction}?type=STOCK_OUT'),
            onAddProduct: canManageProducts ? () => context.push(AppRoutes.newProduct) : null,
            onReports: canExportReports ? () => context.push(AppRoutes.reports) : null,
          ),
          const SyncStatusLine(),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 4),
            child: Row(
              children: [
                const Expanded(
                  child: Text(
                    'Katalog Stok',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                      color: AppColors.ink,
                      letterSpacing: -0.2,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                _ArchivedToggle(selected: _showArchived, onTap: () => setState(() => _showArchived = !_showArchived)),
              ],
            ),
          ),
          if (allProducts.isNotEmpty || hasExtraFilter)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 4),
              child: Align(
                alignment: Alignment.centerLeft,
                child: _CatalogFilterChips(
                  stockFilter: _stockFilter,
                  lowStockCount: lowStockCount,
                  selectedCategory: _selectedCategory,
                  hasCategories: categories.isNotEmpty || _selectedCategory != null,
                  onStockFilterChanged: (next) => setState(() => _stockFilter = next),
                  onCategoryTap: () => _openCategoryPicker(categories),
                ),
              ),
            ),
          Expanded(
            child: filteredProducts.when(
              loading: () => const CatalogSkeletonList(),
              error: (error, _) => Center(child: Text(messageOf(error))),
              data: (items) {
                if (items.isEmpty) {
                  if (_query.trim().isNotEmpty) {
                    return _EmptySearchResult(query: _query.trim(), onReset: _clearSearch);
                  }
                  if (hasExtraFilter) {
                    return _EmptyFilterResult(onReset: _resetFilters);
                  }
                  if (syncSummary != null && !syncSummary.initialPullDone) {
                    return _InitialPullState(
                      isSyncing: syncSummary.isSyncing,
                      isOffline: syncSummary.isOffline,
                      onRetry: _triggerSync,
                    );
                  }
                  return RefreshIndicator(
                    color: AppColors.primary,
                    onRefresh: _triggerSync,
                    child: CustomScrollView(
                      physics: const AlwaysScrollableScrollPhysics(),
                      slivers: [
                        SliverFillRemaining(
                          hasScrollBody: false,
                          child: _EmptyCatalog(
                            onAddProduct: canManageProducts ? () => context.push(AppRoutes.newProduct) : null,
                          ),
                        ),
                      ],
                    ),
                  );
                }
                return RefreshIndicator(
                  color: AppColors.primary,
                  onRefresh: _triggerSync,
                  child: CustomScrollView(
                    physics: const AlwaysScrollableScrollPhysics(),
                    keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
                    slivers: [
                      SliverPadding(
                        padding: const EdgeInsets.fromLTRB(16, 2, 16, 20),
                        sliver: DecoratedSliver(
                          decoration: BoxDecoration(
                            color: AppColors.white,
                            borderRadius: BorderRadius.circular(kCardRadius),
                            border: Border.all(color: AppColors.line),
                          ),
                          sliver: SliverList.separated(
                            itemCount: items.length,
                            separatorBuilder: (_, _) => const Divider(
                              height: 1,
                              thickness: 1,
                              indent: 14,
                              endIndent: 14,
                              color: AppColors.line,
                            ),
                            itemBuilder: (context, index) {
                              final product = items[index];
                              final isFirst = index == 0;
                              final isLast = index == items.length - 1;
                              final radius = BorderRadius.vertical(
                                top: isFirst ? const Radius.circular(kCardRadius) : Radius.zero,
                                bottom: isLast ? const Radius.circular(kCardRadius) : Radius.zero,
                              );
                              return ProductTile(
                                key: Key('product-${product.id}'),
                                product: product,
                                grouped: true,
                                borderRadius: radius,
                                onTap: () => context.push(AppRoutes.product(product.id)),
                              );
                            },
                          ),
                        ),
                      ),
                    ],
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

class _HomeHeader extends StatelessWidget {
  const _HomeHeader({
    required this.session,
    required this.syncSummary,
    required this.productCount,
    required this.totalUnits,
    required this.searchController,
    required this.query,
    required this.onQueryChanged,
    required this.onClearSearch,
    required this.onScanTap,
    required this.onSyncTap,
    required this.onProfileTap,
  });

  final AuthSession? session;
  final SyncSummary? syncSummary;
  final int productCount;
  final int totalUnits;
  final TextEditingController searchController;
  final String query;
  final ValueChanged<String> onQueryChanged;
  final VoidCallback onClearSearch;
  final VoidCallback onScanTap;
  final VoidCallback onSyncTap;
  final VoidCallback onProfileTap;

  @override
  Widget build(BuildContext context) {
    final screenWidth = MediaQuery.sizeOf(context).width;
    final horizontalPad = screenWidth < 360 ? 12.0 : 16.0;
    final businessName = session?.businessName ?? 'Toko';
    final businessCode = session?.businessCode;
    final metaSummary = [
      if (businessCode != null && businessCode.isNotEmpty) businessCode,
      '$productCount Produk',
      '$totalUnits Unit',
    ].join(' · ');

    final pendingTotal = (syncSummary?.pendingCount ?? 0) + (syncSummary?.failedCount ?? 0);
    final isSyncing = syncSummary?.isSyncing ?? false;
    final isOffline = syncSummary?.isOffline ?? false;
    final hasFailed = (syncSummary?.failedCount ?? 0) > 0;

    final badgeText = isSyncing
        ? (pendingTotal > 0 ? '$pendingTotal Sync' : 'Sync')
        : isOffline
        ? 'Offline'
        : pendingTotal > 0
        ? '$pendingTotal Sync'
        : 'Tersinkron';

    final dotColor = hasFailed
        ? AppColors.error
        : pendingTotal > 0
        ? AppColors.pending
        : AppColors.primaryLine;

    final ownerName = session?.userName ?? businessName;

    return Container(
      color: AppColors.primary,
      padding: EdgeInsets.fromLTRB(horizontalPad, MediaQuery.paddingOf(context).top + 12, horizontalPad, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Semantics(
                  button: true,
                  hint: 'Buka profil bisnis',
                  child: Material(
                    type: MaterialType.transparency,
                    child: InkWell(
                      key: const Key('home-profile'),
                      borderRadius: BorderRadius.circular(10),
                      onTap: onProfileTap,
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(minHeight: kMinTouchTarget),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Flexible(
                                  child: Text(
                                    businessName,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      color: AppColors.white,
                                      fontSize: 19,
                                      fontWeight: FontWeight.w800,
                                      letterSpacing: -0.3,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 2),
                                const Icon(Icons.chevron_right, size: 19, color: AppColors.primaryTint),
                              ],
                            ),
                            const SizedBox(height: 2),
                            Text(
                              metaSummary,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                color: AppColors.primaryTint,
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                                fontFeatures: [FontFeature.tabularFigures()],
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Semantics(
                button: true,
                label: 'Status sinkronisasi: $badgeText',
                child: Material(
                  type: MaterialType.transparency,
                  child: InkWell(
                    key: const Key('home-sync-badge'),
                    borderRadius: BorderRadius.circular(999),
                    onTap: isSyncing ? null : onSyncTap,
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(minHeight: kMinTouchTarget, minWidth: kMinTouchTarget),
                      child: Center(
                        child: AnimatedContainer(
                          duration: AppMotion.duration(context, AppMotion.control),
                          curve: AppMotion.easeOut,
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                          decoration: BoxDecoration(
                            color: !isSyncing && isOffline ? AppColors.pendingTint : AppColors.primaryDark,
                            borderRadius: BorderRadius.circular(999),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              if (isSyncing)
                                const SizedBox(
                                  width: 11,
                                  height: 11,
                                  child: CircularProgressIndicator(strokeWidth: 2, color: AppColors.white),
                                )
                              else if (isOffline)
                                const Icon(Icons.cloud_off_outlined, size: 13, color: AppColors.pendingText)
                              else
                                Container(
                                  width: 7,
                                  height: 7,
                                  decoration: BoxDecoration(color: dotColor, shape: BoxShape.circle),
                                ),
                              const SizedBox(width: 6),
                              Text(
                                badgeText,
                                style: TextStyle(
                                  color: !isSyncing && isOffline ? AppColors.pendingText : AppColors.white,
                                  fontSize: 12,
                                  fontWeight: FontWeight.w700,
                                  fontFeatures: const [FontFeature.tabularFigures()],
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 4),
              Semantics(
                button: true,
                label: 'Profil pemilik',
                child: InkWell(
                  key: const Key('home-profile-avatar'),
                  customBorder: const CircleBorder(),
                  onTap: onProfileTap,
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(minWidth: kMinTouchTarget, minHeight: kMinTouchTarget),
                    child: Center(
                      child: StoreAvatar(
                        name: ownerName,
                        logoPath: session?.logoPath,
                        size: 36,
                        circular: true,
                        headerStyle: true,
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          SizedBox(
            height: kMinTouchTarget,
            child: TextField(
              key: const Key('home-search'),
              controller: searchController,
              onChanged: onQueryChanged,
              textInputAction: TextInputAction.search,
              style: const TextStyle(fontSize: 14, color: AppColors.ink),
              decoration: InputDecoration(
                filled: true,
                fillColor: AppColors.white,
                isDense: true,
                hintText: 'Cari produk atau barcode...',
                hintStyle: const TextStyle(fontSize: 14, color: AppColors.muted),
                contentPadding: const EdgeInsets.symmetric(vertical: 11),
                prefixIcon: const Padding(
                  padding: EdgeInsets.only(left: 14, right: 6),
                  child: Icon(Icons.search, color: AppColors.muted, size: 19),
                ),
                prefixIconConstraints: const BoxConstraints(minWidth: 40, minHeight: kMinTouchTarget),
                suffixIcon: AnimatedSwitcher(
                  duration: AppMotion.duration(context, AppMotion.micro),
                  transitionBuilder: (child, animation) => ScaleTransition(scale: animation, child: child),
                  child: query.isNotEmpty
                      ? IconButton(
                          key: const Key('home-search-clear'),
                          tooltip: 'Hapus pencarian',
                          onPressed: onClearSearch,
                          padding: EdgeInsets.zero,
                          constraints: const BoxConstraints(minWidth: kMinTouchTarget, minHeight: kMinTouchTarget),
                          icon: const Icon(Icons.close, color: AppColors.muted, size: 18),
                        )
                      : IconButton(
                          key: const Key('home-search-scan'),
                          tooltip: 'Scan barcode',
                          onPressed: onScanTap,
                          padding: EdgeInsets.zero,
                          constraints: const BoxConstraints(minWidth: kMinTouchTarget, minHeight: kMinTouchTarget),
                          icon: const Icon(Icons.qr_code_scanner, color: AppColors.primary, size: 20),
                        ),
                ),
                suffixIconConstraints: const BoxConstraints(minWidth: kMinTouchTarget, minHeight: kMinTouchTarget),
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
          ),
        ],
      ),
    );
  }
}

class _ArchivedToggle extends StatelessWidget {
  const _ArchivedToggle({required this.selected, required this.onTap});

  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final bg = selected ? AppColors.primaryDark : AppColors.white;
    final fg = selected ? AppColors.white : AppColors.inkSoft;
    final border = selected ? AppColors.primaryDark : AppColors.lineStrong;

    return Semantics(
      button: true,
      toggled: selected,
      label: 'Tampilkan produk arsip',
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          key: const Key('home-toggle-archived'),
          borderRadius: BorderRadius.circular(999),
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minWidth: kMinTouchTarget, minHeight: kMinTouchTarget),
            child: Center(
              child: AnimatedContainer(
                duration: AppMotion.duration(context, AppMotion.micro),
                curve: AppMotion.easeOut,
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                decoration: BoxDecoration(
                  color: bg,
                  borderRadius: BorderRadius.circular(999),
                  border: Border.all(color: border),
                ),
                child: Text(
                  'Arsip',
                  style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: fg),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _QuickActionsBar extends StatelessWidget {
  const _QuickActionsBar({required this.onStockIn, required this.onStockOut, this.onAddProduct, this.onReports});

  final VoidCallback onStockIn;
  final VoidCallback onStockOut;
  final VoidCallback? onAddProduct;
  final VoidCallback? onReports;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          stops: [0.0, 0.5, 0.5, 1.0],
          colors: [AppColors.primary, AppColors.primary, AppColors.canvas, AppColors.canvas],
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 2, 16, 8),
        child: Container(
          decoration: BoxDecoration(
            color: AppColors.white,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: AppColors.line),
            boxShadow: [
              BoxShadow(color: AppColors.ink.withValues(alpha: 0.05), blurRadius: 12, offset: const Offset(0, 4)),
            ],
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 10),
            child: Row(
              children: [
                Expanded(
                  child: _QuickActionItem(
                    key: const Key('quick-stock-in'),
                    icon: Icons.arrow_downward,
                    circleColor: AppColors.primary,
                    label: 'Masuk',
                    onTap: onStockIn,
                  ),
                ),
                Expanded(
                  child: _QuickActionItem(
                    key: const Key('quick-stock-out'),
                    icon: Icons.arrow_upward,
                    circleColor: AppColors.out,
                    label: 'Keluar',
                    onTap: onStockOut,
                  ),
                ),
                if (onAddProduct != null)
                  Expanded(
                    child: _QuickActionItem(
                      key: const Key('quick-add-product'),
                      icon: Icons.add,
                      circleColor: AppColors.primaryDark,
                      label: 'Produk',
                      onTap: onAddProduct!,
                    ),
                  ),
                if (onReports != null)
                  Expanded(
                    child: _QuickActionItem(
                      key: const Key('quick-reports'),
                      icon: Icons.assessment_outlined,
                      circleColor: AppColors.inkSoft,
                      label: 'Laporan',
                      onTap: onReports!,
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _QuickActionItem extends StatelessWidget {
  const _QuickActionItem({
    required this.icon,
    required this.circleColor,
    required this.label,
    required this.onTap,
    super.key,
  });

  final IconData icon;
  final Color circleColor;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return TactileTap(
      child: Semantics(
        button: true,
        label: label,
        child: Material(
          type: MaterialType.transparency,
          child: InkWell(
            borderRadius: BorderRadius.circular(kRadius),
            onTap: onTap,
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 66, minWidth: kMinTouchTarget),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 3, vertical: 6),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Container(
                      width: 40,
                      height: 40,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(color: circleColor, shape: BoxShape.circle),
                      child: Icon(icon, color: AppColors.white, size: 20),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: AppColors.ink),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _InitialPullState extends StatelessWidget {
  const _InitialPullState({required this.isSyncing, required this.isOffline, required this.onRetry});

  final bool isSyncing;
  final bool isOffline;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: Column(
          key: const Key('catalog-initial-pull'),
          mainAxisSize: MainAxisSize.min,
          children: [
            if (isSyncing) ...[
              const CircularProgressIndicator(color: AppColors.primary),
              const SizedBox(height: 16),
              const Text(
                'Menyelaraskan data toko...',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: AppColors.ink),
              ),
              const SizedBox(height: 6),
              const Text(
                'Mengunduh daftar produk agar stok tetap bisa diakses secara offline.',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 13, color: AppColors.muted),
              ),
            ] else ...[
              Icon(isOffline ? Icons.cloud_off_outlined : Icons.cloud_sync_outlined, size: 40, color: AppColors.muted),
              const SizedBox(height: 12),
              const Text(
                'Data toko belum tersinkron',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: AppColors.ink),
              ),
              const SizedBox(height: 6),
              Text(
                isOffline
                    ? 'Hubungkan ke internet lalu ketuk Coba lagi untuk mengunduh data toko.'
                    : 'Ketuk Coba lagi untuk mengambil daftar produk dari server.',
                textAlign: TextAlign.center,
                style: const TextStyle(fontSize: 13, color: AppColors.muted),
              ),
              const SizedBox(height: 16),
              FilledButton(
                key: const Key('catalog-initial-pull-retry'),
                onPressed: onRetry,
                child: const Text('Coba lagi'),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _EmptyCatalog extends StatelessWidget {
  const _EmptyCatalog({this.onAddProduct});

  final VoidCallback? onAddProduct;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: Column(
          key: const Key('catalog-empty'),
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.inventory_2_outlined, size: 40, color: AppColors.subtle),
            const SizedBox(height: 12),
            const Text(
              'Belum ada produk di katalog',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: AppColors.ink),
            ),
            const SizedBox(height: 6),
            Text(
              onAddProduct != null
                  ? 'Tambahkan produk pertama untuk mulai mencatat stok masuk dan keluar.'
                  : 'Minta Pemilik (Owner) menambahkan produk ke katalog terlebih dahulu.',
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 13, color: AppColors.muted),
            ),
            if (onAddProduct != null) ...[
              const SizedBox(height: 16),
              FilledButton(
                key: const Key('catalog-empty-add'),
                onPressed: onAddProduct,
                child: const Text('Tambah Produk'),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _CatalogFilterChips extends StatelessWidget {
  const _CatalogFilterChips({
    required this.stockFilter,
    required this.lowStockCount,
    required this.selectedCategory,
    required this.hasCategories,
    required this.onStockFilterChanged,
    required this.onCategoryTap,
  });

  final ProductStockFilter stockFilter;
  final int lowStockCount;
  final String? selectedCategory;
  final bool hasCategories;
  final ValueChanged<ProductStockFilter> onStockFilterChanged;
  final VoidCallback onCategoryTap;

  /// Bersama `MaterialTapTargetSize.padded` (48dp) menghasilkan area sentuh tepat [kMinTouchTarget].
  static const _chipDensity = VisualDensity(horizontal: -2, vertical: -1);

  @override
  Widget build(BuildContext context) {
    Widget stockChip(Key key, String label, ProductStockFilter value) {
      final selected = stockFilter == value;
      return ChoiceChip(
        key: key,
        label: Text(label),
        selected: selected,
        showCheckmark: false,
        materialTapTargetSize: MaterialTapTargetSize.padded,
        visualDensity: _chipDensity,
        padding: const EdgeInsets.symmetric(horizontal: 6),
        selectedColor: AppColors.primaryDark,
        backgroundColor: AppColors.white,
        side: BorderSide(color: selected ? AppColors.primaryDark : AppColors.lineStrong),
        shape: const StadiumBorder(),
        labelStyle: TextStyle(
          fontSize: 11.5,
          fontWeight: selected ? FontWeight.w700 : FontWeight.w600,
          color: selected ? AppColors.white : AppColors.inkSoft,
        ),
        onSelected: (_) => onStockFilterChanged(value),
      );
    }

    final catActive = selectedCategory != null;
    return Wrap(
      spacing: 6,
      children: [
        stockChip(const Key('catalog-stock-all'), 'Semua', ProductStockFilter.all),
        stockChip(const Key('catalog-stock-in'), 'Tersedia', ProductStockFilter.inStock),
        if (lowStockCount > 0 || stockFilter == ProductStockFilter.lowStock)
          stockChip(
            const Key('catalog-stock-low'),
            lowStockCount > 0 ? 'Menipis ($lowStockCount)' : 'Menipis',
            ProductStockFilter.lowStock,
          ),
        stockChip(const Key('catalog-stock-out'), 'Habis', ProductStockFilter.outOfStock),
        if (hasCategories)
          ActionChip(
            key: const Key('catalog-category-filter'),
            materialTapTargetSize: MaterialTapTargetSize.padded,
            visualDensity: _chipDensity,
            padding: const EdgeInsets.symmetric(horizontal: 6),
            avatar: Icon(Icons.label_outline, size: 13, color: catActive ? AppColors.white : AppColors.inkSoft),
            label: Text(selectedCategory ?? 'Kategori'),
            onPressed: onCategoryTap,
            backgroundColor: catActive ? AppColors.primaryDark : AppColors.white,
            side: BorderSide(color: catActive ? AppColors.primaryDark : AppColors.lineStrong),
            shape: const StadiumBorder(),
            labelStyle: TextStyle(
              fontSize: 11.5,
              fontWeight: catActive ? FontWeight.w700 : FontWeight.w600,
              color: catActive ? AppColors.white : AppColors.inkSoft,
            ),
          ),
      ],
    );
  }
}

class _EmptyFilterResult extends StatelessWidget {
  const _EmptyFilterResult({required this.onReset});

  final VoidCallback onReset;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: Column(
          key: const Key('catalog-filter-empty'),
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.filter_alt_off_outlined, size: 38, color: AppColors.subtle),
            const SizedBox(height: 12),
            const Text(
              'Tidak ada produk yang cocok dengan filter',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: AppColors.ink),
            ),
            const SizedBox(height: 10),
            TextButton(key: const Key('catalog-filter-reset'), onPressed: onReset, child: const Text('Reset Filter')),
          ],
        ),
      ),
    );
  }
}

class _EmptySearchResult extends StatelessWidget {
  const _EmptySearchResult({required this.query, required this.onReset});

  final String query;
  final VoidCallback onReset;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: Column(
          key: const Key('catalog-search-empty'),
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.search_off, size: 40, color: AppColors.subtle),
            const SizedBox(height: 12),
            Text(
              'Produk "$query" tidak ditemukan',
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: AppColors.ink),
            ),
            const SizedBox(height: 6),
            const Text(
              'Coba kata kunci nama barang atau kode barcode lain.',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 13, color: AppColors.muted),
            ),
            const SizedBox(height: 12),
            TextButton(
              key: const Key('catalog-search-reset'),
              onPressed: onReset,
              child: const Text('Reset Pencarian'),
            ),
          ],
        ),
      ),
    );
  }
}
