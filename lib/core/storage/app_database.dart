import 'package:drift/drift.dart';
import 'package:drift_flutter/drift_flutter.dart';
import 'package:stokflow/core/utils/uuid_generator.dart';
// enums.dart dan enum_converters.dart dibutuhkan kode generated (app_database.g.dart)
// untuk tipe kolom enum.
import 'package:stokflow/domain/entities/enums.dart';

import '../../data/datasources/local/daos/audit_log_dao.dart';
import '../../data/datasources/local/daos/batch_dao.dart';
import '../../data/datasources/local/daos/business_dao.dart';
import '../../data/datasources/local/daos/category_dao.dart';
import '../../data/datasources/local/daos/product_dao.dart';
import '../../data/datasources/local/daos/pull_merge_dao.dart';
import '../../data/datasources/local/daos/purchase_order_dao.dart';
import '../../data/datasources/local/daos/staff_dao.dart';
import '../../data/datasources/local/daos/super_admin_dao.dart';
import '../../data/datasources/local/daos/supplier_dao.dart';
import '../../data/datasources/local/daos/sync_dao.dart';
import '../../data/datasources/local/daos/sync_queue_dao.dart';
import '../../data/datasources/local/daos/transaction_dao.dart';
import '../../data/datasources/local/enum_converters.dart';
import '../../data/datasources/local/tables/audit_logs.dart';
import '../../data/datasources/local/tables/businesses.dart';
import '../../data/datasources/local/tables/categories.dart';
import '../../data/datasources/local/tables/platform_accounts.dart';
import '../../data/datasources/local/tables/product_batches.dart';
import '../../data/datasources/local/tables/products.dart';
import '../../data/datasources/local/tables/purchase_order_items.dart';
import '../../data/datasources/local/tables/purchase_orders.dart';
import '../../data/datasources/local/tables/staff_members.dart';
import '../../data/datasources/local/tables/stock_transaction_items.dart';
import '../../data/datasources/local/tables/stock_transactions.dart';
import '../../data/datasources/local/tables/suppliers.dart';
import '../../data/datasources/local/tables/sync_states.dart';

part 'app_database.g.dart';

/// Database lokal offline-first (SQLite lewat Drift).
/// v1: MVP Fase 1 | v2: `products.category` + `audit_logs` | v3: `businesses.logo_path`
/// v4: `products.min_stock` + `staff_members` | v5: `categories` + `products.category_id` + `staff_members.can_view_cost_price`
/// v6: `suppliers`, `purchase_orders`, `purchase_order_items`, `product_batches` (FEFO), `platform_accounts` + `businesses.deactivated_*`
/// v7: `businesses.owner_name` + `businesses.profile_edited_at` (preservasi edit profil lokal saat login ulang).
/// v8: tanpa perubahan skema; mengisi `categories` dari kategori yang sudah dipakai produk.
@DriftDatabase(
  tables: [
    Businesses,
    Categories,
    Products,
    StockTransactions,
    StockTransactionItems,
    SyncStates,
    AuditLogs,
    StaffMembers,
    Suppliers,
    PurchaseOrders,
    PurchaseOrderItems,
    ProductBatches,
    PlatformAccounts,
  ],
  daos: [
    BusinessDao,
    CategoryDao,
    ProductDao,
    TransactionDao,
    SyncDao,
    SyncQueueDao,
    PullMergeDao,
    AuditLogDao,
    StaffDao,
    SupplierDao,
    PurchaseOrderDao,
    BatchDao,
    SuperAdminDao,
  ],
)
class AppDatabase extends _$AppDatabase {
  AppDatabase(super.executor);

  /// Database file di perangkat. Untuk tes pakai `AppDatabase(NativeDatabase.memory())`.
  factory AppDatabase.open() => AppDatabase(driftDatabase(name: 'stokflow'));

  @override
  int get schemaVersion => 8;

  @override
  MigrationStrategy get migration => MigrationStrategy(
    onCreate: (migrator) => migrator.createAll(),
    // Satu transaksi termasuk penanda versi: bila HP mati di tengah upgrade, semua langkah batal dan
    // diulang dari awal, bukan gagal selamanya karena kolomnya sudah terlanjur ada.
    onUpgrade: (migrator, from, to) => transaction(() async {
      if (from < 2) {
        await migrator.addColumn(products, products.category);
        await migrator.createIndex(ixProductsCategory);
        await migrator.createTable(auditLogs);
        await migrator.createIndex(ixAuditBusinessCreated);
      }
      if (from < 3) {
        await migrator.addColumn(businesses, businesses.logoPath);
      }
      if (from < 4) {
        await migrator.addColumn(products, products.minStock);
        await migrator.createTable(staffMembers);
        await migrator.createIndex(ixStaffBusiness);
      }
      if (from < 5) {
        if (from >= 4) {
          await migrator.addColumn(staffMembers, staffMembers.canViewCostPrice);
        }
        await migrator.addColumn(products, products.categoryId);
        await migrator.createTable(categories);
        await migrator.createIndex(ixCategoriesBusinessName);
      }
      if (from < 6) {
        await migrator.addColumn(businesses, businesses.deactivatedAt);
        await migrator.addColumn(businesses, businesses.deactivatedBy);
        await migrator.addColumn(businesses, businesses.deactivationReason);
        await migrator.createTable(suppliers);
        await migrator.createIndex(ixSuppliersBusinessStatus);
        await migrator.createTable(purchaseOrders);
        await migrator.createIndex(ixPoBusinessCreated);
        await migrator.createTable(purchaseOrderItems);
        await migrator.createIndex(ixPoItemsOrder);
        await migrator.createTable(productBatches);
        await migrator.createIndex(ixBatchesBusinessExpiry);
        await migrator.createIndex(ixBatchesProductExpiry);
        await migrator.createTable(platformAccounts);
        await migrator.createIndex(ixPlatformAccountsBusiness);
      }
      if (from < 7) {
        await migrator.addColumn(businesses, businesses.ownerName);
        await migrator.addColumn(businesses, businesses.profileEditedAt);
        // Pengguna pra-v7 (termasuk v0.2.0) belum punya penanda `profile_edited_at`.
        // Backfill agar nama/detail toko yang diubah sebelum upgrade tetap bertahan saat login ulang.
        await customStatement('UPDATE businesses SET profile_edited_at = updated_at WHERE profile_edited_at IS NULL');
      }
      if (from < 8) await _backfillCategoriesFromProducts();
      await customStatement('PRAGMA user_version = $to');
    }),
    beforeOpen: (details) async {
      await customStatement('PRAGMA foreign_keys = ON');
    },
  );

  /// Kategori produk sebelum v5 hanya teks di `products.category`, sehingga layar Kelola Kategori
  /// kosong setelah upgrade. Buat satu baris per nama (case-insensitive) per bisnis lalu tautkan
  /// produknya. SQL mentah dipakai agar migrasi ini tidak ikut berubah bersama definisi tabel.
  Future<void> _backfillCategoriesFromProducts() async {
    const ids = UuidV4Generator();
    String keyOf(QueryRow row, String nameColumn) =>
        '${row.read<String>('business_id')}|${row.read<String>(nameColumn).trim().toLowerCase()}';

    final existing = await customSelect('SELECT id, business_id, name FROM categories').get();
    final idByKey = {for (final row in existing) keyOf(row, 'name'): row.read<String>('id')};

    final used = await customSelect(
      'SELECT business_id, category, MIN(created_at) AS first_used FROM products '
      "WHERE category IS NOT NULL AND TRIM(category) <> '' "
      'GROUP BY business_id, category ORDER BY first_used, category',
    ).get();
    for (final row in used) {
      final businessId = row.read<String>('business_id');
      final category = row.read<String>('category');
      if (category.trim().isEmpty) continue; // TRIM SQLite hanya membuang spasi, bukan tab/baris baru.
      final key = keyOf(row, 'category');
      var id = idByKey[key];
      if (id == null) {
        id = ids.newId();
        idByKey[key] = id;
        final firstUsed = row.read<String>('first_used');
        await customStatement(
          'INSERT INTO categories (id, business_id, name, created_at, updated_at) VALUES (?, ?, ?, ?, ?)',
          [id, businessId, category.trim(), firstUsed, firstUsed],
        );
      }
      await customStatement(
        'UPDATE products SET category_id = ? WHERE business_id = ? AND category = ? AND category_id IS NULL',
        [id, businessId, category],
      );
    }
  }
}
