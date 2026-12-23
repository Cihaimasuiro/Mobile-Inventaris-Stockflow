<p align="left">
  <img src="assets/images/stokflow_logo.png" alt="Logo StokFlow" width="72" />
</p>

# StokFlow — Mobile Inventaris UMKM

[![CI Quality Gate](https://github.com/Cihaimasuiro/Mobile-Inventaris-Stockflow/actions/workflows/ci.yml/badge.svg)](https://github.com/Cihaimasuiro/Mobile-Inventaris-Stockflow/actions/workflows/ci.yml)
[![Build iOS](https://github.com/Cihaimasuiro/Mobile-Inventaris-Stockflow/actions/workflows/ios-build.yml/badge.svg)](https://github.com/Cihaimasuiro/Mobile-Inventaris-Stockflow/actions/workflows/ios-build.yml)
[![Release](https://github.com/Cihaimasuiro/Mobile-Inventaris-Stockflow/actions/workflows/release.yml/badge.svg)](https://github.com/Cihaimasuiro/Mobile-Inventaris-Stockflow/actions/workflows/release.yml)
[![GitHub Release](https://img.shields.io/github/v/release/Cihaimasuiro/Mobile-Inventaris-Stockflow?include_prereleases&label=release)](https://github.com/Cihaimasuiro/Mobile-Inventaris-Stockflow/releases)

Aplikasi mobile inventaris barang untuk pelaku UMKM berbasis **Flutter (Android & iOS)** dengan arsitektur **Offline-First** (Drift SQLite), pemindaian barcode kamera instan, valuasi aset & ekspor CSV/Excel/PDF, serta sinkronisasi latar belakang ke **Stockflow REST API** ([Dokumentasi API](https://stokflow-be.vercel.app/api-docs)).

---

## Status Fitur (Rilis `v0.2.0` vs Cabang `dev`)

Dibangun mengikuti prinsip **YAGNI & Zero Over-Engineering** agar pencatatan stok toko/gudang tetap cepat (`< 0,5` detik pencarian lokal, `< 15` detik pencatatan transaksi):

| Modul | Rilis `v0.2.0` (`main`) & Cabang `dev` | Dukungan Backend Live (15 Endpoint) |
|---|---|---|
| **Otentikasi & Profil Toko** | Register, Login, Logout (peringatan antrean lokal), edit profil & logo toko lokal (bertahan saat login ulang), proteksi RBAC `OWNER`/`STAFF` | Auth MVP aktif. OTP/Reset Password (`/forgot-password`), Staf (`/staff`), dan Super Admin (`/admin`) disembunyikan di build produksi lewat *feature flag* hingga endpoint backend tersedia |
| **Master Produk & Katalog** | Tambah, edit, arsip lunak & *unarchive*, kategori relasional (`/categories`), `min_stock` & filter Menipis, scan barcode kamera (`mobile_scanner`) | Produk CRUD & sync aktif. Kategori & `min_stock` tersimpan lokal (tidak terhapus saat sync) |
| **Transaksi, Opname & PO** | `STOCK_IN` & `STOCK_OUT` multi-item (anti-stok-minus, `unit_cost_snapshot`), *Stock Opname* (`/stock-opname`), Supplier & Purchase Order (`/suppliers`, `/purchase-orders`) | Transaksi, Opname, dan Terima PO otomatis sinkron stok via `/api/sync/push` |
| **Batch FEFO, Cetak & Laporan** | Pelacakan Batch & Kedaluwarsa FEFO (`/batches`), cetak Struk Thermal 58/80mm (PDF & ESC/POS) & Label Barcode 50×30mm, Laporan Aset & ekspor CSV/Excel/PDF, Jejak Audit | Laporan & ekspor berjalan 100% dari SQLite lokal; cetak thermal & barcode berjalan *pure Dart* tanpa SDK native rentan |
| **Offline-First & Keandalan** | Drift SQLite (migrasi teruji `v1 → v8`), auto-sync `connectivity_plus`, isolasi HTTP 5xx *poison pill*, pagination `cursor`, cek pembaruan `version.json`, diagnostik ter-sanitasi | Penuh — termasuk rilis Android 64-bit (`arm64-v8a`) & 32-bit (`armeabi-v7a`) mulai rilis berikutnya |

---

## Unduh & Instalasi

Artefak rilis resmi tersedia di halaman [GitHub Releases](https://github.com/Cihaimasuiro/Mobile-Inventaris-Stockflow/releases):

- **Android (64-bit & 32-bit):** `StokFlow-<tag>-android-arm64.apk` (perangkat modern) dan `StokFlow-<tag>-android-armeabi-v7a.apk` (HP Android budget 32-bit, mulai rilis berikutnya) — ditandatangani dengan upload keystore tetap (`signed_with_release_key: true` pada rilis stabil) agar update menimpa aplikasi lama tanpa kehilangan data SQLite lokal.
- **iOS (Pilot):** `StokFlow-<tag>-ios-unsigned.ipa` — dibangun dengan Xcode 26+ (pasang via Sideloadly/AltStore hingga distribusi TestFlight/App Store pada `v1.0.0`).
- **Verifikasi Integritas:** Bandingkan checksum berkas dengan `SHA256SUMS.txt` dari halaman rilis yang sama:
  ```bash
  # macOS / Linux
  sha256sum -c SHA256SUMS.txt

  # Windows PowerShell
  Get-FileHash .\StokFlow-v0.2.0-android-arm64.apk -Algorithm SHA256
  ```

---

## Mulai Cepat (Pengembangan Lokal)

### Prasyarat
- **Flutter** `3.50+` (Dart SDK `^3.14.0`)
- **Android SDK** (Android Studio / command-line tools) untuk target Android
- **Xcode `26+`** (macOS) untuk target iOS

### 1. Clone & Persiapan Dependensi
```bash
git clone https://github.com/Cihaimasuiro/Mobile-Inventaris-Stockflow.git
cd Mobile-Inventaris-Stockflow
flutter pub get
dart run build_runner build
```

### 2. Jalankan Aplikasi
```bash
# Mode produksi (terhubung ke https://stokflow-be.vercel.app/api + Drift SQLite lokal)
flutter run

# Mode demo offline tanpa backend (data contoh toko TMJ01 sudah terisi;
# password apa pun >= 6 karakter berhasil, password "salah" memicu error login)
flutter run -t lib/dev/main_fake.dart
```

### 3. Verifikasi Quality Gate Lokal
```bash
dart format --output=none --set-exit-if-changed .
flutter analyze
flutter test
```

> Catatan: Jalankan `dart format` sebelum `dart run build_runner build` (atau hanya pada berkas `.dart` ter-track Git) karena berkas generated `*.g.dart` di-gitignore dan tidak diperiksa formatnya di CI.

---

## Konfigurasi Runtime & Signing

### Variabel `--dart-define`
Konfigurasi runtime diteruskan lewat `--dart-define` tanpa membundel file `.env` ke dalam aplikasi (lihat [app_config.dart](lib/core/constants/app_config.dart) dan [app_update_checker.dart](lib/core/update/app_update_checker.dart)):

| Variabel | Default | Keterangan |
|---|---|---|
| `API_BASE_URL` | `https://stokflow-be.vercel.app/api` | URL REST API backend (wajib HTTPS, kecuali `localhost`, `127.0.0.1`, `10.0.2.2`) |
| `REQUEST_TIMEOUT_MS` | `15000` | Batas waktu permintaan HTTP (milidetik) |
| `OFFLINE_SYNC_INTERVAL_SEC` | `30` | Interval sinkronisasi otomatis latar belakang (detik) |
| `APP_VERSION` | `0.3.0-beta.2` | Versi tampilan aplikasi (otomatis disuntikkan pipeline rilis) |
| `APP_BUILD_NUMBER` | `6` | Build number monotonik (`+BUILD`) untuk pemeriksaan pembaruan |
| `UPDATE_MANIFEST_URL` | `.../releases/latest/download/version.json` | URL manifest JSON CDN GitHub Releases |
| `ENABLE_OTP_AUTH` | `false` | Aktifkan tautan Lupa Kata Sandi (`/forgot-password`) di build produksi setelah backend OTP aktif |
| `ENABLE_STAFF_MANAGEMENT` | `false` | Aktifkan menu Kelola Staf (`/staff`) di build produksi setelah backend `/api/staff` aktif |
| `ENABLE_SUPER_ADMIN` | `false` | Aktifkan Konsol Super Admin (`/admin`) di build produksi setelah backend `/api/admin/*` aktif |

Contoh menjalankan dengan backend lokal (Android Emulator):
```bash
flutter run \
  --dart-define=API_BASE_URL=http://10.0.2.2:3000/api \
  --dart-define=REQUEST_TIMEOUT_MS=15000 \
  --dart-define=OFFLINE_SYNC_INTERVAL_SEC=30
```

### Android Release Signing
- **Lokal (opsional):** letakkan `android/app/upload-keystore.jks` dan `android/key.properties` (keduanya otomatis di-gitignore).
- **CI Rilis (`.github/workflows/release.yml`):** gunakan 4 **Repository secrets** (`ANDROID_KEYSTORE_BASE64`, `ANDROID_KEYSTORE_PASSWORD`, `ANDROID_KEY_ALIAS`, `ANDROID_KEY_PASSWORD`). Tag rilis stabil mewajibkan `REQUIRE_RELEASE_SIGNING=true`.
- **Larangan Keras:** jangan pernah men-commit `.env`, `*.jks`, `*.keystore`, `key.properties`, sertifikat, atau token ke Git.

---

## Tech Stack

| Lapisan | Teknologi |
|---|---|
| **Framework & UI** | Flutter, Dart `^3.14.0`, `material_ui` (tema minimalis Gojek Green) |
| **State & Routing** | `flutter_riverpod`, `go_router` |
| **Offline Database** | `drift` + `drift_flutter` (SQLite lokal, skema v7) |
| **Jaringan & Sync** | `dio`, `connectivity_plus`, `uuid` (v4 idempoten) |
| **Keamanan & Media** | `flutter_secure_storage` (Keystore/Keychain), `mobile_scanner`, `image_picker`, `path_provider`, `share_plus` |
| **Backend API** | Stockflow REST API (`https://stokflow-be.vercel.app/api`) |

---

## Arsitektur Proyek

Aplikasi menggunakan **Pragmatic Layered Architecture** (layer `presentation/` hanya bergantung pada kontrak di `domain/` dan `core/di/`, tidak pernah mengimpor `data/` secara langsung):

```text
lib/
├── core/
│   ├── constants/       # Konfigurasi runtime (--dart-define), URL API, konstanta
│   ├── di/              # Provider abstrak Riverpod (batas DI antar-layer)
│   ├── errors/          # Hierarki AppException & pesan error terlokalisasi
│   ├── network/         # HTTP client Dio, interceptor JWT & pemetaan error API
│   ├── observability/   # ErrorReporter ter-sanitasi (zero JWT/PII) untuk UAT/diagnostik
│   ├── router/          # Konfigurasi GoRouter & auth guard
│   ├── storage/         # Drift AppDatabase (v3), SecureSessionStore, StoreLogoService
│   ├── theme/           # Palet warna Gojek Green, tipografi & spacing standar
│   ├── update/          # In-App Update Checker berbasis version.json CDN
│   └── utils/           # Format Rupiah/tanggal, nomor transaksi, CSV exporter, share helper
│
├── data/
│   ├── datasources/
│   │   ├── local/       # Tabel & DAO Drift SQLite (Business, Product, Transaction, Sync, AuditLog)
│   │   └── remote/      # Adapter HTTP Stockflow REST API (auth & sync)
│   └── repositories/    # Implementasi Offline-First (Drift + RemoteAuth + SyncEngine)
│
├── domain/
│   ├── entities/        # Entitas bisnis (AuthSession, Product, StockTransaction, AuditLog, InventorySummary)
│   ├── repositories/    # Kontrak antarmuka repositori
│   └── validation/      # Validasi aturan bisnis (produk, barcode, stok)
│
├── dev/                 # Entry point & fake in-memory khusus pengembangan/pengujian
│
└── presentation/
    ├── auth/            # Layar Login, Registrasi & alur Logout aman
    ├── audit/           # Layar Jejak Audit Aktivitas (/audit-logs, khusus Owner)
    ├── catalog/         # Layar Beranda/Katalog, Tambah & Detail/Edit Produk
    ├── history/         # Layar Riwayat Transaksi, Pencarian, Filter Tanggal & Detail Struk
    ├── profile/         # Layar Profil Bisnis, Logo Toko, Edit Profil, Status Sync & Diagnostik
    ├── reports/         # Layar Laporan Nilai Aset & Ekspor CSV (/reports, khusus Owner)
    ├── scanner/         # Layar Pemindai Barcode Kamera & input manual
    ├── transactions/    # Form Keranjang Transaksi Barang Masuk & Keluar
    └── shared/          # Komponen UI bersama (StoreAvatar, ProductMonogram, SyncStatusLine, motion)
```

---

## Aturan Bisnis & Keamanan Data

1. **Isolasi Multi-Business:** Setiap tabel (`products`, `stock_transactions`, `stock_transaction_items`, `audit_logs`) dan berkas logo toko lokal (`store_logos/`) wajib terisolasi ketat berdasarkan `business_id`.
2. **Zero Negative Stock:** Setiap `STOCK_OUT` divalidasi secara atomik di database lokal (`current_stock >= quantity`).
3. **Arsip Lunak (No Hard Delete):** Produk yang pernah dipakai bertransaksi tidak pernah dihapus permanen; status diubah menjadi `ARCHIVED` dan dapat dipulihkan (*unarchive*).
4. **Integritas Harga Modal Historis:** Setiap item transaksi menyimpan `unit_cost_snapshot` saat transaksi dibuat sehingga perubahan harga modal di masa depan tidak mengubah laporan historis.
5. **Format Nomor Transaksi:** `[BUSINESS_CODE]-[TAHUN]-[NOMOR_URUT]` (kode toko dikunci agar penomoran tetap konsisten).
6. **RBAC & Sanitasi:** Peran `STAFF` diblokir di lapisan repositori (`ForbiddenException`) dan UI dari melihat `cost_price`, mengubah master produk/profil toko, mengekspor laporan, dan membaca jejak audit. Ekspor CSV dilengkapi mitigasi *CSV Formula Injection* (OWASP CWE-1236) dan `ErrorReporter` menyensor JWT, password, email, serta nomor HP.

---

## Alur Kerja Git & Rilis

Repositori ini menerapkan alur percabangan dua tingkat standar **SIM-SARPRAS**:

```text
feature/*  ──►  PR  ──►  dev (Default)  ──►  Release PR  ──►  main (Protected)  ──►  Tag vX.Y.Z
```

| Branch | Fungsi | Proteksi |
|---|---|---|
| `main` | Rilis stabil produksi | **Protected** (wajib Release PR + CI hijau; direct push diblokir) |
| `dev` | Cabang pengembangan aktif (*Default*) | Target merge semua cabang `feature/*` |
| `feature/*` | Fitur baru / perbaikan bug | Dibuat dari `dev`, di-squash rapi sebelum PR ke `dev` |

### Kontribusi Singkat
```bash
git checkout dev && git pull origin dev
git checkout -b feature/nama-fitur
# Gunakan Conventional Commits: feat(scope): ..., fix(scope): ..., refactor(scope): ..., test(scope): ...
git commit -m "feat(catalog): tambah filter kategori produk"
```

### Menerbitkan Rilis
Lihat prosedur lengkap, *Pre-Launch Gate Checklist*, dan *Rollback Playbook* di [docs/RELEASE_POLICY.md](docs/RELEASE_POLICY.md). Setiap push annotated tag SemVer (`git tag -a v0.2.0 -m "Release v0.2.0" && git push origin v0.2.0`) otomatis menjalankan pipeline [release.yml](.github/workflows/release.yml) untuk validasi gate, build Android APK + iOS IPA, `version.json`, `SHA256SUMS.txt`, dan publikasi GitHub Release.

---

## Dokumentasi Proyek

- [AGENTS.md](AGENTS.md) — Panduan rekayasa wajib, batasan MVP, aturan bisnis, dan standar Git.
- [Product Requirements Document (PRD MVP)](docs/prd_sistem_inventaris_umkm_mvp.md) — Spesifikasi lengkap alur pengguna, skema data, dan aturan bisnis.
- [Mockup Visual High-Fidelity (PDF)](docs/Mockup%20Visual%20High-Fidelity%20StokFlow%20UMKM%20(MVP).pdf) — Referensi antarmuka layar aplikasi.
- [Kebijakan & Mekanisme Rilis](docs/RELEASE_POLICY.md) — Standar SemVer 2.0.0, gerbang rilis, signing, rollout, dan rollback.
- [Roadmap Rilis (`v0.1.0-beta.1` → `v1.0.0`)](docs/RELEASE_ROADMAP.md) — Peta evolusi fitur, exit criteria, dan strategi Website Admin.
- [Dokumentasi & Laporan Unit Testing](docs/UNIT_TESTING_REPORT.md) — Hasil eksekusi seluruh test suite, laporan coverage per layer (`>= 80%` wajib di CI), inventaris file test, dan panduan reproduksi.
- [CHANGELOG.md](CHANGELOG.md) — Catatan perubahan per versi (Keep a Changelog 1.1.0).
