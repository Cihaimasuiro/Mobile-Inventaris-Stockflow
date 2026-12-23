import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:stokflow/core/di/providers.dart';
import 'package:stokflow/core/errors/app_exception.dart';
import 'package:stokflow/core/theme/app_colors.dart';
import 'package:stokflow/core/theme/app_theme.dart';
import 'package:stokflow/dev/fakes/demo_seed.dart';
import 'package:stokflow/domain/entities/auth_session.dart';
import 'package:stokflow/domain/entities/enums.dart';
import 'package:stokflow/domain/entities/inputs.dart';
import 'package:stokflow/domain/entities/otp_models.dart';
import 'package:stokflow/domain/repositories/auth_repository.dart';
import 'package:stokflow/presentation/auth/auth_screen.dart';
import 'package:stokflow/presentation/catalog/home_screen.dart';
import 'package:stokflow/presentation/shared/stokflow_logo.dart';

import '../../support/pump_app.dart';

class _ThrowingAuthRepository implements AuthRepository {
  _ThrowingAuthRepository(this.error);

  final Object error;
  int loginCalls = 0;

  @override
  Stream<AuthSession?> watchSession() => Stream.value(null);

  @override
  Future<AuthSession> login({required String identifier, required String password}) async {
    loginCalls++;
    throw error;
  }

  @override
  Future<AuthSession> register(RegisterInput input) async => throw error;

  @override
  Future<void> logout() async {}

  @override
  Future<AuthSession> updateProfile(UpdateProfileInput input) async => throw error;

  @override
  Future<OtpSendResult> sendOtp({required String destination, required OtpPurpose purpose}) async => throw error;

  @override
  Future<AuthSession> verifyRegistrationOtp({required String destination, required String code}) async => throw error;

  @override
  Future<void> resetPasswordWithOtp({
    required String destination,
    required String code,
    required String newPassword,
  }) async => throw error;
}

class _RecordingAuthRepository implements AuthRepository {
  RegisterInput? lastRegister;

  @override
  Stream<AuthSession?> watchSession() => Stream.value(null);

  @override
  Future<AuthSession> login({required String identifier, required String password}) async => kDemoSession;

  @override
  Future<AuthSession> register(RegisterInput input) async {
    lastRegister = input;
    return AuthSession(
      userId: 'u-new',
      userName: input.name,
      businessId: 'b-new',
      businessCode: input.businessCode,
      businessName: input.businessName,
    );
  }

  @override
  Future<void> logout() async {}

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

Future<void> _enter(WidgetTester tester, String key, String text) async {
  final finder = find.byKey(Key(key));
  await tester.ensureVisible(finder);
  await tester.enterText(finder, text);
  await tester.pump();
}

Future<void> _submit(WidgetTester tester) async {
  final finder = find.byKey(const Key('auth-submit'));
  await tester.ensureVisible(finder);
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

Future<void> _openRegister(WidgetTester tester) async {
  await tester.tap(find.byKey(const Key('tab-register')));
  await tester.pumpAndSettle();
}

void main() {
  group('looksLikeEmailOrPhone', () {
    test('email dan nomor HP yang wajar dianggap valid', () {
      expect(looksLikeEmailOrPhone('budi@tokomajujaya.com'), isTrue);
      expect(looksLikeEmailOrPhone('0812-3456-7890'), isTrue);
      expect(looksLikeEmailOrPhone('+62 812 3456 7890'), isTrue);
    });

    test('teks lain tidak', () {
      for (final bad in ['', 'abc', 'budi@', '@toko.com', '12345', 'budi@toko']) {
        expect(looksLikeEmailOrPhone(bad), isFalse, reason: bad);
      }
    });
  });

  group('Masuk', () {
    testWidgets('belum login: tampil layar masuk editorial bersih dengan tab putih aktif dan hint', (tester) async {
      await pumpApp(tester, loggedIn: false);

      expect(find.byKey(const Key('auth-logo')), findsOneWidget);
      expect(find.byType(StokflowLogo), findsOneWidget);
      expect(find.text('Kelola stok toko\nlebih cepat.'), findsOneWidget);
      expect(find.text('Catat barang masuk dan keluar langsung dari HP.'), findsOneWidget);
      expect(find.text('Masuk'), findsOneWidget);
      expect(find.text('Daftar Baru'), findsOneWidget);
      expect(find.text('Nomor HP atau Email'), findsOneWidget);
      expect(find.text('PIN / Kata Sandi'), findsOneWidget);
      expect(find.text('Masuk ke Toko'), findsOneWidget);

      final idField = tester.widget<TextField>(find.byKey(const Key('auth-identifier')));
      final passField = tester.widget<TextField>(find.byKey(const Key('auth-password')));
      expect(idField.decoration?.hintText, '0812-3456-7890 atau email');
      expect(passField.decoration?.hintText, 'Minimal 6 karakter');

      final activePillAlign = tester.widget<AnimatedAlign>(find.byKey(const Key('auth-mode-pill-align')));
      final activePill = tester.widget<DecoratedBox>(find.byKey(const Key('auth-mode-pill')));
      expect(activePillAlign.alignment, Alignment.centerLeft);
      expect((activePill.decoration as BoxDecoration).color, AppColors.primaryDark);
    });

    testWidgets('submit kosong menampilkan kesalahan per field dan tidak memanggil server', (tester) async {
      final h = await pumpApp(tester, loggedIn: false);

      await _submit(tester);

      expect(find.text('Nomor HP atau email wajib diisi.'), findsOneWidget);
      expect(find.text('PIN / kata sandi wajib diisi.'), findsOneWidget);
      expect(h.backend.session, isNull);
    });

    testWidgets('validasi format email/HP dan minimal 6 karakter kata sandi sebelum memanggil server', (tester) async {
      final repo = _ThrowingAuthRepository(const UnauthorizedException('Identitas atau kata sandi salah.'));
      await tester.pumpWidget(
        ProviderScope(
          overrides: [authRepositoryProvider.overrideWithValue(repo)],
          child: MaterialApp(theme: buildAppTheme(), home: const AuthScreen()),
        ),
      );
      await tester.pumpAndSettle();

      await _enter(tester, 'auth-identifier', 'bukan-email');
      await _enter(tester, 'auth-password', '12345');
      await _submit(tester);

      expect(find.text('Masukkan nomor HP atau email yang valid.'), findsOneWidget);
      expect(find.text('Kata sandi minimal 6 karakter.'), findsOneWidget);
      expect(repo.loginCalls, 0);
    });

    testWidgets('kata sandi salah menampilkan pesan dari server dan tetap di layar masuk', (tester) async {
      final repo = _ThrowingAuthRepository(const UnauthorizedException('Identitas atau kata sandi salah.'));
      await tester.pumpWidget(
        ProviderScope(
          overrides: [authRepositoryProvider.overrideWithValue(repo)],
          child: MaterialApp(theme: buildAppTheme(), home: const AuthScreen()),
        ),
      );
      await tester.pumpAndSettle();

      await _enter(tester, 'auth-identifier', 'budi@tokomajujaya.com');
      await _enter(tester, 'auth-password', 'salah123');
      await _submit(tester);

      expect(repo.loginCalls, 1);
      expect(find.byKey(const Key('auth-form-error')), findsOneWidget);
      expect(find.text('Identitas atau kata sandi salah.'), findsOneWidget);
      expect(find.text('Masuk ke Toko'), findsOneWidget);
    });

    testWidgets('kesalahan tak terduga (non-AppException) tertangkap rapi via messageOf', (tester) async {
      final repo = _ThrowingAuthRepository(StateError('internal secret detail'));
      await tester.pumpWidget(
        ProviderScope(
          overrides: [authRepositoryProvider.overrideWithValue(repo)],
          child: MaterialApp(theme: buildAppTheme(), home: const AuthScreen()),
        ),
      );
      await tester.pumpAndSettle();

      await _enter(tester, 'auth-identifier', '081234567890');
      await _enter(tester, 'auth-password', 'rahasia1');
      await _submit(tester);

      expect(find.byKey(const Key('auth-form-error')), findsOneWidget);
      expect(find.text('Terjadi kesalahan tak terduga.'), findsOneWidget);
      expect(find.textContaining('internal secret'), findsNothing);
    });

    testWidgets('login berhasil: auth guard mengarahkan ke beranda', (tester) async {
      final h = await pumpApp(tester, loggedIn: false);
      await _enter(tester, 'auth-identifier', '081234567890');
      await _enter(tester, 'auth-password', 'rahasia1');

      await _submit(tester);

      expect(h.backend.session, kDemoSession);
      expect(find.byType(HomeScreen), findsOneWidget);
      expect(find.byKey(const Key('home-search')), findsOneWidget);
      expect(find.byKey(const Key('auth-submit')), findsNothing);
    });

    testWidgets('tombol Tampilkan membuka dan menyembunyikan kata sandi', (tester) async {
      await pumpApp(tester, loggedIn: false);
      bool obscured() => tester.widget<TextField>(find.byKey(const Key('auth-password'))).obscureText;

      expect(obscured(), isTrue);
      await tester.tap(find.byKey(const Key('auth-toggle-password')));
      await tester.pump();
      expect(obscured(), isFalse);
      expect(find.text('Sembunyikan'), findsOneWidget);
    });

    testWidgets('lencana Valid hanya muncul untuk email atau nomor HP yang wajar', (tester) async {
      await pumpApp(tester, loggedIn: false);

      await _enter(tester, 'auth-identifier', 'abc');
      expect(find.text('Valid'), findsNothing);

      await _enter(tester, 'auth-identifier', '0812-3456-7890');
      expect(find.text('Valid'), findsOneWidget);
    });

    testWidgets('tidak overflow pada layar sempit 320x568', (tester) async {
      tester.view
        ..physicalSize = const Size(320, 568)
        ..devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [authRepositoryProvider.overrideWithValue(_ThrowingAuthRepository(StateError('unused')))],
          child: MaterialApp(theme: buildAppTheme(), home: const AuthScreen()),
        ),
      );
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
    });
  });

  group('Daftar Baru + buat toko', () {
    testWidgets('tab Daftar menampilkan nama pemilik, nama toko, dan kode toko', (tester) async {
      await pumpApp(tester, loggedIn: false);

      await _openRegister(tester);

      expect(find.byKey(const Key('auth-name')), findsOneWidget);
      expect(find.byKey(const Key('auth-business-name')), findsOneWidget);
      expect(find.byKey(const Key('auth-business-code')), findsOneWidget);
      expect(find.text('Buat Toko & Masuk'), findsOneWidget);
    });

    testWidgets('kode toko otomatis huruf besar, hanya huruf/angka, maksimal 10', (tester) async {
      await pumpApp(tester, loggedIn: false);
      await _openRegister(tester);

      await _enter(tester, 'auth-business-code', 'tmj-01x');
      String code() => tester.widget<TextField>(find.byKey(const Key('auth-business-code'))).controller!.text;
      expect(code(), 'TMJ01X');

      await _enter(tester, 'auth-business-code', 'abcdefghijklmnop');
      expect(code(), 'ABCDEFGHIJ');
    });

    testWidgets('submit kosong dan kode toko tidak valid menampilkan kesalahan', (tester) async {
      await pumpApp(tester, loggedIn: false);
      await _openRegister(tester);
      await _enter(tester, 'auth-business-code', 'A');

      await _submit(tester);

      expect(find.text('Nama pemilik wajib diisi.'), findsOneWidget);
      expect(find.text('Nama toko wajib diisi.'), findsOneWidget);
      expect(find.text('Kode toko 2-10 karakter, huruf besar atau angka.'), findsOneWidget);
    });

    testWidgets('kode toko yang sudah terdaftar (409) menampilkan pesan konflik', (tester) async {
      await pumpApp(tester, loggedIn: false);
      await _openRegister(tester);
      await _enter(tester, 'auth-name', 'Budi');
      await _enter(tester, 'auth-identifier', 'budi@toko.com');
      await _enter(tester, 'auth-password', 'rahasia1');
      await _enter(tester, 'auth-business-name', 'Toko Maju Jaya');
      await _enter(tester, 'auth-business-code', 'tmj01');

      await _submit(tester);

      expect(find.text('Kode toko, email, atau nomor HP sudah terdaftar.'), findsOneWidget);
    });

    testWidgets('daftar berhasil: toko baru dibuat dan langsung masuk ke beranda', (tester) async {
      final h = await pumpApp(tester, loggedIn: false);
      await _openRegister(tester);
      await _enter(tester, 'auth-name', 'Sari');
      await _enter(tester, 'auth-identifier', '081298765432');
      await _enter(tester, 'auth-password', 'rahasia1');
      await _enter(tester, 'auth-business-name', 'Warung Sari');
      await _enter(tester, 'auth-business-code', 'wrg77');

      await _submit(tester);

      expect(h.backend.session?.businessCode, 'WRG77');
      expect(h.backend.session?.businessName, 'Warung Sari');
      expect(find.byType(HomeScreen), findsOneWidget);
      expect(find.byKey(const Key('home-search')), findsOneWidget);
    });

    testWidgets('pindah tab membersihkan kesalahan sebelumnya', (tester) async {
      await pumpApp(tester, loggedIn: false);
      await _submit(tester);
      expect(find.text('Nomor HP atau email wajib diisi.'), findsOneWidget);

      await _openRegister(tester);

      expect(find.text('Nomor HP atau email wajib diisi.'), findsNothing);
    });

    testWidgets('dropdown Jenis Usaha tampil di tab Daftar, dapat diubah, dan dikirim ke RegisterInput', (
      tester,
    ) async {
      final repo = _RecordingAuthRepository();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [authRepositoryProvider.overrideWithValue(repo)],
          child: MaterialApp(theme: buildAppTheme(), home: const AuthScreen()),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('auth-business-type')), findsNothing);

      await _openRegister(tester);

      final dropdownFinder = find.byKey(const Key('auth-business-type'));
      expect(dropdownFinder, findsOneWidget);
      expect(find.text('Jenis Usaha'), findsOneWidget);
      expect(find.text('Ritel / Kelontong'), findsOneWidget);

      await _enter(tester, 'auth-name', 'Sari');
      await _enter(tester, 'auth-identifier', '081298765432');
      await _enter(tester, 'auth-password', 'rahasia1');
      await _enter(tester, 'auth-business-name', 'Kedai Kopi Sari');

      await tester.ensureVisible(dropdownFinder);
      await tester.pumpAndSettle();
      await tester.tap(dropdownFinder);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Kuliner / F&B').last);
      await tester.pumpAndSettle();

      expect(find.text('Kuliner / F&B'), findsOneWidget);

      await _enter(tester, 'auth-business-code', 'kks01');
      await _submit(tester);

      expect(repo.lastRegister, isNotNull);
      expect(repo.lastRegister!.businessType, 'fnb');
      expect(repo.lastRegister!.businessCode, 'KKS01');
      expect(repo.lastRegister!.businessName, 'Kedai Kopi Sari');
    });

    testWidgets('tab Daftar tidak overflow pada layar sempit 320x568', (tester) async {
      tester.view
        ..physicalSize = const Size(320, 568)
        ..devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [authRepositoryProvider.overrideWithValue(_RecordingAuthRepository())],
          child: MaterialApp(theme: buildAppTheme(), home: const AuthScreen()),
        ),
      );
      await tester.pumpAndSettle();
      await _openRegister(tester);

      expect(find.byKey(const Key('auth-business-type')), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });
}
