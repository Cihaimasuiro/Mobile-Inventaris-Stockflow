# PRD — StokFlow / Inventaris UMKM (Revisi)

**Versi:** MVP (Fase 1) dengan roadmap hingga Fase 4\
**Platform:** Mobile App (Flutter — Android & iOS) + Web/Panel Super Admin (Fase 3)\
**Model Produk:** Multi-business SaaS (Shared Database, Shared Schema)\
**Tagline:** Pencatatan dan Pengelolaan Stok Barang UMKM Secara Cepat & Offline-First

## 1. Ringkasan Produk

StokFlow adalah platform mobile untuk membantu pelaku UMKM mencatat dan mengelola pergerakan inventaris barang secara akurat, ringan, dan tetap dapat digunakan saat internet tidak stabil (*offline-first*).

**MVP berfokus pada:**

- Autentikasi pemilik usaha (`OWNER`) dan isolasi data antar-bisnis (`business_id`)
- Master data produk & pemindaian *barcode* via kamera HP
- Pencatatan barang masuk (`STOCK_IN`) dan barang keluar (`STOCK_OUT`)
- Riwayat transaksi dan jumlah stok terkini (*real-time* secara lokal)
- Penyimpanan lokal (*offline-first*) dengan sinkronisasi otomatis ke *cloud*

*Yang belum termasuk MVP: verifikasi OTP (Fase 2), multi-user/staf (Fase 2), ekspor laporan (Fase 2), peringatan stok menipis (Fase 3), dan fitur Super Admin (Fase 3).*

## 2. Latar Belakang

Pencatatan stok mayoritas UMKM masih memakai buku tulis atau *spreadsheet* terpisah yang rentan salah hitung.

**Masalah yang sering terjadi:**

- Selisih antara stok fisik dengan catatan pembukuan.
- Pencatatan barang masuk/keluar memakan waktu karena ditulis manual.
- Sinyal internet di gudang atau ruko sering tidak stabil sehingga aplikasi *cloud* murni gagal menyimpan transaksi.
- Data barang dan riwayat keluar-masuk mudah hilang atau tertukar.

StokFlow menjawabnya lewat pencatatan mobile yang sederhana, *offline-first*, dan mendukung *scan barcode* dari kamera HP.

## 3. Visi Produk

Menjadi aplikasi mobile operasional inventaris paling ringan, cepat, dan andal bagi pelaku UMKM di Indonesia dalam mendigitalisasi pengelolaan stok harian.

## 4. Misi Produk

- Mendigitalisasi pencatatan barang masuk dan keluar secara instan.
- Memastikan pencatatan tetap berjalan tanpa hambatan koneksi internet.
- Mengurangi kesalahan pencatatan manual melalui pemindaian *barcode*.
- Menyediakan fondasi arsitektur *multi-business* yang siap dikembangkan ke fitur lanjutan.

## 5. Tujuan MVP

### Tujuan Utama

- Waktu pencatatan transaksi stok kurang dari 15 detik per transaksi.
- 0% kehilangan data transaksi saat perangkat *offline*.
- Informasi jumlah stok terkini yang akurat.
- Isolasi data antar-bisnis (`business_id`) berjalan ketat.

### Tujuan Bisnis

- Memvalidasi alur pencatatan inti pada pengguna UMKM secara cepat.
- Menyediakan produk dasar yang siap diuji coba toko ritel, grosir, maupun F&B.
- Menyiapkan fondasi ekosistem digital UMKM yang terintegrasi.

## 6. Definisi Istilah

| Istilah | Definisi |
| :-- | :-- |
| **Business / Store** | Entitas usaha atau toko UMKM yang terdaftar pada platform |
| **Super Admin (`SUPER_ADMIN`)** | Pengelola platform secara keseluruhan (fitur lengkapnya tersedia di Fase 3) |
| **Owner (`OWNER`)** | Pemilik usaha yang mengelola data produk dan mencatat transaksi |
| **Produk (`Product`)** | Data master barang dagangan dengan SKU/Barcode, satuan, harga, dan stok |
| **Stock In** | Penambahan stok (pembelian dari pemasok atau retur pelanggan) |
| **Stock Out** | Pengurangan stok (terjual, rusak, atau pemakaian internal) |
| **Offline-First** | Data disimpan ke database lokal perangkat dahulu sebelum disinkronkan ke *cloud* |
| **OTP** | *One-Time Password* untuk verifikasi email/nomor HP (Fase 2) |
| **Audit Log** | Catatan aktivitas pengguna dan admin untuk pelacakan (Fase 3) |

## 7. Target Pengguna

Sektor UMKM: toko kelontong & minimarket mandiri; toko pakaian, aksesoris & distro; toko bangunan & elektronik; usaha kuliner / F&B (bahan baku); agen distributor & grosir skala kecil-menengah.

**Persona 1: Pemilik Usaha (`OWNER`)** — membutuhkan aplikasi praktis untuk mencatat stok masuk/keluar sendiri dengan cepat, tanpa koneksi internet yang selalu stabil.

**Persona 2: Super Admin (`SUPER_ADMIN`)** *(Fase 3)* — membutuhkan dashboard untuk memantau jumlah dan status bisnis terdaftar, mengelola akun, dan menelusuri log aktivitas platform.

## 8. Model Multi-Business

Pendekatan **Shared Database, Shared Schema**: seluruh bisnis memakai tabel yang sama di server *cloud*, namun setiap data wajib memiliki `business_id`. Setiap bisnis memiliki ruang data terisolasi untuk master produk, riwayat transaksi, dan akun pengguna.

## 9. Ruang Lingkup MVP (Fase 1)

### Termasuk dalam MVP

- Registrasi, login, dan logout `OWNER` (Email atau Nomor HP + Password/PIN, **tanpa OTP**)
- Manajemen master produk dasar (Tambah, Lihat, Edit, Arsip)
- Pemindaian *barcode* via kamera HP
- Transaksi `STOCK_IN` dan `STOCK_OUT`
- Pencarian produk (nama atau *barcode*)
- Riwayat transaksi dasar
- Penyimpanan lokal (*offline-first*) dan sinkronisasi otomatis ke *cloud*
- Isolasi data antar-bisnis (`business_id`)

### Tidak Termasuk dalam MVP

- **Verifikasi OTP email/nomor HP** (Fase 2)
- **Manajemen multi-user / akun `STAFF` & pembatasan hak akses** (Fase 2)
- **Kategori produk & ekspor laporan CSV/Excel** (Fase 2)
- **Fitur Super Admin: dashboard, kelola bisnis & akun, log aktivitas** (Fase 3)
- **Peringatan stok menipis** (Fase 3)
- *Stock Opname* terpandu, cetak label *barcode* & struk *thermal*, manajemen *Supplier* & PO, pelacakan *batch*/*expired date* (Fase 3)
- Multi-gudang/cabang dan modul kasir (POS) (Fase 4)

## 10. Peran dan Hak Akses

### 10.1 Owner (`OWNER`)

- Mengelola profil bisnis.
- Menambah, mengedit, dan mengarsipkan master produk.
- Memindai *barcode* produk via kamera.
- Mencatat transaksi `STOCK_IN` dan `STOCK_OUT`.
- Melihat seluruh daftar stok dan riwayat transaksi bisnisnya.

### 10.2 Super Admin (`SUPER_ADMIN`) — *berlaku mulai Fase 3*

- Melihat dashboard platform dan jumlah bisnis terdaftar.
- Melihat daftar bisnis dan daftar akun.
- Mengedit data akun pengguna.
- Menonaktifkan/mengaktifkan bisnis (berdampak ke seluruh akun bisnis tersebut).
- Melihat log aktivitas.
- Tidak dapat mengakses rincian operasional bisnis (produk dan transaksi) tanpa otorisasi dukungan teknis.

## 11. Alur Utama Produk

### 11.1 Registrasi & Setup Awal

```text
Owner mengunduh aplikasi Flutter
  ↓
Registrasi akun & membuat profil bisnis
  ↓
(Fase 2) Verifikasi OTP ke email / nomor HP
  ↓
Menambahkan produk awal (manual atau scan barcode)
  ↓
Data tersimpan di database lokal & tersinkron ke cloud
```

### 11.2 Pencatatan Barang Masuk / Keluar

```text
Owner membuka menu Transaksi
  ↓
Memilih jenis transaksi (Barang Masuk / Barang Keluar)
  ↓
Memindai barcode produk atau mencari nama barang
  ↓
Memasukkan jumlah (quantity) dan catatan opsional
  ↓
Konfirmasi transaksi
  ↓
Stok lokal langsung terbarui & masuk antrean sinkronisasi cloud
```

### 11.3 Penonaktifan Bisnis oleh Super Admin (Fase 3)

```text
Super Admin membuka daftar bisnis
  ↓
Memilih bisnis → Nonaktifkan
  ↓
Status bisnis = INACTIVE & seluruh akun bisnis tersebut otomatis INACTIVE
  ↓
Aktivitas dicatat di audit log
  ↓
(Jika diaktifkan kembali) status bisnis = ACTIVE & seluruh akun bisnis tersebut ikut ACTIVE
```

## 12. Kebutuhan Fungsional

### 12.1 Autentikasi (Fase 1)

- **FR-01:** Sistem menyediakan registrasi dan login menggunakan Email atau Nomor HP beserta Password/PIN (tanpa OTP pada MVP).
- **FR-02:** Sistem menyediakan logout dengan peringatan jika masih ada data *offline* yang belum tersinkron.
- **FR-03:** Sistem memvalidasi status aktif pengguna dan bisnis sebelum mengizinkan akses.

### 12.2 Master Data Produk (Fase 1)

- **FR-04:** `OWNER` dapat menambah produk baru dengan atribut wajib: Nama Produk, Satuan (*pcs, dus, kg, pack*), Harga Jual, dan Stok Awal.
- **FR-05:** SKU/Barcode dan Harga Modal bersifat opsional saat input awal.
- **FR-06:** `OWNER` dapat memindai *barcode* (EAN-13, UPC, QR) untuk mengisi kolom kode barang otomatis.
- **FR-07:** Sistem mencegah duplikasi kode *barcode* dalam satu `business_id`.
- **FR-08:** `OWNER` dapat mengubah informasi produk atau mengarsipkan produk yang tidak dijual lagi.

### 12.3 Pencarian Produk (Fase 1)

- **FR-09:** `OWNER` dapat mencari produk berdasarkan nama atau SKU/Barcode secara *case-insensitive*.
- **FR-10:** Pencarian membaca langsung dari database lokal sehingga hasil muncul instan tanpa internet.
- **FR-11:** `OWNER` dapat memindai *barcode* di kolom pencarian untuk membuka detail produk atau menambahkannya ke transaksi.

### 12.4 Transaksi Stok (Fase 1)

- **FR-12:** `OWNER` dapat mencatat `STOCK_IN` untuk menambah stok.
- **FR-13:** `OWNER` dapat mencatat `STOCK_OUT` untuk mengurangi stok.
- **FR-14:** Sistem memvalidasi jumlah `STOCK_OUT` tidak melebihi stok tersedia (mencegah stok minus).
- **FR-15:** `OWNER` dapat memasukkan satu atau lebih item produk dalam satu nomor transaksi.
- **FR-16:** Sistem membuat nomor transaksi otomatis berformat `[BUSINESS_CODE]-[TAHUN]-[NOMOR_URUT]`.
- **FR-17:** Setiap transaksi menyimpan `transaction_at`, jenis transaksi, catatan opsional, dan `created_by`.

### 12.5 Offline-First & Sinkronisasi (Fase 1)

- **FR-18:** Seluruh operasi baca/tulis master produk dan transaksi dijalankan lebih dulu pada database lokal Flutter (SQLite/Drift/Isar).
- **FR-19:** Setiap perubahan data lokal ditandai status sinkronisasi (`PENDING`, `SYNCED`, `FAILED`).
- **FR-20:** Aplikasi otomatis mengirim antrean `PENDING` ke server saat koneksi internet stabil terdeteksi.

### 12.6 Riwayat Transaksi (Fase 1)

- **FR-21:** `OWNER` dapat melihat riwayat `STOCK_IN` dan `STOCK_OUT` berdasarkan urutan waktu terbaru.
- **FR-22:** `OWNER` dapat memfilter riwayat berdasarkan jenis transaksi.

### 12.7 Verifikasi OTP (Fase 2)

- **FR-23:** Sistem mengirim kode OTP ke Email atau Nomor HP saat registrasi untuk memverifikasi kepemilikan kontak.
- **FR-24:** OTP berlaku terbatas (mis. 5 menit), sekali pakai, dan dapat dikirim ulang dengan batas percobaan serta jeda antar pengiriman.
- **FR-25:** Akun yang belum terverifikasi tidak dapat mengakses fitur utama aplikasi.
- **FR-26:** OTP juga dapat dipakai untuk pemulihan akun/reset password.

### 12.8 Manajemen Super Admin (Fase 3)

- **FR-27:** `SUPER_ADMIN` melihat dashboard platform yang berisi jumlah bisnis terdaftar, jumlah bisnis aktif/nonaktif, dan jumlah akun.
- **FR-28:** `SUPER_ADMIN` melihat daftar seluruh bisnis terdaftar beserta statusnya.
- **FR-29:** `SUPER_ADMIN` dapat menonaktifkan atau mengaktifkan bisnis.
- **FR-30:** Saat bisnis dinonaktifkan, seluruh akun yang terkait bisnis tersebut otomatis berstatus `INACTIVE`; saat bisnis diaktifkan kembali, seluruh akun terkait otomatis kembali `ACTIVE`.
- **FR-31:** `SUPER_ADMIN` dapat melihat daftar dan detail akun pengguna.
- **FR-32:** `SUPER_ADMIN` dapat mengedit data akun (nama, email, nomor HP, status).
- **FR-33:** Sistem mencatat log aktivitas (siapa, aksi, target, waktu) untuk aksi penting, termasuk perubahan status bisnis dan edit akun, dan `SUPER_ADMIN` dapat melihat serta memfilternya.
- **FR-34:** Pengguna yang sedang aktif dan akunnya dinonaktifkan akan dikeluarkan saat token berikutnya divalidasi.

## 13. Struktur Data

### 13.1 `businesses`

- `id` (UUID, PK), `code` (String, Unique), `name` (String)
- `business_type` (String — ritel, fnb, grosir, dll.), `address` (Text, Nullable)
- `status` (Enum: `ACTIVE`, `INACTIVE`, `SUSPENDED`)
- `created_at`, `updated_at`

**Kolom tambahan (Fase 3):**

- `deactivated_at` (Timestamp, Nullable)
- `deactivated_by` (UUID, FK → `users.id`, Nullable)
- `deactivation_reason` (Text, Nullable)

### 13.2 `users`

- `id` (UUID, PK), `business_id` (UUID, FK → `businesses.id`; *Nullable untuk `SUPER_ADMIN`*)
- `name`, `phone` (Nullable), `email` (Nullable), `password_hash`
- `role` (Enum: `SUPER_ADMIN`, `OWNER`, `STAFF` — *MVP hanya `OWNER`; `STAFF` di Fase 2; `SUPER_ADMIN` aktif di Fase 3*)
- `status` (Enum: `ACTIVE`, `INACTIVE`)
- `is_verified` (Boolean, Default: false — *dipakai mulai Fase 2*)
- `last_login_at` (Timestamp), `created_at`, `updated_at`

**Kolom tambahan:**

- *(Fase 2)* `email_verified_at` dan `phone_verified_at` (Timestamp, Nullable), menggantikan `is_verified` agar verifikasi tercatat per kanal
- *(Fase 2)* `can_view_cost_price` (Boolean) untuk membatasi akses harga modal `STAFF`
- *(Fase 3)* `inactive_reason` (Enum: `MANUAL`, `BUSINESS_INACTIVE`, Nullable)
- *(Fase 3)* `status_changed_at` (Timestamp)

**Constraint:** `business_id` boleh NULL hanya jika `role = SUPER_ADMIN`; `email` dan `phone` masing-masing unik jika terisi (unique index parsial).

### 13.3 `products`

- `id` (UUID, PK), `business_id` (FK), `sku_barcode` (Nullable), `name`, `unit`
- `cost_price` (Decimal, Default 0), `selling_price` (Decimal, Default 0), `current_stock` (Integer, Default 0)
- `status` (Enum: `ACTIVE`, `ARCHIVED`), `sync_status` (Enum: `PENDING`, `SYNCED`, `FAILED`)
- `created_at`, `updated_at`

**Kolom tambahan (Fase 2):**

- `category_id` (UUID, FK → `categories.id`, Nullable)

### 13.4 `stock_transactions`

- `id` (UUID, PK), `business_id` (FK), `transaction_number`
- `type` (Enum: `STOCK_IN`, `STOCK_OUT`), `notes` (Nullable)
- `created_by` (FK → `users.id`), `transaction_at` (Timestamp — waktu kejadian di perangkat)
- `sync_status`, `created_at`, `updated_at`

### 13.5 `stock_transaction_items`

- `id` (UUID, PK), `business_id` (FK), `transaction_id` (FK), `product_id` (FK)
- `quantity` (Integer), `unit_cost_snapshot` (Decimal — harga modal saat transaksi), `created_at`

### 13.6 `otp_codes` *(Fase 2)*

- `id` (UUID, PK), `user_id` (FK → `users.id`)
- `channel` (Enum: `EMAIL`, `PHONE`), `code_hash` (String), `purpose` (Enum: `REGISTER`, `RESET_PASSWORD`)
- `expires_at`, `used_at` (Nullable), `attempt_count` (Integer), `created_at`

### 13.7 `audit_logs` *(Fase 3)*

- `id` (UUID, PK), `actor_id` (FK → `users.id`), `business_id` (FK, Nullable)
- `action` (String — mis. `BUSINESS_DEACTIVATED`, `BUSINESS_ACTIVATED`, `ACCOUNT_UPDATED`)
- `target_type` (String), `target_id` (UUID), `metadata` (JSON, Nullable), `created_at`

**Kolom tambahan:**

- `ip_address` (String, Nullable)
- `user_agent` (Text, Nullable)

### 13.8 `categories` *(Fase 2)*

- `id` (UUID, PK), `business_id` (FK), `name` (String), `created_at`, `updated_at`
- Unique `(business_id, name)`

### 13.9 `refresh_tokens` *(Fase 3)*

- `id` (UUID, PK), `user_id` (FK → `users.id`), `token_hash` (String)
- `expires_at`, `revoked_at` (Nullable), `created_at`
- Fungsi: saat bisnis atau akun dinonaktifkan, token milik akun terkait di-*revoke* sehingga pengguna langsung terputus (FR-34). Tanpa tabel ini, JWT tetap berlaku sampai kedaluwarsa.

### 13.10 `business_sequences` *(Fase 1)*

- `business_id` (FK), `year` (Integer), `last_number` (Integer); PK `(business_id, year)`
- Fungsi: penomoran transaksi `[BUSINESS_CODE]-[TAHUN]-[NOMOR_URUT]`. Karena *offline-first*, perangkat memakai nomor sementara, lalu server memberi nomor final saat sinkronisasi agar tidak bentrok antar perangkat.

### 13.11 Index, Constraint, dan Konvensi

- **Fase 1:** unique index parsial `products (business_id, sku_barcode)` hanya untuk `status = ACTIVE` dan `sku_barcode` tidak null (Aturan Bisnis no. 3).
- **Fase 1:** unique `stock_transactions (business_id, transaction_number)`.
- **Fase 1:** index `business_id` di semua tabel; aktifkan *Row-Level Security* PostgreSQL (Neon) berbasis `business_id` untuk memperkuat isolasi antar-bisnis.
- **Fase 1:** semua tabel yang disinkronkan memiliki `updated_at` dan `deleted_at` (*soft delete*) agar sinkronisasi dapat mengambil perubahan sejak waktu tertentu.
- **Fase 2:** index `otp_codes (user_id, purpose, expires_at)`; kolom `destination` dan `last_sent_at` pada `otp_codes` untuk tujuan OTP dan jeda kirim ulang.
- **Fase 3:** index `audit_logs` pada `created_at`, `actor_id`, `business_id`, dan `action` untuk filter log.
- **Fase 3:** dashboard Super Admin memakai query `COUNT ... GROUP BY status`, tanpa tabel baru; *materialized view* hanya jika data sudah besar.

## 14. Status Data

**Status Sinkronisasi (`sync_status`):** `PENDING` (menunggu dikirim ke server), `SYNCED` (tersimpan di *cloud*), `FAILED` (gagal validasi saat sinkronisasi).

**Status Produk:** `ACTIVE` (dapat dipilih dalam transaksi), `ARCHIVED` (tidak muncul di pilihan transaksi, tetap tersimpan untuk menjaga riwayat).

**Status Bisnis & Akun:** `ACTIVE` dan `INACTIVE`. Status akun mengikuti status bisnisnya (lihat Aturan Bisnis no. 5–6).

**Jenis Transaksi:** `STOCK_IN` (tambah stok), `STOCK_OUT` (kurangi stok).

## 15. Prinsip Frontend

Frontend MVP berorientasi pada kecepatan pencatatan transaksi di toko/gudang.

**Halaman Mobile (Owner):** Login & Registrasi; Daftar Produk & Cek Stok (dengan tombol cepat *Scan Barcode*); Input Transaksi; Riwayat Transaksi; Profil Bisnis & Pengaturan Akun. *(Fase 2: halaman verifikasi OTP.)*

**Halaman Super Admin (Fase 3):** Dashboard; Daftar Bisnis; Daftar & Detail/Edit Akun; Log Aktivitas.

## 16. Persyaratan Non-Fungsional

### Keamanan & Isolasi Data

- Password di-*hash* dengan algoritma standar industri (Bcrypt/Argon2).
- Setiap permintaan API wajib menyertakan token autentikasi (JWT) yang memuat konteks `business_id`.
- Backend memvalidasi `business_id` dari token sesi, bukan dari parameter mentah klien.
- *(Fase 2)* Kode OTP disimpan dalam bentuk *hash*, memiliki masa berlaku, dan dibatasi jumlah percobaan.
- *(Fase 3)* Endpoint Super Admin dibatasi khusus role `SUPER_ADMIN`; seluruh aksinya tercatat di `audit_logs`.

### Performa

- Pencarian produk dan pemindaian *barcode* pada database lokal merespons **kurang dari 0,5 detik**.
- Aplikasi berjalan lancar pada Android kelas menengah (RAM minimal 3 GB).

### Konsistensi Data

- Pembaruan `current_stock` dan pencatatan `stock_transaction_items` dieksekusi dalam satu transaksi database atomik (*ACID*).
- Sinkronisasi klien ke server bersifat *idempotent* menggunakan UUID yang dibuat di perangkat.
- *(Fase 3)* Perubahan status bisnis dan status seluruh akun terkait dijalankan dalam satu transaksi atomik.

## 17. Aturan Bisnis

1. Stok barang tidak boleh negatif (`current_stock >= 0`).
2. Produk yang pernah digunakan dalam transaksi tidak boleh dihapus permanen; ubah menjadi `ARCHIVED`.
3. Satu `sku_barcode` hanya boleh dimiliki satu produk aktif dalam satu bisnis.
4. Perubahan harga modal tidak mengubah nilai historis transaksi (`unit_cost_snapshot`).
5. Bisnis berstatus `INACTIVE` atau `SUSPENDED` tidak dapat melakukan transaksi maupun sinkronisasi baru.
6. *(Fase 3)* Saat bisnis dinonaktifkan, seluruh akun yang terkait ikut `INACTIVE`; saat bisnis diaktifkan kembali, seluruh akun terkait ikut `ACTIVE`. Data produk dan transaksi tidak dihapus. Pengecualian: akun yang dinonaktifkan manual (inactive\_reason = MANUAL) tetap nonaktif saat bisnisnya diaktifkan kembali; hanya akun dengan inactive\_reason = BUSINESS\_INACTIVE yang diaktifkan otomatis.
7. *(Fase 2)* Akun baru wajib terverifikasi OTP sebelum dapat menggunakan fitur utama.
8. *(Fase 3)* Setiap perubahan status bisnis dan edit akun oleh Super Admin wajib tercatat di log aktivitas.

## 18. Metrik Keberhasilan

### Metrik Produk

- Waktu pencatatan 1 transaksi (buka menu hingga simpan) **kurang dari 15 detik**.
- Akurasi pembacaan *barcode* di pencahayaan toko normal **minimal 95%**.
- Minimal 80% pengguna uji coba menyelesaikan produk dan transaksi pertama tanpa panduan manual.

### Metrik Operasional

- **0% kehilangan data** pada simulasi mode pesawat ke *online* sebanyak 100 transaksi beruntun.
- Keberhasilan sinkronisasi otomatis **99,5%**.
- **0 insiden** kebocoran data antar-bisnis.

## 19. Acceptance Criteria

### MVP (Fase 1)

- `OWNER` dapat mendaftar, login, dan logout dengan aman; data antar-bisnis tidak tercampur.
- `OWNER` dapat menambah produk lewat *scan barcode* maupun input manual; barcode ganda dalam satu bisnis ditolak.
- Pencarian nama/*barcode* bekerja *case-insensitive* dan tanpa internet.
- `STOCK_IN` menambah stok; `STOCK_OUT` mengurangi stok dan ditolak jika melebihi stok.
- Transaksi tersimpan saat *offline* dan otomatis menjadi `SYNCED` setelah internet aktif.

### Fase 2 — OTP

- Registrasi mengirim OTP ke Email atau Nomor HP; OTP valid mengaktifkan akun, OTP salah/kedaluwarsa ditolak.
- Kirim ulang OTP dibatasi jumlah dan jedanya.

### Fase 3 — Super Admin

- Dashboard menampilkan jumlah bisnis terdaftar yang akurat.
- Menonaktifkan bisnis membuat seluruh akun bisnis tersebut `INACTIVE`; mengaktifkannya kembali membuat seluruh akunnya `ACTIVE`.
- Super Admin dapat melihat dan mengedit akun, dan tiap aksi muncul di log aktivitas.

## 20. Risiko dan Mitigasi

| Risiko | Mitigasi |
| :-- | :-- |
| **Barcode rusak atau produk belum punya barcode** | Pencarian nama produk yang cepat serta opsi input tanpa *barcode*. |
| **Kamera HP spesifikasi rendah lambat membaca barcode** | Pakai `mobile_scanner` dengan lampu *flash* dan fokus otomatis. |
| **Duplikasi transaksi saat sinyal putus-nyambung** | UUID *idempotent* dari klien sehingga server mengabaikan kiriman ulang. |
| **Data hilang jika HP rusak sebelum sinkron** | Indikator data belum sinkron dan peringatan saat logout. |
| **OTP tidak sampai / biaya pengiriman (Fase 2)** | Sediakan kirim ulang dengan batas, dan pilihan kanal Email atau HP. |
| **Penonaktifan bisnis tidak sengaja (Fase 3)** | Dialog konfirmasi, log aktivitas, dan kemampuan mengaktifkan kembali. |

## 21. Roadmap Pengembangan

### Fase 1 — MVP (Fondasi & Pencatatan Inti)

- Autentikasi `OWNER` (Email/Nomor HP + Password/PIN) & isolasi multi-business
- Master produk dasar & *barcode scanner* kamera
- Transaksi `STOCK_IN` & `STOCK_OUT`, riwayat transaksi
- Penyimpanan *offline-first* & sinkronisasi otomatis ke *cloud*

### Fase 2 — Verifikasi, Operasional Tim & Laporan

- **Verifikasi OTP (Email / Nomor HP)** saat registrasi dan reset password
- Manajemen multi-user (`OWNER` & `STAFF`) dengan pembatasan akses harga modal
- Pengkategorian produk & filter lanjutan
- Dashboard ringkasan (Total SKU, Total Stok, Total Nilai Aset)
- Ekspor laporan stok & transaksi ke CSV/Excel
- Indikator status sinkronisasi detail

### Fase 3 — Super Admin, Otomatisasi & Kontrol Stok Lanjutan

- **Super Admin:** dashboard platform, lihat jumlah bisnis terdaftar, nonaktifkan/aktifkan bisnis (akun terkait ikut berubah status), lihat & edit akun, log aktivitas (`audit_logs`)
- Peringatan stok menipis (*Low Stock Alert*) & batas minimum stok
- *Stock Opname* terpandu & penghitungan selisih otomatis
- Cetak label *barcode* & struk via printer *thermal* Bluetooth
- Manajemen *Supplier* & *Purchase Order* (PO)
- Pelacakan *batch* dan tanggal kedaluwarsa (*Expired Date* / FEFO)

### Fase 4 — Ekspansi Bisnis & Ekosistem

- Multi-gudang & multi-cabang, transfer stok antar-cabang
- Modul kasir (POS) terintegrasi (Tunai & QRIS)
- Laporan laba-rugi kotor & analisis *fast-moving* vs *slow-moving*

## 22. Keputusan Produk

| Keputusan | Status |
| :-- | :-- |
| **Platform Utama** | Mobile App (Android & iOS) menggunakan Flutter |
| **Arsitektur Data** | Offline-First (Local DB + Cloud Sync) |
| **Model SaaS** | Multi-business (Shared database, shared schema berbasis `business_id`) |
| **Fokus MVP** | Autentikasi Owner, Master Produk + Scan Barcode, `STOCK_IN`, `STOCK_OUT`, Riwayat, Offline Sync |
| **Verifikasi OTP (Email / HP)** | Di luar MVP (masuk Fase 2) |
| **Multi-User (`STAFF`) & Laporan Excel** | Di luar MVP (masuk Fase 2) |
| **Super Admin (dashboard, kelola bisnis & akun, log aktivitas)** | Di luar MVP (masuk Fase 3) |
| **Peringatan Stok Menipis** | Di luar MVP (masuk Fase 3) |
| **Multi-Cabang & POS** | Di luar MVP (masuk Fase 4) |

## 23. Ringkasan Produk

PRD ini menjadi acuan utama pengembangan sistem inventaris UMKM tahap **MVP**. MVP difokuskan pada kecepatan pencatatan transaksi, *scan barcode* via kamera, dan keandalan *offline-first*. Verifikasi OTP menyusul di Fase 2, dan pengelolaan platform oleh Super Admin di Fase 3, sebelum produk diperluas ke ekosistem multi-cabang.
