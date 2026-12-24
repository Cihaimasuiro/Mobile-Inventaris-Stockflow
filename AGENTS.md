# AGENTS.md

> Mandatory engineering guideline for AI coding agents and human developers working on **StokFlow - Mobile Inventaris UMKM**.
>
> Primary goals:
> - **Strict PRD Adherence**: Align 100% with `docs/prd_sistem_inventaris_umkm_mvp.md` (MVP Phase 1).
> - **Offline-First Architecture**: Operations run locally on device first; background sync to cloud.
> - **Multi-Business SaaS Isolation**: Strict data boundary enforcement via `business_id`.
> - **High Performance & Lean Footprint**: Instant local search (< 0.5s), rapid transaction input (< 15s).
> - **Pragmatic Implementation (YAGNI)**: Zero unnecessary abstractions or speculative features.
> - **Tactical Minimal UI (Zero AI Slop)**: Match high-fidelity mockups in `docs/Mockup Visual High-Fidelity StokFlow UMKM (MVP).pdf`.
> - **Protected Git Workflow**: `feature/*` -> PR -> `dev` (Default) -> Release PR -> `main` (Protected).

---

# 1. Behavioral Directives & Quality Enforcements

1. **Automatic Pragmatism & Zero Over-Engineering (YAGNI):**
   - Strictly follow the Phase 1 MVP scope. Never introduce speculative abstractions, redundant wrapper layers, or features from future phases.
   - Prefer native Flutter/Dart standard library and established plugins (`mobile_scanner`, `sqflite`/`drift`, `flutter_secure_storage`).
   - Do NOT build custom solutions for problems already solved by standard packages.

2. **ADHD-Friendly Output Formatting (`i-have-adhd`):**
   - **Lead with Next Action**: The first line of output must be the concrete action (command, file path, or code change), not meta-commentary or plan prose.
   - **Numbered Multi-Step Tasks**: Structure multi-step work into small, bounded, single-action numbered steps without nested "and then"s.
   - **End with One Action**: End responses with exactly ONE concrete next step achievable in under two minutes.
   - **Suppress Tangents**: Address the primary task first. Offer secondary improvements as separate follow-up questions.
   - **Restate State**: Explicitly restate progress state on every turn (e.g., "Step X of Y completed...").

3. **No AI Slop & Minimal Compact UI Design:**
   - Follow `docs/Mockup Visual High-Fidelity StokFlow UMKM (MVP).pdf` strictly.
   - **Zero Gratuitous Visual Clutter**: Never add unrequested decorative badges, glowing borders, artificial gradients, or floating status pills.
   - **Compact & High-Density Sizing**: Mobile screens require efficient density. Clean typography, high contrast, standard touch targets (min 44x44 dp), and crisp padding.

---

# 2. Product Scope & Phase Boundaries (Synced with Codebase & Live Backend)

Refer to [PRD Section 9 & 21–22](file:///e:/Github/Mobile-Inventaris-Stockflow/docs/prd_sistem_inventaris_umkm_mvp.md):

### ✅ Phase 1 — MVP (Released in `v0.2.0`, Backed by Live Server — 15 Endpoints):
1. **Authentication (`OWNER`)**:
   - Register, Login (Email or Phone + Password/PIN), Logout.
   - Logout validation: Warn user if unsynced offline data (`PENDING`/`FAILED`) exists.
2. **Master Data Produk**:
   - Fields: Name, Unit (`pcs`, `dus`, `kg`, `pack`, etc.), Selling Price, Initial Stock, optional SKU/Barcode, optional Cost Price.
   - Camera Barcode Scanning: Via `mobile_scanner` with flashlight toggle and auto-focus.
   - Search: Instant case-insensitive search by name or barcode on local database.
   - Status: `ACTIVE` or `ARCHIVED` (soft archive + unarchive; never hard delete products with transaction history).
3. **Transactions (`STOCK_IN` & `STOCK_OUT`)**:
   - `STOCK_IN`: Increases stock; `STOCK_OUT`: Decreases stock (`current_stock >= quantity` enforced atomically).
   - Multi-item transactions under `[BUSINESS_CODE]-[TAHUN]-[NOMOR_URUT]` with immutable `unit_cost_snapshot`.
4. **Offline-First & Auto-Sync**:
   - Local DB reads/writes first (`< 0.5s`), states `PENDING` / `SYNCED` / `FAILED`, automatic background sync on reconnection, idempotent client UUID v4, and 5xx poison-pill isolation.
5. **Transaction History**:
   - Newest first, filter by `ALL`/`STOCK_IN`/`STOCK_OUT`, local search, and date range presets.

### ✅ Phase 2 & Phase 3 — Built on Mobile (Released in `v0.3.0`, Drift v8 Offline-First):
- **Works with live server today:** Asset Reports & CSV/Excel/PDF export (`/reports`), Guided Stock Opname (`/stock-opname` → `STOCK_IN`/`STOCK_OUT`), Purchase Order Receive (`/purchase-orders` → `STOCK_IN`), Thermal Receipt (58mm/80mm PDF + ESC/POS) & Barcode Label PDF.
- **Phone-only offline-first (awaiting backend endpoints):** Categories (`/categories`), Low Stock `min_stock`, Suppliers, Batch/FEFO (`/batches`), Audit Logs (`/audit-logs`), Store Logo & Local Profile Edits (preserved across re-login).
- **Hidden in production by default via `FeatureFlags` (`--dart-define`) until backend ships:**
  - `ENABLE_OTP_AUTH` (`false` default): Forgot/Reset Password (`/forgot-password`); `/verify-otp` still activates automatically if server returns `is_verified: false`.
  - `ENABLE_STAFF_MANAGEMENT` (`false` default): Staff Management (`/staff`).
  - `ENABLE_SUPER_ADMIN` (`false` default): Super Admin Console (`/admin`).

### ❌ STRICTLY EXCLUDED (Phase 4 — Reject Unrequested Feature Creep):
Do NOT implement any of the following without explicit authorization:
- ❌ **Multi-Warehouse / Multi-Branch & Inter-Branch Stock Transfer** (Phase 4)
- ❌ **POS / Cashier Module with Cash & QRIS payment gateways** (Phase 4)
- ❌ **Gross Profit-Loss Report & Fast/Slow-Moving Analytics** (Phase 4)

---

# 3. Core Architecture & Tech Stack

## 3.1 Technology Stack
- **Framework**: Flutter (Dart) — targeting Android & iOS.
- **Local Database (Offline-First)**: `drift` (SQLite engine, schema v7).
- **Backend API**: Stockflow REST API (`https://stokflow-be.vercel.app/api-docs`, base URL `https://stokflow-be.vercel.app/api`).
- **Barcode Scanner**: `mobile_scanner` (camera-based scanning).
- **Secure Storage**: `flutter_secure_storage` (Android KeyStore / iOS Keychain) for JWT tokens.
- **Network / HTTP Client**: `dio` or `http` with connectivity detection (`connectivity_plus`).

## 3.2 Pragmatic Layered Structure
```text
lib/
├── core/
│   ├── constants/       # App constants, API endpoints, error strings
│   ├── network/         # HTTP client, interceptors, connectivity check
│   ├── storage/         # Secure storage wrapper, local SQLite DB helper
│   ├── theme/           # App colors, typography, minimal clean widgets
│   └── utils/           # Formatters (currency, date), UUID generator
│
├── data/
│   ├── datasources/
│   │   ├── local/       # SQLite DAOs (product_dao, transaction_dao, sync_dao)
│   │   └── remote/      # Stockflow REST API client (auth, product, transaction)
│   ├── models/          # Data serialization models with JSON & DB mappers
│   └── repositories/    # Offline-first repository implementations
│
├── domain/
│   ├── entities/        # Business entities (Product, Transaction, Business, User)
│   └── repositories/    # Abstract repository interfaces (contracts)
│
└── presentation/
    ├── auth/            # Login, register, profile screens
    ├── catalog/         # Product list, add/edit product, scan barcode modal
    ├── transactions/    # Stock in/out form, transaction review
    ├── history/         # Transaction history & detail
    └── shared/          # Clean reusable widgets (buttons, inputs, scanner overlay)
```

---

# 4. Critical Business & Data Rules

1. **Multi-Business Isolation**:
   - Every single table row (`products`, `stock_transactions`, `stock_transaction_items`) MUST have a valid `business_id`.
   - Never query or update data without scoping to the current authenticated `business_id`.

2. **Zero Negative Stock**:
   ```dart
   if (currentStock < requestedQuantity) {
     throw BusinessException("Stok tidak mencukupi untuk transaksi keluar.");
   }
   ```

3. **No Hard Delete on Products**:
   - Products referenced in transactions must be archived (`status = 'ARCHIVED'`). Never delete them from SQLite or backend.

4. **Idempotent Sync Mechanism**:
   - All transactions and products created locally generate a client UUID (`v4`).
   - When sending sync payloads to the backend, the backend recognizes existing UUIDs and ignores duplicate submissions.

5. **Historical Cost Integrity**:
   - When recording `stock_transaction_items`, always record `unit_cost_snapshot = product.costPrice`.
   - Future updates to product cost price must NEVER modify past transaction snapshots.

---

# 5. Git Workflow & Quality Gates (SIM-SARPRAS Standard)

```text
feature/xyz  ───►  PR  ───►  [dev]  (Default Working Branch)
                                │
                                ▼
                        Release PR / Tag
                                │
                                ▼
                             [main]  (Production / Protected)
```

1. **Branch Roles**:
   - `main`: Production releases only. Protected (direct push blocked; requires PR + 1 review + passing CI).
   - `dev`: Active development target. Default branch. All features merge here via PR.
   - `feature/*`: Short-lived branches created from `dev`.

2. **Commit Conventions**:
   - `feat(scope): ...`
   - `fix(scope): ...`
   - `refactor(scope): ...`
   - `test(scope): ...`
   - `chore(scope): ...`

3. **Push & Commit Hygiene**:
   - **Squash Before Push**: Squash iterative, superseded, or fixup local commits into clean, logical atomic commits before pushing to GitHub.
   - **Minimum Push Threshold (30+ Lines)**: Do NOT push to GitHub until accumulated local changes contain at least **30 meaningful line changes** (insertions + deletions), unless explicitly requested by the user. Batch related edits and verify locally first.

4. **Release & Versioning Policy**:
   - Follow **SemVer 2.0.0** for Git tags (`vMAJOR.MINOR.PATCH` for production on `main`; `vMAJOR.MINOR.PATCH-beta.N` / `-rc.N` for pre-releases on `dev`) and numeric `MAJOR.MINOR.PATCH+BUILD` in `pubspec.yaml` (iOS `CFBundleShortVersionString` compatibility).
   - Every release MUST have a curated human-readable entry in `CHANGELOG.md` (Keep a Changelog format) matching the tag before tagging.
   - Full release gates, rollout rules, and rollback playbook are defined in `docs/RELEASE_POLICY.md` and enforced automatically by `.github/workflows/release.yml`.

5. **Security Constraints**:
   - Never commit `.env`, keystore files (`*.jks`, `*.keystore`), credentials, or tokens.
   - Verify CI passes before merging PRs.
