# Changelog

Seluruh perubahan penting pada aplikasi **StokFlow — Mobile Inventaris UMKM** dicatat di dokumen ini.

Format mengikuti [Keep a Changelog 1.1.0](https://keepachangelog.com/en/1.1.0/) dan penomoran versi mengikuti [Semantic Versioning 2.0.0](https://semver.org/) (lihat aturan lengkap di [docs/RELEASE_POLICY.md](docs/RELEASE_POLICY.md)).

---

## [Unreleased]

### Planned (Pra-Syarat Store `v1.0.0`)
- Unggah Android Release Keystore ke GitHub Actions Secrets (`ANDROID_KEYSTORE_*`) untuk APK/AAB Play Store.
- Konfigurasi Apple Developer Distribution Certificate & Provisioning Profile untuk TestFlight/App Store.
- Promosi `dev` → `main` lewat Release PR + 1 review.

---

## [0.1.0-beta.1] - 2026-12-17

Pra-rilis **MVP Fase 1 (Production Backend Wired)** untuk pengujian perangkat fisik Android & iOS terhadap Stockflow REST API live.

### Added
- **Integrasi Backend Produksi Lengkap ([lib/main.dart](lib/main.dart)):**
  - `RemoteAuthRepository` (`/api/auth/login`, `/api/auth/register`, `/api/auth/logout`) dengan persistensi JWT aman (`flutter_secure_storage`) dan cache profil bisnis offline di Drift SQLite.
  - `HttpSyncRemote` (`/api/sync/push`, `PUT /api/products/{id}`, `/api/sync/pull`) terverifikasi langsung terhadap live backend Neon PostgreSQL — termasuk proteksi agar edit produk existing tidak menimpa stok server menjadi `0` dan parsing respons Prisma `camelCase` + `Decimal` string.
  - Trigger sinkronisasi otomatis saat jaringan pulih (`connectivity_plus`) + global error boundary aman tanpa membocorkan token/PII.
- **Konfigurasi Release Signing Android:**
  - [android/app/build.gradle.kts](android/app/build.gradle.kts) mendukung `android/key.properties` dan flag `-PrequireReleaseSigning=true` untuk CI produksi (dengan fallback debug untuk beta lokal).
- **Layar 01–08 & Profil Bisnis lengkap** dengan arsitektur offline-first dan bahasa Indonesia operasional UMKM:
  - Autentikasi Pemilik (`OWNER`): Login, Registrasi (dengan pemilih jenis usaha), dan Logout dengan peringatan data belum tersinkron (`PENDING`).
  - Beranda & Katalog Produk: pencarian lokal instan (nama/SKU/barcode), filter produk arsip, dan tombol aksi cepat Barang Masuk / Barang Keluar / Tambah Produk.
  - Manajemen Produk: tambah, lihat detail, edit, dan arsip lunak (`ARCHIVED`, tanpa hard delete).
  - Pemindai Barcode Kamera (`mobile_scanner`) dengan kontrol flash, penanganan izin kamera, dan fallback input manual.
  - Keranjang Transaksi (`STOCK_IN` & `STOCK_OUT`): multi-item dalam satu nomor transaksi (`[BUSINESS_CODE]-[TAHUN]-[NOMOR_URUT]`), validasi anti-stok-minus, dan `unit_cost_snapshot`.
  - Riwayat Transaksi & Detail Struk: pengelompokan tanggal (`HARI INI` / `KEMARIN`), filter jenis transaksi, paginasi, dan tombol coba ulang sinkronisasi.
  - Profil Bisnis: informasi toko, status sinkronisasi lokal, dan manajemen sesi akun.
- **Branding & UI Tema Gojek Green:**
  - Logo resmi StokFlow pada UI, Android adaptive icon & splash screen, serta iOS AppIcon & LaunchScreen.
  - Desain ulang penuh 9 layar dengan tata letak ringkas, kontras tinggi, bebas elemen dekoratif berlebih, dan lolos uji layar kecil `320x568`.
- **Quality Gate & CI/CD Multi-Platform:**
  - 339+ automated tests (unit, widget, contract, Drift SQLite + UI integration, E2E Layar 01–08, remote auth & sync adapter tests).
  - Workflow CI Ubuntu (`Analyze & Test`), build iOS macOS Xcode 26+ (`Build iOS Unsigned IPA`), dan otomatisasi rilis bertag (`release.yml`).

### Security
- Pengamanan manifest Android/iOS (`usesCleartextTraffic=false`, deskripsi izin kamera), penyimpanan sesi lewat `flutter_secure_storage`, validasi HTTPS pada `AppConfig`, dan pemindaian otomatis kebocoran file rahasia di CI.

### Known Limitations
- Artefak pre-release `v0.1.0-beta.1` masih menggunakan debug signing untuk APK Android (kecuali `ANDROID_KEYSTORE_*` secrets disetel) dan unsigned IPA untuk iOS (pemasangan iPhone via Sideloadly / AltServer).
