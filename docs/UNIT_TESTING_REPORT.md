# Dokumentasi & Laporan Unit Testing — StokFlow UMKM

Dokumen ini mendokumentasikan strategi pengujian, cakupan (*coverage*), inventaris lengkap 50 berkas pengujian, serta cara mereproduksi seluruh suite *unit*, *contract*, *integration*, *widget*, dan *E2E test* pada repositori **Mobile-Inventaris-Stockflow**.

---

## 1. Ringkasan Hasil Eksekusi Terverifikasi

| Parameter | Hasil Terverifikasi |
|---|---|
| **Tanggal Eksekusi** | `2026-12-22` |
| **Branch & Scope** | `dev` (Fase 1–3 Mobile + Audit Hardening + Drift v7) |
| **SDK / Toolchain** | Flutter `3.50.0` (stable), Dart `^3.14.0` |
| **Drift Codegen** | `dart run build_runner build` — lulus (`308` output, skema v7) |
| **Static Analysis** | `flutter analyze` — **0 issues** |
| **Total Test Cases** | **428 lulus, 0 gagal, 0 dilewati** (`50` berkas `*_test.dart`) |
| **Line Coverage (Total `lib/` non-generated)** | **`86,9%`** (`8.402 / 9.671` baris — wajib `>= 80%` di CI) |
| **Line Coverage (Non-tabel deklaratif Drift)** | **`88,2%`** (`8.402 / 9.522` baris) |

---

## 2. Ringkasan Line Coverage per Layer

Data diambil langsung dari `coverage/lcov.info` hasil perintah `flutter test --coverage` (mengecualikan berkas generated `*.g.dart` dan fake demo `lib/dev/*`):

| Layer | Baris Teruji (*Hit*) | Total Baris | Persentase Coverage |
|---|---:|---:|---:|
| **`lib/core/`** *(network, storage, router, utils, thermal print, update, error)* | `1.053` | `1.132` | **93,0%** |
| **`lib/presentation/`** *(seluruh layar Fase 1–3, widget, flow)* | `5.214` | `5.855` | **89,1%** |
| **`lib/domain/`** *(entities, validation)* | `264` | `297` | **88,9%** |
| **`lib/data/`** *(repository, DAO, remote, mapper, tabel Drift)* | `1.866` | `2.382` | **78,3%** |
| **Total Non-Tabel Deklaratif** | **`8.402`** | **`9.522`** | **`88,2%`** |
| **Total Seluruh `lib/` Non-Generated** *(termasuk 149 baris tabel Drift)* | **`8.402`** | **`9.671`** | **`86,9%`** |

> **Catatan Teknis (`0%` pada `lib/data/datasources/local/tables/*.dart`):**
> Kedelapan file definisi tabel Drift (`products.dart`, `stock_transactions.dart`, `stock_transaction_items.dart`, `businesses.dart`, `categories.dart`, `staff_members.dart`, `audit_logs.dart`, `sync_states.dart`, total `87` baris) bersifat deklaratif untuk *code generation* `drift_dev` saat kompilasi dan tidak dipanggil langsung di runtime (kode runtime yang dieksekusi berada di `app_database.g.dart`).

### Modul Logika dengan Coverage di Bawah 85% (Prioritas Peningkatan)

| File | Hit / Total | Coverage | Catatan Prioritas |
|---|---:|---:|---|
| [drift_audit_log_repository.dart](../lib/data/repositories/drift_audit_log_repository.dart) | `5 / 14` | `35,7%` | Tambah unit test filter & limit query audit log Drift |
| [staff_dao.dart](../lib/data/datasources/local/daos/staff_dao.dart) | `15 / 22` | `68,2%` | Tambah unit test update status & izin biaya modal staf |
| [otp_verification_screen.dart](../lib/presentation/auth/otp_verification_screen.dart) | `96 / 126` | `76,2%` | Tambah uji edge case countdown resend & error jaringan OTP |
| [drift_category_repository.dart](../lib/data/repositories/drift_category_repository.dart) | `54 / 69` | `78,3%` | Tambah uji duplikasi nama kategori & pembersihan relasi |
| [forgot_password_screen.dart](../lib/presentation/auth/forgot_password_screen.dart) | `137 / 171` | `80,1%` | Tambah uji alur error validasi & reset password gagal |
| [error_reporter.dart](../lib/core/observability/error_reporter.dart) | `43 / 52` | `82,7%` | Tambah uji sanitasi pola kredensial tambahan |
| [report_sharer.dart](../lib/core/utils/report_sharer.dart) | `1 / 4` | `25,0%` | Wrapper tipis platform share (diuji lewat stub di widget test) |

---

## 3. Piramida & Inventaris Lengkap 50 File Pengujian

### 3.1 Layer `core/` — Unit Test Utilitas, Jaringan, Penyimpanan & Router (`18` file)

| Berkas Test | Kasus | Cakupan Pengujian |
|---|---:|---|
| [audit_fixes_test.dart](../test/core/audit_fixes_test.dart) | 3 | FeatureFlags build produksi (sembunyikan layar unbacked + redirect) & isolasi HTTP 5xx *poison pill* SyncEngine |
| [app_config_test.dart](../test/core/constants/app_config_test.dart) | 4 | URL produksi `/api`, normalisasi trailing slash, wajib HTTPS kecuali host lokal |
| [error_messages_test.dart](../test/core/errors/error_messages_test.dart) | 7 | Pesan `AppException`, sanitasi error tak dikenal, pemetaan kode error sync |
| [api_error_mapper_test.dart](../test/core/network/api_error_mapper_test.dart) | 16 | Mapping Zod 400 ke Bahasa Indonesia, 401/403/404/409/429/5xx, deteksi bisnis nonaktif |
| [dio_client_test.dart](../test/core/network/dio_client_test.dart) | 7 | Penyisipan JWT Bearer, bypass token pada `/auth/login` & `/auth/register`, timeout |
| [error_reporter_test.dart](../test/core/observability/error_reporter_test.dart) | 3 | Sanitasi JWT, password, email, dan nomor HP sebelum dicatat |
| [app_redirect_test.dart](../test/core/router/app_redirect_test.dart) | 5 | Auth guard GoRouter untuk pengguna login, logout, dan proteksi rute |
| [database_migration_test.dart](../test/core/storage/database_migration_test.dart) | 1 | Uji migrasi skema Drift SQLite antar versi tanpa kehilangan data lokal |
| [secure_session_store_test.dart](../test/core/storage/secure_session_store_test.dart) | 9 | Simpan/baca/hapus token Keystore/Keychain dan pemulihan saat data korup |
| [store_logo_storage_test.dart](../test/core/storage/store_logo_storage_test.dart) | 3 | Penyimpanan & isolasi file logo toko lokal per `business_id` |
| [app_theme_test.dart](../test/core/theme/app_theme_test.dart) | 3 | Konsistensi palet tema Gojek Green, tipografi, dan tinggi minimum kontrol |
| [app_update_checker_test.dart](../test/core/update/app_update_checker_test.dart) | 4 | Parsing `version.json`, perbandingan `build_number`, aman terhadap 404/503 & non-HTTPS |
| [csv_exporter_test.dart](../test/core/utils/csv_exporter_test.dart) | 5 | Format RFC 4180, UTF-8 BOM, mitigasi CSV Formula Injection (OWASP CWE-1236) |
| [date_formatter_test.dart](../test/core/utils/date_formatter_test.dart) | 5 | Format tanggal Indonesia, waktu jam, dan header grup `HARI INI` / `KEMARIN` |
| [report_exporter_test.dart](../test/core/utils/report_exporter_test.dart) | 6 | Ekspor laporan stok & mutasi transaksi (CSV/PDF) termasuk filter peran |
| [rupiah_formatter_test.dart](../test/core/utils/rupiah_formatter_test.dart) | 2 | Format mata uang Rupiah dengan pemisah ribuan dan spasi konsisten |
| [transaction_number_test.dart](../test/core/utils/transaction_number_test.dart) | 6 | Format `[KODE]-[TAHUN]-[URUT6]`, validasi kode bisnis, dan perhitungan urutan berikutnya |
| [uuid_generator_test.dart](../test/core/utils/uuid_generator_test.dart) | 2 | Validasi format UUID v4 dan keunikan hasil generator |

### 3.2 Layer `domain/` — Entitas & Aturan Validasi Bisnis (`3` file)

| Berkas Test | Kasus | Cakupan Pengujian |
|---|---:|---|
| [entities_test.dart](../test/domain/entities/entities_test.dart) | 10 | Kesetaraan, `copyWith`, enum `wire`, peran `OWNER`/`STAFF`, dan helper entitas |
| [inventory_summary_test.dart](../test/domain/entities/inventory_summary_test.dart) | 1 | Perhitungan ringkasan total SKU, total stok, dan total nilai modal aset |
| [validators_test.dart](../test/domain/validation/validators_test.dart) | 7 | Validasi master produk, normalisasi barcode, dan validasi transaksi stok |

### 3.3 Suite Contract Test Bersama (`2` runner × `29` kasus = `58` verifikasi)

Suite bersama [repository_contract.dart](../test/contract/repository_contract.dart) memastikan perilaku **Drift SQLite produksi** dan **InMemory Fake** 100% identik:

| Berkas Test | Kasus | Cakupan Pengujian |
|---|---:|---|
| [drift_repositories_contract_test.dart](../test/data/repositories/drift_repositories_contract_test.dart) | 29 | Menjalankan seluruh kontrak terhadap `DriftProductRepository` & `DriftTransactionRepository` |
| [in_memory_repositories_contract_test.dart](../test/dev/fakes/in_memory_repositories_contract_test.dart) | 29 | Menjalankan kontrak yang sama terhadap `InMemoryProductRepository` & `InMemoryTransactionRepository` |

Aturan yang diuji di kontrak: pembuatan & update produk tanpa ubah stok, arsip & *unarchive* dengan proteksi duplikat barcode, transaksi `STOCK_IN`/`STOCK_OUT` atomik, **zero negative stock**, snapshot `unit_cost_snapshot`, pencarian + filter tanggal riwayat, serta **isolasi ketat antar `business_id`**.

### 3.4 Layer `data/` & `dev/` — DAO, Sync Engine, Auth Remote & Seed (`9` file)

| Berkas Test | Kasus | Cakupan Pengujian |
|---|---:|---|
| [pull_merge_dao_test.dart](../test/data/datasources/local/daos/pull_merge_dao_test.dart) | 12 | Merge hasil pull cloud, rekonsiliasi stok terhadap antrean lokal `PENDING`, preservasi data lokal |
| [sync_dao_test.dart](../test/data/datasources/local/daos/sync_dao_test.dart) | 9 | Penghitungan antrean `PENDING`/`FAILED`, delta stok pending, dan transisi status sync |
| [http_sync_remote_test.dart](../test/data/datasources/remote/http_sync_remote_test.dart) | 6 | `POST /sync/push` produk baru, `PUT /products/{id}` tanpa hapus stok, transaksi `failed_items`, pagination `cursor` + `limit=200` |
| [business_guard_test.dart](../test/data/repositories/business_guard_test.dart) | 6 | Pemblokiran operasi tulis saat bisnis `INACTIVE`/`SUSPENDED` atau belum ada di cache lokal |
| [drift_sync_repository_test.dart](../test/data/repositories/drift_sync_repository_test.dart) | 10 | Single-flight sync, *exponential backoff*, `retryFailed`, dan streaming `SyncSummary` |
| [drift_sync_repository_triggers_test.dart](../test/data/repositories/drift_sync_repository_triggers_test.dart) | 3 | Pemicu otomatis dari debounce baris `PENDING`, ticker berkala, dan koneksi pulih |
| [remote_auth_repository_test.dart](../test/data/repositories/remote_auth_repository_test.dart) | 10 | Login, register (email/HP), OTP/reset password, cold-start restore, upsert `Businesses`, logout offline |
| [sync_engine_test.dart](../test/data/repositories/sync_engine_test.dart) | 19 | Urutan push produk sebelum transaksi, penanganan penolakan server, CAS guard, pull multi-halaman |
| [demo_seed_test.dart](../test/dev/fakes/demo_seed_test.dart) | 7 | Integritas data seed demo `TMJ01` (produk aktif/arsip, transaksi `SYNCED`/`PENDING`/`FAILED`) |

### 3.5 Layer `integration/` — Integrasi SQLite Penuh & Stress Test Offline (`2` file)

| Berkas Test | Kasus | Cakupan Pengujian |
|---|---:|---|
| [drift_ui_integration_test.dart](../test/integration/drift_ui_integration_test.dart) | 2 | Alur UI lengkap di atas database Drift SQLite asli (`NativeDatabase.memory`) |
| [offline_stress_test.dart](../test/integration/offline_stress_test.dart) | 1 | Uji ketahanan puluhan transaksi offline beruntun, konsistensi stok, dan sinkronisasi idempoten |

### 3.6 Layer `presentation/` — Widget Test Layar 01–09, Fase 2–3 & E2E (`16` file)

| Berkas Test | Kasus | Cakupan Pengujian |
|---|---:|---|
| [phase3_completion_test.dart](../test/presentation/phase3_completion_test.dart) | 7 | Struk thermal 58/80mm & ESC/POS, label barcode EAN-13/Code128, Supplier & PO receive atomik, Batch FEFO, Konsol Super Admin |
| [auth_screen_test.dart](../test/presentation/auth/auth_screen_test.dart) | 19 | Login, registrasi, validasi form, pemilih jenis usaha, OTP, dan layar sempit `320x568` |
| [logout_flow_test.dart](../test/presentation/auth/logout_flow_test.dart) | 8 | Dialog peringatan FR-02 saat ada antrean `PENDING`/`FAILED`, opsi sinkronkan dulu vs keluar paksa |
| [home_screen_test.dart](../test/presentation/catalog/home_screen_test.dart) | 11 | Pencarian lokal instan, toggle produk arsip, filter kategori/stok, aksi cepat, responsif `320x568` |
| [product_crud_test.dart](../test/presentation/catalog/product_crud_test.dart) | 19 | Tambah produk, edit tanpa ubah stok, arsip lunak, *unarchive*, konflik barcode, responsif `320x568` |
| [scanner_screen_test.dart](../test/presentation/scanner/scanner_screen_test.dart) | 12 | Scan barcode, flash toggle, mode `pickOnly`, izin kamera ditolak, input manual |
| [transaction_cart_screen_test.dart](../test/presentation/transactions/transaction_cart_screen_test.dart) | 13 | Keranjang multi-item `STOCK_IN`/`STOCK_OUT`, validasi anti-stok-minus, pratinjau nomor, responsif `320x568` |
| [history_screen_test.dart](../test/presentation/history/history_screen_test.dart) | 13 | Urutan terbaru, filter jenis, pencarian lokal, filter tanggal, pagination 50 item, status sync |
| [transaction_detail_screen_test.dart](../test/presentation/history/transaction_detail_screen_test.dart) | 9 | Struk detail transaksi, item dapat diklik, tampilan error sync & tombol coba lagi |
| [profile_screen_test.dart](../test/presentation/profile/profile_screen_test.dart) | 17 | Identitas & edit profil toko, status sinkronisasi, cek pembaruan `version.json`, logout, responsif `320x568` |
| [reports_and_audit_screen_test.dart](../test/presentation/reports/reports_and_audit_screen_test.dart) | 9 | Layar Laporan Nilai Aset, ekspor CSV, Layar Audit Log, serta pembatasan akses `STAFF` |
| [staff_and_opname_screen_test.dart](../test/presentation/staff_and_opname/staff_and_opname_screen_test.dart) | 5 | Pengelolaan akun staf, izin lihat harga modal per staf, dan alur stok opname |
| [phase2_completion_test.dart](../test/presentation/phase2_completion_test.dart) | 9 | Alur terpadu OTP/reset password, kategori CRUD, dan RBAC `OWNER` vs `STAFF` |
| [motion_test.dart](../test/presentation/shared/motion_test.dart) | 7 | Transisi & animasi mikro serta penghormatan preferensi *reduced motion* |
| [sync_status_line_test.dart](../test/presentation/shared/sync_status_line_test.dart) | 10 | Indikator baris sinkronisasi (offline, syncing, pending, failed, sesi berakhir, toko nonaktif) |
| [e2e_navigation_test.dart](../test/presentation/e2e_navigation_test.dart) | 5 | Perjalanan E2E lintas layar (Auth → Home → CRUD → Scanner → Transaksi → Riwayat → Profil) |

---

## 4. Cara Menjalankan Pengujian (Lokal & CI)

### 4.1 Persiapan Wajib (Setelah `git pull` Perubahan Tabel Drift)
```powershell
# Windows PowerShell (pastikan Flutter ada di PATH, mis. C:\projects\bin)
flutter pub get
dart run build_runner build
```

### 4.2 Perintah Pengujian Harian
```powershell
# 1. Jalankan seluruh suite pengujian
flutter test

# 2. Jalankan seluruh pengujian + hasilkan laporan coverage (coverage/lcov.info)
flutter test --coverage

# 3. Jalankan satu berkas atau folder spesifik (cepat saat pengembangan)
flutter test test/data/repositories/sync_engine_test.dart
flutter test test/presentation/catalog/

# 4. Quality gate penuh (identik dengan GitHub Actions CI)
dart format --output=none --set-exit-if-changed .
flutter analyze
flutter test --coverage
```

### 4.3 Otomatisasi di CI/CD
Seluruh pengujian otomatis dijalankan sebagai gerbang wajib (*blocking quality gate*) di:
- [.github/workflows/ci.yml](../.github/workflows/ci.yml) — pada setiap `push` dan `pull_request` ke `dev` dan `main` (`dart format`, `build_runner`, `flutter analyze`, `flutter test --coverage`).
- [.github/workflows/release.yml](../.github/workflows/release.yml) — pada job `verify-release` sebelum membangun APK Android & IPA iOS rilis.

---

## 5. Standar Kualitas Pengujian Berkelanjutan

Setiap perubahan fitur atau perbaikan bug pada repositori wajib memenuhi standar berikut sebelum merge ke `dev`:
1. **Contract Parity:** Perubahan perilaku pada `ProductRepository` atau `TransactionRepository` wajib ditambahkan ke [repository_contract.dart](../test/contract/repository_contract.dart) agar Drift SQLite dan InMemory Fake selalu terverifikasi identik.
2. **Proteksi Aturan Bisnis Kritis:** Wajib mempertahankan test untuk isolasi `business_id`, *zero negative stock*, *soft archive* (tanpa hard delete), `unit_cost_snapshot`, serta pembatasan akses `cost_price` pada peran `STAFF`.
3. **Regression Test untuk Bugfix:** Setiap commit `fix(...)` wajib disertai minimal 1 test yang gagal sebelum perbaikan dan lulus sesudahnya.
4. **Uji Layar Sempit (`320x568`):** Setiap layar baru atau perubahan tata letak UI wajib diuji pada viewport `320x568` untuk memastikan nol `RenderFlex overflow`.
