import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:stokflow/core/di/providers.dart';
import 'package:stokflow/dev/fakes/demo_seed.dart';
import 'package:stokflow/dev/fakes/fake_backend.dart';
import 'package:stokflow/dev/fakes/in_memory_auth_repository.dart';
import 'package:stokflow/dev/fakes/in_memory_sync_repository.dart';
import 'package:stokflow/domain/entities/auth_session.dart';
import 'package:stokflow/domain/entities/enums.dart';
import 'package:stokflow/domain/entities/inputs.dart';
import 'package:stokflow/domain/entities/otp_models.dart';
import 'package:stokflow/domain/entities/sync_summary.dart';
import 'package:stokflow/domain/repositories/auth_repository.dart';
import 'package:stokflow/domain/repositories/sync_repository.dart';
import 'package:stokflow/presentation/auth/logout_flow.dart';

/// Meniru layar Beranda: mengamati `syncSummaryProvider` lalu memicu `confirmAndLogout`.
/// [watchSummary] false = meniru pemanggil yang tidak mengamati provider (status belum diketahui).
class _Host extends ConsumerWidget {
  const _Host({this.watchSummary = true});

  final bool watchSummary;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (watchSummary) ref.watch(syncSummaryProvider);
    return Scaffold(
      body: Center(
        child: TextButton(
          key: const Key('do-logout'),
          onPressed: () => confirmAndLogout(context, ref),
          child: const Text('Keluar'),
        ),
      ),
    );
  }
}

class _FailingAuthRepository implements AuthRepository {
  @override
  Stream<AuthSession?> watchSession() => Stream.value(kDemoSession);

  @override
  Future<AuthSession> login({required String identifier, required String password}) => throw UnimplementedError();

  @override
  Future<AuthSession> register(RegisterInput input) => throw UnimplementedError();

  @override
  Future<void> logout() async => throw StateError('storage locked');

  @override
  Future<AuthSession> updateProfile(UpdateProfileInput input) => throw UnimplementedError();

  @override
  Future<OtpSendResult> sendOtp({required String destination, required OtpPurpose purpose}) =>
      throw UnimplementedError();

  @override
  Future<AuthSession> verifyRegistrationOtp({required String destination, required String code}) =>
      throw UnimplementedError();

  @override
  Future<void> resetPasswordWithOtp({required String destination, required String code, required String newPassword}) =>
      throw UnimplementedError();
}

class _FailingSyncRepository implements SyncRepository {
  @override
  Stream<SyncSummary> watchSummary() => Stream.value(const SyncSummary(pendingCount: 1, initialPullDone: true));

  @override
  Future<void> syncNow() async => throw StateError('sync exploded');

  @override
  Future<void> retryFailed() async {}
}

Future<({FakeBackend backend, InMemorySyncRepository sync})> _pump(
  WidgetTester tester, {
  bool allSynced = false,
  bool onlyPending = false,
  bool offline = false,
  bool watchSummary = true,
  AuthRepository? authOverride,
  SyncRepository? syncOverride,
}) async {
  final backend = FakeBackend();
  await seedDemoData(backend); // 1 PENDING + 1 FAILED
  if (allSynced) {
    backend.markAllSynced(kDemoSession.businessId);
  } else if (onlyPending) {
    backend.retryFailed(kDemoSession.businessId); // ubah FAILED -> PENDING sehingga tidak ada FAILED
  }
  final sync = InMemorySyncRepository(backend, backend.requireSession)..isOffline = offline;
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        authRepositoryProvider.overrideWithValue(authOverride ?? InMemoryAuthRepository(backend)),
        syncRepositoryProvider.overrideWithValue(syncOverride ?? sync),
      ],
      child: MaterialApp(home: _Host(watchSummary: watchSummary)),
    ),
  );
  await tester.pumpAndSettle(); // beri waktu stream sync memancarkan nilai pertamanya
  return (backend: backend, sync: sync);
}

Future<void> _tapLogout(WidgetTester tester) async {
  await tester.tap(find.byKey(const Key('do-logout')));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('ada data belum tersinkron: peringatan dengan jumlahnya, Batal tidak keluar', (tester) async {
    final h = await _pump(tester);

    await _tapLogout(tester);

    expect(find.byKey(const Key('logout-warning')), findsOneWidget);
    expect(find.textContaining('1 menunggu sinkron dan 1 gagal'), findsOneWidget);

    await tester.tap(find.byKey(const Key('logout-cancel')));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('logout-warning')), findsNothing);
    expect(h.backend.session, isNotNull);
  });

  testWidgets('Tetap keluar: sesi dihapus tetapi data lokal tidak dihapus', (tester) async {
    final h = await _pump(tester);

    await _tapLogout(tester);
    await tester.tap(find.byKey(const Key('logout-confirm')));
    await tester.pumpAndSettle();

    expect(h.backend.session, isNull);
    expect(h.backend.transactions, isNotEmpty, reason: 'logout tidak menghapus data');
  });

  testWidgets('Sinkronkan dulu saat masih ada FAILED: kirim PENDING, tampilkan SnackBar, tidak keluar', (tester) async {
    final h = await _pump(tester);

    await _tapLogout(tester);
    await tester.tap(find.byKey(const Key('logout-sync')));
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pumpAndSettle();

    expect(h.backend.session, isNotNull);
    expect(h.backend.transactions.where((t) => t.syncStatus.wire == 'PENDING'), isEmpty);
    expect(find.textContaining('masih ada 1 data gagal'), findsOneWidget);
  });

  testWidgets('Sinkronkan dulu saat semua PENDING berhasil tersinkron: tampilkan SnackBar lalu keluar', (tester) async {
    final h = await _pump(tester, onlyPending: true);

    await _tapLogout(tester);
    await tester.tap(find.byKey(const Key('logout-sync')));
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pumpAndSettle();

    expect(h.backend.session, isNull);
    expect(find.text('Semua data berhasil tersinkron.'), findsOneWidget);
  });

  testWidgets('Sinkronkan dulu saat offline: tampilkan SnackBar offline dan tetap masuk', (tester) async {
    final h = await _pump(tester, onlyPending: true, offline: true);

    await _tapLogout(tester);
    await tester.tap(find.byKey(const Key('logout-sync')));
    await tester.pumpAndSettle();

    expect(h.backend.session, isNotNull);
    expect(find.textContaining('sedang offline'), findsOneWidget);
  });

  testWidgets('status sinkronisasi belum diketahui: tetap memberi peringatan (gagal aman)', (tester) async {
    final h = await _pump(tester, allSynced: true, watchSummary: false);

    await _tapLogout(tester);

    expect(find.byKey(const Key('logout-warning')), findsOneWidget);
    expect(find.textContaining('Status sinkronisasi belum diketahui'), findsOneWidget);
    expect(h.backend.session, isNotNull);
  });

  testWidgets('semua tersinkron: menampilkan dialog konfirmasi 2 tombol sebelum keluar', (tester) async {
    final h = await _pump(tester, allSynced: true);

    await _tapLogout(tester);

    expect(find.byKey(const Key('logout-warning')), findsNothing);
    expect(find.byKey(const Key('logout-synced-confirm')), findsOneWidget);
    expect(find.text('Keluar dari toko?'), findsOneWidget);

    // Batal tidak keluar.
    await tester.tap(find.byKey(const Key('logout-cancel')));
    await tester.pumpAndSettle();
    expect(h.backend.session, isNotNull);

    // Konfirmasi benar-benar keluar.
    await _tapLogout(tester);
    await tester.tap(find.byKey(const Key('logout-confirm')));
    await tester.pumpAndSettle();
    expect(h.backend.session, isNull);
  });

  testWidgets('error saat syncNow atau logout ditampilkan lewat SnackBar tanpa crash', (tester) async {
    await _pump(tester, syncOverride: _FailingSyncRepository());
    await _tapLogout(tester);
    await tester.tap(find.byKey(const Key('logout-sync')));
    await tester.pumpAndSettle();
    expect(find.text('Terjadi kesalahan tak terduga.'), findsOneWidget);

    await _pump(tester, allSynced: true, authOverride: _FailingAuthRepository());
    await _tapLogout(tester);
    await tester.tap(find.byKey(const Key('logout-confirm')));
    await tester.pumpAndSettle();
    expect(find.text('Terjadi kesalahan tak terduga.'), findsOneWidget);
  });
}
