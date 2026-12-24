import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:stokflow/core/di/providers.dart';
import 'package:stokflow/core/errors/app_exception.dart';
import 'package:stokflow/core/router/app_router.dart';
import 'package:stokflow/core/storage/store_logo_storage.dart';
import 'package:stokflow/core/theme/app_theme.dart';
import 'package:stokflow/core/update/app_update_checker.dart';
import 'package:stokflow/core/utils/date_formatter.dart';
import 'package:stokflow/dev/fakes/demo_seed.dart';
import 'package:stokflow/dev/fakes/fake_backend.dart';
import 'package:stokflow/dev/fakes/in_memory_audit_log_repository.dart';
import 'package:stokflow/dev/fakes/in_memory_auth_repository.dart';
import 'package:stokflow/dev/fakes/in_memory_sync_repository.dart';
import 'package:stokflow/domain/entities/auth_session.dart';
import 'package:stokflow/domain/entities/enums.dart';
import 'package:stokflow/domain/entities/inputs.dart';
import 'package:stokflow/domain/entities/otp_models.dart';
import 'package:stokflow/domain/entities/sync_summary.dart';
import 'package:stokflow/domain/repositories/audit_log_repository.dart';
import 'package:stokflow/domain/repositories/auth_repository.dart';
import 'package:stokflow/domain/repositories/sync_repository.dart';
import 'package:stokflow/presentation/profile/profile_screen.dart';
import 'package:stokflow/presentation/shared/product_monogram.dart';

/// PNG 1x1 transparan valid untuk menguji render `Image.file` pada widget test.
final List<int> _tinyPngBytes = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg==',
);

class _FakeStoreLogoService implements StoreLogoService {
  _FakeStoreLogoService(this.nextPickedPath);

  String? nextPickedPath;
  StoreLogoSource? lastSource;
  int deleteCalls = 0;

  @override
  Future<String?> pickAndSaveLogo({required String businessId, required StoreLogoSource source}) async {
    lastSource = source;
    return nextPickedPath;
  }

  @override
  Future<void> deleteLogo({required String businessId, String? currentPath}) async {
    deleteCalls++;
  }
}

class _StubAuthRepository implements AuthRepository {
  _StubAuthRepository(this.session);

  AuthSession? session;
  int logoutCalls = 0;
  final StreamController<AuthSession?> _controller = StreamController<AuthSession?>.broadcast();

  @override
  Stream<AuthSession?> watchSession() async* {
    yield session;
    yield* _controller.stream;
  }

  @override
  Future<AuthSession> login({required String identifier, required String password}) => throw UnimplementedError();

  @override
  Future<AuthSession> register(RegisterInput input) => throw UnimplementedError();

  @override
  Future<void> logout() async {
    logoutCalls++;
    session = null;
    _controller.add(null);
  }

  @override
  Future<AuthSession> updateProfile(UpdateProfileInput input) async {
    final current = session!;
    final updated = current.copyWith(
      userName: input.userName.trim(),
      businessName: input.businessName.trim(),
      businessType: input.businessType,
      address: input.address,
      logoPath: input.updateLogo ? input.logoPath : current.logoPath,
    );
    session = updated;
    _controller.add(updated);
    return updated;
  }

  @override
  Future<OtpSendResult> sendOtp({required String destination, required OtpPurpose purpose}) =>
      throw UnimplementedError();

  @override
  Future<AuthSession> verifyRegistrationOtp({required String destination, required String code}) =>
      throw UnimplementedError();

  @override
  Future<void> resetPasswordWithOtp({required String destination, required String code, required String newPassword}) =>
      throw UnimplementedError();

  void dispose() => unawaited(_controller.close());
}

class _StubSyncRepository implements SyncRepository {
  _StubSyncRepository(SyncSummary initial, {this.syncError, this.retryError}) : _current = initial;

  SyncSummary _current;
  final Object? syncError;
  final Object? retryError;
  int syncCalls = 0;
  int retryCalls = 0;

  final StreamController<SyncSummary> _controller = StreamController<SyncSummary>.broadcast();

  void emit(SyncSummary next) {
    _current = next;
    _controller.add(next);
  }

  void dispose() => unawaited(_controller.close());

  @override
  Stream<SyncSummary> watchSummary() async* {
    yield _current;
    yield* _controller.stream;
  }

  @override
  Future<void> syncNow() async {
    syncCalls++;
    if (syncError != null) throw syncError!;
  }

  @override
  Future<void> retryFailed() async {
    retryCalls++;
    if (retryError != null) throw retryError!;
  }
}

class _StubUpdateChecker implements AppUpdateChecker {
  _StubUpdateChecker(this.result, {this.isAndroidArm32 = false});

  final AppUpdateCheckResult result;
  @override
  final bool isAndroidArm32;
  @override
  String get currentVersion => '0.1.0-beta.2';
  @override
  int get currentBuildNumber => 2;

  @override
  Future<AppUpdateCheckResult> checkForUpdate() async => result;
}

Future<void> _pumpProfile(
  WidgetTester tester, {
  AuthSession? session = kDemoSession,
  SyncSummary summary = const SyncSummary(initialPullDone: true),
  AuthRepository? authRepo,
  SyncRepository? syncRepo,
  AppUpdateChecker? updateChecker,
  StoreLogoService? logoService,
  AuditLogRepository? auditRepo,
  Size surfaceSize = const Size(390, 844),
}) async {
  tester.view
    ..physicalSize = surfaceSize
    ..devicePixelRatio = 1;
  addTearDown(tester.view.reset);

  final ownedAuth = authRepo == null ? _StubAuthRepository(session) : null;
  if (ownedAuth != null) {
    addTearDown(ownedAuth.dispose);
  }
  final ownedSync = syncRepo == null ? _StubSyncRepository(summary) : null;
  if (ownedSync != null) {
    addTearDown(ownedSync.dispose);
  }
  final effectiveSync = syncRepo ?? ownedSync!;

  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        authRepositoryProvider.overrideWithValue(authRepo ?? ownedAuth!),
        syncRepositoryProvider.overrideWithValue(effectiveSync),
        if (updateChecker != null) appUpdateCheckerProvider.overrideWithValue(updateChecker),
        if (logoService != null) storeLogoServiceProvider.overrideWithValue(logoService),
        if (auditRepo != null) auditLogRepositoryProvider.overrideWithValue(auditRepo),
      ],
      child: MaterialApp(theme: buildAppTheme(), home: const ProfileScreen()),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  group('Store identity card', () {
    testWidgets('menampilkan monogram, nama toko, kode toko, pemilik, dan chip Aktif', (tester) async {
      await _pumpProfile(tester);

      expect(find.text('Profil Bisnis'), findsOneWidget);
      expect(find.byKey(const Key('profile-store-card')), findsOneWidget);
      expect(find.byType(ProductMonogram), findsOneWidget);
      expect(find.text(kDemoSession.businessName), findsOneWidget);
      expect(find.text('Kode ${kDemoSession.businessCode} · ${kDemoSession.userName} (Owner)'), findsOneWidget);
      expect(
        find.descendant(of: find.byKey(const Key('profile-business-status')), matching: find.text('Aktif')),
        findsOneWidget,
      );
    });

    testWidgets('menampilkan chip Nonaktif saat status layanan toko tidak aktif', (tester) async {
      await _pumpProfile(tester, summary: const SyncSummary(initialPullDone: true, issue: SyncIssue.businessInactive));

      expect(
        find.descendant(of: find.byKey(const Key('profile-business-status')), matching: find.text('Nonaktif')),
        findsOneWidget,
      );
      expect(find.text('Layanan toko tidak aktif. Sinkronisasi dihentikan.'), findsOneWidget);
    });
  });

  group('Sync & offline-first status card', () {
    testWidgets('menampilkan Belum pernah saat lastSyncedAt null dan 0 data saat tersinkron', (tester) async {
      await _pumpProfile(tester, summary: const SyncSummary(initialPullDone: true));

      expect(find.byKey(const Key('profile-sync-card')), findsOneWidget);
      expect(
        find.descendant(of: find.byKey(const Key('profile-sync-state')), matching: find.text('Tersinkron')),
        findsOneWidget,
      );
      expect(tester.widget<Text>(find.byKey(const Key('profile-last-synced'))).data, 'Belum pernah');
      expect(tester.widget<Text>(find.byKey(const Key('profile-pending-count'))).data, '0 data');
      expect(tester.widget<Text>(find.byKey(const Key('profile-failed-count'))).data, '0 data');
      expect(find.byKey(const Key('profile-retry-failed')), findsNothing);
    });

    testWidgets('menampilkan Menunggu server saat server menolak semua kiriman', (tester) async {
      await _pumpProfile(
        tester,
        summary: const SyncSummary(initialPullDone: true, pendingCount: 2, serverRejecting: true),
      );

      expect(
        find.descendant(of: find.byKey(const Key('profile-sync-state')), matching: find.text('Menunggu server')),
        findsOneWidget,
      );
    });

    testWidgets('menampilkan waktu sinkron terakhir terformat, jumlah pending, dan jumlah gagal', (tester) async {
      final moment = DateTime(2026, 11, 18, 9, 43);
      await _pumpProfile(
        tester,
        summary: SyncSummary(initialPullDone: true, lastSyncedAt: moment, pendingCount: 3, failedCount: 2),
      );

      expect(
        find.descendant(of: find.byKey(const Key('profile-sync-state')), matching: find.text('Gagal sinkron')),
        findsOneWidget,
      );
      expect(tester.widget<Text>(find.byKey(const Key('profile-last-synced'))).data, formatFullDateTime(moment));
      expect(tester.widget<Text>(find.byKey(const Key('profile-pending-count'))).data, '3 data');
      expect(tester.widget<Text>(find.byKey(const Key('profile-failed-count'))).data, '2 data');
      expect(find.byKey(const Key('profile-retry-failed')), findsOneWidget);
    });

    testWidgets('menampilkan status Menunggu sinkron dan Offline sesuai kondisi', (tester) async {
      final sync = _StubSyncRepository(const SyncSummary(initialPullDone: true, pendingCount: 2));
      addTearDown(sync.dispose);
      await _pumpProfile(tester, syncRepo: sync);

      expect(
        find.descendant(of: find.byKey(const Key('profile-sync-state')), matching: find.text('Menunggu sinkron')),
        findsOneWidget,
      );

      sync.emit(const SyncSummary(initialPullDone: true, isOffline: true, pendingCount: 2));
      await tester.pumpAndSettle();

      expect(
        find.descendant(of: find.byKey(const Key('profile-sync-state')), matching: find.text('Offline')),
        findsOneWidget,
      );
    });

    testWidgets('tombol Sinkronkan Sekarang memanggil syncNow dan nonaktif + spinner saat isSyncing', (tester) async {
      final sync = _StubSyncRepository(const SyncSummary(initialPullDone: true, pendingCount: 1));
      addTearDown(sync.dispose);
      await _pumpProfile(tester, syncRepo: sync);

      final syncButtonFinder = find.byKey(const Key('profile-sync-now'));
      expect(tester.widget<FilledButton>(syncButtonFinder).onPressed, isNotNull);

      await tester.tap(syncButtonFinder);
      await tester.pump();
      expect(sync.syncCalls, 1);

      sync.emit(const SyncSummary(initialPullDone: true, pendingCount: 1, isSyncing: true));
      await tester.pump();

      expect(tester.widget<FilledButton>(syncButtonFinder).onPressed, isNull);
      expect(find.descendant(of: syncButtonFinder, matching: find.byType(CircularProgressIndicator)), findsOneWidget);
    });

    testWidgets('tombol Coba Lagi Data Gagal memanggil retryFailed saat ada data gagal', (tester) async {
      final sync = _StubSyncRepository(const SyncSummary(initialPullDone: true, failedCount: 1));
      addTearDown(sync.dispose);
      await _pumpProfile(tester, syncRepo: sync);

      final retryFinder = find.byKey(const Key('profile-retry-failed'));
      expect(retryFinder, findsOneWidget);

      await tester.tap(retryFinder);
      await tester.pump();
      expect(sync.retryCalls, 1);
    });

    testWidgets('error saat syncNow atau retryFailed ditampilkan lewat SnackBar via messageOf', (tester) async {
      final sync = _StubSyncRepository(
        const SyncSummary(initialPullDone: true, failedCount: 1),
        syncError: const NetworkException(),
        retryError: StateError('rahasia internal'),
      );
      addTearDown(sync.dispose);
      await _pumpProfile(tester, syncRepo: sync);

      await tester.tap(find.byKey(const Key('profile-sync-now')));
      await tester.pumpAndSettle();
      expect(find.text('Tidak ada koneksi internet.'), findsOneWidget);

      await tester.tap(find.byKey(const Key('profile-retry-failed')));
      await tester.pumpAndSettle();
      expect(find.text('Terjadi kesalahan tak terduga.'), findsOneWidget);
      expect(find.textContaining('rahasia internal'), findsNothing);
    });
  });

  group('Account & logout flow', () {
    testWidgets('Keluar dari Akun menampilkan peringatan saat ada data belum tersinkron', (tester) async {
      final backend = FakeBackend();
      await seedDemoData(backend); // 1 PENDING + 1 FAILED
      final sync = InMemorySyncRepository(backend, backend.requireSession);

      await _pumpProfile(tester, authRepo: InMemoryAuthRepository(backend), syncRepo: sync);

      final logoutBtn = find.byKey(const Key('profile-logout'));
      await tester.ensureVisible(logoutBtn);
      await tester.tap(logoutBtn);
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('logout-warning')), findsOneWidget);
      expect(find.textContaining('1 menunggu sinkron dan 1 gagal'), findsOneWidget);

      await tester.tap(find.byKey(const Key('logout-cancel')));
      await tester.pumpAndSettle();
      expect(backend.session, isNotNull);

      await tester.tap(logoutBtn);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('logout-confirm')));
      await tester.pumpAndSettle();

      expect(backend.session, isNull);
      expect(backend.transactions, isNotEmpty);
    });

    testWidgets('Keluar dari Akun menampilkan konfirmasi ringkas saat semua data sudah tersinkron', (tester) async {
      final backend = FakeBackend();
      await seedDemoData(backend);
      backend.markAllSynced(kDemoSession.businessId);
      final sync = InMemorySyncRepository(backend, backend.requireSession);

      await _pumpProfile(tester, authRepo: InMemoryAuthRepository(backend), syncRepo: sync);

      final logoutBtn = find.byKey(const Key('profile-logout'));
      await tester.ensureVisible(logoutBtn);
      await tester.tap(logoutBtn);
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('logout-warning')), findsNothing);
      expect(find.byKey(const Key('logout-synced-confirm')), findsOneWidget);

      await tester.tap(find.byKey(const Key('logout-confirm')));
      await tester.pumpAndSettle();
      expect(backend.session, isNull);
    });
  });

  group('Responsive, accessibility & navigation', () {
    testWidgets('tidak overflow pada layar sempit 320x568 termasuk nama panjang & aksi gagal', (tester) async {
      const longSession = AuthSession(
        userId: 'u-1',
        userName: 'Budi Santoso Prakoso Wijaya',
        businessId: 'b-1',
        businessCode: 'TMJ0123456',
        businessName: 'Toko Kelontong Maju Jaya Sejahtera Abadi',
      );
      await _pumpProfile(
        tester,
        session: longSession,
        summary: SyncSummary(
          initialPullDone: true,
          lastSyncedAt: DateTime(2026, 11, 18, 9, 43),
          pendingCount: 12,
          failedCount: 3,
          issue: SyncIssue.businessInactive,
        ),
        surfaceSize: const Size(320, 568),
      );

      expect(tester.takeException(), isNull);
      expect(tester.getSize(find.byKey(const Key('profile-sync-now'))).height, greaterThanOrEqualTo(kMinTouchTarget));
      expect(
        tester.getSize(find.byKey(const Key('profile-retry-failed'))).height,
        greaterThanOrEqualTo(kMinTouchTarget),
      );
      final logoutFinder = find.byKey(const Key('profile-logout'));
      await tester.ensureVisible(logoutFinder);
      await tester.pumpAndSettle();
      expect(tester.getSize(logoutFinder).height, greaterThanOrEqualTo(kMinTouchTarget));
    });

    testWidgets('tombol kembali mengarah ke beranda saat dibuka langsung via route', (tester) async {
      final router = GoRouter(
        initialLocation: AppRoutes.profile,
        routes: [
          GoRoute(
            path: AppRoutes.home,
            builder: (_, _) => const Scaffold(body: Text('Beranda')),
          ),
          GoRoute(path: AppRoutes.profile, builder: (_, _) => const ProfileScreen()),
        ],
      );
      addTearDown(router.dispose);

      final sync = _StubSyncRepository(const SyncSummary(initialPullDone: true));
      addTearDown(sync.dispose);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            authRepositoryProvider.overrideWithValue(_StubAuthRepository(kDemoSession)),
            syncRepositoryProvider.overrideWithValue(sync),
          ],
          child: MaterialApp.router(theme: buildAppTheme(), routerConfig: router),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byType(BackButton));
      await tester.pumpAndSettle();

      expect(find.text('Beranda'), findsOneWidget);
    });
  });

  group('Cek Pembaruan Aplikasi', () {
    testWidgets('menampilkan versi aktif dan dialog saat pembaruan tersedia', (tester) async {
      await _pumpProfile(
        tester,
        updateChecker: _StubUpdateChecker(
          const AppUpdateCheckResult.available(
            AppUpdateInfo(
              tag: 'v0.1.0-rc.1',
              version: '0.1.0-rc.1',
              buildNumber: 3,
              prerelease: true,
              releaseUrl: 'https://github.com/org/repo/releases/tag/v0.1.0-rc.1',
              notesMarkdown: 'Perbaikan stabilitas.',
              androidDownloadUrl: 'https://github.com/org/repo/releases/download/v0.1.0-rc.1/app.apk',
            ),
          ),
        ),
      );

      expect(find.byKey(const Key('profile-app-version')), findsOneWidget);
      final checkBtn = find.byKey(const Key('profile-check-update'));
      await tester.ensureVisible(checkBtn);
      await tester.tap(checkBtn);
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('update-available-dialog')), findsOneWidget);
      expect(find.text('Pembaruan v0.1.0-rc.1 Tersedia'), findsOneWidget);
      expect(find.byKey(const Key('update-copy-link')), findsOneWidget);
    });

    testWidgets('perangkat Android 32-bit menampilkan tautan APK armeabi-v7a (bukan arm64)', (tester) async {
      await _pumpProfile(
        tester,
        updateChecker: _StubUpdateChecker(
          const AppUpdateCheckResult.available(
            AppUpdateInfo(
              tag: 'v0.3.0',
              version: '0.3.0',
              buildNumber: 5,
              prerelease: false,
              releaseUrl: 'https://github.com/org/repo/releases/tag/v0.3.0',
              notesMarkdown: 'Dukungan Android 32-bit.',
              androidDownloadUrl:
                  'https://github.com/org/repo/releases/download/v0.3.0/StokFlow-v0.3.0-android-arm64.apk',
              androidArm32DownloadUrl:
                  'https://github.com/org/repo/releases/download/v0.3.0/StokFlow-v0.3.0-android-armeabi-v7a.apk',
            ),
          ),
          isAndroidArm32: true,
        ),
      );

      final checkBtn = find.byKey(const Key('profile-check-update'));
      await tester.ensureVisible(checkBtn);
      await tester.tap(checkBtn);
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('update-available-dialog')), findsOneWidget);
      expect(
        find.text('https://github.com/org/repo/releases/download/v0.3.0/StokFlow-v0.3.0-android-armeabi-v7a.apk'),
        findsOneWidget,
      );
      expect(find.textContaining('android-arm64.apk'), findsNothing);
    });

    testWidgets('menampilkan SnackBar bila sudah versi terbaru', (tester) async {
      await _pumpProfile(tester, updateChecker: _StubUpdateChecker(const AppUpdateCheckResult.upToDate()));

      final checkBtn = find.byKey(const Key('profile-check-update'));
      await tester.ensureVisible(checkBtn);
      await tester.tap(checkBtn);
      await tester.pumpAndSettle();

      expect(find.text('Aplikasi sudah menggunakan versi terbaru.'), findsOneWidget);
    });
  });

  group('Logo Toko & Ubah Profil Toko', () {
    testWidgets('OWNER dapat mengubah dan menghapus foto profil / logo toko serta tercatat di audit log', (
      tester,
    ) async {
      final tempDir = Directory.systemTemp.createTempSync('stokflow_profile_widget_');
      addTearDown(() {
        if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
      });
      final logoFile = File('${tempDir.path}${Platform.pathSeparator}logo_demo.png')..writeAsBytesSync(_tinyPngBytes);

      final backend = FakeBackend()..session = kDemoSession;
      final authRepo = InMemoryAuthRepository(backend);
      final auditRepo = InMemoryAuditLogRepository(backend, backend.requireSession);
      final logoService = _FakeStoreLogoService(logoFile.path);

      await _pumpProfile(tester, authRepo: authRepo, logoService: logoService, auditRepo: auditRepo);

      expect(find.byType(ProductMonogram), findsOneWidget);
      expect(find.byKey(const Key('store-avatar-image')), findsNothing);

      // Pilih foto dari galeri.
      await tester.tap(find.byKey(const Key('profile-change-logo')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('profile-logo-sheet')), findsOneWidget);
      expect(find.byKey(const Key('logo-remove')), findsNothing);

      await tester.tap(find.byKey(const Key('logo-pick-gallery')));
      await tester.pumpAndSettle();

      expect(logoService.lastSource, StoreLogoSource.gallery);
      expect(backend.session?.logoPath, logoFile.path);
      expect(find.byKey(const Key('store-avatar-image')), findsOneWidget);
      expect(find.text('Logo toko diperbarui.'), findsOneWidget);

      // Hapus foto profil.
      await tester.tap(find.byKey(const Key('profile-change-logo')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('logo-remove')), findsOneWidget);

      await tester.tap(find.byKey(const Key('logo-remove')));
      await tester.pumpAndSettle();

      expect(logoService.deleteCalls, 1);
      expect(backend.session?.logoPath, isNull);
      expect(find.byType(ProductMonogram), findsOneWidget);
      expect(find.text('Logo toko dihapus.'), findsOneWidget);
      expect(backend.auditLogs.where((l) => l.action == AuditAction.profileUpdated).length, 2);
    });

    testWidgets('OWNER dapat mengubah nama toko, pemilik, jenis usaha, dan alamat toko', (tester) async {
      final backend = FakeBackend()..session = kDemoSession;
      final authRepo = InMemoryAuthRepository(backend);
      final auditRepo = InMemoryAuditLogRepository(backend, backend.requireSession);

      await _pumpProfile(tester, authRepo: authRepo, auditRepo: auditRepo);

      await tester.tap(find.byKey(const Key('profile-edit-button')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('edit-profile-sheet')), findsOneWidget);

      // Validasi saat nama toko dikosongkan.
      await tester.enterText(find.byKey(const Key('edit-profile-business-name')), '   ');
      await tester.tap(find.byKey(const Key('edit-profile-save')));
      await tester.pumpAndSettle();
      expect(find.text('Nama toko wajib diisi.'), findsOneWidget);

      // Isi data valid lalu simpan.
      await tester.enterText(find.byKey(const Key('edit-profile-business-name')), 'Warung Berkah');
      await tester.enterText(find.byKey(const Key('edit-profile-user-name')), 'Siti Aminah');
      await tester.enterText(find.byKey(const Key('edit-profile-address')), 'Jl. Mawar No. 12');
      await tester.tap(find.byKey(const Key('edit-profile-save')));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('edit-profile-sheet')), findsNothing);
      expect(find.text('Warung Berkah'), findsOneWidget);
      expect(find.text('Kode TMJ01 · Siti Aminah (Owner)'), findsOneWidget);
      expect(find.byKey(const Key('profile-business-meta')), findsOneWidget);
      expect(find.text('Jl. Mawar No. 12'), findsOneWidget);
      expect(find.text('Profil toko diperbarui.'), findsOneWidget);
      expect(backend.auditLogs.single.action, AuditAction.profileUpdated);
    });

    testWidgets('RBAC: peran STAFF tidak melihat tombol ubah foto maupun ubah profil toko', (tester) async {
      const staffSession = AuthSession(
        userId: 'u-staff',
        userName: 'Rina Staf',
        businessId: 'demo-biz',
        businessCode: 'TMJ01',
        businessName: 'Toko Maju Jaya',
        role: UserRole.staff,
      );

      await _pumpProfile(tester, session: staffSession);

      expect(find.byKey(const Key('profile-edit-button')), findsNothing);
      expect(find.byKey(const Key('profile-change-logo')), findsNothing);
    });
  });
}
