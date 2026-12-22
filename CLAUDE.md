# Mobile Inventaris Stockflow (CLAUDE.md)

## Foundational Context
- **Product**: StokFlow UMKM — Mobile App Inventaris Cepat & Offline-First (Flutter Android & iOS).
- **Backend API**: Stockflow REST API (`https://stokflow-be.vercel.app/api-docs`, base URL `https://stokflow-be.vercel.app/api`).
- **Branching Model**: `feature/*` -> PR -> `dev` (Default Working Branch) -> Release PR -> `main` (Protected Production).

## Product Phases & Live Backend Parity
- **Phase 1 (MVP — Released in `v0.2.0`, 100% Live Backend Backed):**
  1. Auth `OWNER` (Register/Login via Email or Phone, Logout with offline sync warning).
  2. Master Data Produk (Add/Edit/Soft Archive/Unarchive, Camera Barcode Scanner via `mobile_scanner`).
  3. Transaksi: `STOCK_IN` & `STOCK_OUT` multi-item (`current_stock >= 0` enforced atomically, `unit_cost_snapshot`).
  4. Riwayat Transaksi (Filter jenis, pencarian lokal, filter rentang tanggal, pagination).
  5. Offline-First (Drift SQLite reads/writes `< 0.5s`; auto-sync `PENDING -> SYNCED / FAILED`, UUID v4 idempotent).
- **Phase 2 (Built on Mobile; Partial Backend Support):**
  - Reports (`/reports`), CSV/Excel/PDF export, RBAC UI/repo, Audit Logs (`/audit-logs`), Edit Store Profile + Local Logo, Categories (`/categories`), OTP & Password Reset (`/verify-otp`, `/forgot-password`), Staff Management (`/staff`).
  - **Feature Flags (Production Default OFF for Unbacked Screens):** `ENABLE_OTP_AUTH=false` (`Lupa kata sandi?`), `ENABLE_STAFF_MANAGEMENT=false` (`/staff`), and `ENABLE_SUPER_ADMIN=false` (`/admin`) stay hidden in production builds (`lib/main.dart`) until matching backend endpoints ship (live API currently exposes 15 MVP endpoints).
- **Phase 3 (Built on `dev`, Unreleased; Offline-First):**
  - Low Stock Alerts (`min_stock`), Guided Stock Opname (`/stock-opname`, syncs via standard `STOCK_IN`/`STOCK_OUT`), Thermal Receipt (58mm/80mm PDF + ESC/POS) & Barcode Labels (50×30mm PDF), Suppliers & Purchase Orders (`/suppliers`, `/purchase-orders`, atomic `STOCK_IN` on receive), Batch/FEFO (`/batches`), Super Admin Console (`/admin`, feature-flagged).
- **Phase 4 (NOT Started — Do NOT Implement Without Explicit Request):**
  - ❌ Multi-Warehouse / Multi-Branch & Inter-Branch Stock Transfer
  - ❌ Integrated POS / Cashier Module (Cash & QRIS payment gateways)
  - ❌ Gross Profit-Loss Report & Fast/Slow-Moving Analytics

## Architecture & Code Standards
- **Pattern**: Clean Pragmatic Layered (`core/`, `data/`, `domain/`, `presentation/`).
- **Multi-Business SaaS**: Wajib menyertakan `business_id` pada setiap entitas dan query.
- **UI Design**: Sesuai `docs/Mockup Visual High-Fidelity StokFlow UMKM (MVP).pdf`. Minimalis, padat (*compact*), sentuhan minimal 44×44 dp, tanpa *visual slop*.
- **Security**: Token JWT disimpan di `flutter_secure_storage`. Jangan pernah commit `.env`, `*.jks`, `*.keystore`, atau `key.properties`.
- **Output Style**: ADHD-friendly (Lead with next action, numbered small steps, 1 immediate next action under 2 mins, restate state).
