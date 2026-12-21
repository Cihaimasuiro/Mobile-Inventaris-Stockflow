import 'package:clock/clock.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stokflow/core/observability/error_reporter.dart';

void main() {
  group('sanitizeDiagnosticText', () {
    test('menyensor token JWT, Bearer, password, email, dan nomor HP Indonesia', () {
      const raw =
          'DioException Authorization: Bearer eyJhbGciOiJIUzI1NiJ9.eyJzdWIiOiIxMjM0NTYifQ.sig123456 '
          'password=rahasia123 token:"abc999" user=budi@tokomajujaya.com phone=081234567890 alt=+628199887766';

      final sanitized = sanitizeDiagnosticText(raw, maxLength: 500);

      expect(sanitized, isNot(contains('eyJhbGci')));
      expect(sanitized, isNot(contains('rahasia123')));
      expect(sanitized, isNot(contains('abc999')));
      expect(sanitized, isNot(contains('budi@tokomajujaya.com')));
      expect(sanitized, isNot(contains('081234567890')));
      expect(sanitized, isNot(contains('+628199887766')));
      expect(sanitized, contains('[REDACTED]'));
      expect(sanitized, contains('[REDACTED_EMAIL]'));
      expect(sanitized, contains('[REDACTED_PHONE]'));
    });

    test('memangkas panjang teks dan menormalkan baris baru', () {
      final sanitized = sanitizeDiagnosticText('baris1\nbaris2\t${'x' * 300}', maxLength: 50);
      expect(sanitized.length, lessThanOrEqualTo(50));
      expect(sanitized, isNot(contains('\n')));
      expect(sanitized.endsWith('…'), isTrue);
    });
  });

  group('ErrorReporter', () {
    test('menyimpan ring buffer terbatas (terbaru dulu) dan memanggil sink tanpa crash', () {
      final sunk = <ErrorReport>[];
      final reporter = ErrorReporter(
        maxEntries: 2,
        logToDeveloper: false,
        sink: (r) {
          sunk.add(r);
          throw StateError('sink failure must be swallowed');
        },
      );

      withClock(Clock.fixed(DateTime.utc(2026, 12, 18, 1, 0)), () {
        reporter.record(source: ErrorSource.flutter, error: StateError('rahasia token=xyz'), context: 'first');
      });
      withClock(Clock.fixed(DateTime.utc(2026, 12, 18, 1, 1)), () {
        reporter.record(source: ErrorSource.sync, error: ArgumentError('bad'), context: 'second');
      });
      withClock(Clock.fixed(DateTime.utc(2026, 12, 18, 1, 2)), () {
        reporter.record(source: ErrorSource.platform, error: FormatException('fmt'), context: 'third');
      });

      expect(reporter.count, 2);
      expect(sunk.length, 3);
      expect(reporter.recentReports.map((r) => r.context), ['third', 'second']);
      expect(reporter.recentReports.first.errorType, 'FormatException');

      final summary = reporter.formatDiagnosticSummary(appVersion: '0.2.0', buildNumber: 6);
      expect(summary, contains('StokFlow Diagnostics v0.2.0 (6)'));
      expect(summary, contains('Recorded events: 2'));
      expect(summary, isNot(contains('rahasia')));

      reporter.clear();
      expect(reporter.count, 0);
      expect(reporter.formatDiagnosticSummary(appVersion: '0.2.0', buildNumber: 6), contains('No errors recorded'));
    });
  });
}
