import 'dart:collection';
import 'dart:developer' as developer;

import 'package:clock/clock.dart';

/// Sumber error yang ditangkap oleh boundary aplikasi.
enum ErrorSource {
  flutter('FLUTTER'),
  platform('PLATFORM'),
  sync('SYNC'),
  ui('UI');

  const ErrorSource(this.wire);
  final String wire;
}

/// Catatan error ter-sanitasi (bebas token JWT, password, email, maupun nomor HP).
class ErrorReport {
  const ErrorReport({
    required this.timestamp,
    required this.source,
    required this.errorType,
    required this.context,
    this.stackSummary,
  });

  final DateTime timestamp;
  final ErrorSource source;
  final String errorType;
  final String context;
  final String? stackSummary;

  String toDiagnosticLine() {
    final ts = timestamp.toUtc().toIso8601String();
    final base = '[$ts] ${source.wire} $errorType: $context';
    return stackSummary == null || stackSummary!.isEmpty ? base : '$base ($stackSummary)';
  }
}

/// Hook opsional untuk meneruskan laporan ter-sanitasi ke layanan crash produksi (mis. Sentry/Crashlytics).
typedef ErrorReportSink = void Function(ErrorReport report);

/// Membersihkan teks diagnostik dari kredensial atau PII (JWT, Bearer token, password, email, nomor HP).
String sanitizeDiagnosticText(String raw, {int maxLength = 240}) {
  if (raw.isEmpty) return '';
  var text = raw.replaceAll(RegExp(r'[\r\n\t]+'), ' ').trim();

  // 1. Bearer / token JWT (header.payload.signature).
  text = text.replaceAll(RegExp(r'Bearer\s+[A-Za-z0-9\-._~+/]+=*', caseSensitive: false), 'Bearer [REDACTED]');
  text = text.replaceAll(RegExp(r'eyJ[A-Za-z0-9_-]{6,}\.[A-Za-z0-9_-]{6,}\.[A-Za-z0-9_-]{6,}'), '[REDACTED_JWT]');

  // 2. Pasangan kunci sensitif (token/password/authorization/secret/api_key).
  text = text.replaceAll(
    RegExp(
      r'''(authorization|password|passwd|secret|token|api[_-]?key)\s*[:=]\s*["']?[^\s,"'}]+["']?''',
      caseSensitive: false,
    ),
    r'$1=[REDACTED]',
  );

  // 3. Email & nomor telepon (termasuk format Indonesia 08xx / +628xx).
  text = text.replaceAll(RegExp(r'[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}'), '[REDACTED_EMAIL]');
  text = text.replaceAll(RegExp(r'(?<!\d)(?:\+62|62|0)8\d{7,12}(?!\d)'), '[REDACTED_PHONE]');

  if (text.length > maxLength) {
    text = '${text.substring(0, maxLength - 1).trimRight()}…';
  }
  return text;
}

/// Mengambil maksimal 2 frame pertama stack trace tanpa membawa data nilai runtime.
String? summarizeStackTrace(StackTrace? stack) {
  if (stack == null) return null;
  final lines = stack
      .toString()
      .split('\n')
      .map((l) => l.trim())
      .where((l) => l.isNotEmpty)
      .take(2)
      .map((l) => sanitizeDiagnosticText(l, maxLength: 100))
      .toList();
  return lines.isEmpty ? null : lines.join(' | ');
}

/// Pencatat crash & error terpusat dengan sanitasi ketat (zero JWT/PII) dan ring buffer lokal
/// agar tim UAT dapat menyalin diagnostik ringan dari halaman Profil Bisnis.
class ErrorReporter {
  ErrorReporter({this.maxEntries = 50, this.sink, this.logToDeveloper = true});

  final int maxEntries;
  final ErrorReportSink? sink;
  final bool logToDeveloper;

  final ListQueue<ErrorReport> _entries = ListQueue<ErrorReport>();

  /// Daftar laporan terbaru (urutan terbaru dulu).
  List<ErrorReport> get recentReports => List<ErrorReport>.unmodifiable(_entries.toList().reversed);

  int get count => _entries.length;

  /// Catat error dengan sanitasi penuh. Hanya menyimpan `error.runtimeType` dan konteks ter-sanitasi,
  /// tidak pernah mencetak pesan mentah exception yang bisa memuat payload/token.
  ErrorReport record({
    required ErrorSource source,
    required Object error,
    StackTrace? stackTrace,
    String context = 'app',
  }) {
    final report = ErrorReport(
      timestamp: clock.now().toUtc(),
      source: source,
      errorType: error.runtimeType.toString(),
      context: sanitizeDiagnosticText(context.isEmpty ? 'app' : context),
      stackSummary: summarizeStackTrace(stackTrace),
    );

    if (maxEntries > 0) {
      while (_entries.length >= maxEntries) {
        _entries.removeFirst();
      }
      _entries.addLast(report);
    }

    if (logToDeveloper) {
      developer.log(report.toDiagnosticLine(), stackTrace: stackTrace, name: 'stokflow.error');
    }

    final targetSink = sink;
    if (targetSink != null) {
      try {
        targetSink(report);
      } on Object {
        // Sink telemetry tidak boleh pernah memicu crash sekunder.
      }
    }

    return report;
  }

  void clear() => _entries.clear();

  /// Ringkasan diagnostik siap salin (sudah 100% bebas token/PII).
  String formatDiagnosticSummary({required String appVersion, required int buildNumber}) {
    final buffer = StringBuffer()
      ..writeln('StokFlow Diagnostics v$appVersion ($buildNumber)')
      ..writeln('Recorded events: ${_entries.length}');
    if (_entries.isEmpty) {
      buffer.writeln('Status: No errors recorded in this session.');
    } else {
      for (final report in recentReports) {
        buffer.writeln(report.toDiagnosticLine());
      }
    }
    return buffer.toString().trimRight();
  }
}
