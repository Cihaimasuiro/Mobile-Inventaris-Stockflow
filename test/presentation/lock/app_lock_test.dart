import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:stokflow/core/di/providers.dart';
import 'package:stokflow/core/router/app_router.dart';
import 'package:stokflow/core/security/app_lock_store.dart';
import 'package:stokflow/core/security/device_authenticator.dart';
import 'package:stokflow/core/theme/app_theme.dart';
import 'package:stokflow/dev/fakes/demo_seed.dart';
import 'package:stokflow/dev/fakes/fake_backend.dart';
import 'package:stokflow/dev/fakes/in_memory_auth_repository.dart';
import 'package:stokflow/dev/fakes/in_memory_sync_repository.dart';
import 'package:stokflow/presentation/catalog/home_screen.dart';
import 'package:stokflow/presentation/lock/app_lock_screen.dart';
import 'package:stokflow/presentation/scanner/scanner_screen.dart';
import 'package:stokflow/presentation/transactions/transaction_cart_screen.dart';

import '../../support/pump_app.dart';

class _FakeAuthenticator implements DeviceAuthenticator {
  _FakeAuthenticator({this.available = true, this.result = DeviceAuthResult.success});

  bool available;
  DeviceAuthResult result;
  int calls = 0;

  /// Bila diisi, pemeriksaan menunggu sampai selesai (dialog sistem masih terbuka).
  Completer<void>? gate;

  @override
  Future<bool> isAvailable() async => available;

  @override
  Future<DeviceAuthResult> authenticate(String reason) async {
    calls++;
    await gate?.future;
    return result;
  }
}

class _BrokenStore implements AppLockStore {
  _BrokenStore({this.failRead = false});

  final bool failRead;

  @override
  Future<bool> readEnabled() async => failRead ? throw StateError('Keystore rusak') : false;

  @override
  Future<void> writeEnabled(bool enabled) async => throw StateError('Keystore rusak');
}

final _lock = find.byKey(const Key('app-lock-screen'));
final _unlock = find.byKey(const Key('app-lock-unlock'));
final _toggle = find.byKey(const Key('profile-app-lock'));

void _setLifecycle(WidgetTester tester, List<AppLifecycleState> states) {
  for (final state in states) {
    tester.binding.handleAppLifecycleStateChanged(state);
  }
}

const _toBackground = [AppLifecycleState.inactive, AppLifecycleState.hidden, AppLifecycleState.paused];
const _toForeground = [AppLifecycleState.hidden, AppLifecycleState.inactive, AppLifecycleState.resumed];

Future<void> _background(WidgetTester tester, Duration duration) async {
  _setLifecycle(tester, _toBackground);
  await tester.pump(duration);
  _setLifecycle(tester, _toForeground);
  await tester.pumpAndSettle();
}

Future<void> _openProfileToggle(WidgetTester tester, AppHarness app) async {
  unawaited(app.router.push(AppRoutes.profile));
  await tester.pumpAndSettle();
  await tester.ensureVisible(_toggle);
  await tester.pumpAndSettle();
}

/// Gestur kembali Android 14+: dikirim langsung ke halaman, tidak lewat tombol kembali biasa.
Future<void> _swipeBack(WidgetTester tester) async {
  const event = {
    'touchOffset': [5.0, 300.0],
    'progress': 0.0,
    'swipeEdge': 0,
  };
  for (final call in const [
    MethodCall('startBackGesture', event),
    MethodCall('updateBackGestureProgress', event),
    MethodCall('commitBackGesture'),
  ]) {
    await tester.binding.defaultBinaryMessenger.handlePlatformMessage(
      SystemChannels.backGesture.name,
      SystemChannels.backGesture.codec.encodeMethodCall(call),
      (_) {},
    );
  }
  await tester.pumpAndSettle();
}

bool _toggleValue(WidgetTester tester) => tester.widget<SwitchListTile>(_toggle).value;

void main() {
  group('membuka aplikasi', () {
    testWidgets('tanpa kunci aktif aplikasi langsung terbuka', (tester) async {
      final auth = _FakeAuthenticator();
      await pumpApp(tester, authenticator: auth);
      expect(_lock, findsNothing);
      expect(find.byType(HomeScreen), findsOneWidget);
      expect(auth.calls, 0);
    });

    testWidgets('kunci aktif meminta verifikasi sekali dan terbuka saat berhasil', (tester) async {
      final auth = _FakeAuthenticator();
      await pumpApp(tester, lockStore: InMemoryAppLockStore(enabled: true), authenticator: auth);
      expect(auth.calls, 1);
      expect(_lock, findsNothing);
    });

    testWidgets('isi toko tersembunyi dan tidak bisa disentuh selama terkunci', (tester) async {
      final semantics = tester.ensureSemantics();
      final auth = _FakeAuthenticator(result: DeviceAuthResult.canceled);
      await pumpApp(tester, lockStore: InMemoryAppLockStore(enabled: true), authenticator: auth);
      expect(_lock, findsOneWidget);
      expect(auth.calls, 1, reason: 'pembatalan tidak memunculkan dialog berulang');
      expect(find.byKey(const Key('quick-stock-in')).hitTestable(), findsNothing);
      expect(find.semantics.byLabel(RegExp('Katalog Stok')), findsNothing);

      auth.result = DeviceAuthResult.success;
      await tester.tap(_unlock);
      await tester.pumpAndSettle();
      expect(auth.calls, 2);
      expect(_lock, findsNothing);
      expect(find.byKey(const Key('quick-stock-in')).hitTestable(), findsOneWidget);
      expect(find.semantics.byLabel(RegExp('Katalog Stok')), findsOne);
      semantics.dispose();
    });

    testWidgets('layar login tidak dikunci dan login membuka kunci', (tester) async {
      final auth = _FakeAuthenticator();
      await pumpApp(tester, loggedIn: false, lockStore: InMemoryAppLockStore(enabled: true), authenticator: auth);
      expect(_lock, findsNothing);

      await tester.enterText(find.byKey(const Key('auth-identifier')), 'owner@toko.id');
      await tester.enterText(find.byKey(const Key('auth-password')), 'rahasia123');
      await tester.tap(find.byKey(const Key('auth-submit')));
      await tester.pumpAndSettle();
      expect(find.byType(HomeScreen), findsOneWidget);
      expect(_lock, findsNothing);
      expect(auth.calls, 0);
    });

    testWidgets('pengaturan yang gagal dibaca dianggap aktif', (tester) async {
      await pumpApp(
        tester,
        lockStore: _BrokenStore(failRead: true),
        authenticator: _FakeAuthenticator(result: DeviceAuthResult.canceled),
      );
      expect(_lock, findsOneWidget);
    });

    for (final (result, text) in [
      (DeviceAuthResult.lockedOut, 'Terlalu banyak percobaan'),
      (DeviceAuthResult.unavailable, 'Kunci layar HP belum aktif'),
      (DeviceAuthResult.failed, 'Verifikasi gagal'),
    ]) {
      testWidgets('hasil ${result.name} dijelaskan kepada pengguna', (tester) async {
        await pumpApp(
          tester,
          lockStore: InMemoryAppLockStore(enabled: true),
          authenticator: _FakeAuthenticator(result: result),
        );
        expect(_lock, findsOneWidget);
        expect(find.textContaining(text), findsOneWidget);
      });
    }
  });

  group('kembali dari latar belakang', () {
    testWidgets('sebentar tidak mengunci, satu menit atau lebih mengunci', (tester) async {
      final auth = _FakeAuthenticator();
      await pumpApp(tester, lockStore: InMemoryAppLockStore(enabled: true), authenticator: auth);
      auth.result = DeviceAuthResult.canceled;

      await _background(tester, const Duration(seconds: 59));
      expect(_lock, findsNothing);

      await _background(tester, const Duration(minutes: 1));
      expect(_lock, findsOneWidget);
    });

    testWidgets('keranjang yang belum disimpan tetap utuh dan tombol kembali tidak menembus kunci', (tester) async {
      final auth = _FakeAuthenticator();
      final app = await pumpApp(tester, lockStore: InMemoryAppLockStore(enabled: true), authenticator: auth);
      unawaited(app.router.push(AppRoutes.newTransaction));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const Key('tx-notes')), 'Titipan Bu Sari');
      await tester.pumpAndSettle();

      auth.result = DeviceAuthResult.canceled;
      await _background(tester, const Duration(minutes: 5));
      expect(_lock, findsOneWidget);
      expect(tester.testTextInput.isVisible, isFalse, reason: 'papan ketik tertutup');

      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(_lock, findsOneWidget);
      expect(find.byKey(const Key('cart-discard-dialog')), findsNothing);

      auth.result = DeviceAuthResult.success;
      await tester.tap(_unlock);
      await tester.pumpAndSettle();
      expect(find.byType(TransactionCartScreen), findsOneWidget);
      expect(find.text('Titipan Bu Sari'), findsOneWidget);
    });

    testWidgets('lama di layar PIN HP tidak langsung mengunci lagi setelah berhasil', (tester) async {
      final auth = _FakeAuthenticator()..gate = Completer<void>();
      await pumpApp(tester, lockStore: InMemoryAppLockStore(enabled: true), authenticator: auth, settle: false);
      expect(_lock, findsOneWidget);
      expect(auth.calls, 1);

      // HP lama membuka PIN sebagai layar terpisah: aplikasi dijeda, lalu hasil datang sebelum "resumed".
      _setLifecycle(tester, _toBackground);
      await tester.pump(const Duration(minutes: 2));
      auth.gate!.complete();
      await tester.pump();
      _setLifecycle(tester, _toForeground);
      await tester.pumpAndSettle();
      expect(_lock, findsNothing);
      expect(auth.calls, 1);
    });
  });

  group('layar di balik kunci', () {
    testWidgets('gestur kembali tidak menutup formulir yang sedang diisi', (tester) async {
      final auth = _FakeAuthenticator();
      final app = await pumpApp(tester, lockStore: InMemoryAppLockStore(enabled: true), authenticator: auth);
      unawaited(app.router.push(AppRoutes.newProduct));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const Key('product-name')), 'Gula Aren Curah');

      auth.result = DeviceAuthResult.canceled;
      await _background(tester, const Duration(minutes: 5));
      expect(_lock, findsOneWidget);
      await _swipeBack(tester);
      expect(_lock, findsOneWidget);

      auth.result = DeviceAuthResult.success;
      await tester.tap(_unlock);
      await tester.pumpAndSettle();
      expect(find.text('Gula Aren Curah'), findsOneWidget);
    });

    testWidgets('gestur kembali tetap berfungsi saat tidak terkunci', (tester) async {
      final app = await pumpApp(tester);
      unawaited(app.router.push(AppRoutes.profile));
      await tester.pumpAndSettle();
      expect(_toggle, findsOneWidget);
      await _swipeBack(tester);
      expect(_toggle, findsNothing);
      expect(find.byType(HomeScreen), findsOneWidget);
    });

    testWidgets('barcode yang terbaca selama terkunci diabaikan', (tester) async {
      late void Function(String code) detect;
      final auth = _FakeAuthenticator();
      final app = await pumpApp(
        tester,
        lockStore: InMemoryAppLockStore(enabled: true),
        authenticator: auth,
        scannerBuilder: (_, onDetect) {
          detect = onDetect;
          return const SizedBox.expand();
        },
      );
      final picked = <String?>[];
      unawaited(app.router.push<String>('${AppRoutes.scan}?mode=pick').then(picked.add));
      await tester.pumpAndSettle();

      auth.result = DeviceAuthResult.canceled;
      await _background(tester, const Duration(minutes: 5));
      detect('8992753123456');
      await tester.pumpAndSettle();
      expect(picked, isEmpty);

      auth.result = DeviceAuthResult.success;
      await tester.tap(_unlock);
      await tester.pumpAndSettle();
      expect(find.byType(ScannerScreen), findsOneWidget);
      detect('8992753123456');
      await tester.pumpAndSettle();
      expect(picked, ['8992753123456']);
    });

    testWidgets('kamera scanner tetap mati sampai kunci dibuka', (tester) async {
      const base = 'dev.steenbakker.mobile_scanner/scanner';
      final messenger = tester.binding.defaultBinaryMessenger;
      var starts = 0;
      messenger
        ..setMockMethodCallHandler(const MethodChannel('$base/event'), (_) async => null)
        ..setMockMethodCallHandler(const MethodChannel('$base/deviceOrientation'), (_) async => null)
        ..setMockMethodCallHandler(const MethodChannel('$base/method'), (call) async {
          if (call.method == 'state') return 1;
          if (call.method != 'start') return null;
          starts++;
          return <String, Object?>{
            'textureId': 1,
            'cameraDirection': 1,
            'numberOfCameras': 2,
            'currentTorchState': TorchState.off.rawValue,
            'size': <String, Object?>{'width': 640.0, 'height': 480.0},
            'handlesCropAndRotation': true,
            'naturalDeviceOrientation': 'PORTRAIT_UP',
            'sensorOrientation': 90,
          };
        });
      addTearDown(() {
        for (final name in ['method', 'event', 'deviceOrientation']) {
          messenger.setMockMethodCallHandler(MethodChannel('$base/$name'), null);
        }
        MobileScannerController.resetPlatformSessionOwner();
      });
      final auth = _FakeAuthenticator();
      final app = await pumpApp(
        tester,
        lockStore: InMemoryAppLockStore(enabled: true),
        authenticator: auth,
        scannerBuilder: null,
      );
      unawaited(app.router.push(AppRoutes.scan));
      await tester.pumpAndSettle();
      expect(starts, 1);

      auth.result = DeviceAuthResult.canceled;
      await _background(tester, const Duration(minutes: 5));
      expect(_lock, findsOneWidget);
      expect(starts, 1);

      auth.result = DeviceAuthResult.success;
      await tester.tap(_unlock);
      await tester.pumpAndSettle();
      expect(starts, 2);
    });
  });

  group('masuk dengan password', () {
    Future<void> logOutFromLock(WidgetTester tester) async {
      await tester.tap(find.byKey(const Key('app-lock-use-password')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('app-lock-logout-confirm')));
      await tester.pumpAndSettle();
    }

    testWidgets('meminta konfirmasi, menyebut data belum tersinkron, dan bisa dibatalkan', (tester) async {
      final app = await pumpApp(
        tester,
        lockStore: InMemoryAppLockStore(enabled: true),
        authenticator: _FakeAuthenticator(result: DeviceAuthResult.canceled),
      );
      await tester.tap(find.byKey(const Key('app-lock-use-password')));
      await tester.pumpAndSettle();
      expect(find.textContaining('belum tersinkron'), findsOneWidget);
      expect(app.backend.session, isNotNull);

      await tester.tap(find.byKey(const Key('app-lock-logout-cancel')));
      await tester.pumpAndSettle();
      expect(_unlock, findsOneWidget);
      expect(app.backend.session, isNotNull);
    });

    testWidgets('keluar ke layar login dan kunci tetap aktif bila HP masih punya kunci layar', (tester) async {
      final store = InMemoryAppLockStore(enabled: true);
      final app = await pumpApp(
        tester,
        lockStore: store,
        authenticator: _FakeAuthenticator(result: DeviceAuthResult.canceled),
      );
      await logOutFromLock(tester);
      expect(app.backend.session, isNull);
      expect(find.byKey(const Key('auth-submit')), findsOneWidget);
      expect(_lock, findsNothing);
      expect(store.enabled, isTrue);
    });

    testWidgets('isi toko tidak sempat terlihat saat pindah ke layar login', (tester) async {
      await pumpApp(
        tester,
        lockStore: InMemoryAppLockStore(enabled: true),
        authenticator: _FakeAuthenticator(result: DeviceAuthResult.canceled),
      );
      await tester.tap(find.byKey(const Key('app-lock-use-password')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('app-lock-logout-confirm')));
      var framesWithoutLock = 0;
      for (var frame = 0; frame < 60; frame++) {
        await tester.pump(const Duration(milliseconds: 16));
        if (_lock.evaluate().isNotEmpty) continue;
        framesWithoutLock++;
        expect(find.byType(HomeScreen), findsNothing, reason: 'beranda terlihat di frame $frame');
      }
      expect(framesWithoutLock, greaterThan(0));
      expect(find.byKey(const Key('auth-submit')), findsOneWidget);
    });

    testWidgets('kunci dimatikan bila HP sudah tidak punya kunci layar', (tester) async {
      final store = InMemoryAppLockStore(enabled: true);
      await pumpApp(
        tester,
        lockStore: store,
        authenticator: _FakeAuthenticator(available: false, result: DeviceAuthResult.unavailable),
      );
      await logOutFromLock(tester);
      expect(find.byKey(const Key('auth-submit')), findsOneWidget);
      expect(store.enabled, isFalse);
    });
  });

  group('pengaturan di Profil', () {
    testWidgets('menyalakan dan mematikan selalu butuh verifikasi', (tester) async {
      final store = InMemoryAppLockStore();
      final auth = _FakeAuthenticator(result: DeviceAuthResult.canceled);
      final app = await pumpApp(tester, lockStore: store, authenticator: auth);
      await _openProfileToggle(tester, app);
      expect(_toggleValue(tester), isFalse);

      Future<void> tapWith(DeviceAuthResult result) async {
        auth.result = result;
        await tester.tap(_toggle);
        await tester.pumpAndSettle();
      }

      await tapWith(DeviceAuthResult.canceled);
      expect(_toggleValue(tester), isFalse);
      expect(store.enabled, isFalse);

      await tapWith(DeviceAuthResult.success);
      expect(_toggleValue(tester), isTrue);
      expect(store.enabled, isTrue);
      expect(_lock, findsNothing);

      await tapWith(DeviceAuthResult.canceled);
      expect(store.enabled, isTrue);

      await tapWith(DeviceAuthResult.success);
      expect(_toggleValue(tester), isFalse);
      expect(store.enabled, isFalse);
      expect(auth.calls, 4);
    });

    testWidgets('HP tanpa kunci layar mendapat petunjuk', (tester) async {
      final store = InMemoryAppLockStore();
      final auth = _FakeAuthenticator(available: false);
      final app = await pumpApp(tester, lockStore: store, authenticator: auth);
      await _openProfileToggle(tester, app);
      await tester.tap(_toggle);
      await tester.pumpAndSettle();
      expect(find.textContaining('Kunci layar HP belum aktif'), findsOneWidget);
      expect(store.enabled, isFalse);
      expect(auth.calls, 0);
    });

    testWidgets('gagal menyimpan pengaturan ditampilkan dan kunci tetap mati', (tester) async {
      final app = await pumpApp(tester, lockStore: _BrokenStore(), authenticator: _FakeAuthenticator());
      await _openProfileToggle(tester, app);
      await tester.tap(_toggle);
      await tester.pumpAndSettle();
      expect(find.textContaining('Pengaturan kunci gagal disimpan'), findsOneWidget);
      expect(_toggleValue(tester), isFalse);
    });
  });

  testWidgets('layar kunci tidak overflow di HP kecil dengan teks besar', (tester) async {
    tester.view
      ..physicalSize = const Size(320, 568)
      ..devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    final backend = FakeBackend();
    await seedDemoData(backend);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          authRepositoryProvider.overrideWithValue(InMemoryAuthRepository(backend)),
          syncRepositoryProvider.overrideWithValue(InMemorySyncRepository(backend, backend.requireSession)),
          appLockStoreProvider.overrideWithValue(InMemoryAppLockStore(enabled: true)),
          deviceAuthenticatorProvider.overrideWithValue(_FakeAuthenticator(result: DeviceAuthResult.unavailable)),
        ],
        child: MaterialApp(theme: buildAppTheme(), home: const AppLockScreen()),
      ),
    );
    await tester.pumpAndSettle();
    final usePassword = find.byKey(const Key('app-lock-use-password'));
    await tester.ensureVisible(usePassword);
    await tester.pumpAndSettle();
    expect(tester.getSize(_unlock).height, greaterThanOrEqualTo(kMinTouchTarget));
    expect(tester.getSize(usePassword).height, greaterThanOrEqualTo(kMinTouchTarget));

    await tester.tap(usePassword);
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('app-lock-logout-confirm')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
