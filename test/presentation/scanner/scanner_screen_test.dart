import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:stokflow/core/di/providers.dart';
import 'package:stokflow/core/errors/app_exception.dart';
import 'package:stokflow/core/router/app_router.dart';
import 'package:stokflow/core/theme/app_theme.dart';
import 'package:stokflow/dev/fakes/demo_seed.dart';
import 'package:stokflow/dev/fakes/fake_backend.dart';
import 'package:stokflow/dev/fakes/in_memory_product_repository.dart';
import 'package:stokflow/domain/entities/enums.dart';
import 'package:stokflow/domain/entities/inputs.dart';
import 'package:stokflow/domain/entities/product.dart';
import 'package:stokflow/domain/repositories/product_repository.dart';
import 'package:stokflow/domain/validation/product_input_validator.dart';
import 'package:stokflow/presentation/scanner/scanner_screen.dart';

class _ScannerHarness {
  _ScannerHarness({required this.backend, required this.router, required this.emitCode, required this.pushedLocations});

  final FakeBackend backend;
  final GoRouter router;
  final void Function(String code) emitCode;
  final List<String> pushedLocations;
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

Future<_ScannerHarness> _pumpScanner(
  WidgetTester tester, {
  bool pickOnly = false,
  bool useProviderOverride = false,
  Size physicalSize = const Size(1170, 2532),
  double devicePixelRatio = 3,
  void Function(String?)? onPicked,
  ProductRepository Function(ProductRepository inner)? wrapProductRepo,
}) async {
  tester.view
    ..physicalSize = physicalSize
    ..devicePixelRatio = devicePixelRatio;
  addTearDown(tester.view.reset);

  final backend = FakeBackend();
  await seedDemoData(backend);

  final baseProductRepo = InMemoryProductRepository(backend, backend.requireSession);
  final productRepo = wrapProductRepo != null ? wrapProductRepo(baseProductRepo) : baseProductRepo;

  void Function(String code)? triggerDetect;
  final pushedLocations = <String>[];

  Widget fakeView(BuildContext _, void Function(String code) onDetectCode) {
    triggerDetect = onDetectCode;
    return const ColoredBox(color: Color(0xFF0F172A));
  }

  final router = GoRouter(
    initialLocation: pickOnly ? '/origin' : AppRoutes.scan,
    routes: [
      GoRoute(
        path: '/origin',
        builder: (context, _) => Scaffold(
          body: Center(
            child: FilledButton(
              key: const Key('open-picker'),
              onPressed: () async {
                final picked = await context.push<String>('${AppRoutes.scan}?mode=pick');
                onPicked?.call(picked);
              },
              child: const Text('Buka Scanner'),
            ),
          ),
        ),
      ),
      GoRoute(
        path: AppRoutes.home,
        builder: (_, _) => const Scaffold(body: Text('HOME_ROUTE')),
      ),
      GoRoute(
        path: AppRoutes.scan,
        builder: (_, state) => ScannerScreen(
          pickOnly: pickOnly || state.uri.queryParameters['mode'] == 'pick',
          scannerBuilder: useProviderOverride ? null : fakeView,
        ),
      ),
      GoRoute(
        path: AppRoutes.newTransaction,
        builder: (_, state) {
          pushedLocations.add(state.uri.toString());
          return Scaffold(body: Text('TX:${state.uri}'));
        },
      ),
      GoRoute(
        path: AppRoutes.newProduct,
        builder: (_, state) {
          pushedLocations.add(state.uri.toString());
          return Scaffold(body: Text('NEW_PRODUCT:${state.uri}'));
        },
      ),
      GoRoute(
        path: '/products/:id',
        builder: (_, state) {
          pushedLocations.add(state.uri.toString());
          return Scaffold(body: Text('DETAIL:${state.uri}'));
        },
      ),
    ],
  );
  addTearDown(router.dispose);

  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        productRepositoryProvider.overrideWithValue(productRepo),
        if (useProviderOverride) scannerViewBuilderProvider.overrideWithValue(fakeView),
      ],
      child: MaterialApp.router(theme: buildAppTheme(), routerConfig: router),
    ),
  );
  await tester.pumpAndSettle();

  if (pickOnly) {
    await tester.tap(find.byKey(const Key('open-picker')));
    await tester.pumpAndSettle();
  }

  return _ScannerHarness(
    backend: backend,
    router: router,
    emitCode: (code) => triggerDetect!.call(code),
    pushedLocations: pushedLocations,
  );
}

void main() {
  testWidgets('menampilkan judul Scan Barcode, tombol Flash nonaktif tanpa kamera, petunjuk, dan Input Manual', (
    tester,
  ) async {
    await _pumpScanner(tester);

    expect(find.text('Scan Barcode'), findsOneWidget);
    expect(find.text('Flash'), findsOneWidget);
    expect(find.text('Arahkan ke barcode produk'), findsOneWidget);
    expect(find.byKey(const Key('scanner-back')), findsOneWidget);
    expect(find.byKey(const Key('scanner-flash')), findsOneWidget);
    expect(find.byKey(const Key('scanner-manual-input')), findsOneWidget);

    final flashButton = tester.widget<TextButton>(find.byKey(const Key('scanner-flash')));
    expect(flashButton.onPressed, isNull);

    // Mengetuk Flash yang nonaktif tidak boleh crash.
    await tester.tap(find.byKey(const Key('scanner-flash')));
    await tester.pump();
    expect(find.text('Scan Barcode'), findsOneWidget);
  });

  testWidgets('scan barcode produk aktif menampilkan kartu KETEMU dan navigasi ke transaksi atau detail', (
    tester,
  ) async {
    final h = await _pumpScanner(tester);
    final kopi = h.backend.products.firstWhere((p) => p.skuBarcode == '8992753123456');

    h.emitCode('  8992753123456  ');
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('scanner-found-card')), findsOneWidget);
    expect(find.text('Ditemukan · 8992753123456'), findsOneWidget);
    expect(find.text(kopi.name), findsOneWidget);
    expect(find.text('Stok di rak: ${kopi.currentStock} ${kopi.unit} · Rp 15.000'), findsOneWidget);

    await tester.tap(find.byKey(const Key('scanner-add-to-cart')));
    await tester.pumpAndSettle();

    expect(h.pushedLocations.last, '${AppRoutes.newTransaction}?productId=${kopi.id}');
    expect(find.text('TX:${AppRoutes.newTransaction}?productId=${kopi.id}'), findsOneWidget);
  });

  testWidgets('tombol Lihat Detail Produk navigasi ke halaman detail produk', (tester) async {
    final h = await _pumpScanner(tester);
    final kopi = h.backend.products.firstWhere((p) => p.skuBarcode == '8992753123456');

    h.emitCode('8992753123456');
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('scanner-view-detail')));
    await tester.pumpAndSettle();

    expect(h.pushedLocations.last, AppRoutes.product(kopi.id));
    expect(find.text('DETAIL:${AppRoutes.product(kopi.id)}'), findsOneWidget);
  });

  testWidgets('scan barcode tidak dikenal menampilkan TIDAK DITEMUKAN dan navigasi ke tambah produk', (tester) async {
    final h = await _pumpScanner(tester);

    h.emitCode('8990001112223');
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('scanner-not-found-card')), findsOneWidget);
    expect(find.text('Tidak ditemukan · 8990001112223'), findsOneWidget);
    expect(find.text('Produk belum terdaftar'), findsOneWidget);
    expect(find.text('Barcode tidak ditemukan di katalog aktif.'), findsOneWidget);

    await tester.tap(find.byKey(const Key('scanner-create-product')));
    await tester.pumpAndSettle();

    expect(h.pushedLocations.last, '${AppRoutes.newProduct}?barcode=8990001112223');
    expect(find.text('NEW_PRODUCT:${AppRoutes.newProduct}?barcode=8990001112223'), findsOneWidget);
  });

  testWidgets('Scan Barang Lain membersihkan kartu hasil dan mengizinkan scan kedua', (tester) async {
    final h = await _pumpScanner(tester);

    h.emitCode('8992753123456');
    await tester.pumpAndSettle();
    expect(find.text('Ditemukan · 8992753123456'), findsOneWidget);

    // Deteksi cepat berulang saat kartu tampil harus diabaikan.
    h.emitCode('8999999000011');
    await tester.pumpAndSettle();
    expect(find.text('Ditemukan · 8992753123456'), findsOneWidget);
    expect(find.text('Ditemukan · 8999999000011'), findsNothing);

    await tester.tap(find.byKey(const Key('scanner-rescan')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('scanner-found-card')), findsNothing);

    h.emitCode('8999999000011');
    await tester.pumpAndSettle();
    expect(find.text('Ditemukan · 8999999000011'), findsOneWidget);
    expect(find.text('Minyak Goreng 1L'), findsOneWidget);
  });

  testWidgets('mode pickOnly langsung pop membawa kode barcode', (tester) async {
    String? pickedCode;
    final h = await _pumpScanner(tester, pickOnly: true, onPicked: (code) => pickedCode = code);

    // String kosong diabaikan.
    h.emitCode('   ');
    await tester.pumpAndSettle();
    expect(pickedCode, isNull);
    expect(find.text('Scan Barcode'), findsOneWidget);

    h.emitCode(' 8992753123456 ');
    await tester.pumpAndSettle();

    expect(pickedCode, '8992753123456');
    expect(find.byKey(const Key('open-picker')), findsOneWidget);
  });

  testWidgets('dialog Input Manual memvalidasi kosong, membatasi panjang barcode, dan mencari produk', (tester) async {
    await _pumpScanner(tester);

    await tester.tap(find.byKey(const Key('scanner-manual-input')));
    await tester.pumpAndSettle();

    expect(find.text('Input Barcode Manual'), findsOneWidget);

    // Submit kosong menampilkan pesan error.
    await tester.tap(find.byKey(const Key('scanner-manual-submit')));
    await tester.pumpAndSettle();
    expect(find.text('Kode barcode atau SKU wajib diisi.'), findsOneWidget);

    // Panjang input dibatasi maksimal kMaxBarcodeLength (64 karakter).
    await tester.enterText(find.byKey(const Key('scanner-manual-field')), '9' * (kMaxBarcodeLength + 20));
    await tester.pump();
    final field = tester.widget<TextField>(find.byKey(const Key('scanner-manual-field')));
    expect(field.controller!.text.length, kMaxBarcodeLength);

    // Masukkan barcode valid dan cari.
    await tester.enterText(find.byKey(const Key('scanner-manual-field')), '8999999000028');
    await tester.tap(find.byKey(const Key('scanner-manual-submit')));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('scanner-found-card')), findsOneWidget);
    expect(find.text('Ditemukan · 8999999000028'), findsOneWidget);
    expect(find.text('Beras Pandan Wangi 5kg'), findsOneWidget);
  });

  testWidgets('dialog Input Manual pada mode pickOnly langsung pop membawa kode', (tester) async {
    String? pickedCode;
    await _pumpScanner(tester, pickOnly: true, onPicked: (code) => pickedCode = code);

    await tester.tap(find.byKey(const Key('scanner-manual-input')));
    await tester.pumpAndSettle();

    expect(find.text('Gunakan'), findsOneWidget);
    await tester.enterText(find.byKey(const Key('scanner-manual-field')), ' 8999999000011 ');
    await tester.tap(find.byKey(const Key('scanner-manual-submit')));
    await tester.pumpAndSettle();

    expect(pickedCode, '8999999000011');
    expect(find.byKey(const Key('open-picker')), findsOneWidget);
  });

  testWidgets('override scannerViewBuilderProvider menyuntikkan preview palsu tanpa parameter scannerBuilder', (
    tester,
  ) async {
    final h = await _pumpScanner(tester, useProviderOverride: true);

    expect(find.text('Arahkan ke barcode produk'), findsOneWidget);
    h.emitCode('8992753123456');
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('scanner-found-card')), findsOneWidget);
    expect(find.text('Ditemukan · 8992753123456'), findsOneWidget);
  });

  testWidgets('error dari findByBarcode menampilkan SnackBar tanpa crash', (tester) async {
    final h = await _pumpScanner(
      tester,
      wrapProductRepo: (inner) =>
          _FailingBarcodeProductRepository(inner, const UnexpectedException('Gagal membaca database lokal.')),
    );

    h.emitCode('8992753123456');
    await tester.pumpAndSettle();

    expect(find.text('Gagal membaca database lokal.'), findsOneWidget);
    expect(find.byKey(const Key('scanner-found-card')), findsNothing);
  });

  testWidgets('izin kamera ditolak menampilkan _CameraErrorView, Flash nonaktif, Input Manual & resume izin jalan', (
    tester,
  ) async {
    tester.view
      ..physicalSize = const Size(1170, 2532)
      ..devicePixelRatio = 3;
    addTearDown(tester.view.reset);

    const methodChannel = MethodChannel('dev.steenbakker.mobile_scanner/scanner/method');
    const eventChannel = MethodChannel('dev.steenbakker.mobile_scanner/scanner/event');
    const orientationChannel = MethodChannel('dev.steenbakker.mobile_scanner/scanner/deviceOrientation');

    var permissionGranted = false;
    var pauseCount = 0;
    var startCount = 0;

    final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(eventChannel, (_) async => null);
    messenger.setMockMethodCallHandler(orientationChannel, (_) async => null);
    messenger.setMockMethodCallHandler(methodChannel, (call) async {
      switch (call.method) {
        case 'state':
          return permissionGranted ? 1 : 2;
        case 'request':
          return permissionGranted;
        case 'start':
          startCount++;
          return <String, Object?>{
            'textureId': 1,
            'cameraDirection': 1,
            'numberOfCameras': 2,
            'currentTorchState': TorchState.off.rawValue,
            'size': <String, Object?>{'width': 640.0, 'height': 480.0},
            'handlesCropAndRotation': true,
            'naturalDeviceOrientation': 'PORTRAIT_UP',
            'sensorOrientation': 90,
          };
        case 'pause':
          pauseCount++;
          return null;
        case 'stop':
        case 'dispose':
        case 'toggleTorch':
          return null;
      }
      return null;
    });
    addTearDown(() {
      messenger.setMockMethodCallHandler(methodChannel, null);
      messenger.setMockMethodCallHandler(eventChannel, null);
      messenger.setMockMethodCallHandler(orientationChannel, null);
      MobileScannerController.resetPlatformSessionOwner();
    });

    final backend = FakeBackend();
    await seedDemoData(backend);

    final router = GoRouter(
      initialLocation: AppRoutes.scan,
      routes: [GoRoute(path: AppRoutes.scan, builder: (_, _) => const ScannerScreen())],
    );
    addTearDown(router.dispose);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          productRepositoryProvider.overrideWithValue(InMemoryProductRepository(backend, backend.requireSession)),
        ],
        child: MaterialApp.router(theme: buildAppTheme(), routerConfig: router),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Scan Barcode'), findsOneWidget);
    expect(find.byKey(const Key('scanner-camera-error')), findsOneWidget);
    expect(find.byKey(const Key('scanner-error-manual-input')), findsOneWidget);

    final disabledFlash = tester.widget<TextButton>(find.byKey(const Key('scanner-flash')));
    expect(disabledFlash.onPressed, isNull);

    // Input manual dari layar error tetap bisa mencari produk.
    await tester.tap(find.byKey(const Key('scanner-error-manual-input')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('scanner-manual-field')), '8992753123456');
    await tester.tap(find.byKey(const Key('scanner-manual-submit')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('scanner-found-card')), findsOneWidget);

    await tester.tap(find.byKey(const Key('scanner-rescan')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('scanner-camera-error')), findsOneWidget);

    // Setelah pengguna memberi izin kamera di Pengaturan dan kembali ke aplikasi (resumed),
    // kamera otomatis menyala ulang dan tombol Flash aktif kembali.
    permissionGranted = true;
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();

    expect(startCount, 1);
    expect(find.byKey(const Key('scanner-camera-error')), findsNothing);
    expect(find.text('Arahkan ke barcode produk'), findsOneWidget);
    final enabledFlash = tester.widget<TextButton>(find.byKey(const Key('scanner-flash')));
    expect(enabledFlash.onPressed, isNotNull);

    // Saat kartu hasil terbuka kamera dijeda; Scan Barang Lain menyalakan ulang kamera.
    await tester.tap(find.byKey(const Key('scanner-manual-input')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('scanner-manual-field')), '8992753123456');
    await tester.tap(find.byKey(const Key('scanner-manual-submit')));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('scanner-found-card')), findsOneWidget);
    expect(pauseCount, 1);

    await tester.tap(find.byKey(const Key('scanner-rescan')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('scanner-found-card')), findsNothing);
    expect(startCount, 2);
  });

  testWidgets('render aman tanpa overflow pada layar sempit 320dp', (tester) async {
    final h = await _pumpScanner(
      tester,
      physicalSize: const Size(640, 1136),
      devicePixelRatio: 2, // 320x568 logical dp
    );

    expect(find.text('Scan Barcode'), findsOneWidget);
    expect(tester.takeException(), isNull);

    h.emitCode('8992753123456');
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('scanner-found-card')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
