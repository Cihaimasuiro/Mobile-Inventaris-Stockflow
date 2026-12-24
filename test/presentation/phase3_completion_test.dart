import 'dart:convert';
import 'dart:typed_data';

import 'package:clock/clock.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:stokflow/core/di/providers.dart';
import 'package:stokflow/core/router/app_router.dart';
import 'package:stokflow/core/theme/app_theme.dart';
import 'package:stokflow/core/utils/report_sharer.dart';
import 'package:stokflow/core/utils/thermal_print_generator.dart';
import 'package:stokflow/dev/fakes/demo_seed.dart';
import 'package:stokflow/dev/fakes/fake_backend.dart';
import 'package:stokflow/dev/fakes/in_memory_audit_log_repository.dart';
import 'package:stokflow/dev/fakes/in_memory_auth_repository.dart';
import 'package:stokflow/dev/fakes/in_memory_batch_repository.dart';
import 'package:stokflow/dev/fakes/in_memory_category_repository.dart';
import 'package:stokflow/dev/fakes/in_memory_product_repository.dart';
import 'package:stokflow/dev/fakes/in_memory_purchase_order_repository.dart';
import 'package:stokflow/dev/fakes/in_memory_staff_repository.dart';
import 'package:stokflow/dev/fakes/in_memory_super_admin_repository.dart';
import 'package:stokflow/dev/fakes/in_memory_supplier_repository.dart';
import 'package:stokflow/dev/fakes/in_memory_sync_repository.dart';
import 'package:stokflow/dev/fakes/in_memory_transaction_repository.dart';
import 'package:stokflow/domain/entities/auth_session.dart';
import 'package:stokflow/domain/entities/enums.dart';
import 'package:stokflow/domain/entities/inputs.dart';
import 'package:stokflow/domain/entities/super_admin_models.dart';
import 'package:stokflow/presentation/admin/super_admin_screen.dart';
import 'package:stokflow/presentation/batches/batch_expiry_screen.dart';
import 'package:stokflow/presentation/catalog/product_detail_screen.dart';
import 'package:stokflow/presentation/history/transaction_detail_screen.dart';
import 'package:stokflow/presentation/reports/reports_screen.dart';
import 'package:stokflow/presentation/suppliers/purchase_order_screen.dart';
import 'package:stokflow/presentation/suppliers/supplier_management_screen.dart';

const _staffSession = AuthSession(
  userId: 'demo-staff',
  userName: 'Rina Staf',
  businessId: 'demo-biz',
  businessCode: 'TMJ01',
  businessName: 'Toko Maju Jaya',
  role: UserRole.staff,
);

const _adminSession = AuthSession(
  userId: 'super-admin-1',
  userName: 'Admin Platform',
  businessId: 'demo-biz',
  businessCode: 'PLATFORM',
  businessName: 'StokFlow HQ',
  role: UserRole.superAdmin,
);

class _RecordingSharer implements ReportSharer {
  final List<({String filename, Uint8List bytes, String mimeType})> shared = [];

  @override
  Future<void> shareFile({
    required String filename,
    required Uint8List bytes,
    required String mimeType,
    String? subject,
  }) async {
    shared.add((filename: filename, bytes: bytes, mimeType: mimeType));
  }
}

Future<({FakeBackend backend, _RecordingSharer sharer})> _pumpScreen(
  WidgetTester tester, {
  required Widget home,
  FakeBackend? existingBackend,
  AuthSession? sessionOverride,
}) async {
  tester.view
    ..physicalSize = const Size(390, 844)
    ..devicePixelRatio = 1;
  addTearDown(tester.view.reset);

  final backend = existingBackend ?? FakeBackend();
  if (existingBackend == null) {
    await seedDemoData(backend);
  }
  if (sessionOverride != null) {
    backend.session = sessionOverride;
  }
  final sharer = _RecordingSharer();

  final router = GoRouter(
    initialLocation: '/target',
    routes: [
      GoRoute(path: '/target', builder: (_, _) => home),
      GoRoute(
        path: AppRoutes.home,
        builder: (_, _) => const Scaffold(body: Text('HOME')),
      ),
      GoRoute(
        path: AppRoutes.history,
        builder: (_, _) => const Scaffold(body: Text('HISTORY')),
      ),
      GoRoute(
        path: AppRoutes.profile,
        builder: (_, _) => const Scaffold(body: Text('PROFILE')),
      ),
      GoRoute(path: AppRoutes.batches, builder: (_, _) => const BatchExpiryScreen()),
      GoRoute(path: AppRoutes.purchaseOrders, builder: (_, _) => const PurchaseOrderScreen()),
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
        categoryRepositoryProvider.overrideWithValue(InMemoryCategoryRepository(backend, backend.requireSession)),
        supplierRepositoryProvider.overrideWithValue(InMemorySupplierRepository(backend, backend.requireSession)),
        purchaseOrderRepositoryProvider.overrideWithValue(
          InMemoryPurchaseOrderRepository(backend, backend.requireSession),
        ),
        batchRepositoryProvider.overrideWithValue(InMemoryBatchRepository(backend, backend.requireSession)),
        superAdminRepositoryProvider.overrideWithValue(InMemorySuperAdminRepository(backend, backend.requireSession)),
        syncRepositoryProvider.overrideWithValue(InMemorySyncRepository(backend, backend.requireSession)),
        reportSharerProvider.overrideWithValue(sharer),
      ],
      child: MaterialApp.router(theme: buildAppTheme(), routerConfig: router),
    ),
  );
  await tester.pumpAndSettle();
  return (backend: backend, sharer: sharer);
}

void main() {
  group('Fase 3B — Cetak Struk Thermal & Label Barcode', () {
    test(
      'ThermalPrintGenerator menghasilkan PDF 58mm/80mm, ESC/POS bytes (RBAC-aware), dan label EAN-13/Code128',
      () async {
        final backend = FakeBackend();
        await seedDemoData(backend);
        final tx = backend.transactions.first;
        final prod = backend.products.firstWhere((p) => (p.skuBarcode ?? '').isNotEmpty);

        final pdf58 = await ThermalPrintGenerator.buildThermalReceiptPdf(
          transaction: tx,
          session: kDemoSession,
          paperWidthMm: 58,
        );
        expect(utf8.decode(pdf58.sublist(0, 4)), '%PDF');

        final pdf80 = await ThermalPrintGenerator.buildThermalReceiptPdf(
          transaction: tx,
          session: kDemoSession,
          paperWidthMm: 80,
        );
        expect(utf8.decode(pdf80.sublist(0, 4)), '%PDF');

        // ESC/POS: ESC @ init & GS V 66 0 cut; RBAC menyembunyikan Nilai Modal untuk STAFF.
        final ownerEsc = ThermalPrintGenerator.buildEscPosReceiptBytes(transaction: tx, session: kDemoSession);
        expect(ownerEsc.sublist(0, 2), [0x1B, 0x40]);
        expect(ownerEsc.sublist(ownerEsc.length - 4), [0x1D, 0x56, 0x42, 0x00]);
        expect(latin1.decode(ownerEsc), contains('Nilai Modal'));

        final staffEsc = ThermalPrintGenerator.buildEscPosReceiptBytes(transaction: tx, session: _staffSession);
        expect(latin1.decode(staffEsc), isNot(contains('Nilai Modal')));

        final labelPdf = await ThermalPrintGenerator.buildBarcodeLabelPdf(
          product: prod,
          session: kDemoSession,
          copies: 3,
        );
        expect(utf8.decode(labelPdf.sublist(0, 4)), '%PDF');

        final noBarcodeProd = prod.copyWith(skuBarcode: null);
        expect(
          () => ThermalPrintGenerator.buildBarcodeLabelPdf(product: noBarcodeProd, session: kDemoSession),
          throwsArgumentError,
        );
      },
    );

    testWidgets('TransactionDetailScreen & ProductDetailScreen membagikan struk thermal dan label barcode', (
      tester,
    ) async {
      final backend = FakeBackend();
      await seedDemoData(backend);
      final tx = backend.transactions.first;
      final prod = backend.products.firstWhere((p) => (p.skuBarcode ?? '').isNotEmpty);

      final h1 = await _pumpScreen(
        tester,
        home: TransactionDetailScreen(transactionId: tx.id),
        existingBackend: backend,
      );
      await tester.tap(find.byKey(const Key('detail-print-receipt')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('thermal-receipt-sheet')), findsOneWidget);
      await tester.tap(find.byKey(const Key('print-receipt-escpos')));
      await tester.pumpAndSettle();
      expect(h1.sharer.shared.single.filename, endsWith('.bin'));

      final h2 = await _pumpScreen(
        tester,
        home: ProductDetailScreen(productId: prod.id),
        existingBackend: backend,
      );
      await tester.tap(find.byKey(const Key('product-print-label')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('barcode-label-sheet')), findsOneWidget);
      await tester.tap(find.byKey(const Key('barcode-copies-4')));
      await tester.pumpAndSettle();
      expect(h2.sharer.shared.single.filename, endsWith('_4x.pdf'));
    });
  });

  group('Fase 3B — Supplier & Purchase Order (PO)', () {
    testWidgets('OWNER dapat CRUD Supplier, buat PO, dan Terima Barang otomatis menambah stok via STOCK_IN', (
      tester,
    ) async {
      final h = await _pumpScreen(tester, home: const SupplierManagementScreen());
      expect(find.byKey(const Key('suppliers-empty')), findsOneWidget);

      // Tambah supplier.
      await tester.tap(find.byKey(const Key('supplier-add-button')));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const Key('supplier-name-input')), 'CV Jaya Abadi');
      await tester.enterText(find.byKey(const Key('supplier-phone-input')), '081299998888');
      await tester.tap(find.byKey(const Key('supplier-save-button')));
      await tester.pumpAndSettle();
      expect(find.text('CV Jaya Abadi'), findsOneWidget);
      expect(h.backend.suppliers.length, 1);

      // Buka Purchase Order & buat PO baru (daftar produk diurutkan A-Z oleh repository).
      final activeSorted = h.backend.products.where((p) => p.isActive).toList()
        ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
      final firstProduct = activeSorted.first;
      final stockBefore = firstProduct.currentStock;
      final txCountBefore = h.backend.transactions.length;

      await _pumpScreen(tester, home: const PurchaseOrderScreen(), existingBackend: h.backend);
      await tester.tap(find.byKey(const Key('po-add-button')));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const Key('po-qty-input')), '7');
      await tester.tap(find.byKey(const Key('po-save-button')));
      await tester.pumpAndSettle();

      expect(h.backend.purchaseOrders.length, 1);
      final po = h.backend.purchaseOrders.single;
      expect(find.text(po.orderNumber), findsOneWidget);

      // Tandai Dipesan -> Terima Barang -> stok naik +7 & transaksi STOCK_IN baru tercatat.
      await tester.tap(find.byKey(Key('po-order-${po.id}')));
      await tester.pumpAndSettle();
      expect(h.backend.purchaseOrders.single.status, PurchaseOrderStatus.ordered);

      await tester.tap(find.byKey(Key('po-receive-${po.id}')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('po-receive-dialog')), findsOneWidget);
      await tester.tap(find.byKey(const Key('po-receive-confirm')));
      await tester.pumpAndSettle();

      expect(h.backend.purchaseOrders.single.status, PurchaseOrderStatus.received);
      expect(h.backend.findProduct(kDemoSession.businessId, firstProduct.id)!.currentStock, stockBefore + 7);
      expect(h.backend.transactions.length, txCountBefore + 1);
      expect(h.backend.transactions.last.type, TransactionType.stockIn);
    });

    testWidgets('RBAC: STAFF diblokir mengakses Supplier dan Purchase Order', (tester) async {
      await _pumpScreen(tester, home: const SupplierManagementScreen(), sessionOverride: _staffSession);
      expect(find.byKey(const Key('suppliers-restricted')), findsOneWidget);

      await _pumpScreen(tester, home: const PurchaseOrderScreen(), sessionOverride: _staffSession);
      expect(find.byKey(const Key('po-restricted')), findsOneWidget);
    });
  });

  group('Fase 3B — Batch & Kedaluwarsa (FEFO)', () {
    testWidgets('urut FEFO, peringatan di Laporan, deduksi otomatis STOCK_OUT, dan read-only bagi STAFF', (
      tester,
    ) async {
      final backend = FakeBackend();
      await seedDemoData(backend);
      final prod = backend.products.where((p) => p.isActive).first;
      final batchRepo = InMemoryBatchRepository(backend, backend.requireSession);
      final txRepo = InMemoryTransactionRepository(backend, backend.requireSession);
      final now = clock.now().toUtc();

      final bExp = await batchRepo.addBatch(
        productId: prod.id,
        batchCode: 'LOT-OLD',
        expiryDate: now.subtract(const Duration(days: 3)),
        quantity: 4,
      );
      final bSoon = await batchRepo.addBatch(
        productId: prod.id,
        batchCode: 'LOT-SOON',
        expiryDate: now.add(const Duration(days: 12)),
        quantity: 6,
      );

      // Layar Batch & FEFO menampilkan ringkasan dan filter.
      await _pumpScreen(tester, home: const BatchExpiryScreen(), existingBackend: backend);
      expect(find.byKey(const Key('batch-fefo-summary')), findsOneWidget);
      expect(find.textContaining('Batch LOT-OLD'), findsOneWidget);
      expect(find.textContaining('Batch LOT-SOON'), findsOneWidget);
      expect(find.byKey(const Key('batch-add-button')), findsOneWidget);

      await tester.tap(find.byKey(const Key('batch-filter-expired')));
      await tester.pumpAndSettle();
      expect(find.textContaining('Batch LOT-OLD'), findsOneWidget);
      expect(find.textContaining('Batch LOT-SOON'), findsNothing);

      // Laporan menampilkan peringatan FEFO.
      await _pumpScreen(tester, home: const ReportsScreen(), existingBackend: backend);
      expect(find.byKey(const Key('reports-batch-expiry-alert')), findsOneWidget);

      // STOCK_OUT 5 unit -> LOT-OLD (4) habis dulu, LOT-SOON (6) sisa 5 (FEFO).
      await txRepo.createTransaction(
        NewTransaction(
          type: TransactionType.stockOut,
          items: [NewTransactionItem(productId: prod.id, quantity: 5)],
        ),
      );
      expect(backend.batches.firstWhere((b) => b.id == bExp.id).quantity, 0);
      expect(backend.batches.firstWhere((b) => b.id == bSoon.id).quantity, 5);

      // STAFF melihat daftar FEFO tanpa tombol tambah.
      await _pumpScreen(
        tester,
        home: const BatchExpiryScreen(),
        existingBackend: backend,
        sessionOverride: _staffSession,
      );
      expect(find.byKey(const Key('batch-add-button')), findsNothing);
    });
  });

  group('Fase 3B — Konsol Super Admin (FR-27..FR-34)', () {
    testWidgets('RBAC: OWNER dan STAFF diblokir mengakses Konsol Super Admin', (tester) async {
      await _pumpScreen(tester, home: const SuperAdminScreen());
      expect(find.byKey(const Key('admin-restricted')), findsOneWidget);

      await _pumpScreen(tester, home: const SuperAdminScreen(), sessionOverride: _staffSession);
      expect(find.byKey(const Key('admin-restricted')), findsOneWidget);
    });

    testWidgets('SUPER_ADMIN melihat dashboard, cascade nonaktif/aktif bisnis (Aturan 6), edit akun, & audit log', (
      tester,
    ) async {
      final now = clock.now().toUtc();
      final backend = FakeBackend();
      await seedDemoData(backend);
      backend.platformBusinesses.add(
        PlatformBusiness(
          id: 'biz-a',
          code: 'TKA01',
          name: 'Toko Alpha',
          status: BusinessStatus.active,
          accountCount: 2,
          updatedAt: now,
        ),
      );
      backend.platformAccounts.addAll([
        PlatformAccount(
          id: 'acc-1',
          businessId: 'biz-a',
          businessCode: 'TKA01',
          businessName: 'Toko Alpha',
          name: 'Andi Owner',
          email: 'andi@alpha.id',
          role: UserRole.owner,
          status: StaffStatus.active,
          statusChangedAt: now,
        ),
        PlatformAccount(
          id: 'acc-2',
          businessId: 'biz-a',
          businessCode: 'TKA01',
          businessName: 'Toko Alpha',
          name: 'Susi Manual',
          phone: '081999',
          role: UserRole.staff,
          status: StaffStatus.inactive,
          inactiveReason: InactiveReason.manual,
          statusChangedAt: now,
        ),
      ]);

      await _pumpScreen(
        tester,
        home: const SuperAdminScreen(),
        existingBackend: backend,
        sessionOverride: _adminSession,
      );
      expect(find.byKey(const Key('admin-stats-card')), findsOneWidget);
      expect(find.text('Toko Alpha (TKA01)'), findsOneWidget);

      // Nonaktifkan bisnis -> Andi Owner ikut nonaktif (BUSINESS_INACTIVE), Susi Manual tetap MANUAL.
      await tester.tap(find.byKey(const Key('admin-toggle-biz-biz-a')));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const Key('admin-deactivate-reason')), 'Tunggakan');
      await tester.tap(find.byKey(const Key('admin-deactivate-confirm')));
      await tester.pumpAndSettle();

      expect(backend.platformBusinesses.single.isActive, isFalse);
      expect(backend.platformAccounts.firstWhere((a) => a.id == 'acc-1').status, StaffStatus.inactive);
      expect(
        backend.platformAccounts.firstWhere((a) => a.id == 'acc-1').inactiveReason,
        InactiveReason.businessInactive,
      );
      expect(backend.platformAccounts.firstWhere((a) => a.id == 'acc-2').inactiveReason, InactiveReason.manual);

      // Aktifkan kembali -> Andi Owner aktif lagi, Susi Manual TETAP nonaktif!
      await tester.tap(find.byKey(const Key('admin-toggle-biz-biz-a')));
      await tester.pumpAndSettle();
      expect(backend.platformAccounts.firstWhere((a) => a.id == 'acc-1').status, StaffStatus.active);
      expect(backend.platformAccounts.firstWhere((a) => a.id == 'acc-2').status, StaffStatus.inactive);

      // Tab Akun -> edit nama Andi Owner.
      await tester.tap(find.byKey(const Key('admin-tab-accounts')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('admin-edit-acc-acc-1')));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const Key('admin-acc-name')), 'Andi Pratama');
      await tester.tap(find.byKey(const Key('admin-acc-save')));
      await tester.pumpAndSettle();
      expect(backend.platformAccounts.firstWhere((a) => a.id == 'acc-1').name, 'Andi Pratama');

      // Tab Log Aktivitas mencatat ketiga aksi Super Admin.
      await tester.tap(find.byKey(const Key('admin-tab-logs')));
      await tester.pumpAndSettle();
      expect(
        backend.auditLogs.map((l) => l.action),
        containsAll([AuditAction.businessDeactivated, AuditAction.businessActivated, AuditAction.accountUpdated]),
      );
    });
  });
}
