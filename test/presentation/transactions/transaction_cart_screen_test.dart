import 'dart:async';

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
import 'package:stokflow/domain/repositories/product_repository.dart';
import 'package:stokflow/domain/repositories/transaction_repository.dart';
import 'package:stokflow/domain/validation/new_transaction_validator.dart';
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
  Stream<List<StockTransaction>> watchTransactions({
    TransactionType? type,
    String query = '',
    DateTime? startDate,
    DateTime? endDate,
    int limit = 100,
  }) => _inner.watchTransactions(type: type, query: query, startDate: startDate, endDate: endDate, limit: limit);

  @override
  Stream<StockTransaction?> watchTransaction(String id) => _inner.watchTransaction(id);

  @override
  Stream<String> watchNextTransactionNumber() => _inner.watchNextTransactionNumber();

  @override
  Future<StockTransaction> createTransaction(NewTransaction input) async => throw _error;
}

/// Menahan penyimpanan sampai [gate] selesai agar keadaan "sedang menyimpan" bisa diuji.
class _HeldCreateTransactionRepository implements TransactionRepository {
  _HeldCreateTransactionRepository(this._inner, this.gate);

  final TransactionRepository _inner;
  final Future<void> gate;

  @override
  Stream<List<StockTransaction>> watchTransactions({
    TransactionType? type,
    String query = '',
    DateTime? startDate,
    DateTime? endDate,
    int limit = 100,
  }) => _inner.watchTransactions(type: type, query: query, startDate: startDate, endDate: endDate, limit: limit);

  @override
  Stream<StockTransaction?> watchTransaction(String id) => _inner.watchTransaction(id);

  @override
  Stream<String> watchNextTransactionNumber() => _inner.watchNextTransactionNumber();

  @override
  Future<StockTransaction> createTransaction(NewTransaction input) async {
    await gate;
    return _inner.createTransaction(input);
  }
}

class _FailingBarcodeProductRepository implements ProductRepository {
  _FailingBarcodeProductRepository(this._inner, this._error);

  final ProductRepository _inner;
  final Object _error;

  @override
  Stream<List<Product>> watchProducts({
    String query = '',
    bool includeArchived = false,
    String? category,
    ProductStockFilter stockFilter = ProductStockFilter.all,
  }) => _inner.watchProducts(
    query: query,
    includeArchived: includeArchived,
    category: category,
    stockFilter: stockFilter,
  );

  @override
  Stream<List<String>> watchCategories() => _inner.watchCategories();

  @override
  Stream<Product?> watchProduct(String id) => _inner.watchProduct(id);

  @override
  Future<Product?> findByBarcode(String barcode) async => throw _error;

  @override
  Future<Product> create(ProductInput input, {int initialStock = 0}) =>
      _inner.create(input, initialStock: initialStock);

  @override
  Future<Product> update(String id, ProductInput input) => _inner.update(id, input);

  @override
  Future<void> archive(String id) => _inner.archive(id);

  @override
  Future<Product> unarchive(String id) => _inner.unarchive(id);
}

Future<_CartHarness> _pumpCart(
  WidgetTester tester, {
  TransactionType initialType = TransactionType.stockOut,
  String? initialProductName,
  bool seeded = true,
  Size physicalSize = const Size(1170, 2532),
  double devicePixelRatio = 3,
  ProductRepository Function(ProductRepository inner)? wrapProductRepo,
  TransactionRepository Function(TransactionRepository inner)? wrapTransactionRepo,
  String? scanReturnCode,
  Future<void> Function(FakeBackend backend, InMemoryProductRepository products)? beforePump,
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

  final authRepo = InMemoryAuthRepository(backend);
  final baseProductRepo = InMemoryProductRepository(backend, backend.requireSession);
  final baseTxRepo = InMemoryTransactionRepository(backend, backend.requireSession);
  final syncRepo = InMemorySyncRepository(backend, backend.requireSession);

  if (beforePump != null) {
    await beforePump(backend, baseProductRepo);
  }

  final productRepo = wrapProductRepo != null ? wrapProductRepo(baseProductRepo) : baseProductRepo;
  final txRepo = wrapTransactionRepo != null ? wrapTransactionRepo(baseTxRepo) : baseTxRepo;

  final initialProductId = initialProductName == null
      ? null
      : backend.products.firstWhere((p) => p.name == initialProductName).id;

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

  return _CartHarness(backend: backend, products: baseProductRepo, router: router);
}

const _kopiName = 'Kopi Susu Gula Aren 250ml';

/// Buka keranjang dari Beranda agar tombol kembali benar-benar menutup layar, bukan memakai rute cadangan.
Future<void> _openFromHome(WidgetTester tester, _CartHarness h) async {
  h.router.go(AppRoutes.home);
  await tester.pumpAndSettle();
  unawaited(h.router.push(AppRoutes.newTransaction));
  await tester.pumpAndSettle();
}

Future<void> _pickProduct(WidgetTester tester, Product product) async {
  await tester.tap(find.byKey(const Key('tx-add-item')));
  await tester.pumpAndSettle();
  await tester.tap(find.byKey(Key('picker-product-${product.id}')));
  await tester.pumpAndSettle();
}

double _contrastWithWhite(Color color) => 1.05 / (color.computeLuminance() + 0.05);

void main() {
  group('keluar dari keranjang', () {
    final dialog = find.byKey(const Key('cart-discard-dialog'));

    testWidgets('tombol kembali Android meminta konfirmasi dan Lanjut Mencatat mempertahankan isi', (tester) async {
      final h = await _pumpCart(tester);
      await _openFromHome(tester, h);
      final kopi = h.productByName(_kopiName);
      await _pickProduct(tester, kopi);

      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(dialog, findsOneWidget);

      await tester.tap(find.byKey(const Key('cart-discard-no')));
      await tester.pumpAndSettle();
      expect(dialog, findsNothing);
      expect(find.byKey(Key('cart-item-${kopi.id}')), findsOneWidget);
    });

    testWidgets('panah kembali meminta konfirmasi dan Buang menutup layar', (tester) async {
      final h = await _pumpCart(tester);
      await _openFromHome(tester, h);
      await _pickProduct(tester, h.productByName(_kopiName));

      await tester.tap(find.byType(BackButton));
      await tester.pumpAndSettle();
      expect(dialog, findsOneWidget);

      await tester.tap(find.byKey(const Key('cart-discard-yes')));
      await tester.pumpAndSettle();
      expect(find.byType(TransactionCartScreen), findsNothing);
      expect(find.text('Beranda'), findsOneWidget);
    });

    testWidgets('catatan yang sudah ditulis juga dilindungi', (tester) async {
      final h = await _pumpCart(tester);
      await _openFromHome(tester, h);
      await tester.enterText(find.byKey(const Key('tx-notes')), 'Titipan Bu Sari');
      await tester.pump();

      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(dialog, findsOneWidget);
    });

    testWidgets('keranjang kosong langsung keluar tanpa pertanyaan', (tester) async {
      final h = await _pumpCart(tester);
      await _openFromHome(tester, h);

      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(dialog, findsNothing);
      expect(find.text('Beranda'), findsOneWidget);
    });

    testWidgets('barang bawaan dari scan hanya dilindungi setelah diubah', (tester) async {
      final h = await _pumpCart(tester, initialProductName: _kopiName);
      await _openFromHome(tester, h);
      final id = h.productByName(_kopiName).id;
      expect(find.byKey(Key('cart-item-$id')), findsOneWidget);

      await tester.tap(find.byKey(Key('cart-inc-$id')));
      await tester.pumpAndSettle();
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(dialog, findsOneWidget);
      await tester.tap(find.byKey(const Key('cart-discard-no')));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(Key('cart-dec-$id')));
      await tester.pumpAndSettle();
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(dialog, findsNothing);
      expect(find.text('Beranda'), findsOneWidget);
    });
  });

  testWidgets('tombol kembali diabaikan selama transaksi sedang disimpan', (tester) async {
    final gate = Completer<void>();
    final h = await _pumpCart(
      tester,
      wrapTransactionRepo: (inner) => _HeldCreateTransactionRepository(inner, gate.future),
    );
    await _openFromHome(tester, h);
    await _pickProduct(tester, h.productByName(_kopiName));
    await tester.tap(find.byKey(const Key('tx-submit')));
    await tester.pump(const Duration(milliseconds: 300));

    // pumpAndSettle tidak dipakai di sini karena indikator simpan terus beranimasi.
    // Diperiksa setelah setiap tombol: ketukan kedua bisa menutup dialog yang dibuka tombol pertama.
    final dialog = find.byKey(const Key('cart-discard-dialog'));
    await tester.binding.handlePopRoute();
    await tester.pump(const Duration(milliseconds: 500));
    expect(dialog, findsNothing);
    await tester.tap(find.byType(BackButton));
    await tester.pump(const Duration(milliseconds: 500));
    expect(dialog, findsNothing);
    expect(find.byType(TransactionCartScreen), findsOneWidget);

    gate.complete();
    await tester.pumpAndSettle();
    expect(find.byType(TransactionDetailScreen), findsOneWidget);
  });

  testWidgets('contoh catatan mengikuti jenis transaksi', (tester) async {
    await _pumpCart(tester, initialType: TransactionType.stockIn);
    expect(find.text('Contoh: Belanja stok dari supplier'), findsOneWidget);
    expect(find.text('Contoh: Penjualan harian toko tunai'), findsNothing);

    await tester.tap(find.byKey(const Key('tx-type-out')));
    await tester.pumpAndSettle();
    expect(find.text('Contoh: Penjualan harian toko tunai'), findsOneWidget);
  });

  for (final type in TransactionType.values) {
    testWidgets('teks putih tombol simpan ${type.name} memenuhi kontras 4,5:1', (tester) async {
      await _pumpCart(tester, initialType: type);
      final button = tester.widget<FilledButton>(find.byKey(const Key('tx-submit')));
      expect(_contrastWithWhite(button.style!.backgroundColor!.resolve({})!), greaterThanOrEqualTo(4.5));
    });
  }

  testWidgets('menampilkan pratinjau nomor transaksi #TMJ01-<TAHUN>-000006 pada data seeded', (tester) async {
    await withClock(Clock.fixed(DateTime(2026, 6, 15, 10, 30)), () async {
      await _pumpCart(tester);

      final preview = find.byKey(const Key('tx-number-preview'));
      expect(preview, findsOneWidget);
      expect(tester.widget<Text>(preview).data, '#TMJ01-2026-000006');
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
      expect(
        find.text(
          'Stok $initialKopiStock ${kopi.unit} → Akhir ${initialKopiStock + 3} ${kopi.unit}',
          findRichText: true,
        ),
        findsOneWidget,
      );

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
      expect(
        find.text(
          'Stok $initialGulaStock ${gula.unit} → Akhir ${initialGulaStock + 10} ${gula.unit}',
          findRichText: true,
        ),
        findsOneWidget,
      );

      // Isi catatan dan simpan.
      await tester.enterText(find.byKey(const Key('tx-notes')), 'Restock supplier pagi');
      expect(find.text('Simpan Barang Masuk · 2 Item'), findsOneWidget);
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

    expect(find.text('Stok $initialStock pcs → Sisa ${initialStock - 1} pcs', findRichText: true), findsOneWidget);

    // Tambah menjadi 3 lalu kurangi menjadi 2.
    await tester.tap(find.byKey(Key('cart-inc-${kopi.id}')));
    await tester.tap(find.byKey(Key('cart-inc-${kopi.id}')));
    await tester.pumpAndSettle();
    expect(find.text('Stok $initialStock pcs → Sisa ${initialStock - 3} pcs', findRichText: true), findsOneWidget);

    await tester.tap(find.byKey(Key('cart-dec-${kopi.id}')));
    await tester.pumpAndSettle();
    expect(find.text('Stok $initialStock pcs → Sisa ${initialStock - 2} pcs', findRichText: true), findsOneWidget);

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

      expect(find.text('Stok 1 dus → Sisa 0 dus', findRichText: true), findsOneWidget);

      // Coba tekan tombol + melampaui stok.
      await tester.tap(find.byKey(Key('cart-inc-${mie.id}')));
      await tester.pumpAndSettle();

      expect(find.descendant(of: find.byKey(Key('cart-qty-${mie.id}')), matching: find.text('1')), findsOneWidget);
      expect(find.text('Stok tidak mencukupi untuk transaksi keluar.'), findsOneWidget);
    });

    testWidgets('produk stok 0 pada mode STOCK_OUT ditandai Stok habis di picker dan ditolak saat dipilih', (
      tester,
    ) async {
      late Product zeroStock;
      await _pumpCart(
        tester,
        seeded: false,
        initialType: TransactionType.stockOut,
        beforePump: (_, products) async {
          zeroStock = await products.create(
            const ProductInput(name: 'Kerupuk Kaleng', unit: 'pcs', sellingPrice: 5000),
            initialStock: 0,
          );
        },
      );

      await tester.tap(find.byKey(const Key('tx-add-item')));
      await tester.pumpAndSettle();

      expect(find.text('Stok habis'), findsOneWidget);
      await tester.tap(find.byKey(Key('picker-product-${zeroStock.id}')));
      await tester.pumpAndSettle();

      // Picker tetap terbuka dengan umpan balik dan item tidak masuk keranjang.
      expect(find.byKey(const Key('picker-out-of-stock-notice')), findsOneWidget);
      expect(find.text('Stok Kerupuk Kaleng kosong, tidak dapat dicatat keluar.'), findsOneWidget);

      await tester.tap(find.byKey(const Key('picker-close')));
      await tester.pumpAndSettle();
      expect(find.byKey(Key('cart-item-${zeroStock.id}')), findsNothing);
    });

    testWidgets('produk stok 0 boleh ditambahkan pada mode STOCK_IN lewat picker dan initialProductId', (tester) async {
      late Product zeroStock;
      await _pumpCart(
        tester,
        seeded: false,
        initialType: TransactionType.stockIn,
        beforePump: (_, products) async {
          zeroStock = await products.create(
            const ProductInput(name: 'Kerupuk Kaleng', unit: 'pcs', sellingPrice: 5000),
            initialStock: 0,
          );
        },
      );

      await tester.tap(find.byKey(const Key('tx-add-item')));
      await tester.pumpAndSettle();

      expect(find.text('Stok habis'), findsNothing);
      expect(find.text('0 pcs'), findsOneWidget);
      await tester.tap(find.byKey(Key('picker-product-${zeroStock.id}')));
      await tester.pumpAndSettle();

      expect(find.byKey(Key('cart-item-${zeroStock.id}')), findsOneWidget);
      expect(find.text('Stok 0 pcs → Akhir 1 pcs', findRichText: true), findsOneWidget);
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

  group('initialProductId, validasi input, dan scan barcode', () {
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

    testWidgets('initialProductId stok 0 pada STOCK_OUT ditolak dengan feedback, sedangkan di STOCK_IN diterima', (
      tester,
    ) async {
      final backend = FakeBackend()..session = kDemoSession;
      final products = InMemoryProductRepository(backend, backend.requireSession);
      final zeroStock = await products.create(
        const ProductInput(name: 'Kerupuk Kaleng', unit: 'pcs', sellingPrice: 5000),
        initialStock: 0,
      );

      final outRouter = GoRouter(
        initialLocation: AppRoutes.newTransaction,
        routes: [
          GoRoute(
            path: AppRoutes.newTransaction,
            builder: (_, _) =>
                TransactionCartScreen(initialType: TransactionType.stockOut, initialProductId: zeroStock.id),
          ),
        ],
      );
      addTearDown(outRouter.dispose);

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
          child: MaterialApp.router(theme: buildAppTheme(), routerConfig: outRouter),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byKey(Key('cart-item-${zeroStock.id}')), findsNothing);
      expect(find.byKey(const Key('tx-form-error')), findsOneWidget);
      expect(find.text('Stok Kerupuk Kaleng kosong, tidak dapat dicatat keluar.'), findsOneWidget);

      // Pada STOCK_IN, produk stok 0 masuk ke keranjang dengan qty 1.
      final inRouter = GoRouter(
        initialLocation: AppRoutes.newTransaction,
        routes: [
          GoRoute(
            path: AppRoutes.newTransaction,
            builder: (_, _) =>
                TransactionCartScreen(initialType: TransactionType.stockIn, initialProductId: zeroStock.id),
          ),
        ],
      );
      addTearDown(inRouter.dispose);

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
          child: MaterialApp.router(theme: buildAppTheme(), routerConfig: inRouter),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byKey(Key('cart-item-${zeroStock.id}')), findsOneWidget);
      expect(find.text('Stok 0 pcs → Akhir 1 pcs', findRichText: true), findsOneWidget);
    });

    testWidgets('keranjang kosong ditolak; catatan dibatasi 500 karakter; input qty dibatasi 9 digit', (tester) async {
      final h = await _pumpCart(tester, initialType: TransactionType.stockIn);

      expect(find.text('Simpan Barang Masuk'), findsOneWidget);
      await tester.tap(find.byKey(const Key('tx-submit')));
      await tester.pumpAndSettle();

      final banner = find.byKey(const Key('tx-form-error'));
      expect(banner, findsOneWidget);
      expect(find.descendant(of: banner, matching: find.text('Tambahkan minimal 1 produk.')), findsOneWidget);

      // Tambah produk dan uji batas 9 digit pada dialog input jumlah.
      final kopi = h.productByName('Kopi Susu Gula Aren 250ml');
      await tester.tap(find.byKey(const Key('tx-add-item')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(Key('picker-product-${kopi.id}')));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(Key('cart-qty-${kopi.id}')));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const Key('qty-dialog-input')), '9' * 22);
      await tester.pump();
      final qtyField = tester.widget<TextField>(find.byKey(const Key('qty-dialog-input')));
      expect(qtyField.controller!.text.length, 9);
      await tester.tap(find.byKey(const Key('qty-dialog-save')));
      await tester.pumpAndSettle();

      // Isi catatan 600 karakter -> otomatis terpotong rapi di 500 karakter.
      await tester.enterText(find.byKey(const Key('tx-notes')), 'a' * 600);
      await tester.pump();
      final notesField = tester.widget<TextField>(find.byKey(const Key('tx-notes')));
      expect(notesField.controller!.text.length, kMaxNotesLength);
      expect(find.text('$kMaxNotesLength/$kMaxNotesLength'), findsOneWidget);

      await tester.tap(find.byKey(const Key('tx-submit')));
      await tester.pumpAndSettle();

      expect(h.backend.transactions.last.notes?.length, kMaxNotesLength);
      expect(find.text('Detail Transaksi'), findsOneWidget);
    });

    testWidgets('scan barcode valid menambah produk; tidak dikenal, stok 0, dan error lookup tampil SnackBar', (
      tester,
    ) async {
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

      // Uji barcode produk stok 0 pada STOCK_OUT ditolak dengan SnackBar.
      await _pumpCart(
        tester,
        seeded: false,
        scanReturnCode: '8990000000099',
        beforePump: (_, products) async {
          await products.create(
            const ProductInput(name: 'Kerupuk Kaleng', unit: 'pcs', sellingPrice: 5000, skuBarcode: '8990000000099'),
            initialStock: 0,
          );
        },
      );
      await tester.tap(find.byKey(const Key('tx-scan-item')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('fake-scan-return')));
      await tester.pumpAndSettle();

      expect(find.text('Stok Kerupuk Kaleng kosong, tidak dapat dicatat keluar.'), findsOneWidget);

      // Uji error dari findByBarcode saat scan tampil sebagai SnackBar tanpa crash.
      await _pumpCart(
        tester,
        scanReturnCode: '8992753123456',
        wrapProductRepo: (inner) =>
            _FailingBarcodeProductRepository(inner, const UnexpectedException('Database lokal sibuk.')),
      );
      await tester.tap(find.byKey(const Key('tx-scan-item')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('fake-scan-return')));
      await tester.pumpAndSettle();

      expect(find.text('Database lokal sibuk.'), findsOneWidget);
    });

    testWidgets('tampilan responsif tanpa overflow pada lebar 320dp dengan Semantics stepper lengkap', (tester) async {
      final h = await _pumpCart(
        tester,
        physicalSize: const Size(640, 1136),
        devicePixelRatio: 2, // 320x568 logical dp
      );
      final kopi = h.productByName('Kopi Susu Gula Aren 250ml');

      // Keadaan kosong tampil dengan aksi cepat tanpa overflow.
      expect(find.byKey(const Key('cart-empty')), findsOneWidget);
      expect(tester.takeException(), isNull);

      await tester.tap(find.byKey(const Key('cart-empty-add')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(Key('picker-product-${kopi.id}')));
      await tester.pumpAndSettle();

      expect(find.byKey(Key('cart-item-${kopi.id}')), findsOneWidget);
      expect(find.bySemanticsLabel('Kurangi jumlah ${kopi.name}'), findsOneWidget);
      expect(find.bySemanticsLabel('Tambah jumlah ${kopi.name}'), findsOneWidget);
      expect(tester.getSize(find.byKey(Key('cart-dec-${kopi.id}'))).width, greaterThanOrEqualTo(kMinTouchTarget));
      expect(tester.getSize(find.byKey(Key('cart-inc-${kopi.id}'))).width, greaterThanOrEqualTo(kMinTouchTarget));
      expect(tester.takeException(), isNull);
    });
  });
}
