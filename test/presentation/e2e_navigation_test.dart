import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:stokflow/app.dart';
import 'package:stokflow/core/di/providers.dart';
import 'package:stokflow/core/router/app_router.dart';
import 'package:stokflow/dev/fakes/demo_seed.dart';
import 'package:stokflow/dev/fakes/fake_backend.dart';
import 'package:stokflow/dev/fakes/in_memory_auth_repository.dart';
import 'package:stokflow/dev/fakes/in_memory_product_repository.dart';
import 'package:stokflow/dev/fakes/in_memory_sync_repository.dart';
import 'package:stokflow/dev/fakes/in_memory_transaction_repository.dart';
import 'package:stokflow/domain/entities/enums.dart';
import 'package:stokflow/domain/entities/inputs.dart';
import 'package:stokflow/presentation/auth/auth_screen.dart';
import 'package:stokflow/presentation/catalog/add_product_screen.dart';
import 'package:stokflow/presentation/catalog/home_screen.dart';
import 'package:stokflow/presentation/catalog/product_detail_screen.dart';
import 'package:stokflow/presentation/history/history_screen.dart';
import 'package:stokflow/presentation/history/transaction_detail_screen.dart';
import 'package:stokflow/presentation/profile/profile_screen.dart';
import 'package:stokflow/presentation/scanner/scanner_screen.dart';
import 'package:stokflow/presentation/transactions/transaction_cart_screen.dart';

class _E2eHarness {
  _E2eHarness({required this.tester, required this.backend, required this.productRepo, required this.emitBarcode});

  final WidgetTester tester;
  final FakeBackend backend;
  final InMemoryProductRepository productRepo;
  final void Function(String code) emitBarcode;

  GoRouter get router => ProviderScope.containerOf(tester.element(find.byType(StokflowApp))).read(routerProvider);

  Future<void> openHistory() async {
    await tester.tap(find.byKey(const Key('nav-history')));
    await tester.pumpAndSettle();
  }
}

Future<_E2eHarness> _pumpE2eApp(WidgetTester tester, {bool seeded = true, bool loggedIn = true}) async {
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
  if (!loggedIn) backend.session = null;

  final authRepo = InMemoryAuthRepository(backend);
  final productRepo = InMemoryProductRepository(backend, backend.requireSession);
  final transactionRepo = InMemoryTransactionRepository(backend, backend.requireSession);
  final syncRepo = InMemorySyncRepository(backend, backend.requireSession);

  void Function(String code)? onDetectCode;

  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        authRepositoryProvider.overrideWithValue(authRepo),
        productRepositoryProvider.overrideWithValue(productRepo),
        transactionRepositoryProvider.overrideWithValue(transactionRepo),
        syncRepositoryProvider.overrideWithValue(syncRepo),
        scannerViewBuilderProvider.overrideWithValue((_, detect) {
          onDetectCode = detect;
          return const ColoredBox(color: Color(0xFF0F172A));
        }),
      ],
      child: const StokflowApp(),
    ),
  );
  await tester.pumpAndSettle();

  return _E2eHarness(
    tester: tester,
    backend: backend,
    productRepo: productRepo,
    emitBarcode: (code) =>
        (onDetectCode ?? (throw StateError('ScannerScreen belum aktif saat emitBarcode dipanggil'))).call(code),
  );
}

void main() {
  testWidgets('Journey A: Auth -> Home -> Add Product -> Detail/Edit -> Archive pada router asli', (tester) async {
    final h = await _pumpE2eApp(tester, seeded: false, loggedIn: false);

    // 1. Belum login -> auth guard mengarahkan ke AuthScreen (Layar 01).
    expect(find.byType(AuthScreen), findsOneWidget);
    expect(find.byType(HomeScreen), findsNothing);

    await tester.enterText(find.byKey(const Key('auth-identifier')), 'owner@toko.id');
    await tester.enterText(find.byKey(const Key('auth-password')), 'rahasia123');
    await tester.tap(find.byKey(const Key('auth-submit')));
    await tester.pumpAndSettle();

    // 2. Mendarat di HomeScreen (Layar 02).
    expect(find.byType(HomeScreen), findsOneWidget);
    expect(find.text('Toko Maju Jaya'), findsOneWidget);
    expect(find.text('TMJ01 · 0 Produk · 0 Unit'), findsOneWidget);

    // 3. Buka Tambah Produk (Layar 03) lewat aksi cepat.
    await tester.tap(find.byKey(const Key('quick-add-product')));
    await tester.pumpAndSettle();
    expect(find.byType(AddProductScreen), findsOneWidget);

    await tester.enterText(find.byKey(const Key('product-barcode')), '8991234567890');
    await tester.enterText(find.byKey(const Key('product-name')), 'Teh Melati 500ml');
    await tester.enterText(find.byKey(const Key('product-initial-stock')), '15');
    await tester.enterText(find.byKey(const Key('product-cost-price')), '8000');
    await tester.enterText(find.byKey(const Key('product-selling-price')), '12000');
    await tester.tap(find.byKey(const Key('product-save')));
    await tester.pumpAndSettle();

    // 4. Kembali ke HomeScreen dan produk baru tampil dengan stok & harga sesuai.
    expect(find.byType(HomeScreen), findsOneWidget);
    expect(find.text('Teh Melati 500ml'), findsOneWidget);
    expect(find.text('15'), findsOneWidget);
    expect(find.text('Rp 12.000 · 8991234567890'), findsOneWidget);

    final created = h.backend.products.singleWhere((p) => p.name == 'Teh Melati 500ml');

    // 5. Ketuk produk -> buka ProductDetailScreen (Layar 07) lalu ubah nama & harga jual.
    await tester.tap(find.byKey(Key('product-${created.id}')));
    await tester.pumpAndSettle();
    expect(find.byType(ProductDetailScreen), findsOneWidget);
    expect(tester.widget<Text>(find.byKey(const Key('product-current-stock'))).data, '15');

    await tester.enterText(find.byKey(const Key('product-name')), 'Teh Melati Premium 500ml');
    await tester.enterText(find.byKey(const Key('product-selling-price')), '14000');
    await tester.ensureVisible(find.byKey(const Key('product-update')));
    await tester.tap(find.byKey(const Key('product-update')));
    await tester.pumpAndSettle();

    // 6. Kembali ke HomeScreen: nama & harga terbarui, currentStock tetap 15.
    expect(find.byType(HomeScreen), findsOneWidget);
    expect(find.text('Teh Melati Premium 500ml'), findsOneWidget);
    expect(find.text('Rp 14.000 · 8991234567890'), findsOneWidget);
    expect(find.text('15'), findsOneWidget);
    expect(h.backend.findProduct(kDemoSession.businessId, created.id)!.currentStock, 15);

    // 7. Buka detail lagi, pastikan stok masih 15, lalu arsipkan produk.
    await tester.tap(find.byKey(Key('product-${created.id}')));
    await tester.pumpAndSettle();
    expect(find.byType(ProductDetailScreen), findsOneWidget);
    expect(tester.widget<Text>(find.byKey(const Key('product-current-stock'))).data, '15');

    await tester.ensureVisible(find.byKey(const Key('product-archive')));
    await tester.tap(find.byKey(const Key('product-archive')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('archive-confirm-dialog')), findsOneWidget);

    await tester.tap(find.byKey(const Key('archive-confirm-yes')));
    await tester.pumpAndSettle();

    // 8. Produk tersembunyi dari daftar aktif HomeScreen namun tetap tersimpan sebagai ARCHIVED.
    expect(find.byType(HomeScreen), findsOneWidget);
    expect(find.byKey(Key('product-${created.id}')), findsNothing);
    expect(find.text('Teh Melati Premium 500ml'), findsNothing);
    expect(h.backend.findProduct(kDemoSession.businessId, created.id)!.status, ProductStatus.archived);
  });

  testWidgets('Journey B: Scanner -> Cart -> Transaction Detail -> History, dan barcode baru -> AddProduct prefill', (
    tester,
  ) async {
    final h = await _pumpE2eApp(tester);
    final kopi = h.backend.products.firstWhere((p) => p.skuBarcode == '8992753123456');
    final stockBefore = kopi.currentStock;
    final previousLatestTxId = h.backend.transactions.last.id;

    // 1. Buka Scanner (Layar 04) lewat tombol tengah navigasi bawah.
    await tester.tap(find.byKey(const Key('nav-scan')));
    await tester.pumpAndSettle();
    expect(find.byType(ScannerScreen), findsOneWidget);

    // 2. Simulasikan scan barcode dikenal -> kartu ditemukan -> masuk keranjang transaksi (?productId=).
    h.emitBarcode('8992753123456');
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('scanner-found-card')), findsOneWidget);
    expect(find.text('Ditemukan · 8992753123456'), findsOneWidget);

    await tester.tap(find.byKey(const Key('scanner-add-to-cart')));
    await tester.pumpAndSettle();
    expect(find.byType(TransactionCartScreen), findsOneWidget);
    expect(find.byKey(Key('cart-item-${kopi.id}')), findsOneWidget);
    expect(find.text('Simpan Barang Keluar · 1 Item'), findsOneWidget);

    // 3. Simpan STOCK_OUT -> mendarat di TransactionDetailScreen (Layar 08).
    await tester.tap(find.byKey(const Key('tx-submit')));
    await tester.pumpAndSettle();
    expect(find.byType(TransactionDetailScreen), findsOneWidget);

    final newestTx = h.backend.transactions.last;
    expect(newestTx.id, isNot(previousLatestTxId));
    expect(newestTx.number, matches(RegExp(r'^TMJ01-\d{4}-\d{6}$')));
    expect(h.backend.findProduct(kDemoSession.businessId, kopi.id)!.currentStock, stockBefore - 1);

    expect(find.text('BARANG KELUAR'), findsOneWidget);
    expect(tester.widget<Text>(find.byKey(const Key('detail-number'))).data, '#${newestTx.number}');
    expect(find.text('Menunggu'), findsOneWidget);
    expect(find.text('Menunggu sinkronisasi. Data aman di HP.'), findsOneWidget);

    // 4. Ketuk Kembali -> buka tab Riwayat (Layar 06) dan verifikasi transaksi terbaru di posisi teratas.
    await tester.ensureVisible(find.byKey(const Key('detail-back')));
    await tester.tap(find.byKey(const Key('detail-back')));
    await tester.pumpAndSettle();

    await h.openHistory();
    expect(find.byType(HistoryScreen), findsOneWidget);
    expect(find.byKey(ValueKey('tx-${newestTx.id}')), findsOneWidget);
    final newestTop = tester.getTopLeft(find.byKey(ValueKey('tx-${newestTx.id}'))).dy;
    final previousTop = tester.getTopLeft(find.byKey(ValueKey('tx-$previousLatestTxId'))).dy;
    expect(newestTop, lessThan(previousTop));

    // Biarkan SnackBar konfirmasi transaksi selesai tampil sebelum scan berikutnya.
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();

    // 5. Buka Scanner lagi -> scan barcode tidak dikenal -> Tambah Produk Baru (?barcode= prefilled).
    await tester.tap(find.byKey(const Key('nav-scan')));
    await tester.pumpAndSettle();
    expect(find.byType(ScannerScreen), findsOneWidget);

    h.emitBarcode('8990001112223');
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('scanner-not-found-card')), findsOneWidget);
    expect(find.text('Tidak ditemukan · 8990001112223'), findsOneWidget);

    await tester.tap(find.byKey(const Key('scanner-create-product')));
    await tester.pumpAndSettle();
    expect(find.byType(AddProductScreen), findsOneWidget);

    final barcodeField = tester.widget<TextField>(find.byKey(const Key('product-barcode')));
    expect(barcodeField.controller!.text, '8990001112223');
  });

  testWidgets('Journey C: Aksi cepat Masuk/Keluar membuka mode transaksi sesuai query + guard stok 0', (tester) async {
    final h = await _pumpE2eApp(tester);
    final zeroStock = await h.productRepo.create(
      const ProductInput(name: 'Air Mineral Kosong', unit: 'pcs', sellingPrice: 4000, costPrice: 2500),
      initialStock: 0,
    );
    await tester.pumpAndSettle();

    // 1. Aksi cepat Masuk -> membuka TransactionCartScreen dalam mode STOCK_IN (?type=STOCK_IN).
    await tester.tap(find.byKey(const Key('quick-stock-in')));
    await tester.pumpAndSettle();
    expect(find.byType(TransactionCartScreen), findsOneWidget);
    expect(find.text('Simpan Barang Masuk'), findsOneWidget);

    // Produk stok 0 boleh dipilih untuk transaksi masuk.
    await tester.tap(find.byKey(const Key('tx-add-item')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(Key('picker-product-${zeroStock.id}')));
    await tester.pumpAndSettle();
    expect(find.byKey(Key('cart-item-${zeroStock.id}')), findsOneWidget);
    expect(find.text('Simpan Barang Masuk · 1 Item'), findsOneWidget);

    // Kembali ke Beranda; keranjang berisi, jadi pengguna diminta memastikan dulu.
    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('cart-discard-yes')));
    await tester.pumpAndSettle();
    expect(find.byType(HomeScreen), findsOneWidget);

    // 2. Aksi cepat Keluar -> membuka TransactionCartScreen dalam mode STOCK_OUT (?type=STOCK_OUT).
    await tester.tap(find.byKey(const Key('quick-stock-out')));
    await tester.pumpAndSettle();
    expect(find.byType(TransactionCartScreen), findsOneWidget);
    expect(find.text('Simpan Barang Keluar'), findsOneWidget);

    // Produk stok 0 ditandai "Stok habis" dan ditolak saat dipilih untuk barang keluar.
    await tester.tap(find.byKey(const Key('tx-add-item')));
    await tester.pumpAndSettle();
    expect(find.text('Stok habis'), findsOneWidget);

    await tester.tap(find.byKey(Key('picker-product-${zeroStock.id}')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('picker-out-of-stock-notice')), findsOneWidget);
    expect(find.text('Stok Air Mineral Kosong kosong, tidak dapat dicatat keluar.'), findsOneWidget);

    await tester.tap(find.byKey(const Key('picker-close')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('cart-empty')), findsOneWidget);
  });

  testWidgets(
    'Journey D: Logout lewat avatar profil saat ada data belum tersinkron redirect ke AuthScreen tanpa hapus data',
    (tester) async {
      final h = await _pumpE2eApp(tester);
      final productCountBefore = h.backend.products.length;
      final txCountBefore = h.backend.transactions.length;
      expect(productCountBefore, greaterThan(0));
      expect(txCountBefore, greaterThan(0));

      await tester.tap(find.byKey(const Key('home-profile-avatar')));
      await tester.pumpAndSettle();
      expect(find.byType(ProfileScreen), findsOneWidget);

      final logoutBtn = find.byKey(const Key('profile-logout'));
      await tester.ensureVisible(logoutBtn);
      await tester.tap(logoutBtn);
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('logout-warning')), findsOneWidget);
      expect(find.textContaining('1 menunggu sinkron dan 1 gagal'), findsOneWidget);

      await tester.tap(find.byKey(const Key('logout-confirm')));
      await tester.pumpAndSettle();

      // Auth guard otomatis mengarahkan ke Layar 01 (AuthScreen), data lokal tetap utuh.
      expect(find.byType(AuthScreen), findsOneWidget);
      expect(h.backend.session, isNull);
      expect(h.backend.products.length, productCountBefore);
      expect(h.backend.transactions.length, txCountBefore);
    },
  );

  testWidgets('Journey E: HomeScreen (home-profile) -> ProfileScreen -> profile-logout -> redirect ke AuthScreen', (
    tester,
  ) async {
    final h = await _pumpE2eApp(tester);
    final productCountBefore = h.backend.products.length;
    final txCountBefore = h.backend.transactions.length;

    expect(find.byType(HomeScreen), findsOneWidget);

    await tester.tap(find.byKey(const Key('home-profile')));
    await tester.pumpAndSettle();

    expect(find.byType(ProfileScreen), findsOneWidget);
    expect(h.router.routerDelegate.currentConfiguration.last.matchedLocation, AppRoutes.profile);
    expect(find.byKey(const Key('profile-store-card')), findsOneWidget);
    expect(find.text(kDemoSession.businessName), findsOneWidget);
    expect(find.text('Kode ${kDemoSession.businessCode} · ${kDemoSession.userName} (Owner)'), findsOneWidget);
    expect(find.byKey(const Key('profile-sync-card')), findsOneWidget);
    expect(tester.widget<Text>(find.byKey(const Key('profile-pending-count'))).data, '1 data');
    expect(tester.widget<Text>(find.byKey(const Key('profile-failed-count'))).data, '1 data');
    expect(find.byKey(const Key('profile-retry-failed')), findsOneWidget);

    final logoutBtn = find.byKey(const Key('profile-logout'));
    await tester.ensureVisible(logoutBtn);
    await tester.tap(logoutBtn);
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('logout-warning')), findsOneWidget);
    expect(find.textContaining('1 menunggu sinkron dan 1 gagal'), findsOneWidget);

    await tester.tap(find.byKey(const Key('logout-confirm')));
    await tester.pumpAndSettle();

    expect(find.byType(AuthScreen), findsOneWidget);
    expect(h.backend.session, isNull);
    expect(h.backend.products.length, productCountBefore);
    expect(h.backend.transactions.length, txCountBefore);
  });
}
