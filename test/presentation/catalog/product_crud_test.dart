import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:stokflow/core/di/providers.dart';
import 'package:stokflow/core/router/app_router.dart';
import 'package:stokflow/core/theme/app_theme.dart';
import 'package:stokflow/dev/fakes/demo_seed.dart';
import 'package:stokflow/dev/fakes/fake_backend.dart';
import 'package:stokflow/dev/fakes/in_memory_product_repository.dart';
import 'package:stokflow/dev/fakes/in_memory_sync_repository.dart';
import 'package:stokflow/domain/entities/enums.dart';
import 'package:stokflow/domain/entities/inputs.dart';
import 'package:stokflow/domain/entities/product.dart';
import 'package:stokflow/domain/repositories/product_repository.dart';
import 'package:stokflow/presentation/catalog/add_product_screen.dart';
import 'package:stokflow/presentation/catalog/product_detail_screen.dart';
import 'package:stokflow/presentation/catalog/product_form_fields.dart';

class _CrudHarness {
  _CrudHarness(this.backend, this.router);

  final FakeBackend backend;
  final GoRouter router;
  Object? lastPoppedResult;
}

class _ThrowingProductRepository implements ProductRepository {
  @override
  Stream<List<Product>> watchProducts({
    String query = '',
    bool includeArchived = false,
    String? category,
    ProductStockFilter stockFilter = ProductStockFilter.all,
  }) => Stream.value(const []);

  @override
  Stream<List<String>> watchCategories() => Stream.value(const []);

  @override
  Stream<Product?> watchProduct(String id) => Stream.value(null);

  @override
  Future<Product?> findByBarcode(String barcode) async => null;

  @override
  Future<Product> create(ProductInput input, {int initialStock = 0}) async => throw StateError('db locked');

  @override
  Future<Product> update(String id, ProductInput input) async => throw StateError('db locked');

  @override
  Future<void> archive(String id) async => throw StateError('db locked');

  @override
  Future<Product> unarchive(String id) async => throw StateError('db locked');
}

Future<_CrudHarness> _pumpCrudApp(
  WidgetTester tester, {
  String? mockedScanBarcode,
  Size physicalSize = const Size(1170, 2532),
  double devicePixelRatio = 3,
  ProductRepository? productOverride,
}) async {
  tester.view
    ..physicalSize = physicalSize
    ..devicePixelRatio = devicePixelRatio;
  addTearDown(tester.view.reset);

  final backend = FakeBackend();
  await seedDemoData(backend);
  final repo = productOverride ?? InMemoryProductRepository(backend, backend.requireSession);
  final sync = InMemorySyncRepository(backend, backend.requireSession);

  late final _CrudHarness harness;
  final router = GoRouter(
    initialLocation: AppRoutes.home,
    routes: [
      GoRoute(
        path: AppRoutes.home,
        builder: (context, _) => Scaffold(
          body: Column(
            children: [
              const Text('HOME_HOST'),
              TextButton(
                key: const Key('host-open-add'),
                onPressed: () async {
                  harness.lastPoppedResult = await context.push<Product>(AppRoutes.newProduct);
                },
                child: const Text('Open Add'),
              ),
              TextButton(
                key: const Key('host-open-add-barcode'),
                onPressed: () async {
                  harness.lastPoppedResult = await context.push<Product>(
                    '${AppRoutes.newProduct}?barcode=8990001112223',
                  );
                },
                child: const Text('Open Add Barcode'),
              ),
            ],
          ),
        ),
      ),
      GoRoute(
        path: AppRoutes.newProduct,
        builder: (_, state) => AddProductScreen(initialBarcode: state.uri.queryParameters['barcode']),
      ),
      GoRoute(
        path: '/products/:id',
        builder: (_, state) => ProductDetailScreen(productId: state.pathParameters['id']!),
      ),
      GoRoute(
        path: AppRoutes.scan,
        builder: (context, state) => Scaffold(
          body: Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text('SCAN_MODE_${state.uri.queryParameters['mode'] ?? 'none'}'),
                FilledButton(
                  key: const Key('mock-scan-return'),
                  onPressed: () => context.pop(mockedScanBarcode ?? '8997776665554'),
                  child: const Text('Return Barcode'),
                ),
              ],
            ),
          ),
        ),
      ),
    ],
  );

  harness = _CrudHarness(backend, router);
  addTearDown(router.dispose);

  await tester.pumpWidget(
    ProviderScope(
      overrides: [productRepositoryProvider.overrideWithValue(repo), syncRepositoryProvider.overrideWithValue(sync)],
      child: MaterialApp.router(theme: buildAppTheme(), routerConfig: router),
    ),
  );
  await tester.pumpAndSettle();
  return harness;
}

void main() {
  group('product_form_fields helpers', () {
    test('formatRupiahInput and parseRupiahInput handle Rupiah integers', () {
      expect(formatRupiahInput(0), '0');
      expect(formatRupiahInput(14500), '14.500');
      expect(formatRupiahInput(1250000), '1.250.000');

      expect(parseRupiahInput('14.500'), 14500);
      expect(parseRupiahInput('Rp 14.500'), 14500);
      expect(parseRupiahInput('15000'), 15000);
      expect(parseRupiahInput('   '), isNull);
      expect(parseRupiahInput('abc'), isNull);
    });

    test('RupiahInputFormatter preserves cursor offset on mid-number edits and caps at 9 digits', () {
      const formatter = RupiahInputFormatter();

      // Ketik normal di akhir.
      final typed = formatter.formatEditUpdate(
        const TextEditingValue(text: '1.450', selection: TextSelection.collapsed(offset: 5)),
        const TextEditingValue(text: '1.4500', selection: TextSelection.collapsed(offset: 6)),
      );
      expect(typed.text, '14.500');
      expect(typed.selection.baseOffset, 6);

      // Sisip digit di tengah angka ('14.500' -> sisip '2' setelah '1' => '124.500', kursor di offset 2).
      final insertedMid = formatter.formatEditUpdate(
        const TextEditingValue(text: '14.500', selection: TextSelection.collapsed(offset: 1)),
        const TextEditingValue(text: '124.500', selection: TextSelection.collapsed(offset: 2)),
      );
      expect(insertedMid.text, '124.500');
      expect(insertedMid.selection.baseOffset, 2);

      // Sisip digit yang memicu titik pemisah baru ('123.500' -> sisip '4' setelah '3' => '1.234.500', offset 5).
      final insertedCrossSep = formatter.formatEditUpdate(
        const TextEditingValue(text: '123.500', selection: TextSelection.collapsed(offset: 3)),
        const TextEditingValue(text: '1234.500', selection: TextSelection.collapsed(offset: 4)),
      );
      expect(insertedCrossSep.text, '1.234.500');
      expect(insertedCrossSep.selection.baseOffset, 5);

      // Hapus digit di tengah ('12.500' -> hapus '2' => '1.500', offset 1).
      final deletedMid = formatter.formatEditUpdate(
        const TextEditingValue(text: '12.500', selection: TextSelection.collapsed(offset: 2)),
        const TextEditingValue(text: '1.500', selection: TextSelection.collapsed(offset: 1)),
      );
      expect(deletedMid.text, '1.500');
      expect(deletedMid.selection.baseOffset, 1);

      // Normalisasi nol di depan ('0' -> ketik '5' => '5', offset 1).
      final leadingZero = formatter.formatEditUpdate(
        const TextEditingValue(text: '0', selection: TextSelection.collapsed(offset: 1)),
        const TextEditingValue(text: '05', selection: TextSelection.collapsed(offset: 2)),
      );
      expect(leadingZero.text, '5');
      expect(leadingZero.selection.baseOffset, 1);

      // Batas aman 9 digit (<= 999.999.999).
      final pastedLong = formatter.formatEditUpdate(
        TextEditingValue.empty,
        const TextEditingValue(text: '123456789012', selection: TextSelection.collapsed(offset: 12)),
      );
      expect(pastedLong.text, '123.456.789');

      final blockedExtra = formatter.formatEditUpdate(
        const TextEditingValue(text: '999.999.999', selection: TextSelection.collapsed(offset: 11)),
        const TextEditingValue(text: '999.999.9991', selection: TextSelection.collapsed(offset: 12)),
      );
      expect(blockedExtra.text, '999.999.999');
    });
  });

  group('Layar 03 - AddProductScreen', () {
    testWidgets('creates a valid product, shows SnackBar, and pops with created Product', (tester) async {
      final h = await _pumpCrudApp(tester);
      final beforeCount = h.backend.products.length;

      await tester.tap(find.byKey(const Key('host-open-add')));
      await tester.pumpAndSettle();

      expect(find.text('Tambah Produk'), findsOneWidget);
      expect(find.text('Baru'), findsNothing);

      // Stok awal default kosong dengan hint '0' agar mengetik '24' menghasilkan '24' (bukan '024').
      final stockField = tester.widget<TextField>(find.byKey(const Key('product-initial-stock')));
      expect(stockField.controller?.text, isEmpty);
      expect(stockField.decoration?.hintText, '0');

      await tester.enterText(find.byKey(const Key('product-barcode')), '8992761134011');
      await tester.enterText(find.byKey(const Key('product-name')), 'Kopi Kapal Api 165gr');

      // Pilih satuan 'dus'.
      await tester.tap(find.byKey(const Key('product-unit')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('dus').last);
      await tester.pumpAndSettle();

      await tester.enterText(find.byKey(const Key('product-initial-stock')), '24');
      await tester.enterText(find.byKey(const Key('product-cost-price')), '12000');
      await tester.enterText(find.byKey(const Key('product-selling-price')), '14500');

      await tester.tap(find.byKey(const Key('product-save')));
      await tester.pumpAndSettle();

      expect(find.text('HOME_HOST'), findsOneWidget);
      expect(find.text('Produk berhasil ditambahkan.'), findsOneWidget);
      expect(h.backend.products.length, beforeCount + 1);
      final created = h.lastPoppedResult as Product?;
      expect(created, isNotNull);
      expect(created!.name, 'Kopi Kapal Api 165gr');
      expect(created.skuBarcode, '8992761134011');
      expect(created.unit, 'dus');
      expect(created.currentStock, 24);
      expect(created.costPrice, 12000);
      expect(created.sellingPrice, 14500);
      expect(created.status, ProductStatus.active);
      expect(created.syncStatus, SyncStatus.pending);
    });

    testWidgets('empty initial stock defaults to 0 on save and stock caps at 9 digits', (tester) async {
      final h = await _pumpCrudApp(tester);

      await tester.tap(find.byKey(const Key('host-open-add')));
      await tester.pumpAndSettle();

      // Cek batas 9 digit pada stok awal.
      await tester.enterText(find.byKey(const Key('product-initial-stock')), '123456789012');
      await tester.pump();
      expect(tester.widget<TextField>(find.byKey(const Key('product-initial-stock'))).controller?.text, '123456789');

      // Kosongkan stok awal -> tersimpan sebagai 0.
      await tester.enterText(find.byKey(const Key('product-initial-stock')), '');
      await tester.enterText(find.byKey(const Key('product-name')), 'Garam Dapur');
      await tester.enterText(find.byKey(const Key('product-selling-price')), '3500');
      await tester.tap(find.byKey(const Key('product-save')));
      await tester.pumpAndSettle();

      final created = h.lastPoppedResult as Product?;
      expect(created?.currentStock, 0);
    });

    testWidgets('shows validation errors when required fields are empty', (tester) async {
      final h = await _pumpCrudApp(tester);
      final beforeCount = h.backend.products.length;

      await tester.tap(find.byKey(const Key('host-open-add')));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('product-save')));
      await tester.pumpAndSettle();

      expect(find.text('Nama produk wajib diisi.'), findsOneWidget);
      expect(find.text('Harga jual wajib diisi.'), findsOneWidget);
      expect(h.backend.products.length, beforeCount);
    });

    testWidgets('attaches DuplicateBarcodeException directly to skuBarcode field and banner', (tester) async {
      final h = await _pumpCrudApp(tester);
      final existingBarcode = h.backend.products.first.skuBarcode!;

      await tester.tap(find.byKey(const Key('host-open-add')));
      await tester.pumpAndSettle();

      await tester.enterText(find.byKey(const Key('product-barcode')), existingBarcode);
      await tester.enterText(find.byKey(const Key('product-name')), 'Produk Duplikat');
      await tester.enterText(find.byKey(const Key('product-selling-price')), '10000');

      await tester.tap(find.byKey(const Key('product-save')));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('product-form-error')), findsOneWidget);
      final barcodeField = tester.widget<TextField>(find.byKey(const Key('product-barcode')));
      expect(barcodeField.decoration?.errorText, contains(existingBarcode));
    });

    testWidgets('shows inline error when business is inactive', (tester) async {
      final h = await _pumpCrudApp(tester);
      h.backend.setBusinessStatus(kDemoSession.businessId, BusinessStatus.inactive);

      await tester.tap(find.byKey(const Key('host-open-add')));
      await tester.pumpAndSettle();

      await tester.enterText(find.byKey(const Key('product-name')), 'Teh Celup');
      await tester.enterText(find.byKey(const Key('product-selling-price')), '8000');
      await tester.tap(find.byKey(const Key('product-save')));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('product-form-error')), findsOneWidget);
      expect(find.textContaining('tidak aktif'), findsOneWidget);
    });

    testWidgets('catches unexpected non-AppException via messageOf', (tester) async {
      await _pumpCrudApp(tester, productOverride: _ThrowingProductRepository());

      await tester.tap(find.byKey(const Key('host-open-add')));
      await tester.pumpAndSettle();

      await tester.enterText(find.byKey(const Key('product-name')), 'Teh Botol');
      await tester.enterText(find.byKey(const Key('product-selling-price')), '5000');
      await tester.tap(find.byKey(const Key('product-save')));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('product-form-error')), findsOneWidget);
      expect(find.text('Terjadi kesalahan tak terduga.'), findsOneWidget);
    });

    testWidgets('prefills barcode when initialBarcode is provided', (tester) async {
      await _pumpCrudApp(tester);

      await tester.tap(find.byKey(const Key('host-open-add-barcode')));
      await tester.pumpAndSettle();

      final field = tester.widget<TextField>(find.byKey(const Key('product-barcode')));
      expect(field.controller?.text, '8990001112223');
    });

    testWidgets('picks barcode via /scan?mode=pick and populates field', (tester) async {
      await _pumpCrudApp(tester, mockedScanBarcode: '8991234567890');

      await tester.tap(find.byKey(const Key('host-open-add')));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('product-scan-barcode')));
      await tester.pumpAndSettle();

      expect(find.text('SCAN_MODE_pick'), findsOneWidget);

      await tester.tap(find.byKey(const Key('mock-scan-return')));
      await tester.pumpAndSettle();

      final field = tester.widget<TextField>(find.byKey(const Key('product-barcode')));
      expect(field.controller?.text, '8991234567890');
    });
  });

  group('Layar 07 - ProductDetailScreen', () {
    testWidgets('displays summary card and updates product while preserving currentStock', (tester) async {
      final h = await _pumpCrudApp(tester);
      final target = h.backend.products.first;
      final originalStock = target.currentStock;

      final pushFuture = h.router.push<Product>(AppRoutes.product(target.id));
      await tester.pumpAndSettle();

      expect(find.text('Detail Produk'), findsOneWidget);
      expect(find.text('Mode Edit'), findsNothing);
      expect(find.text('SKU ${target.skuBarcode}'), findsOneWidget);
      expect(find.text('Stok saat ini'), findsOneWidget);
      expect(find.byKey(const Key('product-current-stock')), findsOneWidget);
      expect(find.text('$originalStock'), findsOneWidget);
      expect(find.textContaining('· '), findsOneWidget);
      expect(find.byKey(const Key('product-initial-stock')), findsNothing);

      await tester.enterText(find.byKey(const Key('product-name')), 'Kopi Susu Special');
      await tester.enterText(find.byKey(const Key('product-barcode')), '8990000999888');
      await tester.enterText(find.byKey(const Key('product-cost-price')), '9000');
      await tester.enterText(find.byKey(const Key('product-selling-price')), '16500');

      final saveBtn = find.byKey(const Key('product-update'));
      await tester.ensureVisible(saveBtn);
      await tester.tap(saveBtn);
      await tester.pumpAndSettle();

      final popped = await pushFuture;
      expect(popped, isNotNull);
      final stored = h.backend.findProduct(kDemoSession.businessId, target.id)!;
      expect(stored.name, 'Kopi Susu Special');
      expect(stored.skuBarcode, '8990000999888');
      expect(stored.costPrice, 9000);
      expect(stored.sellingPrice, 16500);
      expect(stored.currentStock, originalStock);
      expect(stored.syncStatus, SyncStatus.pending);
    });

    testWidgets('shows FAILED sync error card with retry button calling retryFailed', (tester) async {
      final h = await _pumpCrudApp(tester);
      final target = h.backend.products.first;
      h.backend.replaceProduct(target.copyWith(syncStatus: SyncStatus.failed, syncErrorCode: 'DUPLICATE_BARCODE'));
      h.backend.notify();

      h.router.go(AppRoutes.product(target.id));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('product-sync-error')), findsOneWidget);
      expect(find.textContaining('Barcode sudah dipakai produk lain.'), findsOneWidget);
      expect(find.byKey(const Key('product-sync-retry')), findsOneWidget);

      await tester.tap(find.byKey(const Key('product-sync-retry')));
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('product-sync-error')), findsNothing);
      expect(h.backend.findProduct(kDemoSession.businessId, target.id)!.syncStatus, SyncStatus.synced);
    });

    testWidgets('picks barcode via /scan?mode=pick on edit screen', (tester) async {
      final h = await _pumpCrudApp(tester, mockedScanBarcode: '8995554443332');
      final target = h.backend.products.first;

      h.router.go(AppRoutes.product(target.id));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('product-scan-barcode')));
      await tester.pumpAndSettle();
      expect(find.text('SCAN_MODE_pick'), findsOneWidget);

      await tester.tap(find.byKey(const Key('mock-scan-return')));
      await tester.pumpAndSettle();

      final field = tester.widget<TextField>(find.byKey(const Key('product-barcode')));
      expect(field.controller?.text, '8995554443332');
    });

    testWidgets('catches duplicate barcode on update and attaches to field and banner', (tester) async {
      final h = await _pumpCrudApp(tester);
      final first = h.backend.products[0];
      final secondBarcode = h.backend.products[1].skuBarcode!;

      h.router.go(AppRoutes.product(first.id));
      await tester.pumpAndSettle();

      await tester.enterText(find.byKey(const Key('product-barcode')), secondBarcode);
      final saveBtn = find.byKey(const Key('product-update'));
      await tester.ensureVisible(saveBtn);
      await tester.tap(saveBtn);
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('product-form-error')), findsOneWidget);
      final barcodeField = tester.widget<TextField>(find.byKey(const Key('product-barcode')));
      expect(barcodeField.decoration?.errorText, contains('sudah dipakai'));
    });

    testWidgets('archive dialog cancel keeps ACTIVE, confirm archives and pops', (tester) async {
      final h = await _pumpCrudApp(tester);
      final target = h.backend.products.first;

      final pushFuture = h.router.push<void>(AppRoutes.product(target.id));
      await tester.pumpAndSettle();

      // Tap archive, then cancel.
      final archiveBtn = find.byKey(const Key('product-archive'));
      await tester.ensureVisible(archiveBtn);
      await tester.tap(archiveBtn);
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('archive-confirm-dialog')), findsOneWidget);
      expect(find.textContaining('Riwayat transaksi tetap terjaga'), findsOneWidget);

      await tester.tap(find.text('Batal'));
      await tester.pumpAndSettle();

      expect(h.backend.findProduct(kDemoSession.businessId, target.id)!.status, ProductStatus.active);
      expect(find.text('Detail Produk'), findsOneWidget);

      // Tap archive again, then confirm.
      await tester.ensureVisible(archiveBtn);
      await tester.tap(archiveBtn);
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('archive-confirm-yes')));
      await tester.pumpAndSettle();
      await pushFuture;

      expect(find.text('HOME_HOST'), findsOneWidget);
      final stored = h.backend.findProduct(kDemoSession.businessId, target.id)!;
      expect(stored.status, ProductStatus.archived);
      expect(stored.syncStatus, SyncStatus.pending);
    });

    testWidgets('archived product displays Diarsipkan badge, read-only notice, and disables inputs', (tester) async {
      final h = await _pumpCrudApp(tester);
      final archived = h.backend.products.firstWhere((p) => p.status == ProductStatus.archived);

      h.router.go(AppRoutes.product(archived.id));
      await tester.pumpAndSettle();

      expect(find.text('Diarsipkan'), findsOneWidget);
      expect(find.text('Mode Edit'), findsNothing);
      expect(find.text('Produk sudah diarsipkan (hanya baca).'), findsOneWidget);
      expect(find.text('ARCHIVED'), findsOneWidget);

      final nameField = tester.widget<TextField>(find.byKey(const Key('product-name')));
      final barcodeField = tester.widget<TextField>(find.byKey(const Key('product-barcode')));
      final costField = tester.widget<TextField>(find.byKey(const Key('product-cost-price')));
      final sellField = tester.widget<TextField>(find.byKey(const Key('product-selling-price')));
      final scanBtn = tester.widget<FilledButton>(find.byKey(const Key('product-scan-barcode')));
      final unitDropdown = tester.widget<DropdownButton<String>>(find.byKey(const Key('product-unit')));
      final updateBtn = tester.widget<FilledButton>(find.byKey(const Key('product-update')));
      final archiveBtn = tester.widget<TextButton>(find.byKey(const Key('product-archive')));

      expect(nameField.enabled, isFalse);
      expect(barcodeField.enabled, isFalse);
      expect(costField.enabled, isFalse);
      expect(sellField.enabled, isFalse);
      expect(scanBtn.onPressed, isNull);
      expect(unitDropdown.onChanged, isNull);
      expect(updateBtn.onPressed, isNull);
      expect(archiveBtn.onPressed, isNull);
    });

    testWidgets('unarchive flow restores archived product to active and makes form editable again', (tester) async {
      final h = await _pumpCrudApp(tester);
      final target = h.backend.products.first;
      h.backend.replaceProduct(target.copyWith(status: ProductStatus.archived));
      h.backend.notify();

      h.router.go(AppRoutes.product(target.id));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('product-unarchive')), findsOneWidget);
      await tester.tap(find.byKey(const Key('product-unarchive')));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('unarchive-confirm-dialog')), findsOneWidget);
      await tester.tap(find.byKey(const Key('unarchive-confirm-yes')));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('product-archived-notice')), findsNothing);
      final restored = h.backend.products.firstWhere((p) => p.id == target.id);
      expect(restored.status, ProductStatus.active);
      expect(tester.widget<TextField>(find.byKey(const Key('product-name'))).enabled, isTrue);
    });

    testWidgets('unknown productId shows not-found message without crashing', (tester) async {
      final h = await _pumpCrudApp(tester);

      h.router.go(AppRoutes.product('tidak-ditemukan'));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('product-not-found')), findsOneWidget);
    });

    testWidgets('renders cleanly without overflow on narrow 320x568 viewport', (tester) async {
      final h = await _pumpCrudApp(tester, physicalSize: const Size(320, 568), devicePixelRatio: 1);
      final target = h.backend.products.first;

      h.router.go(AppRoutes.product(target.id));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });
  });
}
