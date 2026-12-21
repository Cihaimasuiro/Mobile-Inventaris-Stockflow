import 'dart:io';
import 'dart:typed_data';

import 'package:clock/clock.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image_picker/image_picker.dart';
import 'package:stokflow/core/errors/app_exception.dart';
import 'package:stokflow/core/storage/store_logo_storage.dart';

void main() {
  late Directory tempRoot;

  setUp(() async {
    tempRoot = await Directory.systemTemp.createTemp('stokflow_logo_test_');
  });

  tearDown(() async {
    if (await tempRoot.exists()) {
      await tempRoot.delete(recursive: true);
    }
  });

  test('pickAndSaveLogo menyimpan logo per businessId, mengganti logo lama, dan mengisolasi bisnis lain', () async {
    final sampleA = Uint8List.fromList([0xFF, 0xD8, 0xFF, 0xE0, 1, 2, 3, 4]);
    final sampleB = Uint8List.fromList([0xFF, 0xD8, 0xFF, 0xE0, 9, 8, 7, 6]);
    var currentBytes = sampleA;

    final service = DeviceStoreLogoService(
      pickImage: (_) async => XFile.fromData(currentBytes, name: 'picked.jpg'),
      getRootDir: () async => tempRoot,
    );

    final pathBiz1Old = await withClock(
      Clock.fixed(DateTime.utc(2026, 12, 21, 8, 0, 1)),
      () => service.pickAndSaveLogo(businessId: 'biz-1', source: StoreLogoSource.gallery),
    );
    expect(pathBiz1Old, isNotNull);
    expect(File(pathBiz1Old!).existsSync(), isTrue);

    final pathBiz2 = await withClock(
      Clock.fixed(DateTime.utc(2026, 12, 21, 8, 0, 2)),
      () => service.pickAndSaveLogo(businessId: 'biz-2', source: StoreLogoSource.camera),
    );
    expect(pathBiz2, isNotNull);
    expect(File(pathBiz2!).existsSync(), isTrue);

    // Ganti logo biz-1 -> file lama biz-1 terhapus, file biz-2 tetap utuh.
    currentBytes = sampleB;
    final pathBiz1New = await withClock(
      Clock.fixed(DateTime.utc(2026, 12, 21, 8, 0, 3)),
      () => service.pickAndSaveLogo(businessId: 'biz-1', source: StoreLogoSource.gallery),
    );
    expect(pathBiz1New, isNotNull);
    expect(pathBiz1New, isNot(pathBiz1Old));
    expect(File(pathBiz1New!).existsSync(), isTrue);
    expect(File(pathBiz1Old).existsSync(), isFalse);
    expect(File(pathBiz2).existsSync(), isTrue);
    expect(await File(pathBiz1New).readAsBytes(), sampleB);

    // Hapus logo biz-1 tidak mengganggu logo biz-2.
    await service.deleteLogo(businessId: 'biz-1', currentPath: pathBiz1New);
    expect(File(pathBiz1New).existsSync(), isFalse);
    expect(File(pathBiz2).existsSync(), isTrue);
  });

  test('mengembalikan null saat batal memilih dan menolak berkas kosong atau > 5 MB', () async {
    final cancelService = DeviceStoreLogoService(pickImage: (_) async => null, getRootDir: () async => tempRoot);
    expect(await cancelService.pickAndSaveLogo(businessId: 'biz-1', source: StoreLogoSource.gallery), isNull);

    final emptyService = DeviceStoreLogoService(
      pickImage: (_) async => XFile.fromData(Uint8List(0), name: 'empty.jpg'),
      getRootDir: () async => tempRoot,
    );
    await expectLater(
      emptyService.pickAndSaveLogo(businessId: 'biz-1', source: StoreLogoSource.gallery),
      throwsA(isA<ValidationException>()),
    );

    final hugeService = DeviceStoreLogoService(
      pickImage: (_) async => XFile.fromData(Uint8List(DeviceStoreLogoService.maxLogoBytes + 1), name: 'huge.jpg'),
      getRootDir: () async => tempRoot,
    );
    await expectLater(
      hugeService.pickAndSaveLogo(businessId: 'biz-1', source: StoreLogoSource.gallery),
      throwsA(isA<ValidationException>()),
    );
  });

  test(
    'sanitasi businessId mencegah path traversal dan deleteLogo tidak menghapus berkas di luar store_logos',
    () async {
      final outsideFile = File('${tempRoot.path}${Platform.pathSeparator}important.txt');
      await outsideFile.writeAsString('jangan hapus');

      final service = DeviceStoreLogoService(
        pickImage: (_) async => XFile.fromData(Uint8List.fromList([1, 2, 3]), name: 'a.jpg'),
        getRootDir: () async => tempRoot,
      );

      final saved = await service.pickAndSaveLogo(businessId: '../../evil/id', source: StoreLogoSource.gallery);
      expect(saved, isNotNull);
      final logoDirPath = Directory('${tempRoot.path}${Platform.pathSeparator}store_logos').absolute.path;
      expect(File(saved!).absolute.path.startsWith(logoDirPath), isTrue);

      await service.deleteLogo(businessId: '../../evil/id', currentPath: outsideFile.path);
      expect(outsideFile.existsSync(), isTrue);
    },
  );
}
