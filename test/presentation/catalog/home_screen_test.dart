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
import 'package:stokflow/domain/entities/sync_summary.dart';
import 'package:stokflow/domain/repositories/sync_repository.dart';
import 'package:stokflow/presentation/catalog/home_screen.dart';
import 'package:stokflow/presentation/catalog/product_tile.dart';

class _StubSyncRepo implements SyncRepository {
  _StubSyncRepo(this.summary);

  final SyncSummary summary;
  int syncCalls = 0;

  @override
  Stream<SyncSummary> watchSummary() => Stream.value(summary);

  @override
  Future<void> syncNow() async {
    syncCalls++;
  }

  @override
  Future<void> retryFailed() async {}
}

class _HomeHarness {
  _HomeHarness(this.backend, this.syncRepo, this.lastLocation);

  final FakeBackend backend;
  final InMemorySyncRepository syncRepo;
  final ValueNotifier<String> lastLocation;
}

Future<_HomeHarness> _pumpHome(
  WidgetTester tester, {
  bool seeded = true,
  Size physicalSize = const Size(1170, 2532),
  double devicePixelRatio = 3,
  SyncRepository? syncOverride,
}) async {
  tester.view
    ..physicalSize = physicalSize
    ..devicePixelRatio = devicePixelRatio;
  addTearDown(tester.view.reset);

  final backend = FakeBackend();
  if (seeded) {
    await seedDemoData(backend);
  } else {
    backend.session = kDemoSession;
  }

  final syncRepo = InMemorySyncRepository(backend, backend.requireSession);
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
      GoRoute(path: AppRoutes.profile, builder: (_, state) => stubRoute('PROFILE', state)),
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
        syncRepositoryProvider.overrideWithValue(syncOverride ?? syncRepo),
      ],
      child: MaterialApp.router(theme: buildAppTheme(), routerConfig: router),
    ),
  );
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 50));
  return _HomeHarness(backend, syncRepo, lastLocation);
}

void main() {
  testWidgets('menampilkan header toko, ringkasan produk & total unit, dan hanya produk aktif', (tester) async {
    await _pumpHome(tester);

    expect(find.text('Toko Maju Jaya'), findsOneWidget);
    // 5 produk aktif: kopi(32) + minyak(55) + beras(16) + gula(28) + mie(1) = 132 unit.
    expect(find.text('TMJ01 · 5 Produk · 132 Unit'), findsOneWidget);
    expect(find.text('Katalog Stok'), findsOneWidget);
    expect(find.text('2 Sync'), findsOneWidget);
    expect(find.byKey(const Key('home-profile-avatar')), findsOneWidget);
    expect(find.text('BS'), findsOneWidget);

    expect(find.byType(ProductTile), findsNWidgets(5));
    expect(find.text('Kopi Susu Gula Aren 250ml'), findsOneWidget);
    expect(find.text('Rp 15.000 · 8992753123456 · Minuman'), findsOneWidget);
    expect(find.text('32'), findsOneWidget);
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
    expect(find.text('TMJ01 · 5 Produk · 132 Unit'), findsOneWidget);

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

  testWidgets('badge sync memicu sinkronisasi dan SyncStatusLine mencoba ulang data gagal', (tester) async {
    await _pumpHome(tester);

    expect(find.text('2 Sync'), findsOneWidget);
    expect(find.byKey(const Key('sync-status-line')), findsOneWidget);

    // Tap home-sync-badge mengirim yang PENDING, FAILED tetap 1.
    await tester.tap(find.byKey(const Key('home-sync-badge')));
    await tester.pumpAndSettle();
    expect(find.text('1 Sync'), findsOneWidget);

    // Tap Coba lagi di SyncStatusLine mengirim ulang yang FAILED hingga semua tersinkron.
    await tester.tap(find.byKey(const Key('sync-retry')));
    await tester.pumpAndSettle();
    expect(find.text('Tersinkron'), findsOneWidget);
    expect(find.byKey(const Key('sync-status-line')), findsNothing);
  });

  for (final width in [320.0, 384.0]) {
    testWidgets('filter katalog mudah disentuh (>= 44dp) dan terbaca pada lebar ${width.toInt()}dp', (tester) async {
      await _pumpHome(tester, physicalSize: Size(width, 800), devicePixelRatio: 1);

      for (final key in ['catalog-stock-all', 'catalog-stock-in', 'catalog-stock-out', 'catalog-category-filter']) {
        final size = tester.getSize(find.byKey(Key(key)));
        expect(size.height, greaterThanOrEqualTo(kMinTouchTarget), reason: key);
        expect(size.width, greaterThanOrEqualTo(kMinTouchTarget), reason: key);
      }
      final selected = tester.widget<ChoiceChip>(find.byKey(const Key('catalog-stock-all'))).selectedColor!;
      expect(1.05 / (selected.computeLuminance() + 0.05), greaterThanOrEqualTo(4.5));
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('badge menampilkan Offline (bukan Tersinkron) ketika perangkat offline', (tester) async {
    final h = await _pumpHome(tester, seeded: false);
    expect(find.text('Tersinkron'), findsOneWidget);

    h.syncRepo.isOffline = true;
    await tester.pumpAndSettle();

    expect(find.text('Offline'), findsOneWidget);
    expect(find.text('Tersinkron'), findsNothing);
    expect(find.text('Offline. Data tetap tersimpan di HP.'), findsOneWidget);
  });

  testWidgets('initialPullDone false dan katalog kosong menampilkan state sinkronisasi awal', (tester) async {
    final syncingRepo = _StubSyncRepo(const SyncSummary(isSyncing: true, initialPullDone: false));
    await _pumpHome(tester, seeded: false, syncOverride: syncingRepo);

    expect(find.byKey(const Key('catalog-initial-pull')), findsOneWidget);
    expect(find.text('Menyelaraskan data toko...'), findsOneWidget);
    expect(find.byKey(const Key('catalog-empty')), findsNothing);

    final idleRepo = _StubSyncRepo(const SyncSummary(isSyncing: false, initialPullDone: false));
    await _pumpHome(tester, seeded: false, syncOverride: idleRepo);

    expect(find.byKey(const Key('catalog-initial-pull')), findsOneWidget);
    expect(find.text('Data toko belum tersinkron'), findsOneWidget);
    expect(find.byKey(const Key('catalog-empty')), findsNothing);

    await tester.tap(find.byKey(const Key('catalog-initial-pull-retry')));
    await tester.pump();
    expect(idleRepo.syncCalls, 1);
  });

  testWidgets('avatar pemilik di header membuka layar profil (logout dipindah ke Profil Bisnis)', (tester) async {
    final h = await _pumpHome(tester);

    expect(find.byKey(const Key('home-logout')), findsNothing);
    final avatar = find.byKey(const Key('home-profile-avatar'));
    expect(avatar, findsOneWidget);
    expect(tester.getSize(avatar).height, greaterThanOrEqualTo(kMinTouchTarget));

    await tester.tap(avatar);
    await tester.pumpAndSettle();

    expect(h.lastLocation.value, AppRoutes.profile);
  });

  testWidgets('katalog kosong menampilkan state kosong dengan tombol tambah produk', (tester) async {
    final h = await _pumpHome(tester, seeded: false);

    expect(find.text('TMJ01 · 0 Produk · 0 Unit'), findsOneWidget);
    expect(find.text('Tersinkron'), findsOneWidget);
    expect(find.byKey(const Key('catalog-empty')), findsOneWidget);
    expect(find.byType(ProductTile), findsNothing);

    await tester.tap(find.byKey(const Key('catalog-empty-add')));
    await tester.pumpAndSettle();
    expect(h.lastLocation.value, AppRoutes.newProduct);
  });

  testWidgets('toggle Arsip menampilkan dan menyembunyikan produk arsip tanpa mengubah ringkasan aktif', (
    tester,
  ) async {
    final h = await _pumpHome(tester);
    final archived = h.backend.products.firstWhere((p) => !p.isActive);

    expect(find.byType(ProductTile), findsNWidgets(5));
    expect(find.text('Teh Botol Lama'), findsNothing);
    expect(find.byKey(Key('product-archived-badge-${archived.id}')), findsNothing);
    expect(find.text('TMJ01 · 5 Produk · 132 Unit'), findsOneWidget);

    final toggle = find.byKey(const Key('home-toggle-archived'));
    expect(tester.getSize(toggle).height, greaterThanOrEqualTo(kMinTouchTarget));

    // Nyalakan filter Arsip -> Teh Botol Lama tampil dengan lencana ARSIP, ringkasan aktif tetap 5 / 132.
    await tester.tap(toggle);
    await tester.pumpAndSettle();

    expect(find.byType(ProductTile), findsNWidgets(6));
    expect(find.text('Teh Botol Lama'), findsOneWidget);
    expect(find.byKey(Key('product-archived-badge-${archived.id}')), findsOneWidget);
    expect(find.text('ARSIP'), findsOneWidget);
    expect(find.text('TMJ01 · 5 Produk · 132 Unit'), findsOneWidget);

    // Mengetuk produk arsip tetap membuka layar detail produk (Layar 07).
    await tester.scrollUntilVisible(
      find.byKey(Key('product-${archived.id}')),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(find.byKey(Key('product-${archived.id}')));
    await tester.pumpAndSettle();
    expect(h.lastLocation.value, AppRoutes.product(archived.id));

    Navigator.of(tester.element(find.byType(Scaffold))).pop();
    await tester.pumpAndSettle();

    // Matikan filter Arsip -> Teh Botol Lama disembunyikan lagi.
    await tester.tap(toggle);
    await tester.pumpAndSettle();

    expect(find.byType(ProductTile), findsNWidgets(5));
    expect(find.text('Teh Botol Lama'), findsNothing);
    expect(find.byKey(Key('product-archived-badge-${archived.id}')), findsNothing);
  });

  testWidgets('mengetuk identitas toko membuka layar profil', (tester) async {
    final h = await _pumpHome(tester);

    final profileTrigger = find.byKey(const Key('home-profile'));
    expect(profileTrigger, findsOneWidget);
    expect(tester.getSize(profileTrigger).height, greaterThanOrEqualTo(kMinTouchTarget));

    await tester.tap(profileTrigger);
    await tester.pumpAndSettle();

    expect(h.lastLocation.value, AppRoutes.profile);
  });

  testWidgets('tidak overflow pada ukuran sempit 320x568 dan standar 390x844', (tester) async {
    await _pumpHome(tester, physicalSize: const Size(320, 568), devicePixelRatio: 1);
    expect(tester.takeException(), isNull);

    await tester.tap(find.byKey(const Key('home-toggle-archived')));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);

    await tester.enterText(find.byKey(const Key('home-search')), 'Kopi Susu');
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);

    await _pumpHome(tester, physicalSize: const Size(390, 844), devicePixelRatio: 1);
    expect(tester.takeException(), isNull);
  });
}
