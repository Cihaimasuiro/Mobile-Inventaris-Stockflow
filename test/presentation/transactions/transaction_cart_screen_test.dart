import 'package:clock/clock.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:stokflow/core/di/providers.dart';
import 'package:stokflow/core/errors/app_exception.dart';
import 'package:stokflow/core/router/app_router.dart';
import 'package:stokflow/core/theme/app_theme.dart';
import 'package:stokflow/dev/fakes/demo_seed.dart';
import 'package:stokflow/dev/fakes/fake_backend.dart';
import 'package:stokflow/dev/fakes/in_memory_auth_repository.dart';
import 'package:stokflow/dev/fakes/in_memory_product_repository.dart';
import 'package:stokflow/dev/fakes/in_memory_sync_repository.dart';
import 'package:stokflow/dev/fakes/in_memory_transaction_repository.dart';
import 'package:stokflow/domain/entities/enums.dart';
import 'package:stokflow/domain/entities/inputs.dart';
import 'package:stokflow/domain/entities/product.dart';
import 'package:stokflow/domain/entities/stock_transaction.dart';
import 'package:stokflow/domain/repositories/transaction_repository.dart';
import 'package:stokflow/presentation/history/transaction_detail_screen.dart';
import 'package:stokflow/presentation/transactions/transaction_cart_screen.dart';

class _CartHarness {
  _CartHarness({required this.backend, required this.products, required this.router});

  final FakeBackend backend;
  final InMemoryProductRepository products;
  final GoRouter router;

  Product productByName(String name) => backend.products.firstWhere((p) => p.name == name);
}

class _FailingCreateTransactionRepository implements TransactionRepository {
  _FailingCreateTransactionRepository(this._inner, this._error);

  final TransactionRepository _inner;
  final Object _error;

  @override
  Stream<List<StockTransaction>> watchTransactions({TransactionType? type, int limit = 100}) =>
      _inner.watchTransactions(type: type, limit: limit);

  @override
  Stream<StockTransaction?> watchTransaction(String id) => _inner.watchTransaction(id);

  @override
  Future<StockTransaction> createTransaction(NewTransaction input) async => throw _error;
}

Future<_CartHarness> _pumpCart(
  WidgetTester tester, {
  TransactionType initialType = TransactionType.stockOut,
  String? initialProductId,
  bool seeded = true,
  TransactionRepository Function(TransactionRepository inner)? wrapTransactionRepo,
  String? scanReturnCode,
  Future<void> Function(FakeBackend backend, InMemoryProductRepository products)? beforePump,
}) async {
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

  final authRepo = InMemoryAuthRepository(backend);
  final productRepo = InMemoryProductRepository(backend, backend.requireSession);
  final baseTxRepo = InMemoryTransactionRepository(backend, backend.requireSession);
  final syncRepo = InMemorySyncRepository(backend, backend.requireSession);

  if (beforePump != null) {
    await beforePump(backend, productRepo);
  }

  final txRepo = wrapTransactionRepo != null ? wrapTransactionRepo(baseTxRepo) : baseTxRepo;

  final router = GoRouter(
    initialLocation: AppRoutes.newTransaction,
    routes: [
      GoRoute(
        path: AppRoutes.home,
        builder: (_, _) => const Scaffold(body: Center(child: Text('Beranda'))),
      ),
      GoRoute(
        path: AppRoutes.newTransaction,
        builder: (_, _) => TransactionCartScreen(initialType: initialType, initialProductId: initialProductId),
      ),
      GoRoute(
        path: '${AppRoutes.history}/:id',
        builder: (_, state) => TransactionDetailScreen(transactionId: state.pathParameters['id']!),
      ),
      GoRoute(
        path: AppRoutes.scan,
        builder: (context, state) => Scaffold(
          body: Center(
            child: FilledButton(
              key: const Key('fake-scan-return'),
              onPressed: () => context.pop(scanReturnCode),
              child: Text('Mode: ${state.uri.queryParameters['mode']}'),
            ),
          ),
        ),
      ),
    ],
  );
  addTearDown(router.dispose);

  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        authRepositoryProvider.overrideWithValue(authRepo),
        productRepositoryProvider.overrideWithValue(productRepo),
        transactionRepositoryProvider.overrideWithValue(txRepo),
        syncRepositoryProvider.overrideWithValue(syncRepo),
      ],
      child: MaterialApp.router(theme: buildAppTheme(), routerConfig: router),
    ),
  );
  await tester.pumpAndSettle();

  return _CartHarness(backend: backend, products: productRepo, router: router);
}

void main() {
  testWidgets('menampilkan pratinjau nomor transaksi #TMJ01-<TAHUN>-000006 pada data seeded', (tester) async {
    await withClock(Clock.fixed(DateTime(2026, 6, 15, 10, 30)), () async {
      await _pumpCart(tester);

      final preview = find.byKey(const Key('tx-number-preview'));
      expect(preview, findsOneWidget);
      expect(find.descendant(of: preview, matching: find.text('#TMJ01-2026-000006')), findsOneWidget);
    });
  });

  testWidgets('tambah banyak produk lewat picker (arsip disembunyikan) dan simpan STOCK_IN', (tester) async {
    await withClock(Clock.fixed(DateTime(2026, 6, 15, 10, 30)), () async {
      final h = await _pumpCart(tester);
      final kopi = h.productByName('Kopi Susu Gula Aren 250ml');
      final gula = h.productByName('Gula Pasir 1kg');
      final archived = h.productByName('Teh Botol Lama');
      final initialKopiStock = kopi.currentStock;
      final initialGulaStock = gula.currentStock;

      await tester.tap(find.byKey(const Key('tx-type-in')));
      await tester.pumpAndSettle();

      // Buka picker dan pastikan produk arsip tidak muncul.
      await tester.tap(find.byKey(const Key('tx-add-item')));
      await tester.pumpAndSettle();
      expect(find.byKey(Key('picker-product-${archived.id}')), findsNothing);
      expect(find.byKey(Key('picker-product-${kopi.id}')), findsOneWidget);

      // Cari dan pilih Kopi.
      await tester.enterText(find.byKey(const Key('picker-search')), 'kopi');
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(Key('picker-product-${kopi.id}')));
      await tester.pumpAndSettle();

      // Naikkan qty kopi menjadi 3.
      await tester.tap(find.byKey(Key('cart-inc-${kopi.id}')));
      await tester.tap(find.byKey(Key('cart-inc-${kopi.id}')));
      await tester.pumpAndSettle();
      expect(find.text('Stok akhir: ${initialKopiStock + 3} ${kopi.unit}'), findsOneWidget);

      // Tambah produk kedua: Gula Pasir.
      await tester.tap(find.byKey(const Key('tx-add-item')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(Key('picker-product-${gula.id}')));
      await tester.pumpAndSettle();

      // Ketuk angka qty untuk input cepat 10.
      await tester.tap(find.byKey(Key('cart-qty-${gula.id}')));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const Key('qty-dialog-input')), '10');
      await tester.tap(find.byKey(const Key('qty-dialog-save')));
      await tester.pumpAndSettle();
      expect(find.text('Stok akhir: ${initialGulaStock + 10} ${gula.unit}'), findsOneWidget);

      // Isi catatan dan simpan.
      await tester.enterText(find.byKey(const Key('tx-notes')), 'Restock supplier pagi');
      expect(find.text('Simpan Barang Masuk (2 Item)'), findsOneWidget);
      await tester.tap(find.byKey(const Key('tx-submit')));
      await tester.pumpAndSettle();

      // Verifikasi stok bertambah, nomor benar, unitCostSnapshot tersimpan, dan navigasi ke detail.
      expect(h.productByName('Kopi Susu Gula Aren 250ml').currentStock, initialKopiStock + 3);
      expect(h.productByName('Gula Pasir 1kg').currentStock, initialGulaStock + 10);

      final saved = h.backend.transactions.last;
      expect(saved.type, TransactionType.stockIn);
      expect(saved.number, 'TMJ01-2026-000006');
      expect(saved.notes, 'Restock supplier pagi');
      expect(saved.items, hasLength(2));
      expect(saved.items[0].productId, kopi.id);
      expect(saved.items[0].quantity, 3);
      expect(saved.items[0].unitCostSnapshot, kopi.costPrice);
      expect(saved.items[1].productId, gula.id);
      expect(saved.items[1].quantity, 10);
      expect(saved.items[1].unitCostSnapshot, gula.costPrice);

      expect(find.text('Detail Transaksi'), findsOneWidget);
      expect(find.text('Transaksi TMJ01-2026-000006 tersimpan.'), findsOneWidget);
    });
  });

  testWidgets('transaksi STOCK_OUT menurunkan stok dan memperbarui sisa stok secara langsung', (tester) async {
    final h = await _pumpCart(tester);
    final kopi = h.productByName('Kopi Susu Gula Aren 250ml');
    final initialStock = kopi.currentStock;

    await tester.tap(find.byKey(const Key('tx-add-item')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(Key('picker-product-${kopi.id}')));
    await tester.pumpAndSettle();

    expect(find.text('Stok awal: $initialStock pcs'), findsOneWidget);
    expect(find.text('Sisa stok: ${initialStock - 1} pcs'), findsOneWidget);

    // Tambah menjadi 3 lalu kurangi menjadi 2.
    await tester.tap(find.byKey(Key('cart-inc-${kopi.id}')));
    await tester.tap(find.byKey(Key('cart-inc-${kopi.id}')));
    await tester.pumpAndSettle();
    expect(find.text('Sisa stok: ${initialStock - 3} pcs'), findsOneWidget);

    await tester.tap(find.byKey(Key('cart-dec-${kopi.id}')));
    await tester.pumpAndSettle();
    expect(find.text('Sisa stok: ${initialStock - 2} pcs'), findsOneWidget);

    await tester.enterText(find.byKey(const Key('tx-notes')), 'Penjualan harian');
    await tester.tap(find.byKey(const Key('tx-submit')));
    await tester.pumpAndSettle();

    expect(h.productByName('Kopi Susu Gula Aren 250ml').currentStock, initialStock - 2);
    final saved = h.backend.transactions.last;
    expect(saved.type, TransactionType.stockOut);
    expect(saved.notes, 'Penjualan harian');
    expect(saved.items.single.quantity, 2);
    expect(find.text('Detail Transaksi'), findsOneWidget);
  });

  group('validasi stok tidak minus (ZERO NEGATIVE STOCK)', () {
    testWidgets('tidak dapat menambah qty melebihi stok pada STOCK_OUT dan tampil feedback', (tester) async {
      final h = await _pumpCart(tester);
      // Mie Instan Goreng memiliki stok 1 dus pada data seeded (3 - 2 = 1).
      final mie = h.productByName('Mie Instan Goreng');
      expect(mie.currentStock, 1);

      await tester.tap(find.byKey(const Key('tx-add-item')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(Key('picker-product-${mie.id}')));
      await tester.pumpAndSettle();

      expect(find.text('Sisa stok: 0 dus'), findsOneWidget);

      // Coba tekan tombol + melampaui stok.
      await tester.tap(find.byKey(Key('cart-inc-${mie.id}')));
      await tester.pumpAndSettle();

      expect(find.descendant(of: find.byKey(Key('cart-qty-${mie.id}')), matching: find.text('1')), findsOneWidget);
      expect(find.text('Stok tidak mencukupi untuk transaksi keluar.'), findsOneWidget);
    });

    testWidgets('beralih dari STOCK_IN dengan qty > stok ke STOCK_OUT menampilkan error merah dan blokir simpan', (
      tester,
    ) async {
      final h = await _pumpCart(tester, initialType: TransactionType.stockIn);
      final mie = h.productByName('Mie Instan Goreng');
      final txCountBefore = h.backend.transactions.length;

      await tester.tap(find.byKey(const Key('tx-add-item')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(Key('picker-product-${mie.id}')));
      await tester.pumpAndSettle();

      // Di STOCK_IN, qty boleh melebihi stok (mis. 5 > 1).
      await tester.tap(find.byKey(Key('cart-qty-${mie.id}')));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const Key('qty-dialog-input')), '5');
      await tester.tap(find.byKey(const Key('qty-dialog-save')));
      await tester.pumpAndSettle();

      // Pindah ke STOCK_OUT.
      await tester.tap(find.byKey(const Key('tx-type-out')));
      await tester.pumpAndSettle();

      expect(find.byKey(Key('cart-stock-error-${mie.id}')), findsOneWidget);
      expect(find.text('Stok tidak mencukupi (tersisa 1)'), findsOneWidget);

      // Tekan simpan -> harus diblokir dan menampilkan error form.
      await tester.tap(find.byKey(const Key('tx-submit')));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('tx-form-error')), findsOneWidget);
      expect(h.backend.transactions.length, txCountBefore);
    });

    testWidgets('InsufficientStockException dari repository ditampilkan rapi di tx-form-error', (tester) async {
      late Product kopi;
      await _pumpCart(
        tester,
        beforePump: (backend, _) async {
          kopi = backend.products.firstWhere((p) => p.name == 'Kopi Susu Gula Aren 250ml');
        },
        wrapTransactionRepo: (inner) => _FailingCreateTransactionRepository(
          inner,
          InsufficientStockException(productId: kopi.id, productName: kopi.name, available: 0, requested: 1),
        ),
      );

      await tester.tap(find.byKey(const Key('tx-add-item')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(Key('picker-product-${kopi.id}')));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('tx-submit')));
      await tester.pumpAndSettle();

      final banner = find.byKey(const Key('tx-form-error'));
      expect(banner, findsOneWidget);
      expect(
        find.descendant(
          of: banner,
          matching: find.text('Stok Kopi Susu Gula Aren 250ml tidak mencukupi (tersisa 0, diminta 1).'),
        ),
        findsOneWidget,
      );
    });
  });

  group('initialProductId, validasi kosong, dan scan barcode', () {
    testWidgets('initialProductId mengisi keranjang otomatis dengan qty 1 dan arsip diabaikan', (tester) async {
      final backend = FakeBackend();
      await seedDemoData(backend);
      final kopi = backend.products.firstWhere((p) => p.name == 'Kopi Susu Gula Aren 250ml');
      final archived = backend.products.firstWhere((p) => p.name == 'Teh Botol Lama');

      tester.view
        ..physicalSize = const Size(1170, 2532)
        ..devicePixelRatio = 3;
      addTearDown(tester.view.reset);

      final router = GoRouter(
        initialLocation: AppRoutes.newTransaction,
        routes: [
          GoRoute(
            path: AppRoutes.newTransaction,
            builder: (_, _) => TransactionCartScreen(initialProductId: kopi.id),
          ),
        ],
      );
      addTearDown(router.dispose);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            authRepositoryProvider.overrideWithValue(InMemoryAuthRepository(backend)),
            productRepositoryProvider.overrideWithValue(InMemoryProductRepository(backend, backend.requireSession)),
            transactionRepositoryProvider.overrideWithValue(
              InMemoryTransactionRepository(backend, backend.requireSession),
            ),
            syncRepositoryProvider.overrideWithValue(InMemorySyncRepository(backend, backend.requireSession)),
          ],
          child: MaterialApp.router(theme: buildAppTheme(), routerConfig: router),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byKey(Key('cart-item-${kopi.id}')), findsOneWidget);
      expect(find.descendant(of: find.byKey(Key('cart-qty-${kopi.id}')), matching: find.text('1')), findsOneWidget);

      // Menekan minus saat qty == 1 menghapus item dari keranjang.
      await tester.tap(find.byKey(Key('cart-dec-${kopi.id}')));
      await tester.pumpAndSettle();
      expect(find.byKey(Key('cart-item-${kopi.id}')), findsNothing);

      // Produk arsip tidak boleh otomatis masuk keranjang.
      final archivedRouter = GoRouter(
        initialLocation: AppRoutes.newTransaction,
        routes: [
          GoRoute(
            path: AppRoutes.newTransaction,
            builder: (_, _) => TransactionCartScreen(initialProductId: archived.id),
          ),
        ],
      );
      addTearDown(archivedRouter.dispose);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            authRepositoryProvider.overrideWithValue(InMemoryAuthRepository(backend)),
            productRepositoryProvider.overrideWithValue(InMemoryProductRepository(backend, backend.requireSession)),
            transactionRepositoryProvider.overrideWithValue(
              InMemoryTransactionRepository(backend, backend.requireSession),
            ),
            syncRepositoryProvider.overrideWithValue(InMemorySyncRepository(backend, backend.requireSession)),
          ],
          child: MaterialApp.router(theme: buildAppTheme(), routerConfig: archivedRouter),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byKey(Key('cart-item-${archived.id}')), findsNothing);
    });

    testWidgets('initialProductId dengan stok 0 pada STOCK_OUT tetap tampil beserta error stok kurang', (tester) async {
      final backend = FakeBackend()..session = kDemoSession;
      final products = InMemoryProductRepository(backend, backend.requireSession);
      final zeroStock = await products.create(
        const ProductInput(name: 'Kerupuk Kaleng', unit: 'pcs', sellingPrice: 5000),
        initialStock: 0,
      );

      final router = GoRouter(
        initialLocation: AppRoutes.newTransaction,
        routes: [
          GoRoute(
            path: AppRoutes.newTransaction,
            builder: (_, _) =>
                TransactionCartScreen(initialType: TransactionType.stockOut, initialProductId: zeroStock.id),
          ),
        ],
      );
      addTearDown(router.dispose);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            authRepositoryProvider.overrideWithValue(InMemoryAuthRepository(backend)),
            productRepositoryProvider.overrideWithValue(products),
            transactionRepositoryProvider.overrideWithValue(
              InMemoryTransactionRepository(backend, backend.requireSession),
            ),
            syncRepositoryProvider.overrideWithValue(InMemorySyncRepository(backend, backend.requireSession)),
          ],
          child: MaterialApp.router(theme: buildAppTheme(), routerConfig: router),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byKey(Key('cart-item-${zeroStock.id}')), findsOneWidget);
      expect(find.byKey(Key('cart-stock-error-${zeroStock.id}')), findsOneWidget);
      expect(find.text('Stok tidak mencukupi (tersisa 0)'), findsOneWidget);
    });

    testWidgets('simpan keranjang kosong dan catatan > 500 karakter menampilkan pesan validasi', (tester) async {
      final h = await _pumpCart(tester);

      expect(find.text('Simpan Barang Keluar'), findsOneWidget);
      await tester.tap(find.byKey(const Key('tx-submit')));
      await tester.pumpAndSettle();

      final banner = find.byKey(const Key('tx-form-error'));
      expect(banner, findsOneWidget);
      expect(find.descendant(of: banner, matching: find.text('Tambahkan minimal 1 produk.')), findsOneWidget);

      // Tambah produk lalu isi catatan > 500 karakter.
      final kopi = h.productByName('Kopi Susu Gula Aren 250ml');
      await tester.tap(find.byKey(const Key('tx-add-item')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(Key('picker-product-${kopi.id}')));
      await tester.pumpAndSettle();

      await tester.enterText(find.byKey(const Key('tx-notes')), 'a' * 501);
      await tester.tap(find.byKey(const Key('tx-submit')));
      await tester.pumpAndSettle();

      expect(find.descendant(of: banner, matching: find.text('Catatan maksimal 500 karakter.')), findsOneWidget);
    });

    testWidgets('scan barcode valid menambah produk; barcode tidak dikenal menampilkan SnackBar', (tester) async {
      final h = await _pumpCart(tester, scanReturnCode: '8992753123456');
      final kopi = h.productByName('Kopi Susu Gula Aren 250ml');

      await tester.tap(find.byKey(const Key('tx-scan-item')));
      await tester.pumpAndSettle();
      expect(find.text('Mode: pick'), findsOneWidget);
      await tester.tap(find.byKey(const Key('fake-scan-return')));
      await tester.pumpAndSettle();

      expect(find.byKey(Key('cart-item-${kopi.id}')), findsOneWidget);

      // Uji barcode tidak ditemukan.
      await _pumpCart(tester, scanReturnCode: '0000000000000');
      await tester.tap(find.byKey(const Key('tx-scan-item')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('fake-scan-return')));
      await tester.pumpAndSettle();

      expect(find.text('Barcode tidak ditemukan.'), findsOneWidget);
    });
  });
}
