# Roadmap Rilis & Evolusi Produk — StokFlow UMKM

Dokumen ini merinci rencana rilis bertahap dari **`v0.1.0-beta.1`** hingga rilis utama produksi **`v1.0.0`**, selaras dengan [PRD MVP Fase 1](prd_sistem_inventaris_umkm_mvp.md) dan [Kebijakan Rilis](RELEASE_POLICY.md).

---

## 1. Peta Lintasan Versi (`v0.1.0-beta.1` ➔ `v1.0.0`)

```text
v0.1.0-beta.1 ──► v0.1.0-beta.2 ──► v0.1.0-rc.1 ──► v0.1.0 ──► v0.1.1 ──► v0.2.0 ──► v1.0.0
(MVP Wired)       (Polish + BE)     (Feature Freeze) (MVP GA)   (Patch)    (Fase 2)   (Store + Web Admin)
```

| Versi (Git Tag) | `pubspec.yaml` | Branch | Jenis Rilis | Fokus Utama |
|---|---|---|---|---|
| **`v0.1.0-beta.1`** | `0.1.0+1` | `dev` | Pre-release | Baseline MVP Fase 1 terhubung backend produksi + APK keystore tetap + IPA + `version.json` |
| **`v0.1.0-beta.2`** | `0.1.0+2` | `dev` | Pre-release | Polish operasional lapangan + perbaikan 3 bug kritis BE + In-App Update Checker |
| **`v0.1.0-rc.1`** | `0.1.0+3` | `dev` → `main` | Release Candidate | *Feature freeze*, uji UAT perangkat fisik 48 jam, crash reporting, migrasi & stress-test offline |
| **`v0.1.0`** | `0.1.0+4` | `main` | Stable (Pre-1.0) | Rilis stabil MVP Fase 1 penuh untuk pilot terbatas UMKM |
| **`v0.1.1`** | `0.1.1+5` | `main` | Patch (Bugfix) | Perbaikan bug lapangan, edge case scanner/sync, dan optimasi performa tanpa fitur baru |
| **`v0.2.0`** | `0.2.0+6` | `main` | Minor (Fase 2) | Operasional Tim & Laporan: Ringkasan Aset, Ekspor CSV/Excel, Kategori, Multi-User `STAFF`, Audit Log |
| **`v1.0.0`** | `1.0.0+10` | `main` | Major (Rilis Utama) | Launch publik Play Store & App Store + Website Admin Portal terpisah + Staged Rollout penuh |

---

## 2. Rincian Scope & Exit Criteria per Rilis

### 2.1 `v0.1.0-beta.1` (`0.1.0+1`) — Baseline MVP Fase 1 *(Status: Ter-tag)*
- **Target:** Verifikasi end-to-end perangkat fisik Android & iOS terhadap backend live.
- **Cakupan:**
  - 9 layar MVP Fase 1 (Layar 01–08 + Profil Bisnis) dengan tema Gojek Green & logo resmi.
  - `lib/main.dart` terhubung ke Stockflow REST API (`RemoteAuthRepository`, `HttpSyncRemote`, Drift SQLite, auto-sync `connectivity_plus`).
  - Pipeline CI/CD rilis otomatis menghasilkan APK (signed keystore tetap), iOS unsigned IPA (Xcode 26+), `version.json`, dan `SHA256SUMS.txt`.
- **Exit Criteria:** Pipeline `release.yml` hijau; login, tambah produk, scan barcode, transaksi masuk/keluar, dan sync berjalan di Android & iPhone fisik.

---

### 2.2 `v0.1.0-beta.2` (`0.1.0+2`) — Operational Polish & Backend Hardening
- **Target:** Menutup celah pemakaian harian di lapangan & menyelesaikan seluruh temuan audit backend.
- **Cakupan Mobile (Flutter):**
  1. **Aktifkan Kembali Produk (*Unarchive*):** tombol pulihkan status `ARCHIVED` → `ACTIVE` di Detail Produk.
  2. **Pencarian & Filter Tanggal di Riwayat:** cari nomor transaksi / nama produk dan filter rentang tanggal lokal SQLite.
  3. **In-App Update Checker:** membaca `version.json` dari GitHub Releases CDN (non-blocking) di halaman Profil / startup untuk memberi tahu versi baru + tautan unduh APK.
  4. **Koreksi Salah Input Aman (*Adjustment Note* / panduan koreksi)** tanpa merusak integritas riwayat transaksi.
- **Cakupan Backend (Wajib Selesai Bersama Tim BE):**
  1. **[KRITIS]** Fix `POST /api/sync/push` agar blok `update` produk **tidak pernah mereset `currentStock` menjadi `0`**.
  2. **[TINGGI]** Validasi parameter `:id` dengan Zod UUID + global error handler agar error internal Prisma tidak pernah bocor ke respons HTTP.
  3. **[MENENGAH]** Tambah pagination (`cursor`, `has_more`, `limit`) pada `GET /api/sync/pull` untuk mencegah timeout serverless Vercel saat data membesar.
  4. **[MENENGAH]** Samakan format DTO respons (`snake_case` + tipe numerik konsisten dengan Swagger `/api-docs`).
- **Exit Criteria:** Uji update in-place APK `v0.1.0-beta.1` → `v0.1.0-beta.2` di Android berhasil **tanpa uninstall dan tanpa kehilangan data SQLite**; seluruh 4 perbaikan BE lulus test integrasi live.

---

### 2.3 `v0.1.0-rc.1` (`0.1.0+3`) — Release Candidate (*Feature Freeze*)
- **Target:** Pembekuan fitur (*feature freeze*) untuk memastikan stabilitas sebelum promosi ke branch `main`.
- **Cakupan:**
  1. **Telemetry & Crash Reporting:** integrasi pencatatan crash produksi (mis. Sentry / Firebase Crashlytics) dengan sanitasi ketat (zero token JWT & zero PII).
  2. **Stress-Test Offline-First:** uji 50+ transaksi offline beruntun, mati-nyala koneksi, restart HP, konflik barcode, dan verifikasi idempotensi UUID di server.
  3. **UAT 48 Jam:** uji lapangan oleh 2–3 pemilik toko / tester pada Android & iOS fisik.
  4. **Release PR `dev` → `main`:** review menyeluruh + checklist pra-rilis di [RELEASE_POLICY.md](RELEASE_POLICY.md) 100% hijau.
- **Exit Criteria:** 0 bug P0/P1 selama 48 jam UAT; crash-free sessions ≥ 99,5%; PR `dev → main` disetujui.

---

### 2.4 `v0.1.0` (`0.1.0+4`) — Rilis Stabil MVP Fase 1
- **Target:** Rilis stabil pertama dari branch `main` untuk pilot terbatas pelaku UMKM.
- **Cakupan:**
  - Promosi 1:1 dari `v0.1.0-rc.1` tanpa penambahan kode fitur baru (hanya perbaikan blocker RC jika ada).
  - Tag stabil `v0.1.0` dibuat dari `main` dengan catatan pengguna lengkap di [CHANGELOG.md](../CHANGELOG.md).
- **Exit Criteria:** Seluruh gerbang `verify-release`, Android APK, iOS IPA, `version.json`, dan `SHA256SUMS.txt` terbit bersih di GitHub Releases (non-prerelease).

---

### 2.5 `v0.1.1` (`0.1.1+5`) — Rilis Perbaikan (*Stabilization Patch*)
- **Target:** Menambal bug nyata dari penggunaan pilot UMKM `v0.1.0` dengan cepat dan aman.
- **Cakupan Khusus `PATCH` (Dilarang menyelipkan fitur baru):**
  - Perbaikan edge case kamera barcode pada beragam merek HP Android (auto-focus / low-light / permission resume).
  - Perbaikan performa query pencarian lokal / paginasi riwayat jika ditemukan lag pada >500 produk.
  - Perbaikan minor UI/kontras/overflow berdasarkan umpan balik lapangan.
- **Exit Criteria:** Setiap bugfix disertai *regression test* otomatis; seluruh suite test lulus 100%; migrasi data lokal aman.

---

### 2.6 `v0.2.0` (`0.2.0+6`) — Fitur Baru: MVP Fase 2 (*Operasional Tim & Laporan*)
- **Target:** Menaikkan nilai bisnis dari sekadar pencatat stok menjadi alat kontrol tim & keuangan ringan sesuai **PRD Bagian 21 (Fase 2)**.
- **Cakupan Fitur:**
  1. **Ringkasan Aset & Stok:** kartu ringkas Total SKU Aktif, Total Unit Stok, dan **Total Nilai Modal Aset (`Σ stok × cost_price`)**.
  2. **Ekspor Laporan CSV / Excel + Bagikan:** ekspor posisi stok & riwayat mutasi per rentang tanggal agar bisa langsung dikirim via WhatsApp atau dibuka di Excel.
  3. **Kategori Produk & Filter Lanjutan:** manajemen kategori ringan + filter katalog berdasarkan kategori dan status stok (`Tersedia` / `Habis`).
  4. **Multi-User (`OWNER` & `STAFF`) + Proteksi Harga Modal:** owner dapat membuat/menonaktifkan akun staf; peran `STAFF` dapat scan & catat transaksi tetapi **tidak dapat melihat `cost_price` (HPP)**, mengedit master produk, atau mengarsipkan produk.
  5. **Jejak Audit Aktivitas (`audit_logs`):** mencatat pelaku & waktu pada setiap transaksi/perubahan penting.
  6. **Edit Profil Bisnis & Ganti/Lupa Password:** pembaruan nama toko, alamat, jenis usaha, dan pemulihan akses akun.
- **Exit Criteria:** Migrasi skema Drift `schemaVersion` teruji otomatis dari `v0.1.x` → `v0.2.0` tanpa kehilangan data; uji RBAC membuktikan `STAFF` tidak pernah menerima/melihat `cost_price` baik di UI maupun respons API.

---

### 2.7 `v1.0.0` (`1.0.0+10`) — Rilis Utama Produksi (*General Availability*)
- **Target:** Peluncuran publik resmi ke **Google Play Store**, **Apple App Store / TestFlight**, dan **Website Admin Portal**.
- **Cakupan:**
  1. **Distribusi Store Resmi:**
     - Android: format `.aab` (*Android App Bundle*) dengan Play App Signing + *In-App Updates* resmi Google Play.
     - iOS: Apple Developer Distribution Certificate + TestFlight & App Store Connect (menggantikan unsigned IPA / Sideloadly).
  2. **Hardening Keamanan & Operasional Produksi:**
     - CORS backend dikunci ke whitelist domain resmi (hapus `*`).
     - Rate limiting pada `/api/auth/login` & `/api/auth/register`.
     - Backup harian otomatis Neon PostgreSQL + prosedur restore teruji + monitoring uptime & error budget.
  3. **Website Admin Portal (Terpisah dari Repo Mobile — lihat Bagian 3).**
  4. **Staged Rollout:** Canary 5% (24–48 jam) → 25% → 50% → 100% mengikuti threshold rollback di [RELEASE_POLICY.md](RELEASE_POLICY.md).
- **Exit Criteria:** Seluruh *Pre-Launch Gate Checklist* Bagian A & B di [RELEASE_POLICY.md](RELEASE_POLICY.md) 100% lulus; zero critical/high security findings; rollback playbook terverifikasi.

---

## 3. Keputusan Arsitektur: Website Admin (Apakah Perlu & Kapan Dibangun?)

**Kesimpulan:** **YA, perlu pada tahap `v1.0.0`**, tetapi **JANGAN dibangun terlalu dini di `v0.1.x`** (prinsip YAGNI) dan **pisahkan menjadi repositori web tersendiri** (mis. Next.js / Vite + TypeScript) yang mengonsumsi REST API backend yang sama.

### Pisahkan 2 Peran Website Admin (Jangan Dicampur)

| Jenis Web | Pengguna | Fungsi Utama | Waktu Tepat Dibangun |
|---|---|---|---|
| **1. Super-Admin Platform** | Tim internal StokFlow (`role: SUPER_ADMIN`) | Aktivasi / *suspend* toko (`ACTIVE`/`INACTIVE`/`SUSPENDED`), pantau jumlah tenant & metrik kesehatan sistem, bantu reset akun pemilik, atur `min_supported_version` | Saat mulai onboarding >10–20 UMKM (`v1.0.0`) — selama pilot `v0.1.x` cukup lewat Neon Console / Prisma Studio |
| **2. Web Back-Office Pemilik** | Pemilik UMKM (`role: OWNER`) di laptop/PC | Import massal ratusan SKU dari Excel/CSV, unduh rekap bulanan, kelola akun staf & audit log lebih leluasa di layar besar | Pasca `v0.2.0` / masuk paket `v1.0.0` (operasional harian scan barang tetap 100% di aplikasi mobile!) |

### Prasyarat Wajib di Backend Sebelum Web Admin Aktif
1. **CORS Whitelist:** ubah `Access-Control-Allow-Origin: *` menjadi daftar domain web admin resmi saja.
2. **RBAC Enforcement Ketat:** endpoint `/api/admin/*` wajib memeriksa `role === 'SUPER_ADMIN'` di middleware server (bukan hanya disembunyikan di UI).
3. **Autentikasi Web Aman:** gunakan `HttpOnly; Secure; SameSite=Lax` cookie atau short-lived JWT + refresh token + rate limiting login.
4. **Audit Log Admin:** setiap aksi *suspend* toko atau reset akun wajib tercatat permanen di `audit_logs`.

---

## 4. Horizon Setelah `v1.0.0` (Ringkasan PRD Fase 3 & 4)
- **`v1.1.0` (Fase 3A):** *Low Stock Alert* (batas stok minimum) & *Stock Opname* terpandu dengan perhitungan selisih otomatis.
- **`v1.2.0` (Fase 3B):** Cetak label barcode & struk via printer thermal Bluetooth, manajemen *Supplier* & *Purchase Order* (PO), serta pelacakan *Batch / Expired Date* (FEFO).
- **`v2.0.0` (Fase 4):** Multi-gudang/multi-cabang, transfer stok antar-cabang, modul kasir POS (Tunai & QRIS), serta laporan laba-rugi kotor & analisis *fast/slow-moving*.
