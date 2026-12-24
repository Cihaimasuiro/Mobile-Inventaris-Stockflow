# Kebijakan & Mekanisme Rilis — StokFlow UMKM

Dokumen ini menjadi standar baku (*Single Source of Truth*) untuk penomoran versi, validasi pra-rilis, otomatisasi distribusi Android & iOS, rollout bertahap, serta prosedur rollback di repositori **Mobile-Inventaris-Stockflow**.

---

## 1. Format Versi (SemVer 2.0.0 + Flutter Build Number)

StokFlow menggunakan **[Semantic Versioning 2.0.0](https://semver.org/)** yang diselaraskan dengan aturan ketat Android (`versionCode`) dan iOS (`CFBundleShortVersionString` / `CFBundleVersion`).

### 1.1 Struktur Versi

| Tempat | Format | Contoh Pra-Rilis | Contoh Produksi |
|---|---|---|---|
| **Git Tag & GitHub Release** | `vMAJOR.MINOR.PATCH[-PRERELEASE]` | `v0.1.0-beta.1` | `v1.0.0` |
| **`pubspec.yaml` (`version:`)** | `MAJOR.MINOR.PATCH+BUILD` | `0.1.0+1` | `1.0.0+10` |
| **`CHANGELOG.md`** | `## [MAJOR.MINOR.PATCH[-PRERELEASE]] - YYYY-MM-DD` | `## [0.1.0-beta.1] - 2026-12-17` | `## [1.0.0] - 2027-01-15` |

> **Mengapa `pubspec.yaml` tidak memakai akhiran `-beta.1`?**
> Apple `CFBundleShortVersionString` hanya menerima maksimal 3 angka dipisah titik (`X.Y.Z`). Flutter menghapus karakter non-digit pada iOS sehingga `0.1.0-beta.1` akan berubah menjadi `0.1.0.1` (4 segmen, tidak valid di App Store/Xcode). Karena itu `pubspec.yaml` selalu `MAJOR.MINOR.PATCH+BUILD`, sedangkan identitas pra-rilis berada pada **Git Tag**, **GitHub Release**, dan **`CHANGELOG.md`**.

### 1.2 Aturan Kenaikan Angka Versi

- **`MAJOR` (`X.0.0`)**: Perubahan *breaking* (migrasi skema SQLite destruktif, kontrak API backend tidak kompatibel mundur, atau perombakan alur pengguna besar).
- **`MINOR` (`0.X.0`)**: Penambahan fitur baru yang kompatibel mundur (mis. modul kategori/ekspor Fase 2, *Stock Opname* Fase 3).
- **`PATCH` (`0.0.X`)**: Perbaikan bug, perbaikan keamanan, atau optimasi performa tanpa mengubah perilaku kontrak yang ada.
- **`0.x.y` (Pre-1.0)**: Tahap pengembangan MVP awal sebelum seluruh blocker produksi (`lib/main.dart` terhubung backend asli + release signing) selesai.
- **`-alpha.N` / `-beta.N` / `-rc.N`**:
  - `alpha`: uji internal tim pengembang.
  - `beta`: uji coba perangkat fisik terbatas / demo stakeholder.
  - `rc` (*Release Candidate*): kandidat final yang identik dengan build produksi sebelum dipromosikan menjadi `vX.Y.Z`.
- **`+BUILD` (`versionCode` / `CFBundleVersion`)**: Bilangan bulat positif yang **wajib selalu naik monotonik** pada setiap rilis atau pre-release (Android Play Console & Apple App Store menolak build number yang sama atau lebih kecil).

---

## 2. Alur Promosi Branch & Tagging

```text
feature/*  ──(PR + CI)──►  dev  ──(Pre-Release Tag: v0.x.y-beta.N)──►  GitHub Pre-Release
                            │
                  Release PR + 1 Review + CI Hijau
                            │
                            ▼
                          main  ──(Stable Tag: vX.Y.Z)──────────────►  GitHub Release + Store
```

### Aturan Penempatan Tag
1. **Tag Pra-Rilis (`v*-alpha.*`, `v*-beta.*`, `v*-rc.*`)**:
   - Boleh dibuat dari branch `dev` (atau `main` untuk `rc`).
   - Otomatis ditandai sebagai **Pre-release** di GitHub Releases oleh [release.yml](../.github/workflows/release.yml).
2. **Tag Rilis Stabil (`vMAJOR.MINOR.PATCH` tanpa akhiran `-alpha`/`-beta`/`-rc`, mis. `v0.2.0`, `v1.0.0`)**:
   - **WAJIB** dibuat dari commit yang sudah masuk di branch `main` (melalui Release PR dari `dev` → `main`).
   - Workflow [release.yml](../.github/workflows/release.yml) otomatis **memblokir** tag stabil jika commit bukan bagian dari `main`, atau jika entry point produksi `lib/main.dart` masih memiliki `TODO(A)` / stub.
3. **Tag bersifat Immutable**:
   - Tag yang sudah dipublish **dilarang dihapus atau dipindahkan** ke commit lain. Jika ditemukan bug setelah rilis, terbitkan versi baru (`PATCH + 1` atau `beta.(N+1)`).

---

## 3. Gerbang Pra-Rilis (*Pre-Launch Gate Checklist*)

### A. Wajib untuk Semua Rilis (termasuk Beta `v0.x.y-beta.N`)
- [ ] Seluruh perubahan lokal sudah di-squash rapi dan lulus CI (`CI Quality Gate` hijau).
- [ ] `dart format --output=none --set-exit-if-changed .` bersih (0 perubahan).
- [ ] `flutter analyze` bersih (0 issues).
- [ ] `flutter test` 100% lulus (unit, widget, contract, Drift+UI, E2E).
- [ ] Secret leak check lulus (tidak ada `.env`, `*.jks`, `*.keystore`, token, atau kredensial ter-commit).
- [ ] `pubspec.yaml` memiliki base version `MAJOR.MINOR.PATCH` yang cocok dengan tag dan `+BUILD` sudah dinaikkan.
- [ ] `CHANGELOG.md` sudah memiliki catatan manusiawi untuk versi tersebut (dikelompokkan ke `Added`, `Changed`, `Fixed`, `Security`, `Known Limitations`).
- [ ] *Smoke test* manual lulus di perangkat fisik Android dan/atau iOS (Login → Tambah Produk → Scan Barcode → Stok Masuk/Keluar → Riwayat → Profil).

### B. Wajib Tambahan untuk Production Release (`v1.0.0` ke atas)
- [ ] **`lib/main.dart` Production-Ready**: `authRepositoryProvider` dan `syncRepositoryProvider` terhubung ke backend produksi (`https://stokflow-be.vercel.app/api`) tanpa `TODO` atau fake fallback.
- [ ] **Release Code Signing**:
  - Android: Upload keystore (`*.jks` + `key.properties`) disuntikkan lewat GitHub Actions Secrets (bukan `signingConfigs.debug`).
  - iOS: Distribution Certificate & Provisioning Profile resmi Apple Developer Program (untuk TestFlight / App Store).
- [ ] **Migrasi Database Drift Terverifikasi**: Jika `schemaVersion` naik, tersedia test migrasi upgrade dari versi sebelumnya tanpa kehilangan data lokal (`PENDING` queue tetap utuh).
- [ ] **Observability & Error Reporting**: Pencatatan error runtime (mis. Sentry / Crashlytics) aktif di release build tanpa membocorkan PII atau token JWT.
- [ ] **Health & Contract Check Backend**: Endpoint `/health`, auth, dan sync backend terverifikasi kompatibel dengan versi aplikasi.

---

## 4. Mekanisme Rilis Otomatis (`.github/workflows/release.yml`)

Setiap push tag berformat `v*.*.*` otomatis menjalankan 4 tahap:

1. **`verify-release`**:
   - Memvalidasi format SemVer tag.
   - Memverifikasi kecocokan tag dengan `pubspec.yaml` (`MAJOR.MINOR.PATCH`) dan keberadaan header versi di `CHANGELOG.md`.
   - Memastikan tag stabil (tanpa akhiran `-alpha`/`-beta`/`-rc`, mis. `v0.2.0`, `v1.0.0`) berasal dari `main`, memakai keystore rilis tetap, dan bebas blocker `TODO(A)` di `lib/main.dart`.
   - Menjalankan secret scan, `dart format`, Drift codegen, `flutter analyze`, dan `flutter test`.
2. **`build-android`**:
   - Membangun `StokFlow-<tag>-android-arm64.apk` dan `StokFlow-<tag>-android-armeabi-v7a.apk` (`--split-per-abi`), lalu menghasilkan checksum `SHA-256`.
   - **Jangan kembali ke APK universal setelah rilis split pertama.** Dengan `--split-per-abi`, Flutter menaikkan `versionCode` menjadi `1000 + BUILD` (armeabi-v7a) dan `2000 + BUILD` (arm64). APK universal atau build lokal tanpa split memakai `BUILD` saja, sehingga Android menolaknya sebagai downgrade. Pemeriksa update tidak terpengaruh karena membandingkan `APP_BUILD_NUMBER`, bukan `versionCode`.
3. **`build-ios`**:
   - Menjalankan runner `macos-15-intel` dengan **Xcode 26+** (`Select Xcode 26+`), membangun `StokFlow-<tag>-ios-unsigned.ipa`, dan menghasilkan checksum `SHA-256`.
4. **`publish-release`**:
   - Menggabungkan `SHA256SUMS.txt`.
   - Menghasilkan **`version.json`** (berisi `version`, `build_number`, `download_url`, `sha256`, `size_bytes`, dan `notes_markdown` untuk pemeriksaan update dari CDN GitHub tanpa batas *rate limit* API).
   - Mengekstrak catatan rilis langsung dari section versi di `CHANGELOG.md`.
   - Menerbitkan **GitHub Release** resmi (dengan flag `--prerelease` otomatis untuk tag `-alpha`/`-beta`/`-rc`) beserta APK, IPA, `version.json`, dan `SHA256SUMS.txt`.

### 4.1 Keystore Android Tetap & Mekanisme Update Tanpa Hilang Data
Agar APK versi baru dapat langsung menimpa aplikasi lama di HP pengguna tanpa *uninstall* (data Drift SQLite lokal tetap utuh):
1. Seluruh rilis (termasuk beta) wajib memakai **1 upload keystore tetap** melalui 4 GitHub Actions Secrets:
   - `ANDROID_KEYSTORE_BASE64` — isi file `.jks` dalam format Base64 satu baris.
   - `ANDROID_KEYSTORE_PASSWORD` — kata sandi keystore.
   - `ANDROID_KEY_ALIAS` — alias kunci (`stokflow-upload`).
   - `ANDROID_KEY_PASSWORD` — kata sandi kunci.
2. Untuk rilis stabil (`latest`), metadata update dapat diambil dari URL CDN publik:
   - `https://github.com/Cihaimasuiro/Mobile-Inventaris-Stockflow/releases/latest/download/version.json`
   - Untuk pra-rilis tertentu: `https://github.com/Cihaimasuiro/Mobile-Inventaris-Stockflow/releases/download/<tag>/version.json`
3. Simpan cadangan keystore `.jks` secara terenkripsi di luar repositori Git; jika keystore hilang, pengguna tidak dapat meng-update aplikasi tanpa uninstall.

### Perintah Membuat Rilis
```bash
# 1. Pastikan branch bersih (dev untuk beta, main untuk stable) & sudah update pubspec.yaml + CHANGELOG.md
git status

# 2. Buat annotated tag (wajib -a, bukan lightweight tag)
git tag -a v0.1.0-beta.1 -m "Release v0.1.0-beta.1"

# 3. Push tag untuk memicu pipeline release otomatis
git push origin v0.1.0-beta.1
```

---

## 5. Staged Rollout, Monitoring & Rollback Playbook

### 5.1 Rollout Bertahap (Saat Sudah di Play Store / App Store)
1. **Internal / Beta (`-beta.N`)**: Distribusi ke perangkat tim via GitHub Releases / Firebase App Distribution / TestFlight Internal (observasi minimal 24 jam).
2. **Canary 5%**: Pantau crash-free sessions (target ≥ 99,5%), error sinkronisasi, dan latensi API selama 24–48 jam.
3. **Ekspansi 25% → 50% → 100%**: Naikkan tahap hanya jika tidak ada lonjakan error > 10% dari baseline.

### 5.2 Kondisi Pemicu Rollback Segera
Hentikan rollout segera jika salah satu terjadi:
- Crash rate naik > 2x baseline atau *crash-free rate* turun di bawah 99%.
- Kerusakan integritas data (stok minus lolos validasi, kebocoran data lintas `business_id`, atau data antrean offline hilang).
- Kegagalan login / sinkronisasi massal pada backend produksi.
- Celah keamanan kritis ditemukan.

### 5.3 Prosedur Rollback (Khusus Aplikasi Mobile)
Berbeda dari web server, **aplikasi mobile tidak dapat memaksa downgrade `versionCode` pada perangkat yang sudah terpasang**. Prosedur resmi:
1. **Halt Rollout (< 5 menit)**: Klik *Halt Rollout* di Google Play Console / *Pause Phased Release* di App Store Connect, atau tandai GitHub Release bermasalah sebagai *Draft* / tambahkan peringatan pada catatan rilis.
2. **Isolasi & Revert (< 30 menit)**: Buat branch `hotfix/vX.Y.(Z+1)` dari tag stabil terakhir (atau `git revert <commit>` pada `main`).
3. **Forward Patch Release**: Naikkan `PATCH` + `BUILD` (`vX.Y.(Z+1)`), tambah catatan di `CHANGELOG.md`, verifikasi seluruh test lulus, lalu terbitkan tag patch baru agar pengguna terdampak segera menerima perbaikan.

---

## 6. Red Flags (Larangan Keras)

- Dilarang merilis produksi (`v1.0.0+`) pada Jumat sore atau malam sebelum hari libur tanpa petugas jaga.
- Dilarang menerbitkan rilis tanpa tag Git dan tanpa entri `CHANGELOG.md`.
- Dilarang menulis `CHANGELOG.md` dari hasil copy-paste mentah `git log` — tuliskan dari sudut pandang dampak ke pengguna.
- Dilarang menyalin atau menyimpan keystore rilis, `.p12`, provisioning profile, atau `.env` di repositori Git.
