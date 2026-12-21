import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:stokflow/core/di/providers.dart';
import 'package:stokflow/core/observability/error_reporter.dart';
import 'package:stokflow/core/router/app_router.dart';
import 'package:stokflow/core/theme/app_theme.dart';
import 'package:stokflow/core/utils/report_sharer.dart';
import 'package:stokflow/dev/fakes/demo_seed.dart';
import 'package:stokflow/dev/fakes/fake_backend.dart';
import 'package:stokflow/dev/fakes/in_memory_audit_log_repository.dart';
import 'package:stokflow/dev/fakes/in_memory_auth_repository.dart';
import 'package:stokflow/dev/fakes/in_memory_product_repository.dart';
import 'package:stokflow/dev/fakes/in_memory_sync_repository.dart';
import 'package:stokflow/dev/fakes/in_memory_transaction_repository.dart';
import 'package:stokflow/domain/entities/auth_session.dart';
import 'package:stokflow/domain/entities/enums.dart';
import 'package:stokflow/domain/entities/inputs.dart';
import 'package:stokflow/presentation/audit/audit_log_screen.dart';
import 'package:stokflow/presentation/catalog/home_screen.dart';
import 'package:stokflow/presentation/catalog/product_detail_screen.dart';
import 'package:stokflow/presentation/catalog/product_tile.dart';
import 'package:stokflow/presentation/history/history_screen.dart';
import 'package:stokflow/presentation/history/transaction_detail_screen.dart';
import 'package:stokflow/presentation/profile/profile_screen.dart';
import 'package:stokflow/presentation/reports/reports_screen.dart';

class _RecordingReportSharer implements ReportSharer {
  final List<({String filename, Uint8List bytes, String mimeType, String? subject})> shared = [];

  @override
  Future<void> shareFile({
    required String filename,
    required Uint8List bytes,
    required String mimeType,
    String? subject,
  }) async {
    shared.add((filename: filename, bytes: bytes, mimeType: mimeType, subject: subject));
  }
}

const _staffSession = AuthSession(
  userId: 'demo-staff',
  userName: 'Rina Staf',
  businessId: 'demo-biz',
  businessCode: 'TMJ01',
  businessName: 'Toko Maju Jaya',
  role: UserRole.staff,
);

Future<({FakeBackend backend, _RecordingReportSharer sharer, ErrorReporter reporter})> _pumpScreen(
  WidgetTester tester, {
  required Widget home,
  FakeBackend? existingBackend,
  AuthSession? sessionOverride,
  Size surfaceSize = const Size(390, 844),
  bool seeded = true,
  bool withZeroStockProduct = false,
}) async {
  tester.view
    ..physicalSize = surfaceSize
    ..devicePixelRatio = 1;
  addTearDown(tester.view.reset);

  final backend = existingBackend ?? FakeBackend();
  if (existingBackend == null) {
    if (seeded) {
      await seedDemoData(backend);
    } else {
      backend.session = kDemoSession;
    }
    if (withZeroStockProduct) {
      await InMemoryProductRepository(backend, () => kDemoSession).create(
        const ProductInput(
          name: 'Sabun Kosong',
          unit: 'pcs',
          sellingPrice: 5000,
          costPrice: 3000,
          category: 'Kebersihan',
        ),
        initialStock: 0,
      );
    }
  }
  if (sessionOverride != null) {
    backend.session = sessionOverride;
  }

  final sharer = _RecordingReportSharer();
  final reporter = ErrorReporter(logToDeveloper: false);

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
      GoRoute(path: AppRoutes.reports, builder: (_, _) => const ReportsScreen()),
      GoRoute(path: AppRoutes.auditLogs, builder: (_, _) => const AuditLogScreen()),
      GoRoute(
        path: AppRoutes.scan,
        builder: (_, _) => const Scaffold(body: Text('SCAN')),
      ),
      GoRoute(
        path: AppRoutes.newProduct,
        builder: (_, _) => const Scaffold(body: Text('NEW_PRODUCT')),
      ),
      GoRoute(
        path: AppRoutes.newTransaction,
        builder: (_, _) => const Scaffold(body: Text('NEW_TX')),
      ),
      GoRoute(
        path: '/products/:id',
        builder: (_, state) => ProductDetailScreen(productId: state.pathParameters['id']!),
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
        syncRepositoryProvider.overrideWithValue(InMemorySyncRepository(backend, backend.requireSession)),
        reportSharerProvider.overrideWithValue(sharer),
        errorReporterProvider.overrideWithValue(reporter),
      ],
      child: MaterialApp.router(theme: buildAppTheme(), routerConfig: router),
    ),
  );
  await tester.pumpAndSettle();
  return (backend: backend, sharer: sharer, reporter: reporter);
}

void main() {
  group('ReportsScreen (Ringkasan Aset & Ekspor CSV)', () {
    testWidgets('menampilkan valuasi aset akurat, breakdown kategori, dan membagikan CSV + catat audit log', (
      tester,
    ) async {
      final h = await _pumpScreen(tester, home: const ReportsScreen());

      // Produk aktif demo:
      // kopi(32*8500=272000), minyak(55*14500=797500), beras(16*62000=992000), gula(28*15000=420000), mie(1*95000=95000)
      // Total Nilai Modal = 2.576.500
      expect(tester.widget<Text>(find.byKey(const Key('reports-total-cost'))).data, 'Rp 2.576.500');
      expect(tester.widget<Text>(find.byKey(const Key('reports-active-sku'))).data, '5');
      expect(tester.widget<Text>(find.byKey(const Key('reports-total-units'))).data, '132');
      expect(find.byKey(const Key('reports-category-breakdown')), findsOneWidget);
      expect(find.text('Sembako'), findsOneWidget);
      expect(find.text('Minuman'), findsOneWidget);

      // Bagikan CSV posisi stok -> ReportSharer menerima CSV dengan kolom modal + audit log tercatat.
      final shareBtn = find.byKey(const Key('reports-export-stock-share'));
      await tester.ensureVisible(shareBtn);
      await tester.pumpAndSettle();
      await tester.tap(shareBtn);
      await tester.pumpAndSettle();
      expect(find.text('Laporan posisi stok (CSV) siap dibagikan.'), findsOneWidget);

      expect(h.sharer.shared.length, 1);
      expect(h.sharer.shared.single.filename, endsWith('.csv'));
      expect(h.sharer.shared.single.mimeType, 'text/csv');
      expect(utf8.decode(h.sharer.shared.single.bytes), contains('Nilai Modal Aset'));
      expect(h.backend.auditLogs.any((l) => l.action == AuditAction.reportExported), isTrue);

      // Pindah ke format Excel (.xlsx) lalu bagikan posisi stok.
      ScaffoldMessenger.of(tester.element(find.byType(ReportsScreen))).hideCurrentSnackBar();
      await tester.pumpAndSettle();
      final excelChip = find.byKey(const Key('reports-format-excel'));
      await tester.ensureVisible(excelChip);
      await tester.tap(excelChip);
      await tester.pumpAndSettle();
      await tester.ensureVisible(shareBtn);
      await tester.tap(shareBtn);
      await tester.pumpAndSettle();
      expect(h.sharer.shared.length, 2);
      expect(h.sharer.shared.last.filename, endsWith('.xlsx'));
      expect(h.sharer.shared.last.bytes.take(2).toList(), [0x50, 0x4B]);

      // Pindah ke format PDF lalu bagikan riwayat transaksi.
      ScaffoldMessenger.of(tester.element(find.byType(ReportsScreen))).hideCurrentSnackBar();
      await tester.pumpAndSettle();
      final pdfChip = find.byKey(const Key('reports-format-pdf'));
      await tester.ensureVisible(pdfChip);
      await tester.tap(pdfChip);
      await tester.pumpAndSettle();
      final txShareBtn = find.byKey(const Key('reports-export-tx-share'));
      await tester.ensureVisible(txShareBtn);
      await tester.pumpAndSettle();
      await tester.tap(txShareBtn);
      await tester.pumpAndSettle();
      expect(h.sharer.shared.length, 3);
      expect(h.sharer.shared.last.filename, endsWith('.pdf'));
      expect(h.sharer.shared.last.mimeType, 'application/pdf');
      expect(ascii.decode(h.sharer.shared.last.bytes.take(5).toList()), '%PDF-');
    });

    testWidgets('HistoryScreen dapat mengekspor riwayat transaksi dalam format Excel (.xlsx) dan PDF', (tester) async {
      final h = await _pumpScreen(tester, home: const HistoryScreen());

      // Buka sheet ekspor lalu pilih Excel (.xlsx).
      await tester.tap(find.byKey(const Key('history-export-csv')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('history-export-excel')));
      await tester.pumpAndSettle();
      expect(h.sharer.shared.length, 1);
      expect(h.sharer.shared.last.filename, endsWith('.xlsx'));
      expect(h.sharer.shared.last.bytes.take(2).toList(), [0x50, 0x4B]);

      // Tutup SnackBar lalu ekspor PDF.
      ScaffoldMessenger.of(tester.element(find.byType(HistoryScreen))).hideCurrentSnackBar();
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('history-export-csv')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('history-export-pdf')));
      await tester.pumpAndSettle();
      expect(h.sharer.shared.length, 2);
      expect(h.sharer.shared.last.filename, endsWith('.pdf'));
      expect(ascii.decode(h.sharer.shared.last.bytes.take(5).toList()), '%PDF-');
      expect(h.backend.auditLogs.where((l) => l.action == AuditAction.reportExported).length, 2);
    });

    testWidgets('menolak peran STAFF dan tidak merender angka nilai modal', (tester) async {
      await _pumpScreen(tester, home: const ReportsScreen(), sessionOverride: _staffSession);

      expect(find.byKey(const Key('reports-restricted')), findsOneWidget);
      expect(find.byKey(const Key('reports-total-cost')), findsNothing);
      expect(find.textContaining('2.576.500'), findsNothing);
    });

    testWidgets('tidak overflow pada layar sempit 320x568', (tester) async {
      await _pumpScreen(tester, home: const ReportsScreen(), surfaceSize: const Size(320, 568));
      expect(tester.takeException(), isNull);
    });
  });

  group('AuditLogScreen (Jejak Audit Aktivitas)', () {
    testWidgets('menampilkan catatan aktivitas terbaru dulu dan filter kategori bekerja', (tester) async {
      await _pumpScreen(tester, home: const AuditLogScreen());

      expect(find.text('Jejak Audit Aktivitas'), findsOneWidget);
      expect(find.textContaining('Barang Masuk'), findsWidgets);

      await tester.tap(find.byKey(const Key('audit-filter-products')));
      await tester.pumpAndSettle();
      expect(find.textContaining('Tambah produk'), findsWidgets);
      expect(find.textContaining('Barang Masuk #'), findsNothing);

      await tester.tap(find.byKey(const Key('audit-filter-reports')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('audit-empty')), findsOneWidget);
    });

    testWidgets('menolak peran STAFF mengakses jejak audit', (tester) async {
      await _pumpScreen(tester, home: const AuditLogScreen(), sessionOverride: _staffSession);
      expect(find.byKey(const Key('audit-restricted')), findsOneWidget);
    });
  });

  group('Catalog Filter Lanjutan & RBAC UI (STAFF vs OWNER)', () {
    testWidgets('HomeScreen memfilter berdasarkan status stok (Tersedia/Habis) dan Kategori', (tester) async {
      await _pumpScreen(tester, home: const HomeScreen(), withZeroStockProduct: true);

      // Total 6 produk aktif (5 demo + 1 Sabun Kosong).
      expect(find.byType(ProductTile), findsNWidgets(6));

      // Filter Habis -> hanya Sabun Kosong.
      await tester.tap(find.byKey(const Key('catalog-stock-out')));
      await tester.pumpAndSettle();
      expect(find.byType(ProductTile), findsOneWidget);
      expect(find.text('Sabun Kosong'), findsOneWidget);

      // Kembali ke Semua lalu pilih kategori Minuman lewat bottom sheet.
      await tester.tap(find.byKey(const Key('catalog-stock-all')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('catalog-category-filter')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('category-option-minuman')));
      await tester.pumpAndSettle();

      expect(find.byType(ProductTile), findsOneWidget);
      expect(find.text('Kopi Susu Gula Aren 250ml'), findsOneWidget);
    });

    testWidgets('RBAC UI: STAFF tidak melihat aksi Produk/Laporan, Harga Modal, maupun Modal transaksi', (
      tester,
    ) async {
      // 1. HomeScreen untuk STAFF.
      final h = await _pumpScreen(tester, home: const HomeScreen(), sessionOverride: _staffSession);
      expect(find.byKey(const Key('quick-stock-in')), findsOneWidget);
      expect(find.byKey(const Key('quick-stock-out')), findsOneWidget);
      expect(find.byKey(const Key('quick-add-product')), findsNothing);
      expect(find.byKey(const Key('quick-reports')), findsNothing);

      // 2. ProductDetailScreen untuk STAFF: zero harga modal & read-only.
      final kopi = h.backend.products.first;
      await _pumpScreen(
        tester,
        home: ProductDetailScreen(productId: kopi.id),
        existingBackend: h.backend,
        sessionOverride: _staffSession,
      );
      expect(find.byKey(const Key('product-staff-readonly-notice')), findsOneWidget);
      expect(find.byKey(const Key('product-cost-price')), findsNothing);
      expect(find.byKey(const Key('product-update')), findsNothing);
      expect(find.byKey(const Key('product-archive')), findsNothing);
      expect(find.textContaining('8.500'), findsNothing);

      // 3. TransactionDetailScreen untuk STAFF: tidak ada label Modal / unitCostSnapshot.
      final firstTx = h.backend.transactions.first;
      await _pumpScreen(
        tester,
        home: TransactionDetailScreen(transactionId: firstTx.id),
        existingBackend: h.backend,
        sessionOverride: _staffSession,
      );
      expect(find.textContaining('Modal '), findsNothing);
      expect(find.textContaining('8.500'), findsNothing);

      // 4. ProfileScreen untuk STAFF: label (Staf) & tidak ada bagian Operasional & Laporan.
      await _pumpScreen(
        tester,
        home: const ProfileScreen(),
        existingBackend: h.backend,
        sessionOverride: _staffSession,
      );
      expect(find.textContaining('(Staf)'), findsOneWidget);
      expect(find.byKey(const Key('profile-operations-card')), findsNothing);
    });

    testWidgets('ProfileScreen OWNER menampilkan Laporan, Audit, dan dialog Diagnostik ter-sanitasi', (tester) async {
      final copied = <String>[];
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        (call) async {
          if (call.method == 'Clipboard.setData') {
            copied.add((call.arguments as Map)['text'] as String);
          }
          return null;
        },
      );
      addTearDown(
        () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
          SystemChannels.platform,
          null,
        ),
      );

      final h = await _pumpScreen(tester, home: const ProfileScreen());
      h.reporter.record(
        source: ErrorSource.sync,
        error: StateError('secret'),
        context: 'Bearer eyJhbGciOiJIUzI1NiJ9.eyJzdWIiOiIxMjMifQ.sig999000',
      );

      expect(find.byKey(const Key('profile-operations-card')), findsOneWidget);
      expect(find.byKey(const Key('profile-open-reports')), findsOneWidget);
      expect(find.byKey(const Key('profile-open-audit')), findsOneWidget);

      final diagBtn = find.byKey(const Key('profile-diagnostics'));
      await tester.ensureVisible(diagBtn);
      await tester.tap(diagBtn);
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('diagnostics-dialog')), findsOneWidget);
      await tester.tap(find.byKey(const Key('diagnostics-copy')));
      await tester.pumpAndSettle();

      expect(copied, isNotEmpty);
      expect(copied.single, isNot(contains('eyJhbGci')));
      expect(copied.single, contains('[REDACTED]'));
    });
  });
}
