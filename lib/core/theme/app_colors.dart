import 'dart:ui';

/// Palet tema Gojek Hijau — StokFlow UMKM.
/// Hijau Gojek (`#00AA13` / `#00880D`) untuk identitas utama & barang masuk; oranye coral (`#E8501A`) untuk barang keluar.
abstract final class AppColors {
  // Hijau Gojek (identitas utama, header, CTA, barang masuk).
  static const Color primary = Color(0xFF00AA13);
  static const Color primaryDark = Color(0xFF00880D);
  static const Color primaryText = Color(0xFF007A0C);
  static const Color primaryTint = Color(0xFFE5F7E7);
  static const Color primarySoft = Color(0xFFF0FBF1);
  static const Color primaryLine = Color(0xFFB8E6BC);

  // Barang keluar (oranye coral semantik kontras dengan hijau).
  static const Color out = Color(0xFFE8501A);
  static const Color outText = Color(0xFFC83E0E);
  static const Color outTint = Color(0xFFFFF1EC);

  // Status sinkronisasi & error.
  static const Color pending = Color(0xFFF59E0B);
  static const Color pendingText = Color(0xFFB45309);
  static const Color pendingTint = Color(0xFFFEF6E7);
  static const Color error = Color(0xFFD92D20);
  static const Color errorTint = Color(0xFFFEECEB);

  // Teks, garis hairline, kanvas terang bersih.
  static const Color ink = Color(0xFF1C1F1D);
  static const Color inkSoft = Color(0xFF3E4742);
  static const Color muted = Color(0xFF636D67);
  static const Color subtle = Color(0xFF8D9690);
  static const Color line = Color(0xFFE6EBE7);
  static const Color lineStrong = Color(0xFFD3DDD5);
  static const Color canvas = Color(0xFFF5F7F6);
  static const Color surfaceAlt = Color(0xFFEEF2EF);
  static const Color white = Color(0xFFFFFFFF);
}
