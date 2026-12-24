import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:drift/drift.dart' hide isNotNull, isNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stokflow/core/constants/app_config.dart';
import 'package:stokflow/core/errors/app_exception.dart';
import 'package:stokflow/core/network/dio_client.dart';
import 'package:stokflow/core/storage/app_database.dart';
import 'package:stokflow/core/storage/secure_session_store.dart';
import 'package:stokflow/data/repositories/drift_audit_log_repository.dart';
import 'package:stokflow/data/repositories/drift_batch_repository.dart';
import 'package:stokflow/data/repositories/drift_category_repository.dart';
import 'package:stokflow/data/repositories/drift_product_repository.dart';
import 'package:stokflow/data/repositories/drift_purchase_order_repository.dart';
import 'package:stokflow/data/repositories/drift_staff_repository.dart';
import 'package:stokflow/data/repositories/drift_super_admin_repository.dart';
import 'package:stokflow/data/repositories/drift_supplier_repository.dart';
import 'package:stokflow/data/repositories/drift_transaction_repository.dart';
import 'package:stokflow/data/repositories/remote_auth_repository.dart';
import 'package:stokflow/domain/entities/auth_session.dart';
import 'package:stokflow/domain/entities/enums.dart';
import 'package:stokflow/domain/entities/inputs.dart';
import 'package:stokflow/domain/entities/purchase_order.dart';

/// Database helper yang menciptakan skema PERSIS v0.1.x (`schemaVersion == 1`) di file SQLite nyata
/// untuk menguji jalur `onUpgrade(from: 1, to: 2)` pada [AppDatabase] tanpa kehilangan data.
class _LegacyV1Database extends GeneratedDatabase {
  _LegacyV1Database(super.executor);

  @override
  int get schemaVersion => 1;

  @override
  Iterable<TableInfo<Table, Object?>> get allTables => const [];

  @override
  MigrationStrategy get migration => MigrationStrategy(
    onCreate: (m) async {
      await customStatement('''
        CREATE TABLE businesses (
          id TEXT NOT NULL PRIMARY KEY,
          code TEXT NOT NULL,
          name TEXT NOT NULL,
          business_type TEXT NULL,
          address TEXT NULL,
          status TEXT NOT NULL,
          updated_at TEXT NOT NULL
        );
      ''');
      await customStatement('''
        CREATE TABLE products (
          id TEXT NOT NULL PRIMARY KEY,
          business_id TEXT NOT NULL REFERENCES businesses(id),
          sku_barcode TEXT NULL,
          name TEXT NOT NULL,
          unit TEXT NOT NULL,
          cost_price INTEGER NOT NULL DEFAULT 0 CHECK (cost_price >= 0),
          selling_price INTEGER NOT NULL DEFAULT 0 CHECK (selling_price >= 0),
          current_stock INTEGER NOT NULL DEFAULT 0 CHECK (current_stock >= 0),
          status TEXT NOT NULL,
          sync_status TEXT NOT NULL,
          sync_error_code TEXT NULL,
          last_synced_at TEXT NULL,
          created_at TEXT NOT NULL,
          updated_at TEXT NOT NULL
        );
      ''');
      await customStatement('CREATE INDEX ix_products_list ON products (business_id, status, name);');
      await customStatement('CREATE INDEX ix_products_barcode ON products (business_id, sku_barcode);');
      await customStatement('CREATE INDEX ix_products_sync ON products (business_id, sync_status);');
      await customStatement('''
        CREATE TABLE stock_transactions (
          id TEXT NOT NULL PRIMARY KEY,
          business_id TEXT NOT NULL REFERENCES businesses(id),
          transaction_number TEXT NOT NULL,
          type TEXT NOT NULL,
          notes TEXT NULL,
          created_by TEXT NOT NULL,
          transaction_at TEXT NOT NULL,
          sync_status TEXT NOT NULL,
          sync_error_code TEXT NULL,
          created_at TEXT NOT NULL,
          updated_at TEXT NOT NULL
        );
      ''');
      await customStatement('''
        CREATE TABLE stock_transaction_items (
          id TEXT NOT NULL PRIMARY KEY,
          business_id TEXT NOT NULL REFERENCES businesses(id),
          transaction_id TEXT NOT NULL REFERENCES stock_transactions(id),
          product_id TEXT NOT NULL REFERENCES products(id),
          quantity INTEGER NOT NULL CHECK (quantity >= 1),
          unit_cost_snapshot INTEGER NOT NULL DEFAULT 0 CHECK (unit_cost_snapshot >= 0),
          created_at TEXT NOT NULL
        );
      ''');
      await customStatement('''
        CREATE TABLE sync_states (
          business_id TEXT NOT NULL PRIMARY KEY REFERENCES businesses(id),
          last_pull_server_time TEXT NULL,
          last_sync_ok_at TEXT NULL
        );
      ''');
    },
  );
}

void main() {
  test('migrasi Drift v1 -> v6 mempertahankan 100% data dan mengaktifkan fitur Fase 2 & Fase 3 (kategori, staf HPP, supplier, PO, batch FEFO, super admin)', () async {
    final tempDir = await Directory.systemTemp.createTemp('stokflow_mig_v1_v2_');
    addTearDown(() => tempDir.delete(recursive: true));
    final dbFile = File('${tempDir.path}${Platform.pathSeparator}stokflow.sqlite');

    // 1. Buat database v1 dan isi data produksi simulasi (v0.1.0-beta.2).
    final v1 = _LegacyV1Database(NativeDatabase(dbFile));
    final nowIso = DateTime.utc(2026, 12, 17, 10).toIso8601String();
    await v1.customStatement(
      "INSERT INTO businesses (id, code, name, status, updated_at) VALUES ('biz-1', 'TMJ01', 'Toko Maju', 'ACTIVE', ?)",
      [nowIso],
    );
    await v1.customStatement(
      '''INSERT INTO products (id, business_id, sku_barcode, name, unit, cost_price, selling_price, current_stock, status, sync_status, created_at, updated_at)
         VALUES ('prod-1', 'biz-1', '8991001', 'Kopi Susu', 'pcs', 8500, 15000, 27, 'ACTIVE', 'SYNCED', ?, ?)''',
      [nowIso, nowIso],
    );
    await v1.customStatement(
      '''INSERT INTO stock_transactions (id, business_id, transaction_number, type, notes, created_by, transaction_at, sync_status, created_at, updated_at)
         VALUES ('tx-1', 'biz-1', 'TMJ01-2026-000001', 'STOCK_IN', 'Restock v1', 'u-1', ?, 'SYNCED', ?, ?)''',
      [nowIso, nowIso, nowIso],
    );
    await v1.customStatement(
      '''INSERT INTO stock_transaction_items (id, business_id, transaction_id, product_id, quantity, unit_cost_snapshot, created_at)
         VALUES ('item-1', 'biz-1', 'tx-1', 'prod-1', 12, 8500, ?)''',
      [nowIso],
    );
    await v1.close();

    // 2. Buka file yang sama dengan AppDatabase v8 -> memicu onUpgrade(1 -> 8).
    final v2 = AppDatabase(NativeDatabase(dbFile));
    addTearDown(v2.close);

    final userVersion = (await v2.customSelect('PRAGMA user_version').getSingle()).read<int>('user_version');
    expect(userVersion, 8);

    // Pastikan kolom businesses.logo_path tersedia dan data bisnis v1 tetap utuh.
    final migratedBiz = await v2.businessDao.getById('biz-1');
    expect(migratedBiz, isNotNull);
    expect(migratedBiz!.name, 'Toko Maju');
    expect(migratedBiz.logoPath, isNull);
    await v2.businessDao.upsert(
      BusinessesCompanion.insert(
        id: 'biz-1',
        code: 'TMJ01',
        name: 'Toko Maju Baru',
        logoPath: const Value('/local/store_logos/logo_biz-1.jpg'),
        status: BusinessStatus.active,
        updatedAt: DateTime.utc(2026, 12, 21),
      ),
    );
    expect((await v2.businessDao.getById('biz-1'))!.logoPath, '/local/store_logos/logo_biz-1.jpg');

    // 3. Pastikan seluruh data v1 utuh 100%.
    final migratedProduct = await v2.productDao.getById('biz-1', 'prod-1');
    expect(migratedProduct, isNotNull);
    expect(migratedProduct!.name, 'Kopi Susu');
    expect(migratedProduct.currentStock, 27);
    expect(migratedProduct.costPrice, 8500);
    expect(migratedProduct.sellingPrice, 15000);
    expect(migratedProduct.category, isNull);

    final migratedTx = await v2.transactionDao.getView('biz-1', 'tx-1');
    expect(migratedTx, isNotNull);
    expect(migratedTx!.header.transactionNumber, 'TMJ01-2026-000001');
    expect(migratedTx.items.single.item.unitCostSnapshot, 8500);

    // 4. Pastikan fitur v2 (category + audit_logs) langsung berfungsi pada database hasil migrasi.
    const session = AuthSession(
      userId: 'u-1',
      userName: 'Budi',
      businessId: 'biz-1',
      businessCode: 'TMJ01',
      businessName: 'Toko Maju',
    );
    final productRepo = DriftProductRepository(v2, session);
    final auditRepo = DriftAuditLogRepository(v2, session);

    final updated = await productRepo.update(
      'prod-1',
      const ProductInput(
        name: 'Kopi Susu',
        unit: 'pcs',
        costPrice: 8500,
        sellingPrice: 15000,
        minStock: 30,
        skuBarcode: '8991001',
        category: 'Minuman',
      ),
    );
    expect(updated.category, 'Minuman');
    expect(updated.currentStock, 27);
    expect(updated.minStock, 30);
    expect(updated.isLowStock, isTrue);
    expect(await productRepo.watchCategories().first, ['Minuman']);
    final lowList = await productRepo.watchProducts(stockFilter: ProductStockFilter.lowStock).first;
    expect(lowList.map((p) => p.id), ['prod-1']);

    // Pastikan tabel staff_members v5 aktif dengan isolasi businessId, can_view_cost_price, dan audit log.
    final staffRepo = DriftStaffRepository(v2, session);
    final createdStaff = await staffRepo.createStaff(name: 'Rina Kasir', identifier: '081234567890');
    expect(createdStaff.isActive, isTrue);
    expect(createdStaff.canViewCostPrice, isFalse);
    expect(createdStaff.businessId, 'biz-1');
    final grantedCost = await staffRepo.setCanViewCostPrice(createdStaff.id, true);
    expect(grantedCost.canViewCostPrice, isTrue);
    final deactivated = await staffRepo.setStatus(createdStaff.id, StaffStatus.inactive);
    expect(deactivated.isActive, isFalse);

    // Pastikan tabel categories v5 + products.category_id aktif dan sinkron atomik saat rename/hapus.
    final categoryRepo = DriftCategoryRepository(v2, session);
    final catsAfterProduct = await categoryRepo.watchCategories().first;
    expect(catsAfterProduct.map((c) => c.name), ['Minuman']);
    final minumanCat = catsAfterProduct.single;
    expect(updated.categoryId, minumanCat.id);

    // Duplikat case-insensitive ditolak.
    await expectLater(categoryRepo.createCategory('minuman'), throwsA(isA<ConflictException>()));

    // Rename kategori memperbarui nama kategori di produk secara atomik.
    final renamedCat = await categoryRepo.renameCategory(minumanCat.id, 'Minuman Dingin');
    expect(renamedCat.name, 'Minuman Dingin');
    expect((await productRepo.watchProduct('prod-1').first)!.category, 'Minuman Dingin');

    // Hapus kategori mengosongkan kategori di produk secara atomik tanpa menghapus produk.
    await categoryRepo.deleteCategory(minumanCat.id);
    final clearedProd = (await productRepo.watchProduct('prod-1').first)!;
    expect(clearedProd.category, isNull);
    expect(clearedProd.categoryId, isNull);

    // Pastikan tabel Fase 3B (suppliers, purchase_orders, product_batches FEFO, super_admin cascade) bekerja.
    final supplierRepo = DriftSupplierRepository(v2, session);
    final poRepo = DriftPurchaseOrderRepository(v2, session);
    final batchRepo = DriftBatchRepository(v2, session);
    final txRepo = DriftTransactionRepository(v2, session);

    final sup = await supplierRepo.createSupplier(name: 'PT Sumber Makmur', phone: '0812345');
    final po = await poRepo.createOrder(
      supplierId: sup.id,
      items: [const PurchaseOrderItemInput(productId: 'prod-1', quantity: 5, unitCost: 8200)],
    );
    await poRepo.markOrdered(po.id);
    final received = await poRepo.receiveOrder(po.id);
    expect(received.order.status, PurchaseOrderStatus.received);
    expect(received.transaction.type, TransactionType.stockIn);
    expect((await productRepo.watchProduct('prod-1').first)!.currentStock, 32);

    // FEFO batch deduction: batch A (expired sooner) deducted before batch B.
    final bEarly = await batchRepo.addBatch(
      productId: 'prod-1',
      batchCode: 'LOT-EARLY',
      expiryDate: DateTime.utc(2027, 1, 10),
      quantity: 3,
    );
    final bLate = await batchRepo.addBatch(
      productId: 'prod-1',
      batchCode: 'LOT-LATE',
      expiryDate: DateTime.utc(2027, 6, 10),
      quantity: 10,
    );
    await txRepo.createTransaction(
      const NewTransaction(
        type: TransactionType.stockOut,
        items: [NewTransactionItem(productId: 'prod-1', quantity: 5)],
      ),
    );
    final afterFefo = await batchRepo.watchBatches(productId: 'prod-1', onlyPositive: false).first;
    expect(afterFefo.firstWhere((b) => b.id == bEarly.id).quantity, 0);
    expect(afterFefo.firstWhere((b) => b.id == bLate.id).quantity, 8);

    // Super Admin cascade (Aturan Bisnis 6): akun MANUAL tetap nonaktif saat bisnis diaktifkan kembali.
    final nowUtc = DateTime.utc(2026, 12, 22);
    await v2.superAdminDao.upsertAccount(
      PlatformAccountsCompanion.insert(
        id: 'acc-owner',
        businessId: const Value('biz-1'),
        name: 'Budi Owner',
        email: const Value('budi@toko.id'),
        role: UserRole.owner,
        status: StaffStatus.active,
        statusChangedAt: nowUtc,
        createdAt: nowUtc,
        updatedAt: nowUtc,
      ),
    );
    await v2.superAdminDao.upsertAccount(
      PlatformAccountsCompanion.insert(
        id: 'acc-manual-off',
        businessId: const Value('biz-1'),
        name: 'Staf Nonaktif Manual',
        phone: const Value('081111'),
        role: UserRole.staff,
        status: StaffStatus.inactive,
        inactiveReason: const Value(InactiveReason.manual),
        statusChangedAt: nowUtc,
        createdAt: nowUtc,
        updatedAt: nowUtc,
      ),
    );
    const adminSession = AuthSession(
      userId: 'u-admin',
      userName: 'Super Admin',
      businessId: 'biz-1',
      businessCode: 'ADMIN',
      businessName: 'Platform',
      role: UserRole.superAdmin,
    );
    final adminRepo = DriftSuperAdminRepository(v2, adminSession);
    await adminRepo.setBusinessStatus('biz-1', BusinessStatus.inactive, reason: 'Audit');
    var accs = await adminRepo.watchAccounts(businessId: 'biz-1').first;
    expect(accs.firstWhere((a) => a.id == 'acc-owner').status, StaffStatus.inactive);
    expect(accs.firstWhere((a) => a.id == 'acc-owner').inactiveReason, InactiveReason.businessInactive);
    expect(accs.firstWhere((a) => a.id == 'acc-manual-off').inactiveReason, InactiveReason.manual);

    await adminRepo.setBusinessStatus('biz-1', BusinessStatus.active);
    accs = await adminRepo.watchAccounts(businessId: 'biz-1').first;
    expect(accs.firstWhere((a) => a.id == 'acc-owner').status, StaffStatus.active);
    expect(accs.firstWhere((a) => a.id == 'acc-manual-off').status, StaffStatus.inactive);

    final logs = await auditRepo.watchLogs().first;
    expect(
      logs.map((l) => l.action),
      containsAll([
        AuditAction.productUpdated,
        AuditAction.staffCreated,
        AuditAction.staffPermissionChanged,
        AuditAction.staffStatusChanged,
        AuditAction.categoryUpdated,
        AuditAction.categoryDeleted,
        AuditAction.supplierCreated,
        AuditAction.purchaseOrderCreated,
        AuditAction.purchaseOrderReceived,
        AuditAction.batchAdded,
        AuditAction.businessDeactivated,
        AuditAction.businessActivated,
      ]),
    );
    expect(logs.every((l) => l.businessId == 'biz-1'), isTrue);
  });

  test('upgrade v0.2.0 (skema v3) -> v7 mempertahankan nama toko & pemilik yang sudah diubah sebelum upgrade saat login ulang', () async {
    final tempDir = await Directory.systemTemp.createTemp('stokflow_mig_v3_v7_');
    addTearDown(() => tempDir.delete(recursive: true));
    final dbFile = File('${tempDir.path}${Platform.pathSeparator}stokflow.sqlite');

    // 1. Simulasikan DB v0.2.0 (schemaVersion == 3) tempat pengguna sudah mengubah nama toko.
    final legacy = _LegacyV3Database(NativeDatabase(dbFile));
    final editedAtIso = DateTime.utc(2026, 12, 21, 8, 30).toIso8601String();
    await legacy.customStatement(
      '''INSERT INTO businesses (id, code, name, business_type, address, logo_path, status, updated_at)
           VALUES ('b-1', 'TMJ01', 'Toko Maju Berkah', 'grosir', 'Jl. Sudirman No. 9', '/local/logo.jpg', 'ACTIVE', ?)''',
      [editedAtIso],
    );
    await legacy.close();

    // 2. Upgrade ke AppDatabase v7.
    final upgraded = AppDatabase(NativeDatabase(dbFile));
    addTearDown(upgraded.close);

    final bizRow = await upgraded.businessDao.getById('b-1');
    expect(bizRow, isNotNull);
    expect(bizRow!.name, 'Toko Maju Berkah');
    expect(bizRow.profileEditedAt, isNotNull);

    // 3. Sesi v0.2.0 yang masih login menyimpan nama pemilik hasil edit -> ter-backfill ke SQLite.
    final store = InMemorySessionStore();
    await store.save(
      const StoredSession(
        token: 'v020.jwt',
        session: AuthSession(
          userId: 'u-1',
          userName: 'Budi Pemilik Baru',
          businessId: 'b-1',
          businessCode: 'TMJ01',
          businessName: 'Toko Maju Berkah',
          businessType: 'grosir',
          address: 'Jl. Sudirman No. 9',
          logoPath: '/local/logo.jpg',
        ),
      ),
    );

    final adapter = _StaticLoginAdapter({
      'success': true,
      'data': {
        'token': 'fresh.jwt',
        'user': {'id': 'u-1', 'name': 'Budi Lama Server', 'email': 'budi@toko.id', 'role': 'OWNER'},
        'business': {
          'id': 'b-1',
          'code': 'TMJ01',
          'name': 'Toko Maju Jaya',
          'business_type': 'ritel',
          'address': 'Jl. Merdeka 1',
          'status': 'ACTIVE',
        },
      },
    });
    final config = AppConfig(
      apiBaseUrl: 'https://api.test/api',
      requestTimeout: const Duration(seconds: 5),
      syncInterval: const Duration(seconds: 30),
    );
    late final RemoteAuthRepository authRepo;
    final dio = createDio(config: config, readToken: () => authRepo.readToken(), adapter: adapter);
    authRepo = RemoteAuthRepository(dio: dio, store: store, db: upgraded);
    addTearDown(authRepo.dispose);

    // Cold start setelah upgrade memulihkan sesi & mem-backfill ownerName.
    final restored = await authRepo.watchSession().first;
    expect(restored?.businessName, 'Toko Maju Berkah');
    expect(restored?.userName, 'Budi Pemilik Baru');

    // Logout lalu login ulang -> server mengembalikan nama lama, tetapi editan pra-upgrade tetap bertahan!
    await authRepo.logout();
    final relogged = await authRepo.login(identifier: 'budi@toko.id', password: 'Password123!');
    expect(relogged.businessName, 'Toko Maju Berkah');
    expect(relogged.userName, 'Budi Pemilik Baru');
    expect(relogged.businessType, 'grosir');
    expect(relogged.address, 'Jl. Sudirman No. 9');
    expect(relogged.logoPath, '/local/logo.jpg');
  });

  group('v8 mengisi daftar kategori dari produk yang sudah ada', () {
    const at = '2026-12-21T08:30:00.000Z';

    Future<File> tempDb() async {
      final dir = await Directory.systemTemp.createTemp('stokflow_mig_v8_');
      addTearDown(() => dir.delete(recursive: true));
      return File('${dir.path}${Platform.pathSeparator}stokflow.sqlite');
    }

    Future<void> addBusiness(GeneratedDatabase db, String id) => db.customStatement(
      "INSERT INTO businesses (id, code, name, status, updated_at) VALUES (?, ?, 'Toko', 'ACTIVE', ?)",
      [id, id, at],
    );

    Future<void> addProduct(
      GeneratedDatabase db,
      String id,
      String businessId,
      String? category, {
      String status = 'ACTIVE',
    }) => db.customStatement(
      '''INSERT INTO products (id, business_id, name, category, unit, cost_price, selling_price, current_stock, status, sync_status, created_at, updated_at)
         VALUES (?, ?, ?, ?, 'pack', 10, 20, 5, ?, 'SYNCED', ?, ?)''',
      [id, businessId, id, category, status, at, at],
    );

    test('upgrade v0.2.0: satu kategori per nama per toko, produk tertaut dan datanya utuh', () async {
      final file = await tempDb();
      final legacy = _LegacyV3Database(NativeDatabase(file));
      await addBusiness(legacy, 'b-1');
      await addBusiness(legacy, 'b-2');
      await addProduct(legacy, 'p-1', 'b-1', 'Rumah Tangga');
      await addProduct(legacy, 'p-2', 'b-1', 'rumah tangga ');
      await addProduct(legacy, 'p-3', 'b-1', 'hhg', status: 'ARCHIVED');
      await addProduct(legacy, 'p-4', 'b-1', null);
      await addProduct(legacy, 'p-5', 'b-1', ' \t\n');
      await addProduct(legacy, 'p-6', 'b-2', 'hhg');
      await legacy.close();

      final db = AppDatabase(NativeDatabase(file));
      addTearDown(db.close);

      final first = await db.categoryDao.watchList('b-1').first;
      expect(first.map((c) => c.name), ['hhg', 'Rumah Tangga']);
      final second = await db.categoryDao.watchList('b-2').first;
      expect(second.map((c) => c.name), ['hhg']);
      expect(second.single.id, isNot(first.first.id));

      Future<ProductRow> product(String id, [String business = 'b-1']) async =>
          (await db.productDao.getById(business, id))!;
      expect((await product('p-1')).categoryId, first.last.id);
      expect((await product('p-2')).categoryId, first.last.id);
      expect((await product('p-3')).categoryId, first.first.id);
      expect((await product('p-6', 'b-2')).categoryId, second.single.id);
      expect((await product('p-4')).categoryId, isNull);
      expect((await product('p-5')).categoryId, isNull);

      final untouched = await product('p-1');
      expect(untouched.category, 'Rumah Tangga');
      expect(untouched.currentStock, 5);
      expect(untouched.syncStatus, SyncStatus.synced);
      expect(untouched.updatedAt.toUtc(), DateTime.parse(at));
    });

    test('upgrade yang gagal di tengah jalan dibatalkan utuh dan berhasil saat dicoba lagi', () async {
      final file = await tempDb();
      final legacy = _LegacyV3Database(NativeDatabase(file));
      await addBusiness(legacy, 'b-1');
      await addProduct(legacy, 'p-1', 'b-1', 'hhg');
      // Penghalang buatan: langkah v6 gagal membuat indeks ini SETELAH kolom v4-v6 ditambahkan.
      await legacy.customStatement('CREATE INDEX ix_platform_accounts_business ON products (id)');
      await legacy.close();

      final interrupted = AppDatabase(NativeDatabase(file));
      await expectLater(interrupted.categoryDao.watchList('b-1').first, throwsA(anything));
      await interrupted.close();

      final repair = _LegacyV3Database(NativeDatabase(file));
      await repair.customStatement('DROP INDEX ix_platform_accounts_business');
      await repair.close();

      final db = AppDatabase(NativeDatabase(file));
      addTearDown(db.close);
      expect((await db.categoryDao.watchList('b-1').first).map((c) => c.name), ['hhg']);
      expect((await db.productDao.getById('b-1', 'p-1'))!.currentStock, 5);
    });

    test('kategori non-ASCII hasil upgrade tidak digandakan saat produknya disimpan ulang', () async {
      final file = await tempDb();
      final legacy = _LegacyV3Database(NativeDatabase(file));
      await addBusiness(legacy, 'b-1');
      await addProduct(legacy, 'p-1', 'b-1', 'Éclair');
      await legacy.close();

      final db = AppDatabase(NativeDatabase(file));
      addTearDown(db.close);
      const session = AuthSession(
        userId: 'u-1',
        userName: 'Budi',
        businessId: 'b-1',
        businessCode: 'b-1',
        businessName: 'Toko',
      );
      await DriftProductRepository(db, session).update(
        'p-1',
        const ProductInput(name: 'p-1', unit: 'pack', costPrice: 10, sellingPrice: 25, category: 'Éclair'),
      );

      expect((await db.categoryDao.watchList('b-1').first).map((c) => c.name), ['Éclair']);
      await expectLater(
        DriftCategoryRepository(db, session).createCategory('éCLAIR'),
        throwsA(isA<ConflictException>()),
      );
    });

    test('upgrade v0.3.0-beta.1: kategori yang sudah dibuat tidak digandakan', () async {
      final file = await tempDb();
      final beta = AppDatabase(NativeDatabase(file));
      await addBusiness(beta, 'b-1');
      await addProduct(beta, 'p-1', 'b-1', 'minuman');
      await addProduct(beta, 'p-2', 'b-1', 'Sembako');
      await beta.customStatement(
        "INSERT INTO categories (id, business_id, name, created_at, updated_at) VALUES ('c-1', 'b-1', 'Minuman', ?, ?)",
        [at, at],
      );
      await beta.customStatement('PRAGMA user_version = 7');
      await beta.close();

      final db = AppDatabase(NativeDatabase(file));
      addTearDown(db.close);

      final rows = await db.categoryDao.watchList('b-1').first;
      expect(rows.map((c) => c.name), ['Minuman', 'Sembako']);
      expect(rows.first.id, 'c-1');
      expect((await db.productDao.getById('b-1', 'p-1'))!.categoryId, 'c-1');
    });
  });
}

/// Database helper yang menciptakan skema PERSIS v0.2.0 (`schemaVersion == 3`).
class _LegacyV3Database extends GeneratedDatabase {
  _LegacyV3Database(super.executor);

  @override
  int get schemaVersion => 3;

  @override
  Iterable<TableInfo<Table, Object?>> get allTables => const [];

  @override
  MigrationStrategy get migration => MigrationStrategy(
    onCreate: (m) async {
      await customStatement('''
        CREATE TABLE businesses (
          id TEXT NOT NULL PRIMARY KEY,
          code TEXT NOT NULL,
          name TEXT NOT NULL,
          business_type TEXT NULL,
          address TEXT NULL,
          logo_path TEXT NULL,
          status TEXT NOT NULL,
          updated_at TEXT NOT NULL
        );
      ''');
      await customStatement('''
        CREATE TABLE products (
          id TEXT NOT NULL PRIMARY KEY,
          business_id TEXT NOT NULL REFERENCES businesses(id),
          sku_barcode TEXT NULL,
          name TEXT NOT NULL,
          category TEXT NULL,
          unit TEXT NOT NULL,
          cost_price INTEGER NOT NULL DEFAULT 0 CHECK (cost_price >= 0),
          selling_price INTEGER NOT NULL DEFAULT 0 CHECK (selling_price >= 0),
          current_stock INTEGER NOT NULL DEFAULT 0 CHECK (current_stock >= 0),
          status TEXT NOT NULL,
          sync_status TEXT NOT NULL,
          sync_error_code TEXT NULL,
          last_synced_at TEXT NULL,
          created_at TEXT NOT NULL,
          updated_at TEXT NOT NULL
        );
      ''');
      await customStatement('''
        CREATE TABLE stock_transactions (
          id TEXT NOT NULL PRIMARY KEY,
          business_id TEXT NOT NULL REFERENCES businesses(id),
          transaction_number TEXT NOT NULL,
          type TEXT NOT NULL,
          notes TEXT NULL,
          created_by TEXT NOT NULL,
          transaction_at TEXT NOT NULL,
          sync_status TEXT NOT NULL,
          sync_error_code TEXT NULL,
          created_at TEXT NOT NULL,
          updated_at TEXT NOT NULL
        );
      ''');
      await customStatement('''
        CREATE TABLE stock_transaction_items (
          id TEXT NOT NULL PRIMARY KEY,
          business_id TEXT NOT NULL REFERENCES businesses(id),
          transaction_id TEXT NOT NULL REFERENCES stock_transactions(id),
          product_id TEXT NOT NULL REFERENCES products(id),
          quantity INTEGER NOT NULL CHECK (quantity >= 1),
          unit_cost_snapshot INTEGER NOT NULL DEFAULT 0 CHECK (unit_cost_snapshot >= 0),
          created_at TEXT NOT NULL
        );
      ''');
      await customStatement('''
        CREATE TABLE sync_states (
          business_id TEXT NOT NULL PRIMARY KEY REFERENCES businesses(id),
          last_pull_server_time TEXT NULL,
          last_sync_ok_at TEXT NULL
        );
      ''');
      await customStatement('''
        CREATE TABLE audit_logs (
          id TEXT NOT NULL PRIMARY KEY,
          business_id TEXT NOT NULL REFERENCES businesses(id),
          actor_id TEXT NOT NULL,
          actor_name TEXT NOT NULL,
          actor_role TEXT NOT NULL,
          action TEXT NOT NULL,
          entity_type TEXT NOT NULL,
          entity_id TEXT NULL,
          summary TEXT NOT NULL,
          created_at TEXT NOT NULL
        );
      ''');
    },
  );
}

class _StaticLoginAdapter implements HttpClientAdapter {
  _StaticLoginAdapter(this.loginBody);

  final Map<String, dynamic> loginBody;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    return ResponseBody.fromString(
      jsonEncode(loginBody),
      200,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}
