import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:stokflow/core/di/providers.dart';
import 'package:stokflow/core/router/app_router.dart';
import 'package:stokflow/core/theme/app_theme.dart';
import 'package:stokflow/dev/fakes/demo_seed.dart';
import 'package:stokflow/dev/fakes/fake_backend.dart';
import 'package:stokflow/dev/fakes/in_memory_audit_log_repository.dart';
import 'package:stokflow/dev/fakes/in_memory_auth_repository.dart';
import 'package:stokflow/dev/fakes/in_memory_product_repository.dart';
import 'package:stokflow/dev/fakes/in_memory_staff_repository.dart';
import 'package:stokflow/dev/fakes/in_memory_sync_repository.dart';
import 'package:stokflow/dev/fakes/in_memory_transaction_repository.dart';
import 'package:stokflow/domain/entities/auth_session.dart';
import 'package:stokflow/domain/entities/enums.dart';
import 'package:stokflow/domain/entities/inputs.dart';
import 'package:stokflow/presentation/catalog/home_screen.dart';
import 'package:stokflow/presentation/catalog/product_tile.dart';
import 'package:stokflow/presentation/opname/stock_opname_screen.dart';
import 'package:stokflow/presentation/reports/reports_screen.dart';
import 'package:stokflow/presentation/staff/staff_management_screen.dart';

const _staffSession = AuthSession(
  userId: 'demo-staff',
  userName: 'Rina Staf',
  businessId: 'demo-biz',
  businessCode: 'TMJ01',
  businessName: 'Toko Maju Jaya',
  role: UserRole.staff,
);

Future<FakeBackend> _pumpApp(
  WidgetTester tester, {
  required Widget home,
  FakeBackend? existingBackend,
  AuthSession? sessionOverride,
  Size surfaceSize = const Size(390, 844),
}) async {
  tester.view
    ..physicalSize = surfaceSize
    ..devicePixelRatio = 1;
  addTearDown(tester.view.reset);

  final backend = existingBackend ?? FakeBackend();
  if (existingBackend == null) {
    await seedDemoData(backend);
  }
  if (sessionOverride != null) {
    backend.session = sessionOverride;
  }

  final router = GoRouter(
    initialLocation: '/target',
    routes: [
      GoRoute(path: '/target', builder: (_, _) => home),
      GoRoute(
        path: AppRoutes.home,
        builder: (_, _) => const Scaffold(body: Text('HOME')),
      ),
      GoRoute(
        path: AppRoutes.profile,
        builder: (_, _) => const Scaffold(body: Text('PROFILE')),
      ),
      GoRoute(path: AppRoutes.stockOpname, builder: (_, _) => const StockOpnameScreen()),
      GoRoute(path: AppRoutes.staff, builder: (_, _) => const StaffManagementScreen()),
      GoRoute(
        path: AppRoutes.scan,
        builder: (_, _) => const Scaffold(body: Text('SCAN')),
      ),
    ],
  );
  addTearDown(router.dispose);

  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        authRepositoryProvider.overrideWithValue(InMemoryAuthRepository(backend)),
        productRepositoryProvider.overrideWithValue(InMemoryProductRepository(backend, backend.requireSession)),
        transactionRepositoryProvider.overrideWithValue(InMemoryTransactionRepository(backend, backend.requireSession)),
        auditLogRepositoryProvider.overrideWithValue(InMemoryAuditLogRepository(backend, backend.requireSession)),
        staffRepositoryProvider.overrideWithValue(InMemoryStaffRepository(backend, backend.requireSession)),
        syncRepositoryProvider.overrideWithValue(InMemorySyncRepository(backend, backend.requireSession)),
      ],
      child: MaterialApp.router(theme: buildAppTheme(), routerConfig: router),
    ),
  );
  await tester.pumpAndSettle();
  return backend;
}

void main() {
  group('Fase 2 — StaffManagementScreen (Kelola Staf & Akses)', () {
    testWidgets('OWNER dapat tambah staf, cegah duplikat, toggle aktif/nonaktif, dan catat audit log', (tester) async {
      final backend = await _pumpApp(tester, home: const StaffManagementScreen());

      expect(find.byKey(const Key('staff-permissions-summary')), findsOneWidget);
      expect(find.byKey(const Key('staff-empty')), findsOneWidget);

      await tester.tap(find.byKey(const Key('staff-add-button')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('staff-add-sheet')), findsOneWidget);

      // Validasi kosong ditolak.
      await tester.tap(find.byKey(const Key('staff-save-button')));
      await tester.pumpAndSettle();
      expect(find.text('Nama staf wajib diisi.'), findsOneWidget);

      // Tambah staf valid.
      await tester.enterText(find.byKey(const Key('staff-name-input')), 'Rina Kasir');
      await tester.enterText(find.byKey(const Key('staff-identifier-input')), '081234567890');
      await tester.tap(find.byKey(const Key('staff-save-button')));
      await tester.pumpAndSettle();

      expect(find.text('Rina Kasir'), findsOneWidget);
      expect(find.text('081234567890 · Aktif'), findsOneWidget);
      expect(backend.staffMembers.length, 1);

      // Toggle nonaktif.
      final staffId = backend.staffMembers.single.id;
      await tester.tap(find.byKey(Key('staff-toggle-$staffId')));
      await tester.pumpAndSettle();
      expect(find.text('081234567890 · Nonaktif'), findsOneWidget);

      // Sembunyikan staf nonaktif -> daftar kosong.
      await tester.tap(find.byKey(const Key('staff-filter-toggle')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('staff-empty')), findsOneWidget);

      expect(
        backend.auditLogs.map((l) => l.action),
        containsAll([AuditAction.staffCreated, AuditAction.staffStatusChanged]),
      );
    });

    testWidgets('RBAC: peran STAFF diblokir mengakses Kelola Staf', (tester) async {
      await _pumpApp(tester, home: const StaffManagementScreen(), sessionOverride: _staffSession);
      expect(find.byKey(const Key('staff-restricted')), findsOneWidget);
    });
  });

  group('Fase 3A — StockOpnameScreen (Stock Opname Terpandu)', () {
    testWidgets('menghitung selisih surplus & defisit otomatis dan membuat transaksi STOCK_IN + STOCK_OUT atomik', (
      tester,
    ) async {
      final backend = await _pumpApp(tester, home: const StockOpnameScreen());
      final active = backend.products.where((p) => p.isActive).toList()
        ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
      final pSurplus = active[0]; // Beras Pandan Wangi 5kg (stok 16)
      final pDeficit = active[1]; // Gula Pasir 1kg (stok 28)
      final pExact = active[2]; // Kopi Susu Gula Aren 250ml (stok 32)
      final initialTxCount = backend.transactions.length;

      // Masukkan fisik +3 pada pSurplus, -4 pada pDeficit, dan tandai Sesuai pada pExact.
      await tester.enterText(find.byKey(Key('opname-qty-${pSurplus.id}')), '${pSurplus.currentStock + 3}');
      await tester.enterText(find.byKey(Key('opname-qty-${pDeficit.id}')), '${pDeficit.currentStock - 4}');
      await tester.tap(find.byKey(Key('opname-match-${pExact.id}')));
      await tester.pumpAndSettle();

      expect(find.text('Diperiksa: 3 / ${active.length} SKU · Selisih: 2 produk'), findsOneWidget);
      expect(find.textContaining('+3 ${pSurplus.unit}'), findsOneWidget);
      expect(find.textContaining('-4 ${pDeficit.unit}'), findsOneWidget);
      expect(find.textContaining('Sesuai'), findsOneWidget);

      // Terapkan penyesuaian via dialog konfirmasi.
      await tester.tap(find.byKey(const Key('opname-apply')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('opname-confirm-dialog')), findsOneWidget);

      await tester.tap(find.byKey(const Key('opname-confirm-yes')));
      await tester.pumpAndSettle();

      // 2 transaksi baru: 1 STOCK_IN (+3) & 1 STOCK_OUT (-4), stok akhir tepat sama dengan fisik.
      expect(backend.transactions.length, initialTxCount + 2);
      expect(backend.findProduct(kDemoSession.businessId, pSurplus.id)!.currentStock, pSurplus.currentStock + 3);
      expect(backend.findProduct(kDemoSession.businessId, pDeficit.id)!.currentStock, pDeficit.currentStock - 4);
      expect(backend.findProduct(kDemoSession.businessId, pExact.id)!.currentStock, pExact.currentStock);
      expect(backend.auditLogs.any((l) => l.action == AuditAction.stockOpnameRecorded), isTrue);
    });

    testWidgets('RBAC: peran STAFF diblokir mengakses Stock Opname', (tester) async {
      await _pumpApp(tester, home: const StockOpnameScreen(), sessionOverride: _staffSession);
      expect(find.byKey(const Key('opname-restricted')), findsOneWidget);
    });
  });

  group('Fase 3A — Low Stock Alert (minStock) di Beranda & Laporan', () {
    testWidgets('menampilkan chip Menipis di Beranda, penanda Min di ProductTile, dan peringatan di Laporan', (
      tester,
    ) async {
      final backend = FakeBackend();
      await seedDemoData(backend);
      await InMemoryProductRepository(backend, () => kDemoSession).create(
        const ProductInput(
          name: 'Teh Celup Tipis',
          unit: 'box',
          sellingPrice: 12000,
          costPrice: 9000,
          minStock: 10,
          category: 'Minuman',
        ),
        initialStock: 4,
      );

      // 1. Beranda: chip Menipis (1) muncul dan menyaring hanya produk menipis.
      await _pumpApp(tester, home: const HomeScreen(), existingBackend: backend);
      expect(find.byKey(const Key('catalog-stock-low')), findsOneWidget);
      expect(find.text('Menipis (1)'), findsOneWidget);

      await tester.tap(find.byKey(const Key('catalog-stock-low')));
      await tester.pumpAndSettle();
      expect(find.byType(ProductTile), findsOneWidget);
      expect(find.text('Teh Celup Tipis'), findsOneWidget);
      expect(find.text('box · Min 10'), findsOneWidget);

      // 2. Laporan: banner peringatan stok menipis muncul dengan tombol Opname.
      await _pumpApp(tester, home: const ReportsScreen(), existingBackend: backend);
      expect(find.byKey(const Key('reports-low-stock-alert')), findsOneWidget);
      expect(find.text('1 produk mencapai batas stok minimum.'), findsOneWidget);
    });
  });
}
