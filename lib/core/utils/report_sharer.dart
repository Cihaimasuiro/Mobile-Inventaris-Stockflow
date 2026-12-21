import 'dart:typed_data';

import 'package:share_plus/share_plus.dart';

/// Abstraksi ringan berbagi file laporan (CSV, Excel `.xlsx`, PDF).
/// Mudah diganti stub pada tes widget/unit.
abstract interface class ReportSharer {
  Future<void> shareFile({
    required String filename,
    required Uint8List bytes,
    required String mimeType,
    String? subject,
  });
}

/// Implementasi standar menggunakan `share_plus` (native share sheet Android/iOS ke WhatsApp/Excel/PDF/Drive).
class SharePlusReportSharer implements ReportSharer {
  const SharePlusReportSharer();

  @override
  Future<void> shareFile({
    required String filename,
    required Uint8List bytes,
    required String mimeType,
    String? subject,
  }) async {
    final file = XFile.fromData(bytes, mimeType: mimeType, name: filename);
    await SharePlus.instance.share(ShareParams(files: [file], subject: subject ?? filename));
  }
}
