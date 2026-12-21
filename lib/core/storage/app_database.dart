import 'package:drift/drift.dart';
import 'package:drift_flutter/drift_flutter.dart';
// enums.dart dan enum_converters.dart dibutuhkan kode generated (app_database.g.dart)
// untuk tipe kolom enum.
import 'package:stokflow/domain/entities/enums.dart';

import '../../data/datasources/local/daos/audit_log_dao.dart';
import '../../data/datasources/local/daos/business_dao.dart';
import '../../data/datasources/local/daos/product_dao.dart';
import '../../data/datasources/local/daos/pull_merge_dao.dart';
import '../../data/datasources/local/daos/staff_dao.dart';
import '../../data/datasources/local/daos/sync_dao.dart';
import '../../data/datasources/local/daos/sync_queue_dao.dart';
import '../../data/datasources/local/daos/transaction_dao.dart';
import '../../data/datasources/local/enum_converters.dart';
import '../../data/datasources/local/tables/audit_logs.dart';
import '../../data/datasources/local/tables/businesses.dart';
import '../../data/datasources/local/tables/products.dart';
import '../../data/datasources/local/tables/staff_members.dart';
import '../../data/datasources/local/tables/stock_transaction_items.dart';
import '../../data/datasources/local/tables/stock_transactions.dart';
import '../../data/datasources/local/tables/sync_states.dart';

part 'app_database.g.dart';

/// Database lokal offline-first (SQLite lewat Drift).
/// v1: MVP Fase 1 | v2: `products.category` + `audit_logs` | v3: `businesses.logo_path`
/// v4: `products.min_stock` (Fase 3A Low Stock) + `staff_members` (Fase 2 Kelola Staf).
@DriftDatabase(
  tables: [Businesses, Products, StockTransactions, StockTransactionItems, SyncStates, AuditLogs, StaffMembers],
  daos: [BusinessDao, ProductDao, TransactionDao, SyncDao, SyncQueueDao, PullMergeDao, AuditLogDao, StaffDao],
)
class AppDatabase extends _$AppDatabase {
  AppDatabase(super.executor);

  /// Database file di perangkat. Untuk tes pakai `AppDatabase(NativeDatabase.memory())`.
  factory AppDatabase.open() => AppDatabase(driftDatabase(name: 'stokflow'));

  @override
  int get schemaVersion => 4;

  @override
  MigrationStrategy get migration => MigrationStrategy(
    onCreate: (migrator) => migrator.createAll(),
    onUpgrade: (migrator, from, to) async {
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
    },
    beforeOpen: (details) async {
      await customStatement('PRAGMA foreign_keys = ON');
    },
  );
}
