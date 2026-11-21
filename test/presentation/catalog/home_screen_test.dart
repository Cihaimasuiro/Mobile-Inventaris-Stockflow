import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:stokflow/core/di/providers.dart';
import 'package:stokflow/core/router/app_router.dart';
import 'package:stokflow/core/theme/app_theme.dart';
import 'package:stokflow/dev/fakes/demo_seed.dart';
import 'package:stokflow/dev/fakes/fake_backend.dart';
import 'package:stokflow/dev/fakes/in_memory_auth_repository.dart';
import 'package:stokflow/dev/fakes/in_memory_product_repository.dart';
import 'package:stokflow/dev/fakes/in_memory_sync_repository.dart';
import 'package:stokflow/dev/fakes/in_memory_transaction_repository.dart';
import 'package:stokflow/presentation/catalog/home_screen.dart';
import 'package:stokflow/presentation/catalog/product_tile.dart';

class _HomeHarness {
  _HomeHarness(this.backend, this.lastLocation);

  final FakeBackend backend;
  final ValueNotifier<String> lastLocation;
}

Future<_HomeHarness> _pumpHome(WidgetTester tester, {bool seeded = true}) async {
  tester.view
    ..physicalSize = const Size(1170, 2532)
    ..devicePixelRatio = 3;
  addTearDown(tester.view.reset);

  final backend = FakeBackend();
  if (seeded) {
    await seedDemoData(backend);
  } else {
    backend.session = kDemoSession;
  }

  final lastLocation = ValueNotifier<String>(AppRoutes.home);
  addTearDown(lastLocation.dispose);

  Widget stubRoute(String label, GoRouterState state) {
    final uri = state.uri.toString();
    lastLocation.value = uri;
    return Scaffold(body: Center(child: Text('$label:$uri')));
  }

  final router = GoRouter(
    initialLocation: AppRoutes.home,
    routes: [
      GoRoute(path: AppRoutes.home, builder: (_, _) => const HomeScreen()),
      GoRoute(path: AppRoutes.scan, builder: (_, state) => stubRoute('SCAN', state)),
      GoRoute(path: AppRoutes.newProduct, builder: (_, state) => stubRoute('NEW_PRODUCT', state)),
      GoRoute(path: '/products/:id', builder: (_, state) => stubRoute('PRODUCT_DETAIL', state)),
      GoRoute(path: AppRoutes.newTransaction, builder: (_, state) => stubRoute('NEW_TX', state)),
    ],
  );
  addTearDown(router.dispose);

  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        authRepositoryProvider.overrideWithValue(InMemoryAuthRepository(backend)),
        productRepositoryProvider.overrideWithValue(InMemoryProductRepository(backend, backend.requireSession)),
        transactionRepositoryProvider.overrideWithValue(InMemoryTransactionRepository(backend, backend.requireSession)),
        syncRepositoryProvider.overrideWithValue(InMemorySyncRepository(backend, backend.requireSession)),
      ],
      child: MaterialApp.router(theme: buildAppTheme(), routerConfig: router),
    ),
  );
  await tester.pumpAndSettle();
  return _HomeHarness(backend, lastLocation);
}

void main() {
  testWidgets('menampilkan header toko, ringkasan produk & total unit, dan hanya produk aktif', (tester) async {
    await _pumpHome(tester);

    expect(find.text('Toko Maju Jaya (TMJ01)'), findsOneWidget);
    // 5 produk aktif: kopi(32) + minyak(55) + beras(16) + gula(28) + mie(1) = 132 unit.
    expect(find.text('5 Produk • 132 Total Unit'), findsOneWidget);
    expect(find.text('Stok Barang Terkini'), findsOneWidget);
    expect(find.text('Ketuk untuk detail'), findsOneWidget);
    expect(find.text('2 Sync'), findsOneWidget);

    expect(find.byType(ProductTile), findsNWidgets(5));
    expect(find.text('Kopi Susu Gula Aren 250ml'), findsOneWidget);
    expect(find.text('8992753123456'), findsOneWidget);
    expect(find.text('32 pcs'), findsOneWidget);
    expect(find.text('Rp15.000'), findsOneWidget);
    // Produk ARCHIVED (Teh Botol Lama) tidak boleh muncul di katalog.
    expect(find.text('Teh Botol Lama'), findsNothing);
  });

  testWidgets('pencarian lokal instan case-insensitive berdasarkan nama dan barcode', (tester) async {
    await _pumpHome(tester);

    // Cari berdasarkan nama (huruf besar/kecil campuran).
    await tester.enterText(find.byKey(const Key('home-search')), 'kOpI');
    await tester.pumpAndSettle();

    expect(find.byType(ProductTile), findsOneWidget);
    expect(find.text('Kopi Susu Gula Aren 250ml'), findsOneWidget);
    expect(find.byKey(const Key('home-search-clear')), findsOneWidget);
    // Ringkasan toko tetap menghitung seluruh produk aktif.
    expect(find.text('5 Produk • 132 Total Unit'), findsOneWidget);

    // Cari berdasarkan barcode.
    await tester.enterText(find.byKey(const Key('home-search')), '8999999000028');
    await tester.pumpAndSettle();

    expect(find.byType(ProductTile), findsOneWidget);
    expect(find.text('Beras Pandan Wangi 5kg'), findsOneWidget);

    // Tidak ada hasil -> empty search state.
    await tester.enterText(find.byKey(const Key('home-search')), 'tidak-ada-xyz');
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('catalog-search-empty')), findsOneWidget);
    expect(find.byType(ProductTile), findsNothing);

    // Hapus pencarian -> semua produk aktif tampil lagi.
    await tester.tap(find.byKey(const Key('home-search-clear')));
    await tester.pumpAndSettle();

    expect(find.byType(ProductTile), findsNWidgets(5));
  });

  testWidgets('aksi cepat dan kartu produk menavigasi ke route yang benar', (tester) async {
    final h = await _pumpHome(tester);

    await tester.tap(find.byKey(const Key('quick-stock-in')));
    await tester.pumpAndSettle();
    expect(h.lastLocation.value, '${AppRoutes.newTransaction}?type=STOCK_IN');

    // Kembali ke home.
    Navigator.of(tester.element(find.byType(Scaffold))).pop();
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('quick-stock-out')));
    await tester.pumpAndSettle();
    expect(h.lastLocation.value, '${AppRoutes.newTransaction}?type=STOCK_OUT');

    Navigator.of(tester.element(find.byType(Scaffold))).pop();
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('quick-add-product')));
    await tester.pumpAndSettle();
    expect(h.lastLocation.value, AppRoutes.newProduct);

    Navigator.of(tester.element(find.byType(Scaffold))).pop();
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('home-search-scan')));
    await tester.pumpAndSettle();
    expect(h.lastLocation.value, AppRoutes.scan);

    Navigator.of(tester.element(find.byType(Scaffold))).pop();
    await tester.pumpAndSettle();

    final firstActive = h.backend.products.firstWhere((p) => p.isActive);
    await tester.tap(find.byKey(Key('product-${firstActive.id}')));
    await tester.pumpAndSettle();
    expect(h.lastLocation.value, AppRoutes.product(firstActive.id));
  });

  testWidgets('badge sync dan tombol cepat Sync memicu sinkronisasi', (tester) async {
    await _pumpHome(tester);

    expect(find.text('2 Sync'), findsOneWidget);
    expect(find.byKey(const Key('sync-status-line')), findsOneWidget);

    // Tap quick-sync mengirim yang PENDING, FAILED tetap 1.
    await tester.tap(find.byKey(const Key('quick-sync')));
    await tester.pumpAndSettle();
    expect(find.text('1 Sync'), findsOneWidget);

    // Tap Coba lagi di SyncStatusLine mengirim ulang yang FAILED hingga semua tersinkron.
    await tester.tap(find.byKey(const Key('sync-retry')));
    await tester.pumpAndSettle();
    expect(find.text('Synced'), findsOneWidget);
    expect(find.byKey(const Key('sync-status-line')), findsNothing);
  });

  testWidgets('tombol logout memunculkan peringatan saat ada data belum tersinkron', (tester) async {
    await _pumpHome(tester);

    await tester.tap(find.byKey(const Key('home-logout')));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('logout-warning')), findsOneWidget);
    await tester.tap(find.byKey(const Key('logout-cancel')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('logout-warning')), findsNothing);
  });

  testWidgets('katalog kosong menampilkan state kosong dengan tombol tambah produk', (tester) async {
    final h = await _pumpHome(tester, seeded: false);

    expect(find.text('0 Produk • 0 Total Unit'), findsOneWidget);
    expect(find.text('Synced'), findsOneWidget);
    expect(find.byKey(const Key('catalog-empty')), findsOneWidget);
    expect(find.byType(ProductTile), findsNothing);

    await tester.tap(find.byKey(const Key('catalog-empty-add')));
    await tester.pumpAndSettle();
    expect(h.lastLocation.value, AppRoutes.newProduct);
  });
}
