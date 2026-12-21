import 'dart:convert';
import 'dart:typed_data';

import 'package:share_plus/share_plus.dart';

/// Abstraksi ringan berbagi laporan CSV (mudah diganti stub pada tes widget/unit).
abstract interface class ReportSharer {
  Future<void> shareCsv({required String filename, required String content, String? subject});
}

/// Implementasi standar menggunakan `share_plus` (native share sheet Android/iOS ke WhatsApp/Excel/Drive).
class SharePlusReportSharer implements ReportSharer {
  const SharePlusReportSharer();

  @override
  Future<void> shareCsv({required String filename, required String content, String? subject}) async {
    final bytes = Uint8List.fromList(utf8.encode(content));
    final file = XFile.fromData(bytes, mimeType: 'text/csv', name: filename);
    await SharePlus.instance.share(ShareParams(files: [file], subject: subject ?? filename));
  }
}
