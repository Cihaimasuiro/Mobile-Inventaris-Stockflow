import 'package:flutter_test/flutter_test.dart';
import 'package:stokflow/core/utils/rupiah_formatter.dart';

void main() {
  group('formatRupiah', () {
    test('memformat angka bulat ke format Rupiah Indonesia dengan pemisah ribuan titik', () {
      expect(formatRupiah(0), 'Rp 0');
      expect(formatRupiah(500), 'Rp 500');
      expect(formatRupiah(15000), 'Rp 15.000');
      expect(formatRupiah(1250000), 'Rp 1.250.000');
      expect(formatRupiah(999999999), 'Rp 999.999.999');
    });

    test('memformat angka negatif dengan tanda minus', () {
      expect(formatRupiah(-15000), '-Rp 15.000');
    });
  });
}
