import 'package:flutter_test/flutter_test.dart';
import 'package:stokflow/core/utils/uuid_generator.dart';

void main() {
  final uuidV4Regex = RegExp(r'^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$');

  group('UuidV4Generator', () {
    test('menghasilkan UUID v4 yang valid sesuai RFC 4122', () {
      const IdGenerator generator = UuidV4Generator();
      final id = generator.newId();

      expect(uuidV4Regex.hasMatch(id), isTrue, reason: 'ID tidak sesuai UUID v4: $id');
    });

    test('menghasilkan ID unik pada setiap pemanggilan', () {
      const generator = UuidV4Generator();
      final ids = List<String>.generate(100, (_) => generator.newId());

      expect(ids.toSet().length, 100);
      for (final id in ids) {
        expect(uuidV4Regex.hasMatch(id), isTrue);
      }
    });
  });
}
