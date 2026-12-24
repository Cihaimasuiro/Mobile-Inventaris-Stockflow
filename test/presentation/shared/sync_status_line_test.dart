import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:stokflow/core/di/providers.dart';
import 'package:stokflow/core/theme/app_theme.dart';
import 'package:stokflow/domain/entities/auth_session.dart';
import 'package:stokflow/domain/entities/enums.dart';
import 'package:stokflow/domain/entities/inputs.dart';
import 'package:stokflow/domain/entities/otp_models.dart';
import 'package:stokflow/domain/entities/sync_summary.dart';
import 'package:stokflow/domain/repositories/auth_repository.dart';
import 'package:stokflow/domain/repositories/sync_repository.dart';
import 'package:stokflow/presentation/shared/app_shell.dart';
import 'package:stokflow/presentation/shared/product_monogram.dart';
import 'package:stokflow/presentation/shared/sync_status_line.dart';

class _StubSyncRepository implements SyncRepository {
  _StubSyncRepository(this.summary);

  final SyncSummary summary;
  int retryCalls = 0;
  int syncCalls = 0;

  @override
  Stream<SyncSummary> watchSummary() => Stream.value(summary);

  @override
  Future<void> syncNow() async {
    syncCalls++;
  }

  @override
  Future<void> retryFailed() async {
    retryCalls++;
  }
}

class _StubAuthRepository implements AuthRepository {
  int logoutCalls = 0;

  @override
  Stream<AuthSession?> watchSession() => const Stream.empty();

  @override
  Future<AuthSession> login({required String identifier, required String password}) => throw UnimplementedError();

  @override
  Future<AuthSession> register(RegisterInput input) => throw UnimplementedError();

  @override
  Future<void> logout() async {
    logoutCalls++;
  }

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

Future<({_StubSyncRepository sync, _StubAuthRepository auth})> _pumpBanner(
  WidgetTester tester,
  SyncSummary summary,
) async {
  final sync = _StubSyncRepository(summary);
  final auth = _StubAuthRepository();

  await tester.pumpWidget(
    ProviderScope(
      overrides: [syncRepositoryProvider.overrideWithValue(sync), authRepositoryProvider.overrideWithValue(auth)],
      child: MaterialApp(
        theme: buildAppTheme(),
        home: const Scaffold(body: Column(children: [SyncStatusLine()])),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return (sync: sync, auth: auth);
}

void main() {
  group('productMonogramText', () {
    test('membuat monogram 4 karakter atau 2 inisial yang rapi', () {
      expect(productMonogramText('Kopi Kapal Api 165gr'), 'KOPI');
      expect(productMonogramText('Mie Instan Goreng'), 'MIE');
      expect(productMonogramText('Beras Pandan Wangi 5kg'), 'BP');
      expect(productMonogramText('Minyak Goreng 1L'), 'MG');
      expect(productMonogramText('Detergen'), 'DETE');
      expect(productMonogramText('   ---   '), 'PRD');
    });

    test('shortInitials membentuk 2 inisial tenang untuk avatar pemilik dan toko', () {
      expect(shortInitials('Budi Santoso'), 'BS');
      expect(shortInitials('Toko Maju Jaya'), 'TM');
      expect(shortInitials('Sari'), 'SA');
      expect(shortInitials('  ---  '), 'SF');
    });
  });

  group('SyncStatusLine', () {
    testWidgets('tidak tampil saat semua data tersinkron dan online', (tester) async {
      await _pumpBanner(tester, const SyncSummary(initialPullDone: true));

      expect(find.byKey(const Key('sync-status-line')), findsNothing);
    });

    testWidgets('authRequired menampilkan pesan dan tombol Login ulang yang memanggil logout', (tester) async {
      final stubs = await _pumpBanner(
        tester,
        const SyncSummary(pendingCount: 1, failedCount: 1, issue: SyncIssue.authRequired),
      );

      expect(find.byKey(const Key('sync-status-line')), findsOneWidget);
      expect(find.text('Sesi berakhir. Login ulang untuk melanjutkan sinkronisasi.'), findsOneWidget);
      expect(find.byKey(const Key('sync-relogin')), findsOneWidget);
      expect(find.text('Login ulang'), findsOneWidget);
      // Saat authRequired, Coba lagi disembunyikan agar tidak menumpuk.
      expect(find.byKey(const Key('sync-retry')), findsNothing);

      await tester.tap(find.byKey(const Key('sync-relogin')));
      await tester.pumpAndSettle();
      expect(stubs.auth.logoutCalls, 1);
    });

    testWidgets('businessInactive menampilkan pesan tanpa tombol aksi', (tester) async {
      await _pumpBanner(tester, const SyncSummary(failedCount: 2, issue: SyncIssue.businessInactive));

      expect(find.byKey(const Key('sync-status-line')), findsOneWidget);
      expect(find.text('Layanan toko tidak aktif. Sinkronisasi dihentikan.'), findsOneWidget);
      expect(find.byKey(const Key('sync-relogin')), findsNothing);
      expect(find.byKey(const Key('sync-retry')), findsNothing);
    });

    testWidgets('isOffline tanpa pending menampilkan pesan offline', (tester) async {
      await _pumpBanner(tester, const SyncSummary(isOffline: true));

      expect(find.text('Offline. Data tetap tersimpan di HP.'), findsOneWidget);
      expect(find.byKey(const Key('sync-retry')), findsNothing);
      expect(find.byKey(const Key('sync-relogin')), findsNothing);
    });

    testWidgets('isOffline dengan pending menampilkan jumlah data menunggu', (tester) async {
      await _pumpBanner(tester, const SyncSummary(isOffline: true, pendingCount: 3));

      expect(find.text('Offline. 3 data akan dikirim saat online.'), findsOneWidget);
      expect(find.byKey(const Key('sync-retry')), findsNothing);
    });

    testWidgets('pendingCount saja menampilkan pesan tanpa tombol Coba lagi', (tester) async {
      await _pumpBanner(tester, const SyncSummary(pendingCount: 2));

      expect(find.text('2 menunggu sinkron'), findsOneWidget);
      expect(find.byKey(const Key('sync-retry')), findsNothing);
    });

    testWidgets('failedCount menampilkan tombol Coba lagi yang memanggil retryFailed', (tester) async {
      final stubs = await _pumpBanner(tester, const SyncSummary(pendingCount: 1, failedCount: 2));

      expect(find.text('1 menunggu sinkron • 2 gagal'), findsOneWidget);
      expect(find.byKey(const Key('sync-retry')), findsOneWidget);

      await tester.tap(find.byKey(const Key('sync-retry')));
      await tester.pumpAndSettle();
      expect(stubs.sync.retryCalls, 1);
    });

    testWidgets('server menolak semua kiriman: pesan jelas dan Coba lagi langsung menyinkronkan', (tester) async {
      final stubs = await _pumpBanner(tester, const SyncSummary(pendingCount: 2, serverRejecting: true));

      expect(find.text('Server belum menerima 2 data. Data tetap aman di HP.'), findsOneWidget);

      await tester.tap(find.byKey(const Key('sync-retry')));
      await tester.pumpAndSettle();
      expect(stubs.sync.syncCalls, 1);
      expect(stubs.sync.retryCalls, 0, reason: 'tidak ada baris FAILED yang perlu diubah');
    });

    testWidgets('selama sinkronisasi berjalan tombol menampilkan Mencoba... dan nonaktif', (tester) async {
      for (final summary in const [
        SyncSummary(pendingCount: 2, serverRejecting: true, isSyncing: true),
        SyncSummary(failedCount: 1, isSyncing: true),
      ]) {
        await _pumpBanner(tester, summary);

        expect(find.text('Mencoba...'), findsOneWidget);
        expect(tester.widget<TextButton>(find.byKey(const Key('sync-retry'))).onPressed, isNull);
        await tester.pumpWidget(const SizedBox.shrink());
      }
    });

    testWidgets('pesan server menolak muat di layar 320dp dengan target sentuh 44dp', (tester) async {
      tester.view
        ..physicalSize = const Size(320, 568)
        ..devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      await _pumpBanner(tester, const SyncSummary(pendingCount: 1250, serverRejecting: true));

      expect(tester.takeException(), isNull);
      final button = tester.getSize(find.byKey(const Key('sync-retry')));
      expect(button.width, greaterThanOrEqualTo(44));
      expect(button.height, greaterThanOrEqualTo(44));
    });

    testWidgets('offline didahulukan dari penolakan server', (tester) async {
      await _pumpBanner(tester, const SyncSummary(pendingCount: 2, isOffline: true, serverRejecting: true));

      expect(find.text('Offline. 2 data akan dikirim saat online.'), findsOneWidget);
      expect(find.byKey(const Key('sync-retry')), findsNothing);
    });

    testWidgets('server menolak dan ada data gagal: tetap memakai pesan dan aksi data gagal', (tester) async {
      final stubs = await _pumpBanner(
        tester,
        const SyncSummary(pendingCount: 1, failedCount: 2, serverRejecting: true),
      );

      expect(find.text('1 menunggu sinkron • 2 gagal'), findsOneWidget);
      await tester.tap(find.byKey(const Key('sync-retry')));
      await tester.pumpAndSettle();
      expect(stubs.sync.retryCalls, 1);
    });

    testWidgets('tidak ada data menunggu: penolakan server terakhir tidak ditampilkan', (tester) async {
      await _pumpBanner(tester, const SyncSummary(initialPullDone: true, serverRejecting: true));

      expect(find.byKey(const Key('sync-status-line')), findsNothing);
    });
  });

  group('AppBottomBar', () {
    testWidgets('menampilkan label Beranda, Scan, Riwayat tanpa overflow pada layar sempit 320dp', (tester) async {
      tester.view
        ..physicalSize = const Size(320, 568)
        ..devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      var scanTapped = false;
      await tester.pumpWidget(
        MaterialApp(
          theme: buildAppTheme(),
          home: Scaffold(
            bottomNavigationBar: AppBottomBar(
              currentIndex: 0,
              onHome: () {},
              onHistory: () {},
              onScan: () => scanTapped = true,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(find.text('Beranda'), findsOneWidget);
      expect(find.text('Scan'), findsOneWidget);
      expect(find.text('Riwayat'), findsOneWidget);

      await tester.tap(find.byKey(const Key('nav-scan')));
      await tester.pump();
      expect(scanTapped, isTrue);
    });
  });
}
