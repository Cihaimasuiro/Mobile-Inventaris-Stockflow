import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:stokflow/core/di/providers.dart';
import 'package:stokflow/core/errors/error_messages.dart';
import 'package:stokflow/core/router/app_router.dart';
import 'package:stokflow/core/theme/app_colors.dart';
import 'package:stokflow/core/theme/app_theme.dart';
import 'package:stokflow/domain/entities/auth_session.dart';
import 'package:stokflow/domain/entities/product.dart';
import 'package:stokflow/domain/entities/sync_summary.dart';
import 'package:stokflow/presentation/auth/logout_flow.dart';
import 'package:stokflow/presentation/catalog/catalog_providers.dart';
import 'package:stokflow/presentation/catalog/product_tile.dart';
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

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  void _clearSearch() {
    _searchController.clear();
    setState(() => _query = '');
  }

  @override
  Widget build(BuildContext context) {
    final session = ref.watch(sessionProvider).value;
    final syncSummary = ref.watch(syncSummaryProvider).value;
    final allProducts = ref.watch(productListProvider('')).value ?? const <Product>[];
    final filteredProducts = ref.watch(productListProvider(_query));

    final productCount = allProducts.length;
    final totalUnits = allProducts.fold<int>(0, (sum, p) => sum + p.currentStock);

    return Scaffold(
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
            onSyncTap: () => ref.read(syncRepositoryProvider).syncNow(),
            onLogoutTap: () => confirmAndLogout(context, ref),
          ),
          _QuickActionsBar(
            isSyncing: syncSummary?.isSyncing ?? false,
            onStockIn: () => context.push('${AppRoutes.newTransaction}?type=STOCK_IN'),
            onStockOut: () => context.push('${AppRoutes.newTransaction}?type=STOCK_OUT'),
            onAddProduct: () => context.push(AppRoutes.newProduct),
            onSync: () => ref.read(syncRepositoryProvider).syncNow(),
          ),
          const SyncStatusLine(),
          const Padding(
            padding: EdgeInsets.fromLTRB(16, 14, 16, 8),
            child: Row(
              children: [
                Expanded(
                  flex: 3,
                  child: Text(
                    'Stok Barang Terkini',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: AppColors.ink),
                  ),
                ),
                SizedBox(width: 8),
                Flexible(
                  flex: 2,
                  child: Text(
                    'Ketuk untuk detail',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.end,
                    style: TextStyle(fontSize: 12, color: AppColors.muted),
                  ),
                ),
              ],
            ),
          ),
          Expanded(
            child: filteredProducts.when(
              loading: () => const Center(child: CircularProgressIndicator()),
              error: (error, _) => Center(child: Text(messageOf(error))),
              data: (items) {
                if (items.isEmpty) {
                  return _query.trim().isEmpty
                      ? _EmptyCatalog(onAddProduct: () => context.push(AppRoutes.newProduct))
                      : _EmptySearchResult(query: _query.trim(), onReset: _clearSearch);
                }
                return ListView.separated(
                  keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
                  itemCount: items.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 8),
                  itemBuilder: (context, index) {
                    final product = items[index];
                    return ProductTile(
                      key: Key('product-${product.id}'),
                      product: product,
                      onTap: () => context.push(AppRoutes.product(product.id)),
                    );
                  },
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
    required this.onLogoutTap,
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
  final VoidCallback onLogoutTap;

  @override
  Widget build(BuildContext context) {
    final businessName = session?.businessName ?? 'Toko';
    final businessCode = session?.businessCode;
    final storeLine = businessCode == null ? businessName : '$businessName ($businessCode)';
    final pendingTotal = (syncSummary?.pendingCount ?? 0) + (syncSummary?.failedCount ?? 0);
    final isSyncing = syncSummary?.isSyncing ?? false;
    final hasFailed = (syncSummary?.failedCount ?? 0) > 0;

    final dotColor = hasFailed
        ? AppColors.error
        : pendingTotal > 0
        ? AppColors.pending
        : AppColors.primaryLine;

    return Container(
      color: AppColors.primary,
      padding: EdgeInsets.fromLTRB(16, MediaQuery.paddingOf(context).top + 12, 16, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: SizedBox(
                  height: kMinTouchTarget,
                  child: TextField(
                    key: const Key('home-search'),
                    controller: searchController,
                    onChanged: onQueryChanged,
                    textInputAction: TextInputAction.search,
                    style: const TextStyle(fontSize: 13, color: AppColors.ink),
                    decoration: InputDecoration(
                      filled: true,
                      fillColor: AppColors.white,
                      hintText: 'Cari barang di $businessName...',
                      hintStyle: const TextStyle(fontSize: 13, color: AppColors.subtle),
                      contentPadding: const EdgeInsets.symmetric(vertical: 10),
                      prefixIcon: const Icon(Icons.search, color: AppColors.muted, size: 20),
                      prefixIconConstraints: const BoxConstraints(minWidth: 40, minHeight: kMinTouchTarget),
                      suffixIcon: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (query.isNotEmpty)
                            IconButton(
                              key: const Key('home-search-clear'),
                              tooltip: 'Hapus pencarian',
                              onPressed: onClearSearch,
                              padding: EdgeInsets.zero,
                              constraints: const BoxConstraints(minWidth: kMinTouchTarget, minHeight: kMinTouchTarget),
                              icon: const Icon(Icons.close, color: AppColors.muted, size: 18),
                            ),
                          IconButton(
                            key: const Key('home-search-scan'),
                            tooltip: 'Scan barcode',
                            onPressed: onScanTap,
                            padding: EdgeInsets.zero,
                            constraints: const BoxConstraints(minWidth: kMinTouchTarget, minHeight: kMinTouchTarget),
                            icon: const Icon(Icons.qr_code_scanner, color: AppColors.primary, size: 20),
                          ),
                        ],
                      ),
                      border: OutlineInputBorder(borderRadius: BorderRadius.circular(22), borderSide: BorderSide.none),
                      enabledBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(22),
                        borderSide: BorderSide.none,
                      ),
                      focusedBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(22),
                        borderSide: BorderSide.none,
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Material(
                color: AppColors.primaryDark,
                borderRadius: BorderRadius.circular(22),
                child: InkWell(
                  key: const Key('home-sync-badge'),
                  borderRadius: BorderRadius.circular(22),
                  onTap: isSyncing ? null : onSyncTap,
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(minHeight: kMinTouchTarget, minWidth: kMinTouchTarget),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (isSyncing)
                            const SizedBox(
                              width: 12,
                              height: 12,
                              child: CircularProgressIndicator(strokeWidth: 2, color: AppColors.white),
                            )
                          else
                            Container(
                              width: 8,
                              height: 8,
                              decoration: BoxDecoration(color: dotColor, shape: BoxShape.circle),
                            ),
                          const SizedBox(width: 6),
                          Text(
                            pendingTotal > 0 ? '$pendingTotal Sync' : 'Synced',
                            style: const TextStyle(color: AppColors.white, fontSize: 12, fontWeight: FontWeight.w700),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      storeLine,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(color: AppColors.primaryTint, fontSize: 12, fontWeight: FontWeight.w600),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '$productCount Produk • $totalUnits Total Unit',
                      style: const TextStyle(color: AppColors.white, fontSize: 16, fontWeight: FontWeight.w800),
                    ),
                  ],
                ),
              ),
              IconButton(
                key: const Key('home-logout'),
                tooltip: 'Keluar',
                onPressed: onLogoutTap,
                constraints: const BoxConstraints(minWidth: kMinTouchTarget, minHeight: kMinTouchTarget),
                icon: const Icon(Icons.logout, color: AppColors.white, size: 20),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _QuickActionsBar extends StatelessWidget {
  const _QuickActionsBar({
    required this.isSyncing,
    required this.onStockIn,
    required this.onStockOut,
    required this.onAddProduct,
    required this.onSync,
  });

  final bool isSyncing;
  final VoidCallback onStockIn;
  final VoidCallback onStockOut;
  final VoidCallback onAddProduct;
  final VoidCallback onSync;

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
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
        child: Material(
          color: AppColors.white,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
            side: const BorderSide(color: AppColors.line),
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
            child: Row(
              children: [
                Expanded(
                  child: _QuickActionButton(
                    key: const Key('quick-stock-in'),
                    icon: Icons.arrow_downward,
                    color: AppColors.primary,
                    label: 'Masuk',
                    onTap: onStockIn,
                  ),
                ),
                Expanded(
                  child: _QuickActionButton(
                    key: const Key('quick-stock-out'),
                    icon: Icons.arrow_upward,
                    color: AppColors.out,
                    label: 'Keluar',
                    onTap: onStockOut,
                  ),
                ),
                Expanded(
                  child: _QuickActionButton(
                    key: const Key('quick-add-product'),
                    icon: Icons.add,
                    color: const Color(0xFF0284C7),
                    label: 'Produk+',
                    onTap: onAddProduct,
                  ),
                ),
                Expanded(
                  child: _QuickActionButton(
                    key: const Key('quick-sync'),
                    icon: Icons.sync,
                    color: const Color(0xFF7C3AED),
                    label: 'Sync',
                    loading: isSyncing,
                    onTap: isSyncing ? null : onSync,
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

class _QuickActionButton extends StatelessWidget {
  const _QuickActionButton({
    required this.icon,
    required this.color,
    required this.label,
    required this.onTap,
    this.loading = false,
    super.key,
  });

  final IconData icon;
  final Color color;
  final String label;
  final VoidCallback? onTap;
  final bool loading;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      borderRadius: BorderRadius.circular(kRadius),
      onTap: onTap,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: kMinTouchTarget, minWidth: kMinTouchTarget),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 40,
                height: 40,
                alignment: Alignment.center,
                decoration: BoxDecoration(color: color, shape: BoxShape.circle),
                child: loading
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2, color: AppColors.white),
                      )
                    : Icon(icon, color: AppColors.white, size: 20),
              ),
              const SizedBox(height: 6),
              Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: AppColors.inkSoft),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _EmptyCatalog extends StatelessWidget {
  const _EmptyCatalog({required this.onAddProduct});

  final VoidCallback onAddProduct;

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
            const Text(
              'Tambahkan produk pertama untuk mulai mencatat stok masuk dan keluar.',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 13, color: AppColors.muted),
            ),
            const SizedBox(height: 16),
            FilledButton(
              key: const Key('catalog-empty-add'),
              onPressed: onAddProduct,
              child: const Text('Tambah Produk'),
            ),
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
