import 'package:clock/clock.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:stokflow/app.dart';
import 'package:stokflow/core/di/providers.dart';
import 'package:stokflow/core/errors/app_exception.dart';
import 'package:stokflow/core/router/app_router.dart';
import 'package:stokflow/core/theme/app_theme.dart';
import 'package:stokflow/dev/fakes/demo_seed.dart';
import 'package:stokflow/dev/fakes/fake_backend.dart';
import 'package:stokflow/dev/fakes/in_memory_audit_log_repository.dart';
import 'package:stokflow/dev/fakes/in_memory_auth_repository.dart';
import 'package:stokflow/dev/fakes/in_memory_category_repository.dart';
import 'package:stokflow/dev/fakes/in_memory_product_repository.dart';
import 'package:stokflow/dev/fakes/in_memory_staff_repository.dart';
import 'package:stokflow/dev/fakes/in_memory_sync_repository.dart';
import 'package:stokflow/dev/fakes/in_memory_transaction_repository.dart';
import 'package:stokflow/domain/entities/auth_session.dart';
import 'package:stokflow/domain/entities/enums.dart';
import 'package:stokflow/domain/entities/inputs.dart';
import 'package:stokflow/presentation/auth/auth_screen.dart';
import 'package:stokflow/presentation/auth/forgot_password_screen.dart';
import 'package:stokflow/presentation/auth/otp_verification_screen.dart';
import 'package:stokflow/presentation/catalog/home_screen.dart';
import 'package:stokflow/presentation/catalog/product_form_fields.dart';
import 'package:stokflow/presentation/categories/category_management_screen.dart';
import 'package:stokflow/presentation/scanner/scanner_screen.dart';
import 'package:stokflow/presentation/staff/staff_management_screen.dart';

const _staffSession = AuthSession(
  userId: 'demo-staff',
  userName: 'Rina Staf',
  businessId: 'demo-biz',
  businessCode: 'TMJ01',
  businessName: 'Toko Maju Jaya',
  role: UserRole.staff,
);

Future<({FakeBackend backend, InMemoryAuthRepository auth})> _pumpFullApp(
  WidgetTester tester, {
  bool loggedIn = false,
  bool requireOtpOnRegister = true,
}) async {
  tester.view
    ..physicalSize = const Size(1170, 2532)
    ..devicePixelRatio = 3;
  addTearDown(tester.view.reset);

  final backend = FakeBackend();
  await seedDemoData(backend);
  if (!loggedIn) backend.session = null;
  final auth = InMemoryAuthRepository(backend, requireOtpOnRegister: requireOtpOnRegister);

  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        authRepositoryProvider.overrideWithValue(auth),
        productRepositoryProvider.overrideWithValue(InMemoryProductRepository(backend, backend.requireSession)),
        transactionRepositoryProvider.overrideWithValue(InMemoryTransactionRepository(backend, backend.requireSession)),
        auditLogRepositoryProvider.overrideWithValue(InMemoryAuditLogRepository(backend, backend.requireSession)),
        staffRepositoryProvider.overrideWithValue(InMemoryStaffRepository(backend, backend.requireSession)),
        categoryRepositoryProvider.overrideWithValue(InMemoryCategoryRepository(backend, backend.requireSession)),
        syncRepositoryProvider.overrideWithValue(InMemorySyncRepository(backend, backend.requireSession)),
        scannerViewBuilderProvider.overrideWithValue((_, _) => const SizedBox.shrink()),
      ],
      child: const StokflowApp(),
    ),
  );
  await tester.pumpAndSettle();
  return (backend: backend, auth: auth);
}

Future<FakeBackend> _pumpIsolatedScreen(
  WidgetTester tester, {
  required Widget home,
  AuthSession? sessionOverride,
}) async {
  tester.view
    ..physicalSize = const Size(390, 844)
    ..devicePixelRatio = 1;
  addTearDown(tester.view.reset);

  final backend = FakeBackend();
  await seedDemoData(backend);
  if (sessionOverride != null) {
    backend.session = sessionOverride;
  }

  final router = GoRouter(
    initialLocation: '/target',
    routes: [
      GoRoute(path: '/target', builder: (_, _) => home),
      GoRoute(
        path: AppRoutes.profile,
        builder: (_, _) => const Scaffold(body: Text('PROFILE')),
      ),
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
        syncRepositoryProvider.overrideWithValue(InMemorySyncRepository(backend, backend.requireSession)),
      ],
      child: MaterialApp.router(theme: buildAppTheme(), routerConfig: router),
    ),
  );
  await tester.pumpAndSettle();
  return backend;
}

void main() {
  group('Fase 2 — Router Guard & OTP Engine (FR-23..FR-26)', () {
    test('appRedirect menahan akun belum terverifikasi di /verify-otp dan membuka /forgot-password saat logout', () {
      expect(appRedirect(session: const AsyncData(null), location: AppRoutes.forgotPassword), isNull);
      expect(appRedirect(session: const AsyncData(null), location: AppRoutes.home), AppRoutes.login);

      final unverified = kDemoSession.copyWith(isVerified: false);
      expect(appRedirect(session: AsyncData(unverified), location: AppRoutes.home), AppRoutes.verifyOtp);
      expect(appRedirect(session: AsyncData(unverified), location: AppRoutes.verifyOtp), isNull);

      expect(appRedirect(session: const AsyncData(kDemoSession), location: AppRoutes.verifyOtp), AppRoutes.home);
      expect(appRedirect(session: const AsyncData(kDemoSession), location: AppRoutes.forgotPassword), AppRoutes.home);
    });

    test('InMemoryAuthRepository menegakkan masa berlaku 5 menit, sekali pakai, dan batas kirim ulang', () async {
      final start = DateTime.utc(2026, 12, 21, 10, 0, 0);
      final backend = FakeBackend();
      final auth = InMemoryAuthRepository(backend, requireOtpOnRegister: true);

      await withClock(Clock.fixed(start), () async {
        await auth.sendOtp(destination: 'sari@toko.id', purpose: OtpPurpose.resetPassword);
      });

      // Kedaluwarsa setelah lewat 5 menit.
      await withClock(Clock.fixed(start.add(const Duration(minutes: 6))), () async {
        await expectLater(
          auth.resetPasswordWithOtp(destination: 'sari@toko.id', code: '123456', newPassword: 'newpassword1'),
          throwsA(isA<ValidationException>().having((e) => e.fieldErrors['code'], 'code', contains('kedaluwarsa'))),
        );
      });

      // Kirim ulang setelah cooldown 60 detik berhasil dan OTP hanya bisa dipakai 1x.
      await withClock(Clock.fixed(start.add(const Duration(minutes: 6, seconds: 5))), () async {
        await auth.sendOtp(destination: 'sari@toko.id', purpose: OtpPurpose.resetPassword);
        await auth.resetPasswordWithOtp(destination: 'sari@toko.id', code: '123456', newPassword: 'newpassword1');
        await expectLater(
          auth.resetPasswordWithOtp(destination: 'sari@toko.id', code: '123456', newPassword: 'newpassword2'),
          throwsA(isA<ValidationException>().having((e) => e.fieldErrors['code'], 'code', contains('sudah dipakai'))),
        );
      });
    });

    testWidgets(
      'registrasi baru diarahkan ke OtpVerificationScreen, tolak OTP salah, lalu buka HomeScreen saat OTP benar',
      (tester) async {
        final h = await _pumpFullApp(tester, loggedIn: false, requireOtpOnRegister: true);

        await tester.tap(find.byKey(const Key('tab-register')));
        await tester.pumpAndSettle();

        await tester.enterText(find.byKey(const Key('auth-name')), 'Sari Dewi');
        await tester.enterText(find.byKey(const Key('auth-identifier')), 'sari@toko.id');
        await tester.enterText(find.byKey(const Key('auth-password')), 'rahasia123');
        await tester.enterText(find.byKey(const Key('auth-business-name')), 'Warung Sari');
        await tester.enterText(find.byKey(const Key('auth-business-code')), 'WRS01');
        await tester.ensureVisible(find.byKey(const Key('auth-submit')));
        await tester.tap(find.byKey(const Key('auth-submit')));
        await tester.pumpAndSettle();

        // Diblokir di OtpVerificationScreen karena isVerified == false.
        expect(find.byType(OtpVerificationScreen), findsOneWidget);
        expect(find.byType(HomeScreen), findsNothing);
        expect(h.backend.session?.isVerified, isFalse);
        expect(find.textContaining('sa***@toko.id'), findsOneWidget);

        // Kirim ulang segera ditolak cooldown 60 detik.
        await tester.tap(find.byKey(const Key('otp-resend-button')));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('otp-error-banner')), findsOneWidget);

        // OTP salah menampilkan error per-field.
        await tester.enterText(find.byKey(const Key('otp-code-input')), '000000');
        await tester.tap(find.byKey(const Key('otp-verify-button')));
        await tester.pumpAndSettle();
        expect(find.textContaining('Kode OTP salah'), findsOneWidget);
        expect(find.byType(OtpVerificationScreen), findsOneWidget);

        // OTP valid membuka Beranda otomatis via router guard.
        await tester.enterText(find.byKey(const Key('otp-code-input')), '123456');
        await tester.tap(find.byKey(const Key('otp-verify-button')));
        await tester.pumpAndSettle();

        expect(h.backend.session?.isVerified, isTrue);
        expect(h.backend.session?.emailVerifiedAt, isNotNull);
        expect(find.byType(HomeScreen), findsOneWidget);
      },
    );

    testWidgets('alur Lupa Kata Sandi berbasis OTP mereset password dan dapat dipakai login', (tester) async {
      await _pumpFullApp(tester, loggedIn: false, requireOtpOnRegister: false);
      expect(find.byType(AuthScreen), findsOneWidget);

      await tester.tap(find.byKey(const Key('auth-forgot-password')));
      await tester.pumpAndSettle();
      expect(find.byType(ForgotPasswordScreen), findsOneWidget);

      // Step 1: kirim OTP.
      await tester.enterText(find.byKey(const Key('forgot-identifier')), '081234567890');
      await tester.tap(find.byKey(const Key('forgot-send-otp')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('forgot-otp-code')), findsOneWidget);

      // Step 2: validasi konfirmasi tidak cocok.
      await tester.enterText(find.byKey(const Key('forgot-otp-code')), '123456');
      await tester.enterText(find.byKey(const Key('forgot-new-password')), 'baru12345');
      await tester.enterText(find.byKey(const Key('forgot-confirm-password')), 'beda12345');
      await tester.tap(find.byKey(const Key('forgot-submit')));
      await tester.pumpAndSettle();
      expect(find.text('Konfirmasi kata sandi tidak cocok.'), findsOneWidget);

      // Step 2 valid: simpan kata sandi baru -> kembali ke layar masuk.
      await tester.enterText(find.byKey(const Key('forgot-confirm-password')), 'baru12345');
      await tester.tap(find.byKey(const Key('forgot-submit')));
      await tester.pumpAndSettle();
      expect(find.byType(AuthScreen), findsOneWidget);

      // Login dengan kata sandi lama ditolak, dengan kata sandi baru berhasil.
      await tester.enterText(find.byKey(const Key('auth-identifier')), '081234567890');
      await tester.enterText(find.byKey(const Key('auth-password')), 'lama12345');
      await tester.tap(find.byKey(const Key('auth-submit')));
      await tester.pumpAndSettle();
      expect(find.text('Identitas atau kata sandi salah.'), findsOneWidget);

      await tester.enterText(find.byKey(const Key('auth-password')), 'baru12345');
      await tester.tap(find.byKey(const Key('auth-submit')));
      await tester.pumpAndSettle();
      expect(find.byType(HomeScreen), findsOneWidget);
    });
  });

  group('Fase 2 — Izin Per-Staf can_view_cost_price (Section 13.2)', () {
    test('AuthSession.canViewCostPrice menghormati override per staf', () {
      expect(_staffSession.canViewCostPrice, isFalse);
      expect(_staffSession.copyWith(canViewCostPriceOverride: true).canViewCostPrice, isTrue);
      expect(kDemoSession.canViewCostPrice, isTrue);
    });

    testWidgets('OWNER dapat mengatur toggle akses HPP saat membuat staf maupun mengubah per baris', (tester) async {
      final backend = await _pumpIsolatedScreen(tester, home: const StaffManagementScreen());

      // Tambah staf pertama dengan default HPP tersembunyi.
      await tester.tap(find.byKey(const Key('staff-add-button')));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const Key('staff-name-input')), 'Rina Kasir');
      await tester.enterText(find.byKey(const Key('staff-identifier-input')), '081234567890');
      await tester.tap(find.byKey(const Key('staff-save-button')));
      await tester.pumpAndSettle();

      final staffId = backend.staffMembers.single.id;
      expect(backend.staffMembers.single.canViewCostPrice, isFalse);
      expect(find.text('Akses harga modal (HPP): Tersembunyi'), findsOneWidget);

      // Toggle izin HPP per baris menjadi Boleh lihat.
      await tester.tap(find.byKey(Key('staff-cost-toggle-$staffId')));
      await tester.pumpAndSettle();

      expect(backend.staffMembers.single.canViewCostPrice, isTrue);
      expect(find.text('Akses harga modal (HPP): Boleh lihat'), findsOneWidget);
      expect(backend.auditLogs.any((l) => l.action == AuditAction.staffPermissionChanged), isTrue);

      // Tambah staf kedua dengan toggle HPP aktif sejak awal.
      await tester.tap(find.byKey(const Key('staff-add-button')));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const Key('staff-name-input')), 'Dedi Gudang');
      await tester.enterText(find.byKey(const Key('staff-identifier-input')), 'dedi@toko.id');
      await tester.tap(find.byKey(const Key('staff-add-cost-toggle')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('staff-save-button')));
      await tester.pumpAndSettle();

      final dedi = backend.staffMembers.firstWhere((m) => m.name == 'Dedi Gudang');
      expect(dedi.canViewCostPrice, isTrue);
    });
  });

  group('Fase 2 — CategoryManagementScreen & ProductCategoryField (Section 13.3 & 13.8)', () {
    testWidgets('OWNER dapat CRUD kategori, mencegah duplikat, dan mempropagasi rename/hapus ke produk', (
      tester,
    ) async {
      final backend = await _pumpIsolatedScreen(tester, home: const CategoryManagementScreen());
      final productRepo = InMemoryProductRepository(backend, backend.requireSession);
      final prod = await productRepo.create(
        const ProductInput(name: 'Es Teh Manis', unit: 'pcs', sellingPrice: 5000, category: 'Minuman Dingin'),
        initialStock: 10,
      );
      await tester.pumpAndSettle();

      // Kategori otomatis terbentuk saat membuat produk.
      final cat = backend.categories.firstWhere((c) => c.name == 'Minuman Dingin');
      final catId = cat.id;
      expect(find.text('Minuman Dingin'), findsOneWidget);
      expect(
        find.descendant(of: find.byKey(ValueKey('category-$catId')), matching: find.text('1 produk')),
        findsOneWidget,
      );

      // Tambah kategori duplikat (case-insensitive) ditolak.
      await tester.tap(find.byKey(const Key('category-add-button')));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const Key('category-name-input')), 'minuman dingin');
      await tester.tap(find.byKey(const Key('category-save-button')));
      await tester.pumpAndSettle();
      expect(find.textContaining('sudah ada'), findsOneWidget);

      // Tambah kategori baru valid.
      await tester.enterText(find.byKey(const Key('category-name-input')), 'Kopi Kemasan');
      await tester.tap(find.byKey(const Key('category-save-button')));
      await tester.pumpAndSettle();
      expect(find.text('Kopi Kemasan'), findsOneWidget);

      // Rename kategori -> nama produk ikut ter-update atomik.
      await tester.tap(find.byKey(Key('category-rename-$catId')));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const Key('category-rename-input')), 'Minuman Segar');
      await tester.tap(find.byKey(const Key('category-rename-save')));
      await tester.pumpAndSettle();
      expect(find.text('Minuman Segar'), findsOneWidget);
      expect(backend.findProduct(kDemoSession.businessId, prod.id)!.category, 'Minuman Segar');

      // Hapus kategori -> dilepas dari produk tanpa menghapus produk.
      await tester.tap(find.byKey(Key('category-delete-$catId')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('category-delete-dialog')), findsOneWidget);
      await tester.tap(find.byKey(const Key('category-delete-confirm')));
      await tester.pumpAndSettle();

      expect(find.text('Minuman Segar'), findsNothing);
      expect(backend.findProduct(kDemoSession.businessId, prod.id)!.category, isNull);
      expect(
        backend.auditLogs.map((l) => l.action),
        containsAll([AuditAction.categoryCreated, AuditAction.categoryUpdated, AuditAction.categoryDeleted]),
      );
    });

    testWidgets('RBAC: peran STAFF diblokir mengakses Kelola Kategori', (tester) async {
      await _pumpIsolatedScreen(tester, home: const CategoryManagementScreen(), sessionOverride: _staffSession);
      expect(find.byKey(const Key('categories-restricted')), findsOneWidget);
    });

    testWidgets('ProductCategoryField menampilkan kategori kustom toko bersama preset UMKM', (tester) async {
      final controller = TextEditingController();
      addTearDown(controller.dispose);

      final backend = await _pumpIsolatedScreen(
        tester,
        home: Scaffold(
          body: Padding(
            padding: const EdgeInsets.all(16),
            child: ProductCategoryField(label: 'Kategori', controller: controller, onChanged: (_) {}),
          ),
        ),
      );
      await InMemoryCategoryRepository(backend, backend.requireSession).createCategory('Frozen Food');
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('product-category-pick')));
      await tester.pumpAndSettle();

      expect(find.text('Frozen Food'), findsOneWidget);
      await tester.tap(find.text('Frozen Food'));
      await tester.pumpAndSettle();
      expect(controller.text, 'Frozen Food');
    });
  });
}
