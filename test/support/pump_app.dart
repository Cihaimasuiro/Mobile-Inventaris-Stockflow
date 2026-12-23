/// Helper tes UI: menjalankan seluruh aplikasi (tema, router, auth guard) di atas fake in-memory.
library;

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:stokflow/app.dart';
import 'package:stokflow/core/di/providers.dart';
import 'package:stokflow/core/router/app_router.dart';
import 'package:stokflow/core/security/app_lock_store.dart';
import 'package:stokflow/core/security/device_authenticator.dart';
import 'package:stokflow/dev/fakes/demo_seed.dart';
import 'package:stokflow/dev/fakes/fake_backend.dart';
import 'package:stokflow/dev/fakes/in_memory_audit_log_repository.dart';
import 'package:stokflow/dev/fakes/in_memory_auth_repository.dart';
import 'package:stokflow/dev/fakes/in_memory_product_repository.dart';
import 'package:stokflow/dev/fakes/in_memory_sync_repository.dart';
import 'package:stokflow/dev/fakes/in_memory_transaction_repository.dart';
import 'package:stokflow/presentation/scanner/scanner_screen.dart';

class AppHarness {
  AppHarness(this.tester, this.backend);

  final WidgetTester tester;
  final FakeBackend backend;

  GoRouter get router => ProviderScope.containerOf(tester.element(find.byType(StokflowApp))).read(routerProvider);

  /// Buka tab Riwayat lewat navigasi bawah.
  Future<void> openHistory() async {
    await tester.tap(find.byKey(const Key('nav-history')));
    await tester.pumpAndSettle();
  }
}

Widget _emptyScanner(BuildContext _, void Function(String code) _) => const SizedBox.shrink();

/// [seeded]: isi data demo (5 transaksi, 1 PENDING, 1 FAILED). [loggedIn]: sudah punya sesi.
/// [lockStore]/[authenticator]: uji Kunci aplikasi. [scannerBuilder]: `null` memakai kamera asli (channel dipalsukan). [settle]: `false` bila ada animasi yang memang belum selesai.
Future<AppHarness> pumpApp(
  WidgetTester tester, {
  bool seeded = true,
  bool loggedIn = true,
  AppLockStore? lockStore,
  DeviceAuthenticator? authenticator,
  ScannerViewBuilder? scannerBuilder = _emptyScanner,
  bool settle = true,
}) async {
  tester.view
    ..physicalSize = const Size(1170, 2532)
    ..devicePixelRatio = 3;
  addTearDown(tester.view.reset);

  final backend = FakeBackend();
  if (seeded) {
    await seedDemoData(backend);
  } else {
    backend.session = kDemoSession;
  }
  if (!loggedIn) backend.session = null;

  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        authRepositoryProvider.overrideWithValue(InMemoryAuthRepository(backend)),
        productRepositoryProvider.overrideWithValue(InMemoryProductRepository(backend, backend.requireSession)),
        transactionRepositoryProvider.overrideWithValue(InMemoryTransactionRepository(backend, backend.requireSession)),
        auditLogRepositoryProvider.overrideWithValue(InMemoryAuditLogRepository(backend, backend.requireSession)),
        syncRepositoryProvider.overrideWithValue(InMemorySyncRepository(backend, backend.requireSession)),
        scannerViewBuilderProvider.overrideWithValue(scannerBuilder),
        if (lockStore != null) appLockStoreProvider.overrideWithValue(lockStore),
        if (authenticator != null) deviceAuthenticatorProvider.overrideWithValue(authenticator),
      ],
      child: const StokflowApp(),
    ),
  );
  if (settle) {
    await tester.pumpAndSettle();
  } else {
    for (var i = 0; i < 5; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }
  return AppHarness(tester, backend);
}
