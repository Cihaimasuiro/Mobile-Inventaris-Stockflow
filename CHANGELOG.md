# Changelog

Seluruh perubahan penting pada aplikasi **StokFlow — Mobile Inventaris UMKM** dicatat di dokumen ini.

Format mengikuti [Keep a Changelog 1.1.0](https://keepachangelog.com/en/1.1.0/) dan penomoran versi mengikuti [Semantic Versioning 2.0.0](https://semver.org/) (lihat aturan lengkap di [docs/RELEASE_POLICY.md](docs/RELEASE_POLICY.md)).

---

## [Unreleased]

### Added
- **Kunci aplikasi** (Profil → Keamanan, mati secara bawaan): buka StokFlow dengan sidik jari, wajah, atau PIN HP. Terkunci saat aplikasi dibuka dan setelah ditinggalkan satu menit; keranjang yang belum disimpan tetap ada.

### Planned (Menuju `v1.0.0` & Fase 4)
- Sinkronisasi endpoint backend Fase 2/3 (`/api/staff`, `category`, `min_stock`, `/api/audit-logs`, edit profil bisnis).
- Peluncuran store resmi Google Play (`.aab` + Play App Signing), App Store / TestFlight, dan Website Admin Portal terpisah.

---

## [0.3.0] - 2026-12-23

Rilis stabil **Fase 3** (Build `7`). Bisa dipasang langsung di atas `v0.2.0`, `v0.3.0-beta.1`, atau `v0.3.0-beta.2` tanpa uninstall dan tanpa kehilangan data. Rincian teknis ada di catatan `0.3.0-beta.1` dan `0.3.0-beta.2`.

### Added
- **Peringatan Stok Menipis:** batas stok minimum per produk, filter **Menipis** di Beranda, dan ringkasan di Laporan.
- **Stock Opname Terpandu:** hitung stok fisik, lalu selisihnya dicatat otomatis sebagai stok masuk atau keluar.
- **Supplier & Purchase Order:** simpan kontak pemasok, buat pesanan, dan **Terima Barang** langsung ke stok.
- **Batch & Kedaluwarsa (FEFO):** barang yang paling dekat kedaluwarsa dikurangi lebih dulu saat stok keluar.
- **Cetak Struk & Label Barcode:** struk 58mm/80mm dan label 50×30mm.
- **Kelola Kategori Produk** serta **ekspor laporan ke CSV, Excel, dan PDF**.
- **Pemberitahuan Saat Server Menolak Kiriman:** pesan yang jelas beserta tombol **Coba lagi**.
- **APK Android 32-bit (`armeabi-v7a`)** untuk HP *entry-level*.

### Fixed
- Harga jual tampil utuh di Beranda pada layar sempit.
- Daftar kategori otomatis terisi dari produk yang sudah ada setelah update.
- Update yang terputus di tengah jalan diulang dengan aman saat aplikasi dibuka lagi.
- Satu data yang ditolak server tidak lagi menahan sinkronisasi data lain, dan sinkronisasi tidak lagi berulang tiap ~2 detik.
- Penjualan tidak lagi ditandai gagal hanya karena stok masuknya belum diterima server.
- Perubahan profil toko di HP bertahan setelah keluar dan masuk kembali.
- Menekan kembali saat keranjang masih berisi kini meminta konfirmasi, sehingga catatan tidak hilang tanpa sengaja.
- Tombol filter di Beranda lebih besar dan mudah disentuh, dan warna tombol utama lebih gelap agar mudah dibaca.
- Contoh catatan pada Barang Masuk dan status "Tersinkron" di Beranda kini memakai istilah yang tepat.

### Known Limitations
- Di HP fisik (Galaxy A14) baru diuji: update dari versi sebelumnya, tampilan layar utama, dan pengunduhan data dari server. Simpan produk, stok masuk/keluar, dan sinkronisasi setelah offline baru diuji otomatis.
- Data kategori, `min_stock`, supplier, purchase order, batch, jejak audit, dan edit profil toko hanya tersimpan di perangkat ini; backend produksi saat ini baru menyinkronkan akun, produk, dan transaksi.
- Setelah upgrade dari `v0.2.0`, nama, jenis usaha, dan alamat toko selalu memakai data di perangkat; perubahan dari server tidak ditampilkan.
- Jika satu jenis unggahan rusak di server sementara jenis lain berhasil, data yang sehat dapat ditandai gagal; tombol **Coba lagi** memulihkannya.
- Bila sinyal hilang saat aplikasi menunggu mencoba lagi, pesan "Server belum menerima…" bisa bertahan hingga sekitar 6 menit. Data tetap aman di HP.
- IPA iOS masih *unsigned* (pasang via Sideloadly/AltStore).

---

## [0.3.0-beta.2] - 2026-12-23

Pra-rilis kedua **Fase 3** (Build `6`): perbaikan dari uji coba `v0.3.0-beta.1` di HP fisik. Bisa dipasang langsung di atas `v0.2.0` atau `v0.3.0-beta.1` tanpa uninstall.

### Added
- **Pemberitahuan Saat Server Menolak Kiriman (`SyncStatusLine`, Profil Bisnis):** bila server terjangkau tetapi menolak semua kiriman (HTTP 500), aplikasi kini menampilkan "Server belum menerima N data. Data tetap aman di HP." beserta tombol **Coba lagi**, bukan sekadar "menunggu sinkron".

### Fixed
- **Harga Terpotong di Beranda (`ProductTile`):** harga jual kini tampil paling depan pada baris produk, sehingga yang terpotong di layar sempit adalah barcode atau kategori, bukan harganya.
- **Daftar Kategori Kosong Setelah Update (migrasi Drift v8):** layar **Kelola Kategori Produk** kini otomatis terisi kategori yang sudah dipakai produk, baik saat update dari `v0.2.0` maupun dari `v0.3.0-beta.1`, tanpa menggandakan kategori yang sudah dibuat.
- **Update Terputus Tidak Lagi Merusak Database (`AppDatabase`):** seluruh migrasi kini berjalan dalam satu transaksi, sehingga update yang terhenti di tengah jalan (HP mati, penyimpanan penuh) diulang dari awal saat aplikasi dibuka lagi.
- **Kategori Ganda untuk Huruf Beraksen (`CategoryDao`):** nama seperti "Éclair" kini dikenali sebagai kategori yang sama tanpa membedakan huruf besar/kecil.

### Known Limitations
- Simpan produk, stok masuk/keluar, dan sinkronisasi setelah offline baru diuji otomatis, belum di HP fisik.
- Data kategori, `min_stock`, supplier, purchase order, batch, jejak audit, dan edit profil toko hanya tersimpan di perangkat ini; backend produksi saat ini baru menyinkronkan akun, produk, dan transaksi.
- Setelah upgrade dari `v0.2.0`, nama, jenis usaha, dan alamat toko selalu memakai data di perangkat; perubahan dari server tidak ditampilkan.
- Jika satu jenis unggahan rusak di server sementara jenis lain berhasil, data yang sehat dapat ditandai gagal; tombol **Coba lagi** memulihkannya.
- Bila sinyal hilang saat aplikasi menunggu mencoba lagi, pesan "Server belum menerima…" bisa bertahan sampai percobaan berikutnya (hingga sekitar 6 menit). Data tetap aman di HP.

---

## [0.3.0-beta.1] - 2026-12-23

Pra-rilis **Fase 3 Offline-First** (Build `5`) untuk uji coba di perangkat fisik: peringatan stok menipis, stock opname, cetak struk & label, supplier & purchase order, batch FEFO, ekspor Excel/PDF, serta sinkronisasi yang lebih tahan gangguan server.

### Added
- **Feature Flags Layar Tanpa Backend (`AppConfig.featureFlags`):** layar yang belum memiliki endpoint backend produksi (`Lupa kata sandi?`, `Kelola Staf & Akses`, `Konsol Super Admin`) kini disembunyikan secara default pada build produksi (`lib/main.dart`) dan dapat diaktifkan instan via `--dart-define` (`ENABLE_OTP_AUTH`, `ENABLE_STAFF_MANAGEMENT`, `ENABLE_SUPER_ADMIN`) begitu endpoint server aktif.
- **Dukungan Android 32-bit (`armeabi-v7a`) & Coverage Gate CI:** pipeline rilis (`.github/workflows/release.yml`) kini membangun dan menandatangani APK **64-bit (`arm64-v8a`)** sekaligus **32-bit (`armeabi-v7a`)** untuk HP Android *entry-level*, dan CI (`.github/workflows/ci.yml`) menegakkan batas minimum *line coverage* `>= 80%`.
- **Cetak Struk Thermal (58mm/80mm + ESC/POS) & Label Barcode Produk (Fase 3B):** generator pure-Dart ([thermal_print_generator.dart](lib/core/utils/thermal_print_generator.dart)) untuk cetak/bagikan struk transaksi thermal PDF 58mm/80mm & raw byte ESC/POS Bluetooth (patuh RBAC `can_view_cost_price`) dari Detail Transaksi, serta cetak stiker label barcode 50×30mm (EAN-13 & Code128) dari Detail Produk.
- **Manajemen Supplier & Purchase Order (`/suppliers`, `/purchase-orders`, Fase 3B):** CRUD kontak pemasok (soft-archive) dan siklus Purchase Order (`DRAFT → ORDERED → RECEIVED/CANCELLED`) dengan aksi **Terima Barang** yang atomik menambah stok via transaksi `STOCK_IN` resmi (migrasi Drift v6).
- **Pelacakan Batch & Kedaluwarsa FEFO (`/batches`, Fase 3B):** pencatatan kode batch & tanggal kedaluwarsa, urutan otomatis **FEFO** (*First-Expired, First-Out*), deduksi batch otomatis saat `STOCK_OUT`, filter Kedaluwarsa / Segera ≤30h / Aman, serta banner peringatan di **Laporan & Aset**.
- **Konsol Super Admin Platform (`/admin`, PRD Fase 3 `FR-27`–`FR-34`):** dashboard statistik bisnis & akun, nonaktifkan/aktifkan bisnis dengan propagasi atomik status akun (`BUSINESS_INACTIVE` vs `MANUAL`, Aturan Bisnis #6), edit data akun, dan jejak audit lintas bisnis (khusus peran `SUPER_ADMIN`).
- **Verifikasi OTP & Lupa/Reset Kata Sandi (`/verify-otp`, `/forgot-password`, PRD Fase 2 `FR-23`–`FR-26`):** layar verifikasi OTP 6 digit (masa berlaku 5 menit, sekali pakai, cooldown kirim ulang 60 detik, router guard menahan akun belum terverifikasi sebelum akses fitur utama) dan alur Lupa/Reset Kata Sandi via OTP; tetap kompatibel mundur penuh dengan backend produksi MVP Fase 1 saat ini.
- **Izin Harga Modal (HPP) Per-Staf (`can_view_cost_price`, PRD Fase 2 Section 13.2):** Pemilik (`OWNER`) kini dapat mengaktifkan/menonaktifkan akses lihat harga modal per anggota staf (default tersembunyi) di layar **Kelola Staf & Akses** (migrasi Drift v5 + audit log `Izin Staf`).
- **Manajemen Kategori Produk Relasional (`/categories`, PRD Fase 2 Section 13.3 & 13.8):** tabel SQLite `categories` + `products.category_id` (unik case-insensitive per `business_id`, migrasi Drift `v1 → v5`), layar **Kelola Kategori Produk** khusus Pemilik (tambah, ubah nama dengan propagasi atomik ke produk, dan hapus aman tanpa menghapus produk), serta integrasi dinamis di pemilih kategori form produk.
- **Ekspor Laporan Multi-Format (CSV, Excel `.xlsx`, PDF):** seluruh ekspor di **Laporan & Aset** (Posisi Stok & Riwayat Transaksi) serta **Riwayat** kini mendukung **CSV (UTF-8)**, **Excel (`.xlsx`)** 2-sheet dengan tipe angka asli & sanitasi formula injection (OWASP CWE-1236), serta **PDF A4 Landscape** multi-halaman dengan kepatuhan RBAC penuh.
- **Kelola Staf & Akses (`/staff`, Penutup Fase 2 Mobile):** Pemilik (`OWNER`) dapat menambah staf (`email`/`HP`), mengaktifkan/menonaktifkan staf secara lunak, melihat ringkasan batasan RBAC, dan merekam perubahan di Jejak Audit (terisolasi per `business_id` pada skema Drift v4/v5).
- **Low Stock Alert & Batas Stok Minimum (Fase 3A):** kolom `min_stock` opsional pada Tambah/Detail Produk (migrasi Drift `v1 → v4`), chip filter **Menipis (N)** reaktif di Beranda, indikator `Min N` di katalog, dan banner peringatan cepat di **Laporan & Aset**.
- **Stock Opname Terpandu (`/stock-opname`, Fase 3A):** hitung stok fisik (dukungan scan barcode & tombol cepat **Sesuai**), hitung selisih otomatis (`+`/`-`), lalu terapkan penyesuaian sebagai transaksi standar `STOCK_IN`/`STOCK_OUT` agar menjaga aturan anti-stok-minus, `unit_cost_snapshot`, dan sinkronisasi backend produksi.

### Fixed
- **Preservasi Edit Profil Toko Saat Login Ulang (termasuk Upgrade `v0.2.0` → `v7`):** `RemoteAuthRepository` dan migrasi Drift `v7` (`businesses.owner_name`, `businesses.profile_edited_at` + backfill baris pra-v7 & `ownerName` sesi aktif) kini mempertahankan nama toko, nama pemilik, jenis usaha, alamat, dan logo toko yang diubah secara lokal — baik sebelum maupun sesudah upgrade — saat keluar dan masuk kembali, tanpa menimpa nama pengguna `STAFF`.
- **Isolasi HTTP 500 Poison Pill Aman Terhadap Outage Server (`SyncEngine`, `HttpSyncRemote`, `api_error_mapper.dart`):** HTTP `502`/`503`/`504` selalu diperlakukan sebagai gangguan jaringan sementara. Pada HTTP `500`, item yang gagal tidak lagi menghentikan unggahan lain maupun unduhan. Item hanya dihitung bermasalah jika pada siklus yang sama ada unggahan lain yang diterima sesudahnya, lalu dikarantina ke `FAILED` (`SERVER_ERROR`) pada hitungan ke-3. Tanpa bukti itu item tetap `PENDING`, aplikasi tidak menampilkan "Offline" selama server masih menjawab, dan data baru boleh sekali menembus jeda *backoff*.
- **Penjualan Tidak Lagi Gagal Karena Stok Masuk yang Belum Diterima (`SyncEngine`):** penolakan server atas STOCK_OUT tidak lagi dianggap final selama ada STOCK_IN yang dicatat lebih dulu untuk produk yang sama dan belum diterima server (masih `PENDING`, atau dikarantina `SERVER_ERROR`): penjualannya tetap `PENDING` dan dikirim lagi sampai stok masuknya diterima. Bila satu batch penuh dijawab `500`, satu item berikutnya tetap dicoba: antrean di belakangnya terkirim dan record rusak bisa dikarantina, tanpa membanjiri server saat semua tulisan ditolak.
- **Tautan Pembaruan Android 32-bit (`armeabi-v7a`) pada `AppUpdateChecker`:** `AppUpdateInfo` kini mem-parse `android.arm32.download_url` dari `version.json` dan mendeteksi ABI perangkat (`dart:ffi` *web-safe*) sehingga HP Android 32-bit menerima tautan APK `armeabi-v7a` (atau halaman rilis bila aset 32-bit belum tersedia, bukan APK 64-bit).
- **Sinkronisasi Tidak Lagi Berulang Tiap ~2 Detik (`PullMergeDao`):** hasil pull yang sama dengan data lokal tidak ditulis ulang. Sebelumnya, selama ada data yang tertahan `PENDING` (mis. penjualan dari produk yang ditolak server), setiap pull memicu siklus sinkronisasi berikutnya sehingga boros baterai dan kuota.
- **Modularisasi `ProfileScreen` & Sinkronisasi Dokumentasi:** `profile_screen.dart` dipecah menjadi 3 modul terpisah (`profile_screen.dart`, `edit_profile_sheet.dart`, `profile_sections.dart`); `AGENTS.md`, `CLAUDE.md`, `README.md`, dan `docs/UNIT_TESTING_REPORT.md` diselaraskan dengan kode aktual serta tautan Swagger `/api-docs` yang aktif.

### Known Limitations
- Data kategori, `min_stock`, supplier, purchase order, batch, jejak audit, dan edit profil toko hanya tersimpan di perangkat ini; backend produksi saat ini baru menyinkronkan akun, produk, dan transaksi.
- Setelah upgrade dari `v0.2.0`, nama, jenis usaha, dan alamat toko selalu memakai data di perangkat; perubahan dari server tidak ditampilkan.
- Stok masuk yang selalu dijawab HTTP 500 dapat tetap **Belum tersinkron** tanpa tombol **Coba lagi** selama tidak ada unggahan lain yang diterima server; penjualan produk itu ikut menunggu.
- Jika satu jenis unggahan rusak di server sementara jenis lain berhasil, data yang sehat dapat ditandai gagal; tombol **Coba lagi** memulihkannya.
- Setelah memasang rilis ini, APK universal dari build lokal tidak bisa dipasang di atasnya karena `versionCode` per arsitektur lebih tinggi.

---

## [0.2.0] - 2026-12-21

**Rilis Stabil Pertama** **StokFlow — Mobile Inventaris UMKM** (Build `4`, dipromosikan ke branch `main`), mencakup seluruh fitur **MVP Fase 1** dan **Fase 2 Offline-First** dengan penandatanganan rilis Android tetap (*permanent upload keystore*) untuk pembaruan in-place tanpa kehilangan data lokal.

### Added
- **Rilis Stabil & Kanal Pembaruan `Latest`:**
  - Publikasi resmi non-prerelease pada GitHub Releases dengan `version.json` CDN (`/releases/latest/download/version.json`) aktif untuk fitur **Cek Pembaruan** di Layar Profil Bisnis.
  - Penandatanganan rilis Android permanen (`stokflow-upload`, `REQUIRE_RELEASE_SIGNING=true`) di pipeline CI sehingga pembaruan APK berikutnya menimpa aplikasi lama tanpa *uninstall* dan menjaga data SQLite lokal tetap utuh.
- **Cakupan Penuh MVP Fase 1 + Fase 2 Offline-First:**
  - Autentikasi & isolasi multi-bisnis (`business_id`) terhubung penuh ke Stockflow REST API produksi (`RemoteAuthRepository`, `HttpSyncRemote`, auto-sync `connectivity_plus`, idempoten UUID, pagination `cursor`).
  - Katalog produk offline-first (< 0,5 detik), pemindai barcode kamera (`mobile_scanner`), arsip lunak & aktifkan kembali (*unarchive*), kategori produk, serta filter **Semua / Tersedia / Habis** dan **Kategori**.
  - Transaksi **Barang Masuk (`STOCK_IN`)** & **Barang Keluar (`STOCK_OUT`)** multi-item dengan proteksi anti-stok-minus atomik dan `unit_cost_snapshot` historis, plus pencarian & filter rentang tanggal di Riwayat.
  - **Laporan & Nilai Aset (`/reports`)** (Total Nilai Modal Aset, Potensi Nilai Jual, Estimasi Margin, ringkasan per kategori) serta **Ekspor CSV** (RFC 4180 + UTF-8 BOM + proteksi formula injection OWASP CWE-1236) via Bagikan/Salin.
  - **Logo Toko / Foto Profil & Edit Profil Toko:** Pemilik (`OWNER`) dapat memilih atau mengambil foto logo toko (galeri/kamera, kompresi native 512px, terisolasi lokal per `business_id`, tampil di Beranda & Profil Bisnis) serta mengubah nama toko, nama pemilik, jenis usaha, dan alamat toko (dengan migrasi skema Drift lokal `v1 → v3` teruji otomatis).
  - **Proteksi Peran RBAC (`OWNER` vs `STAFF`)**, **Jejak Audit Aktivitas (`/audit-logs`)**, serta **Diagnostik Aplikasi** ter-sanitasi (`ErrorReporter`, zero token/PII).

### Changed
- **Gerbang Rilis Stabil CI (`.github/workflows/release.yml` & `docs/RELEASE_POLICY.md`):** setiap tag stabil tanpa akhiran `-alpha`/`-beta`/`-rc` (termasuk `v0.2.0` dan `v1.0.0+`) kini wajib berasal dari branch `main`, memakai keystore rilis tetap (`signed_with_release_key: true`), dan diterbitkan sebagai rilis **Latest** non-prerelease.

### Known Limitations
- Distribusi iOS pada rilis pilot ini masih berformat unsigned IPA (untuk Sideloadly/AltStore); sertifikat Apple Developer / TestFlight dijadwalkan untuk `v1.0.0`.
- Fitur Fase 2 (kategori produk, jejak audit lokal, dan proteksi RBAC UI/lokal) berjalan 100% offline-first sambil tetap kompatibel penuh dengan endpoint backend produksi saat ini.

---

## [0.2.0-beta.1] - 2026-12-18

Pra-rilis **MVP Fase 2 (Operasional Tim & Laporan) + Hardening RC** (Build `3`), memperluas StokFlow dengan valuasi aset, ekspor CSV, kategori & filter katalog, proteksi peran `STAFF`, jejak audit lokal, serta telemetry crash ter-sanitasi.

### Added
- **Ringkasan Aset & Ekspor Laporan CSV (`ReportsScreen` `/reports`, PRD Fase 2):**
  - Valuasi aset reaktif dari database lokal SQLite: **Total Nilai Modal Aset (`Σ stok × cost_price`)**, **Potensi Nilai Jual**, **Estimasi Margin**, komposisi SKU (`Aktif`, `Total Unit`, `Tersedia`, `Habis`), serta **Ringkasan per Kategori**.
  - Ekspor **Laporan Posisi Stok (.csv)** dan **Laporan Riwayat Transaksi (.csv)** (berdasarkan rentang `Semua`, `Hari Ini`, `7 Hari`, `30 Hari`, atau filter aktif di Layar Riwayat) menggunakan format RFC 4180 + UTF-8 BOM (kompatibel Excel Indonesia) dan proteksi *CSV Formula Injection* (OWASP CWE-1236), dengan dukungan **Bagikan File CSV** (`share_plus`) maupun **Salin CSV**.
- **Kategori Produk & Filter Lanjutan Katalog (PRD Fase 2):**
  - Migrasi skema Drift lokal `schemaVersion` **1 → 2** (`products.category` + indeks `ix_products_category`, serta tabel `audit_logs` + indeks `ix_audit_business_created`) teruji otomatis tanpa kehilangan data dari versi `v0.1.x`.
  - Input kategori produk (teks bebas + pemilih saran kategori UMKM) pada Tambah/Detail Produk serta filter **Tersedia / Habis** dan **Kategori** di Beranda.
- **Proteksi Peran Multi-User RBAC (`OWNER` vs `STAFF`, PRD Fase 2):**
  - Persistensi `UserRole` (`OWNER`/`STAFF`/`SUPER_ADMIN`) pada `AuthSession`, `SecureSessionStore`, dan `RemoteAuthRepository`.
  - Penegakan RBAC berlapis (Repository `ForbiddenException` + UI): peran `STAFF` tetap dapat memindai barcode dan mencatat transaksi `STOCK_IN`/`STOCK_OUT`, tetapi tidak pernah melihat `cost_price` (HPP), `unit_cost_snapshot`, nilai modal aset, ekspor laporan, maupun tombol ubah/arsip produk.
- **Jejak Audit Aktivitas (`audit_logs` & `AuditLogScreen` `/audit-logs`, PRD Fase 2):**
  - Pencatatan atomik terisolasi per `business_id` pada setiap tambah/ubah/arsip/aktifkan produk, transaksi stok masuk/keluar, dan ekspor laporan CSV, dengan filter kategori aktivitas khusus Pemilik.
- **Telemetry Crash & Diagnostik Ter-sanitasi (`ErrorReporter`, persiapan RC):**
  - Penangkap global error Flutter/Platform/Sync dengan sanitasi ketat (zero JWT, Bearer token, password, email, dan nomor HP), ring buffer diagnostik lokal, serta dialog **Diagnostik Aplikasi** di Profil Bisnis untuk keperluan UAT.
- **Stress-Test Offline-First & Migrasi Skema Otomatis:**
  - Uji otomatis 60 transaksi offline beruntun + penolakan stok minus atomik + imutabilitas `unit_cost_snapshot` + restart file SQLite + pemulihan jaringan putus-nyambung idempoten UUID, serta uji migrasi file SQLite v1 → v2.

### Changed
- **Guardrail Release Signing CI (`.github/workflows/release.yml`):** menampilkan peringatan eksplisit (`::warning::`), status penandatanganan di `release_notes.md`, serta flag `android.signed_with_release_key` di `version.json` ketika pre-release dibangun tanpa Repository Secrets `ANDROID_KEYSTORE_*`.
- **Gerak & Interaksi UI Native (`motion.dart`):** perbaikan routing tombol `Kembali ke Riwayat`, `useRootNavigator: true` pada bottom sheet filter tanggal, serta mikro-animasi native yang menghormati `disableAnimationsOf(context)`.

### Known Limitations
- Endpoint backend produksi saat ini belum menyediakan rute CRUD staf (`/api/staff`), sinkronisasi `category`, `/api/audit-logs`, maupun edit profil bisnis; seluruh fitur baru berjalan 100% offline-first dan tetap kompatibel penuh dengan sinkronisasi backend produksi saat ini.

---

## [0.1.0-beta.2] - 2026-12-17

Pra-rilis **Operational Polish & Backend Sync Alignment** (Build `2`), menyelaraskan aplikasi dengan pembaruan backend produksi 5/5 audit.

### Added
- **Aktifkan Kembali Produk (*Unarchive*):** produk berstatus `ARCHIVED` kini dapat dipulihkan kembali ke `ACTIVE` dari Layar Detail Produk dengan konfirmasi serta validasi keunikan barcode aktif (`DriftProductRepository` & `InMemoryProductRepository`).
- **Pencarian & Filter Tanggal di Riwayat:** kolom pencarian instan (nomor transaksi, nama/barcode produk, catatan) serta pemilih rentang tanggal (`Hari Ini`, `7 Hari`, `30 Hari`, atau rentang kustom) pada Layar 06 Riwayat.
- **Pemeriksa Pembaruan Aplikasi (`version.json`):** bagian **Aplikasi** di Layar Profil Bisnis menampilkan versi/build aktif serta tombol **Cek Pembaruan** yang membaca `version.json` dari CDN GitHub Releases (tanpa *rate limit* API) dan menyediakan salin tautan unduhan HTTPS aman.

### Changed
- **Pagination `/api/sync/pull`:** [HttpSyncRemote](lib/data/datasources/remote/http_sync_remote.dart) kini membaca kunci `cursor` dari backend terbaru dan mengirim batas halaman eksplisit `limit=200`.
- **Pipeline Rilis:** `.github/workflows/release.yml` otomatis menyuntikkan `--dart-define=APP_VERSION` dan `--dart-define=APP_BUILD_NUMBER` saat membangun APK Android & IPA iOS agar tampilan versi aplikasi selalu cocok dengan tag rilis.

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
