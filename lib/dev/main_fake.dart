import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../app.dart';
import '../core/di/providers.dart';
import 'fakes/demo_seed.dart';
import 'fakes/fake_backend.dart';
import 'fakes/in_memory_audit_log_repository.dart';
import 'fakes/in_memory_auth_repository.dart';
import 'fakes/in_memory_batch_repository.dart';
import 'fakes/in_memory_category_repository.dart';
import 'fakes/in_memory_product_repository.dart';
import 'fakes/in_memory_purchase_order_repository.dart';
import 'fakes/in_memory_staff_repository.dart';
import 'fakes/in_memory_super_admin_repository.dart';
import 'fakes/in_memory_supplier_repository.dart';
import 'fakes/in_memory_sync_repository.dart';
import 'fakes/in_memory_transaction_repository.dart';

/// Entry point untuk B: UI penuh tanpa Drift/Dio/jaringan.
///
///   flutter run -t lib/dev/main_fake.dart
///
/// Data awal: toko TMJ01 (sudah login). Login uji: password apa pun (>= 6 karakter);
/// password `salah` memicu UnauthorizedException.
Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final backend = FakeBackend();
  await seedDemoData(backend);

  runApp(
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
      ],
      child: const StokflowApp(),
    ),
  );
}
