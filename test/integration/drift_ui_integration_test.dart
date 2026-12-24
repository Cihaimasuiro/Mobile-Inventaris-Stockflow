import 'package:drift/drift.dart' show DatabaseConnection, driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:stokflow/app.dart';
import 'package:stokflow/core/di/providers.dart';
import 'package:stokflow/core/errors/app_exception.dart';
import 'package:stokflow/core/storage/app_database.dart';
import 'package:stokflow/data/datasources/remote/sync_remote.dart';
import 'package:stokflow/data/repositories/drift_product_repository.dart';
import 'package:stokflow/data/repositories/drift_sync_repository.dart';
import 'package:stokflow/data/repositories/drift_transaction_repository.dart';
import 'package:stokflow/data/repositories/sync_engine.dart';
import 'package:stokflow/domain/entities/auth_session.dart';
import 'package:stokflow/domain/entities/enums.dart';
import 'package:stokflow/domain/entities/inputs.dart';
import 'package:stokflow/domain/entities/otp_models.dart';
import 'package:stokflow/domain/repositories/auth_repository.dart';
import 'package:stokflow/presentation/catalog/add_product_screen.dart';
import 'package:stokflow/presentation/catalog/home_screen.dart';
import 'package:stokflow/presentation/history/history_screen.dart';
import 'package:stokflow/presentation/history/transaction_detail_screen.dart';
import 'package:stokflow/presentation/scanner/scanner_screen.dart';
import 'package:stokflow/presentation/transactions/transaction_cart_screen.dart';

import '../data/repositories/fake_sync_server.dart';

class _ControllableSyncServer extends FakeSyncServer {
  _ControllableSyncServer({this.offline = false});

  bool offline;

  void _checkOnline() {
    if (offline) throw const NetworkException();
  }

  @override
  Future<List<PushItemResult>> pushProducts(List<ProductPush> items) async {
    _checkOnline();
    return super.pushProducts(items);
  }

  @override
  Future<List<PushItemResult>> pushTransactions(List<TransactionPush> items) async {
    _checkOnline();
    return super.pushTransactions(items);
  }

  @override
  Future<PullPage> pull({DateTime? since, String? cursor}) async {
    _checkOnline();
    return super.pull(since: since, cursor: cursor);
  }
}

class _StaticAuthRepository implements AuthRepository {
  _StaticAuthRepository(this._session);

  final AuthSession _session;

  @override
  Stream<AuthSession?> watchSession() => Stream<AuthSession?>.value(_session);

  @override
  Future<AuthSession> login({required String identifier, required String password}) async => _session;

  @override
  Future<AuthSession> register(RegisterInput input) async => _session;

  @override
  Future<void> logout() async {}

  @override
  Future<AuthSession> updateProfile(UpdateProfileInput input) async => _session;

  @override
  Future<OtpSendResult> sendOtp({required String destination, required OtpPurpose purpose}) =>
      throw UnimplementedError();

  @override
  Future<AuthSession> verifyRegistrationOtp({required String destination, required String code}) async => _session;

  @override
  Future<void> resetPasswordWithOtp({
    required String destination,
    required String code,
    required String newPassword,
  }) async {}
}

class _DriftUiHarness {
  _DriftUiHarness({
    required this.container,
    required this.db,
    required this.server,
    required this.products,
    required this.transactions,
    required this.syncRepo,
  });

  final ProviderContainer container;
  final AppDatabase db;
  final _ControllableSyncServer server;
  final DriftProductRepository products;
  final DriftTransactionRepository transactions;
  final DriftSyncRepository syncRepo;

  bool _disposed = false;

  Future<void> dispose(WidgetTester tester) async {
    if (_disposed) return;
    _disposed = true;
    // Lepas pohon widget dan container Riverpod agar semua stream Drift dibatalkan sebelum DB ditutup.
    await tester.pumpWidget(const SizedBox.shrink());
    container.dispose();
    await tester.pumpAndSettle();
    await syncRepo.dispose();
    await db.close();
  }

  Future<void> disposeFallback() async {
    if (_disposed) return;
    _disposed = true;
    container.dispose();
    await syncRepo.dispose();
    await db.close();
  }
}

Future<_DriftUiHarness> _pumpDriftApp(WidgetTester tester, {bool initialOffline = false}) async {
  tester.view
    ..physicalSize = const Size(1170, 2532)
    ..devicePixelRatio = 3;
  addTearDown(tester.view.reset);

  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  // closeStreamsSynchronously mencegah pending timer StreamQueryStore deadlock di dalam FakeAsync testWidgets.
  final db = AppDatabase(DatabaseConnection(NativeDatabase.memory(), closeStreamsSynchronously: true));
  await db.businessDao.upsert(
    BusinessesCompanion.insert(
      id: testSession.businessId,
      code: testSession.businessCode,
      name: testSession.businessName,
      status: BusinessStatus.active,
      updatedAt: DateTime.now().toUtc(),
    ),
  );

  final server = _ControllableSyncServer(offline: initialOffline);
  final productRepo = DriftProductRepository(db, testSession);
  final transactionRepo = DriftTransactionRepository(db, testSession);
  final engine = SyncEngine(db: db, remote: server, session: testSession);
  final syncRepo = DriftSyncRepository(
    db: db,
    session: testSession,
    engine: engine,
    tickInterval: const Duration(days: 1),
    debounce: const Duration(days: 1),
  );
  // Jalankan satu kali siklus sinkronisasi awal tanpa ticker periodik di FakeAsync.
  await syncRepo.syncNow();

  final container = ProviderContainer(
    overrides: [
      authRepositoryProvider.overrideWithValue(_StaticAuthRepository(testSession)),
      productRepositoryProvider.overrideWithValue(productRepo),
      transactionRepositoryProvider.overrideWithValue(transactionRepo),
      syncRepositoryProvider.overrideWithValue(syncRepo),
      scannerViewBuilderProvider.overrideWithValue((_, _) => const SizedBox.shrink()),
    ],
  );

  final harness = _DriftUiHarness(
    container: container,
    db: db,
    server: server,
    products: productRepo,
    transactions: transactionRepo,
    syncRepo: syncRepo,
  );
  addTearDown(harness.disposeFallback);

  await tester.pumpWidget(UncontrolledProviderScope(container: container, child: const StokflowApp()));
  await tester.pumpAndSettle();
  return harness;
}

Future<void> _waitSnackBarDismiss(WidgetTester tester) async {
  await tester.pump(const Duration(seconds: 5));
  await tester.pumpAndSettle();
}

Future<void> _setCartQuantity(WidgetTester tester, String productId, int qty) async {
  await tester.tap(find.byKey(Key('cart-qty-$productId')));
  await tester.pumpAndSettle();
  await tester.enterText(find.byKey(const Key('qty-dialog-input')), '$qty');
  await tester.tap(find.byKey(const Key('qty-dialog-save')));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('Offline creation -> SQLite stock & PENDING UI -> online quick-sync -> SYNCED', (tester) async {
    final h = await _pumpDriftApp(tester, initialOffline: true);
    try {
      expect(find.byType(HomeScreen), findsOneWidget);

      // 1. Buat produk baru lewat AddProductScreen saat server offline.
      await tester.tap(find.byKey(const Key('quick-add-product')));
      await tester.pumpAndSettle();
      expect(find.byType(AddProductScreen), findsOneWidget);

      await tester.enterText(find.byKey(const Key('product-barcode')), '8991112223334');
      await tester.enterText(find.byKey(const Key('product-name')), 'Kopi Tubruk 200g');
      await tester.enterText(find.byKey(const Key('product-initial-stock')), '10');
      await tester.enterText(find.byKey(const Key('product-cost-price')), '9000');
      await tester.enterText(find.byKey(const Key('product-selling-price')), '15000');
      await tester.tap(find.byKey(const Key('product-save')));
      await tester.pumpAndSettle();

      expect(find.byType(HomeScreen), findsOneWidget);
      expect(find.text('Kopi Tubruk 200g'), findsOneWidget);
      expect(find.text('10'), findsOneWidget);
      expect(find.byKey(const Key('sync-status-line')), findsOneWidget);
      expect(find.text('Offline. 1 data akan dikirim saat online.'), findsOneWidget);

      final created = (await h.products.findByBarcode('8991112223334'))!;
      expect(created.currentStock, 10);
      expect(created.syncStatus, SyncStatus.pending);
      await _waitSnackBarDismiss(tester);

      // 2. Catat STOCK_IN (+5) lewat TransactionCartScreen saat offline -> stok SQLite jadi 15.
      await tester.tap(find.byKey(const Key('quick-stock-in')));
      await tester.pumpAndSettle();
      expect(find.byType(TransactionCartScreen), findsOneWidget);

      await tester.tap(find.byKey(const Key('tx-add-item')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(Key('picker-product-${created.id}')));
      await tester.pumpAndSettle();
      await _setCartQuantity(tester, created.id, 5);
      await tester.tap(find.byKey(const Key('tx-submit')));
      await tester.pumpAndSettle();

      expect(find.byType(TransactionDetailScreen), findsOneWidget);
      expect(find.text('Menunggu'), findsOneWidget);
      await _waitSnackBarDismiss(tester);
      await tester.ensureVisible(find.byKey(const Key('detail-back')));
      await tester.tap(find.byKey(const Key('detail-back')));
      await tester.pumpAndSettle();

      expect(find.byType(HistoryScreen), findsOneWidget);
      await tester.tap(find.byKey(const Key('nav-home')));
      await tester.pumpAndSettle();

      expect(find.byType(HomeScreen), findsOneWidget);
      expect(find.text('15'), findsOneWidget);

      // 3. Catat STOCK_OUT (-3) lewat TransactionCartScreen saat offline -> stok SQLite jadi 12.
      await tester.tap(find.byKey(const Key('quick-stock-out')));
      await tester.pumpAndSettle();
      expect(find.byType(TransactionCartScreen), findsOneWidget);

      await tester.tap(find.byKey(const Key('tx-add-item')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(Key('picker-product-${created.id}')));
      await tester.pumpAndSettle();
      await _setCartQuantity(tester, created.id, 3);
      await tester.tap(find.byKey(const Key('tx-submit')));
      await tester.pumpAndSettle();

      expect(find.byType(TransactionDetailScreen), findsOneWidget);
      expect(find.text('Menunggu'), findsOneWidget);
      await _waitSnackBarDismiss(tester);
      await tester.ensureVisible(find.byKey(const Key('detail-back')));
      await tester.tap(find.byKey(const Key('detail-back')));
      await tester.pumpAndSettle();

      // Tombol "Kembali ke Riwayat" langsung membawa ke tab Riwayat: kedua transaksi tampil Menunggu.
      expect(find.byType(HistoryScreen), findsOneWidget);
      expect(find.text('Menunggu'), findsNWidgets(2));
      expect(find.text('Tersinkron'), findsNothing);

      // Verifikasi stok akurat di HomeScreen dan indikator PENDING (1 produk + 2 transaksi).
      await tester.tap(find.byKey(const Key('nav-home')));
      await tester.pumpAndSettle();
      expect(find.byType(HomeScreen), findsOneWidget);
      expect(find.text('12'), findsOneWidget);
      expect(find.byKey(const Key('sync-status-line')), findsOneWidget);
      expect(find.text('Offline. 3 data akan dikirim saat online.'), findsOneWidget);
      expect(h.server.products, isEmpty);
      expect(h.server.transactions, isEmpty);

      // 4. Server kembali online -> ketuk home-sync-badge di Beranda -> UI reaktif berubah ke Tersinkron.
      h.server.offline = false;

      await tester.tap(find.byKey(const Key('home-sync-badge')));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('sync-status-line')), findsNothing);
      expect(find.text('Tersinkron'), findsOneWidget);
      expect(find.text('12'), findsOneWidget);
      expect(h.server.stockOf(created.id), 12);
      expect(h.server.transactions.length, 2);

      // Riwayat juga reaktif menampilkan Tersinkron tanpa sync-status-line.
      await tester.tap(find.byKey(const Key('nav-history')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('sync-status-line')), findsNothing);
      expect(find.text('Menunggu'), findsNothing);
      expect(find.text('Tersinkron'), findsNWidgets(2));
    } finally {
      await h.dispose(tester);
    }
  });

  testWidgets('Failed sync retry dari UI: server tolak tx -> FAILED + pesan error -> detail-retry -> SYNCED', (
    tester,
  ) async {
    final h = await _pumpDriftApp(tester);
    try {
      // 1. Buat & sinkronkan produk awal (stok 10) supaya produk sudah dikenal server.
      final product = await h.products.create(
        const ProductInput(name: 'Gula Pasir 1kg', unit: 'kg', sellingPrice: 18000, costPrice: 15000),
        initialStock: 10,
      );
      await h.syncRepo.syncNow();
      await tester.pumpAndSettle();
      expect(h.server.stockOf(product.id), 10);

      // Simulasikan stok di server menyusut (mis. terjual dari perangkat lain) agar STOCK_OUT 3 ditolak server.
      h.server.setStock(product.id, 1);

      // 2. Catat STOCK_OUT (-3) lewat UI (stok lokal 10 masih cukup).
      await tester.tap(find.byKey(const Key('quick-stock-out')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('tx-add-item')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(Key('picker-product-${product.id}')));
      await tester.pumpAndSettle();
      await _setCartQuantity(tester, product.id, 3);
      await tester.tap(find.byKey(const Key('tx-submit')));
      await tester.pumpAndSettle();

      expect(find.byType(TransactionDetailScreen), findsOneWidget);
      expect(find.text('Menunggu'), findsOneWidget);
      await _waitSnackBarDismiss(tester);

      await tester.ensureVisible(find.byKey(const Key('detail-back')));
      await tester.tap(find.byKey(const Key('detail-back')));
      await tester.pumpAndSettle();

      // 3. Buka Riwayat lalu jalankan Sinkronkan -> server menolak transaksi (INSUFFICIENT_STOCK).
      await tester.tap(find.byKey(const Key('nav-history')));
      await tester.pumpAndSettle();
      expect(find.byType(HistoryScreen), findsOneWidget);

      await tester.tap(find.byKey(const Key('sync-now')));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('sync-status-line')), findsOneWidget);
      expect(find.text('1 gagal'), findsOneWidget);
      expect(find.text('Gagal'), findsOneWidget);

      final failedTx = (await h.db.select(h.db.stockTransactions).get()).single;
      expect(failedTx.syncStatus, SyncStatus.failed);
      expect(failedTx.syncErrorCode, 'INSUFFICIENT_STOCK');

      // 4. Buka Detail Transaksi -> tampil Gagal, pesan penolakan server, dan tombol Coba lagi.
      await tester.tap(find.byKey(ValueKey('tx-${failedTx.id}')));
      await tester.pumpAndSettle();
      expect(find.byType(TransactionDetailScreen), findsOneWidget);
      expect(find.text('Gagal'), findsOneWidget);
      expect(
        tester.widget<Text>(find.byKey(const Key('detail-sync-message'))).data,
        'Ditolak server: Stok di server tidak mencukupi.',
      );
      expect(find.byKey(const Key('detail-retry')), findsOneWidget);

      // 5. Perbaiki stok server agar retry berhasil -> ketuk detail-retry -> berubah ke Tersinkron.
      h.server.setStock(product.id, 10);
      await tester.ensureVisible(find.byKey(const Key('detail-retry')));
      await tester.tap(find.byKey(const Key('detail-retry')));
      await tester.pumpAndSettle();

      expect(find.text('Gagal'), findsNothing);
      expect(find.text('Tersinkron'), findsOneWidget);
      expect(find.byKey(const Key('detail-sync-message')), findsNothing);
      expect(find.byKey(const Key('detail-retry')), findsNothing);
      expect(h.server.stockOf(product.id), 7);

      // Kembali ke Riwayat: banner error hilang dan status transaksi Tersinkron.
      await tester.ensureVisible(find.byKey(const Key('detail-back')));
      await tester.tap(find.byKey(const Key('detail-back')));
      await tester.pumpAndSettle();
      expect(find.byType(HistoryScreen), findsOneWidget);
      expect(find.byKey(const Key('sync-status-line')), findsNothing);
      expect(find.text('Gagal'), findsNothing);
      expect(find.text('Tersinkron'), findsOneWidget);
    } finally {
      await h.dispose(tester);
    }
  });
}
