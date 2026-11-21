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
import 'package:stokflow/presentation/scanner/scanner_screen.dart';

class _ScannerHarness {
  _ScannerHarness({required this.backend, required this.router, required this.emitCode, required this.pushedLocations});

  final FakeBackend backend;
  final GoRouter router;
  final void Function(String code) emitCode;
  final List<String> pushedLocations;
}

Future<_ScannerHarness> _pumpScanner(
  WidgetTester tester, {
  bool pickOnly = false,
  void Function(String?)? onPicked,
}) async {
  tester.view
    ..physicalSize = const Size(1170, 2532)
    ..devicePixelRatio = 3;
  addTearDown(tester.view.reset);

  final backend = FakeBackend();
  await seedDemoData(backend);

  void Function(String code)? triggerDetect;
  final pushedLocations = <String>[];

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
          scannerBuilder: (_, onDetectCode) {
            triggerDetect = onDetectCode;
            return const ColoredBox(color: Color(0xFF0F172A));
          },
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
        productRepositoryProvider.overrideWithValue(InMemoryProductRepository(backend, backend.requireSession)),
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
  testWidgets('menampilkan judul Scan Barcode, tombol Flash, petunjuk, dan Input Manual', (tester) async {
    await _pumpScanner(tester);

    expect(find.text('Scan Barcode'), findsOneWidget);
    expect(find.text('Flash'), findsOneWidget);
    expect(find.text('Arahkan ke barcode produk'), findsOneWidget);
    expect(find.byKey(const Key('scanner-back')), findsOneWidget);
    expect(find.byKey(const Key('scanner-flash')), findsOneWidget);
    expect(find.byKey(const Key('scanner-manual-input')), findsOneWidget);

    // Mengetuk Flash tanpa hardware kamera tidak boleh crash.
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
    expect(find.text('KETEMU • 8992753123456'), findsOneWidget);
    expect(find.text(kopi.name), findsOneWidget);
    expect(find.text('Stok di rak: ${kopi.currentStock} ${kopi.unit} • Rp15.000'), findsOneWidget);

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
    expect(find.text('TIDAK DITEMUKAN • 8990001112223'), findsOneWidget);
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
    expect(find.text('KETEMU • 8992753123456'), findsOneWidget);

    // Deteksi cepat berulang saat kartu tampil harus diabaikan.
    h.emitCode('8999999000011');
    await tester.pumpAndSettle();
    expect(find.text('KETEMU • 8992753123456'), findsOneWidget);
    expect(find.text('KETEMU • 8999999000011'), findsNothing);

    await tester.tap(find.byKey(const Key('scanner-rescan')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('scanner-found-card')), findsNothing);

    h.emitCode('8999999000011');
    await tester.pumpAndSettle();
    expect(find.text('KETEMU • 8999999000011'), findsOneWidget);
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

  testWidgets('dialog Input Manual mencari barcode seperti hasil kamera', (tester) async {
    await _pumpScanner(tester);

    await tester.tap(find.byKey(const Key('scanner-manual-input')));
    await tester.pumpAndSettle();

    expect(find.text('Input Barcode Manual'), findsOneWidget);
    await tester.enterText(find.byKey(const Key('scanner-manual-field')), '8999999000028');
    await tester.tap(find.byKey(const Key('scanner-manual-submit')));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('scanner-found-card')), findsOneWidget);
    expect(find.text('KETEMU • 8999999000028'), findsOneWidget);
    expect(find.text('Beras Pandan Wangi 5kg'), findsOneWidget);
  });

  testWidgets('konstruktor default tanpa scannerBuilder aman dirender di widget test', (tester) async {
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
    expect(find.text('Flash'), findsOneWidget);
    expect(find.text('Arahkan ke barcode produk'), findsOneWidget);
  });
}
