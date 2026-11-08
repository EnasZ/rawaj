# BizFlow — Sprint 0 Architecture & Product Specification (MVP v1.0)

**Document Status:** Draft — Awaiting Architecture Review & Sign-Off Before Sprint 1  
**Target Runtimes:** Windows Desktop (x64) & Android (API 26+)  
**Core Stack:** Flutter 3.24+ · Dart 3.5+ · Riverpod 2.x · GoRouter · Drift (SQLite3 WAL) · Dio  
**Default Locale:** Arabic (`ar`, RTL) with Secondary English (`en`, LTR)

---

## 1. Product Requirements Document (PRD) — MVP v1.0

### 1.1 Vision & Problem Statement
Small and medium enterprises (SMEs)—including retail shops, supermarkets, clothing stores, cafes, and multi-warehouse distributors—frequently operate in regions with intermittent internet connectivity, power fluctuations, and tight hardware budgets. Cloud-only POS/ERP tools halt cashier checkout during ISP outages and impose recurring per-terminal SaaS fees.

**BizFlow** is a local-first, offline-capable, multi-company and multi-branch business management system built natively in Flutter for Windows Desktop and Android. A business can run 100% offline indefinitely with zero mandatory cloud subscription, while retaining the option to activate encrypted Google Drive backups or connect to a self-hosted synchronization server when scaling across remote branches.

### 1.2 Target Personas & Platform Matrix

| Persona | Primary Device | Core Workflows in MVP v1.0 |
| :--- | :--- | :--- |
| **Company Owner / General Manager** | Windows Desktop | Company & branch setup, user/role administration, price lists, tax rules, consolidated P&L and inventory valuation, backup/restore management. |
| **Branch Manager / Accountant** | Windows Desktop | Purchase invoices, supplier ledger, customer credit limits, stock adjustments, inter-warehouse transfers, shift Z-report auditing. |
| **POS Cashier** | Windows Desktop / Android Tablet | Fast barcode/SKU checkout, split payments (Cash/Card/Credit), sales returns, shift open/close, cash drawer reconciliation, thermal receipt printing. |
| **Warehouse / Inventory Clerk** | Android Handheld / Barcode Terminal | Stock receiving against purchase orders, physical cycle count, shelf label check, inter-branch transfer dispatch/receipt. |

### 1.3 In-Scope Functional Modules (MVP v1.0)
1. **Multi-Company & Multi-Branch Foundation:**
   - Independent companies on the same workstation/device via isolated SQLite database files (`bizflow_<company_slug>.sqlite`) or strict `company_id` tenant scoping.
   - Multiple branches (`branches`) and physical storage locations (`warehouses`) per company.
2. **Catalog & Multi-Unit / Variant Inventory:**
   - Categories, brands, tax rates, and units of measure (base unit + barcode-mapped packaging units, e.g., Piece, Box of 12, Carton of 48).
   - Product variants (Size/Color for clothing stores) and batch/expiry tracking (optional flag for supermarkets/pharmacies).
3. **Offline-First Point of Sale (POS) & Shift Management:**
   - Cashier shift lifecycle: Open Shift (opening float) -> Sales / Returns / Cash In-Out -> Close Shift (blind cash count & Z-Report).
   - Sub-50ms barcode scan lookup via local SQLite indexes.
   - Hold/Park multiple active carts simultaneously.
4. **Purchasing, Suppliers & Accounts Payable:**
   - Supplier directory, Purchase Invoices, Purchase Returns, and supplier balance ledger.
5. **Customers & Accounts Receivable:**
   - Customer directory, credit limit enforcement (local branch snapshot), installment/balance receipts.
6. **Inventory Movements & Stock Control:**
   - Immutable `inventory_movements` ledger; cached `stock_balances` updated exclusively inside ACID SQLite transactions.
   - Stock Adjustments (damaged, expired, audit variance) and Two-Step Inter-Warehouse Stock Transfers (`DISPATCHED` -> `IN_TRANSIT` -> `RECEIVED`).
7. **Financial Treasury (Cashboxes & Bank Accounts):**
   - Local cash drawers, main safe, and bank accounts; expense categories; receipt and payment vouchers.
8. **Essential Operational Reporting:**
   - Daily Sales & Shift Z-Report, Low Stock & Reorder Alert, Inventory Valuation (Weighted Average Cost), Customer/Supplier Statement of Account.

### 1.4 Strictly Out-of-Scope for MVP v1.0 (Deferred to Post-MVP)
- Advanced Restaurant Workflows: Kitchen Display Systems (KDS), visual floor/table layout designer, course firing, recipe BOM ingredient auto-depletion.
- Manufacturing & Work Orders (multi-stage assembly BOMs).
- Full Double-Entry Chart of Accounts with automated GAAP/IFRS journal generation (MVP uses an operational sub-ledger for Cashboxes, AR, AP, and Inventory Valuation).
- Payroll, HR attendance biometrics, and e-commerce storefront integrations.

---

## 2. Proposed Clean Architecture Directory Structure (Flutter)

BizFlow enforces a **Feature-First Clean Architecture** with a shared `core/` kernel. Dependencies point strictly inward:
`Presentation (UI / Riverpod Notifiers) -> Domain (Entities / UseCases / Repository Interfaces) <- Data (Drift DAOs / Dio Sources / DTO Mappers / Repository Implementations)`.

```text
bizflow/
├── android/                                 # Android native runner (API 26+, USB/Bluetooth POS permissions)
├── windows/                                 # Windows C++ desktop runner (Win32 / single-instance mutex)
├── assets/
│   ├── fonts/                               # Cairo (Arabic) & PlusJakartaSans (Latin) & JetBrainsMono
│   └── translations/                        # ARB / JSON localization bundles (ar.json, en.json)
├── pubspec.yaml                             # Dart dependencies & asset declarations
├── analysis_options.yaml                    # Strict lints (flutter_lints + custom clean-arch rules)
├── lib/
│   ├── main.dart                            # App bootstrap, ProviderScope, uncaught error boundary
│   ├── app.dart                             # MaterialApp.router, Arabic RTL default, theme & locale wiring
│   ├── core/
│   │   ├── config/                          # App constants, build flavors, environment settings
│   │   ├── database/
│   │   │   ├── app_database.dart            # Central Drift @DriftDatabase definition & schema migrations
│   │   │   ├── connection/                  # NativeDatabase setup (WAL mode, busy_timeout, pragma foreign_keys)
│   │   │   ├── tables/                      # Shared Drift table declarations
│   │   │   └── daos/                        # Transactional Data Access Objects
│   │   ├── error/
│   │   │   ├── exceptions.dart              # Low-level Data/SQLite/Network exceptions
│   │   │   └── failures.dart                # Sealed Failure hierarchy (DatabaseFailure, ValidationFailure, etc.)
│   │   ├── network/
│   │   │   ├── dio_client.dart              # Dio factory with timeouts & TLS pinning options
│   │   │   └── interceptors/                # AuthTokenInterceptor, IdempotencyHeaderInterceptor, RetryInterceptor
│   │   ├── router/
│   │   │   ├── app_router.dart              # GoRouter configuration with Auth & Shift guards
│   │   │   └── route_names.dart             # Typed route constants
│   │   ├── security/
│   │   │   ├── password_hasher.dart         # Argon2id / PBKDF2-HMAC-SHA256 local password hashing
│   │   │   ├── encryption_service.dart      # AES-256-GCM file encryption for backups
│   │   │   └── permission_guard.dart        # RBAC permission evaluator
│   │   ├── sync/
│   │   │   ├── outbox_worker.dart           # Background idempotent sync queue processor
│   │   │   └── conflict_resolver.dart       # Deterministic conflict resolution policies
│   │   ├── theme/                           # Typography, RTL-aware spacing, high-contrast POS color tokens
│   │   ├── utils/                           # UUIDv7 generator, Money/Decimal helpers, Arabic numeral formatters
│   │   └── widgets/                         # Reusable atomic UI widgets (AdaptiveScaffold, PosNumPad, DataGrid)
│   └── features/
│       ├── auth_and_users/
│       │   ├── data/
│       │   │   ├── datasources/             # auth_local_datasource.dart
│       │   │   ├── models/                  # user_model.dart, role_model.dart
│       │   │   └── repositories/            # auth_repository_impl.dart
│       │   ├── domain/
│       │   │   ├── entities/                # user_entity.dart, role_permission_entity.dart
│       │   │   ├── repositories/            # i_auth_repository.dart
│       │   │   └── usecases/                # login_user.dart, switch_branch.dart, verify_supervisor_pin.dart
│       │   └── presentation/
│       │       ├── controllers/             # auth_controller.dart (Riverpod AsyncNotifier)
│       │       ├── screens/                 # login_screen.dart, user_management_screen.dart
│       │       └── widgets/                 # pin_override_dialog.dart
│       ├── company_and_branches/
│       │   ├── data/
│       │   ├── domain/
│       │   └── presentation/
│       ├── catalog_and_products/
│       │   ├── data/
│       │   ├── domain/
│       │   └── presentation/
│       ├── inventory_and_warehouses/
│       │   ├── data/
│       │   ├── domain/
│       │   └── presentation/
│       ├── pos_and_sales/
│       │   ├── data/
│       │   ├── domain/
│       │   └── presentation/
│       ├── purchasing_and_suppliers/
│       │   ├── data/
│       │   ├── domain/
│       │   └── presentation/
│       ├── customers_and_receivables/
│       │   ├── data/
│       │   ├── domain/
│       │   └── presentation/
│       ├── treasury_and_expenses/
│       │   ├── data/
│       │   ├── domain/
│       │   └── presentation/
│       ├── reports_and_analytics/
│       │   ├── data/
│       │   ├── domain/
│       │   └── presentation/
│       └── sync_and_backups/
│           ├── data/
│           ├── domain/
│           └── presentation/
└── test/
    ├── core/                                # Unit tests for encryption, UUIDv7, money math, sync engine
    ├── features/                            # Domain UseCase & Repository tests using in-memory Drift SQLite
    └── integration_test/                    # End-to-end POS checkout & backup recovery tests
```

---

## 3. Justified List of Dart Packages

| Package | Category | Architectural Justification |
| :--- | :--- | :--- |
| `flutter_riverpod` & `riverpod_annotation` | State Management & DI | Compile-safe reactive state management and dependency injection without `BuildContext` coupling. Enables clean separation between UI widgets and application controllers. |
| `go_router` | Navigation | Declarative URL/path-based routing with redirect guards (enforcing active Company, Branch, User Session, and Open Cashier Shift rules). |
| `drift` & `sqlite3_flutter_libs` | Local Persistence | Type-safe reactive SQLite wrapper supporting raw SQL, compile-time checked queries, ACID transactions, schema migrations, and native C SQLite3 performance on Windows & Android. |
| `dio` | Networking | Robust HTTP client for optional central branch synchronization, featuring interceptors for JWT auth, idempotency headers, and exponential backoff retries. |
| `fpdart` | Functional Error Handling | Provides `Either<Failure, T>` and `Option<T>` to enforce explicit error handling across Data and Domain boundaries without unchecked exceptions. |
| `freezed_annotation` & `json_annotation` | Value Equality & DTOs | Generates immutable Entities, sealed States/Failures, `copyWith`, and deterministic JSON serialization for sync payloads. |
| `cryptography` | Security & Encryption | Pure Dart + native-accelerated implementations of **Argon2id / PBKDF2** (password hashing) and **AES-256-GCM** (authenticated encryption for Google Drive backup archives). |
| `flutter_secure_storage` | Key Management | Stores local encryption keys, sync tokens, and Google OAuth refresh tokens inside Windows Credential Locker (`win32`) and Android Keystore. |
| `googleapis` & `googleapis_auth` | Cloud Backup (Optional) | Official Dart client for Google Drive v3 API (`drive.appdata` or dedicated folder) to upload/download encrypted `.bfbak` database snapshots. |
| `uuid` | Identifiers | Generates time-ordered **UUIDv7** primary keys so offline-created records sort chronologically and never collide across branches. |
| `decimal` | Financial Math | Arbitrary-precision decimal arithmetic to eliminate IEEE-754 floating-point rounding errors in tax, discount, and weighted-average cost calculations. |
| `intl` & `flutter_localizations` | Localization & RTL | Official Arabic (`ar`) RTL and English (`en`) LTR localization, currency formatting, and bidirectional text layout. |
| `pdf` & `printing` | Receipts & Reports | Generates ESC/POS-compatible 80mm/58mm thermal receipts and A4 PDF invoices/reports with embedded Arabic shaping fonts. |
| `path_provider` & `path` | File System | Resolves OS-appropriate application data directories (`%APPDATA%\BizFlow` on Windows, app-private storage on Android). |
| `build_runner`, `drift_dev`, `riverpod_generator`, `freezed`, `json_serializable`, `mocktail` | Dev / Test Tooling | Code generation and zero-codegen mocking (`mocktail`) for fast unit and database integration testing. |

---

## 4. Preliminary Relational Database Design (SQLite / Drift)

### 4.1 Global SQLite Pragma & Column Conventions
- **WAL Mode:** `PRAGMA journal_mode = WAL;` and `PRAGMA synchronous = NORMAL;` for high-concurrency reads during POS scanning and crash safety.
- **Foreign Keys:** `PRAGMA foreign_keys = ON;` enforced on every database connection open.
- **Monetary Values:** Stored as **INTEGER in minor currency units (halalas / cents / fils)** OR scaled integer `BIGINT` (`amount * 10000` for 4-decimal precision in unit costs) to guarantee exact SQL `SUM()` aggregation without float drift.
- **Primary Keys:** 36-character `TEXT` containing **UUIDv7** (timestamp-prefixed UUID) generated client-side.
- **Standard Audit & Sync Metadata Columns (present on all mutable business tables):**
  - `id TEXT PRIMARY KEY NOT NULL` (UUIDv7)
  - `company_id TEXT NOT NULL`
  - `branch_id TEXT` (nullable only on company-wide catalog tables; required on all operational/transactional tables)
  - `created_at INTEGER NOT NULL` (UTC Unix epoch milliseconds)
  - `updated_at INTEGER NOT NULL` (UTC Unix epoch milliseconds)
  - `deleted_at INTEGER` (Soft-delete timestamp; `NULL` = active)
  - `created_by_user_id TEXT`
  - `sync_version INTEGER NOT NULL DEFAULT 1` (Monotonically incremented on local mutation)
  - `sync_status TEXT NOT NULL DEFAULT 'LOCAL_ONLY'` (`LOCAL_ONLY`, `PENDING_SYNC`, `SYNCED`, `CONFLICT`)

### 4.2 Core Table Definitions (22 Normalised Tables)

1. **`companies`**: `id`, `code`, `name_ar`, `name_en`, `tax_number`, `base_currency`, `costing_method` (`WEIGHTED_AVG`), `is_active`, + audit columns.
2. **`branches`**: `id`, `company_id`, `code`, `name_ar`, `name_en`, `phone`, `address`, `is_main_branch`, `invoice_prefix`, + audit columns.
3. **`warehouses`**: `id`, `company_id`, `branch_id`, `code`, `name_ar`, `name_en`, `is_default_pos_warehouse`, + audit columns.
4. **`roles`** & **`role_permissions`**: Role definitions (`OWNER`, `BRANCH_MANAGER`, `CASHIER`, `WAREHOUSE_CLERK`) and granular permission keys (`pos.discount.override`, `inventory.adjust`, `reports.view_profit`).
5. **`users`**: `id`, `company_id`, `default_branch_id`, `role_id`, `username`, `full_name`, `password_hash`, `password_salt`, `pin_hash` (for fast supervisor POS override), `is_active`, `failed_login_attempts`, `locked_until`.
6. **`categories`** & **`units_of_measure`**: Hierarchical product categories and base/sub units.
7. **`products`**: `id`, `company_id`, `category_id`, `base_unit_id`, `sku`, `name_ar`, `name_en`, `track_inventory` (bool), `has_variants` (bool), `track_expiry` (bool), `reorder_level`, `tax_rate_bps` (basis points, e.g. 1500 = 15.00%).
8. **`product_variants`**: `id`, `company_id`, `product_id`, `sku_suffix`, `variant_name_ar`, `variant_name_en`, `attributes_json` (e.g., `{"size":"XL","color":"Navy"}`), `cost_price_scaled`, `sale_price_scaled`, `min_sale_price_scaled`.
9. **`product_barcodes`**: `id`, `company_id`, `product_id`, `variant_id`, `unit_id`, `conversion_factor` (e.g. 1 Box = 12 Pieces), `barcode` (indexed for instant POS scan), `unit_sale_price_scaled`.
10. **`stock_balances`**: Materialized current stock per `(company_id, warehouse_id, product_id, variant_id)` with `quantity_on_hand_scaled`, `reserved_quantity_scaled`, and `weighted_avg_cost_scaled`.
11. **`inventory_movements`**: Immutable append-only stock ledger recording every change (`SALE`, `SALE_RETURN`, `PURCHASE`, `PURCHASE_RETURN`, `ADJUSTMENT`, `TRANSFER_OUT`, `TRANSFER_IN`), `quantity_delta_scaled`, `unit_cost_scaled`, `reference_type`, `reference_id`, `performed_by_user_id`.
12. **`customers`** & **`suppliers`**: Contact details, tax IDs, `credit_limit_minor`, and cached `current_balance_minor`.
13. **`cashboxes`**: Branch cash drawers, safes, and bank accounts (`id`, `company_id`, `branch_id`, `name_ar`, `currency`, `current_balance_minor`).
14. **`pos_shifts`**: `id`, `company_id`, `branch_id`, `cashbox_id`, `user_id`, `opened_at`, `closed_at`, `opening_cash_minor`, `expected_closing_cash_minor`, `actual_closing_cash_minor`, `variance_minor`, `status` (`OPEN`, `CLOSED`).
15. **`sales_invoices`**: `id`, `company_id`, `branch_id`, `warehouse_id`, `pos_shift_id`, `customer_id`, `invoice_number` (branch-prefixed sequential, e.g. `BR01-2026-000142`), `invoice_type` (`SALE`, `RETURN`), `status` (`COMPLETED`, `VOIDED`), `subtotal_minor`, `discount_minor`, `tax_minor`, `total_minor`, `paid_minor`, `due_minor`, `idempotency_key`.
16. **`sales_invoice_lines`**: Line items linking `sales_invoice_id`, `product_id`, `variant_id`, `unit_id`, `conversion_factor`, `quantity_scaled`, `unit_price_minor`, `unit_cost_snapshot_scaled` (captures exact COGS at sale time), `discount_minor`, `tax_minor`, `line_total_minor`.
17. **`purchase_invoices`** & **`purchase_invoice_lines`**: Supplier bill headers and line items updating stock and weighted average cost.
18. **`stock_transfers`** & **`stock_transfer_lines`**: Inter-warehouse/inter-branch transfers with `status` (`DRAFT`, `IN_TRANSIT`, `RECEIVED`, `CANCELLED`).
19. **`financial_transactions`**: Immutable ledger of all cash/bank/credit movements (`SALE_RECEIPT`, `SUPPLIER_PAYMENT`, `CUSTOMER_RECEIPT`, `EXPENSE`, `SHIFT_DROP`).
20. **`sync_outbox`** & **`sync_state`**: Transactional outbox queue and per-branch sync watermarks.
21. **`audit_logs`**: Tamper-evident local log of sensitive actions (price overrides, voided invoices, stock adjustments, permission changes, backup restores).

---

## 5. Entity Relationship Overview

```text
[companies] 1 ──── * [branches] 1 ──── * [warehouses]
     │                    │                    │
     │                    ├── * [cashboxes]    ├── * [stock_balances]
     │                    └── * [pos_shifts]   └── * [inventory_movements] (Append-Only Ledger)
     │                               │                        ▲
     ├── * [users] * ── 1 [roles]    │                        │ (ACID Transaction)
     │                               ▼                        │
     ├── * [products] 1 ── * [product_variants] 1 ── * [sales_invoice_lines]
     │         │                     │                        │
     │         └────────── * [product_barcodes]               ▼
     │                                                 [sales_invoices]
     ├── * [customers] 1 ────────────────────────────── *     │
     └── * [suppliers] 1 ── * [purchase_invoices]             ├── * [financial_transactions]
```

**Critical Relational Invariants:**
1. **`inventory_movements` is the Source of Truth:** `stock_balances.quantity_on_hand_scaled` is a high-speed materialized cache that is ONLY mutated inside the same SQLite transaction that inserts a row into `inventory_movements`.
2. **Historical COGS Preservation:** `sales_invoice_lines.unit_cost_snapshot_scaled` freezes the product's weighted average cost at the exact moment of sale so historical profit reports never shift when future purchases change unit costs.
3. **Shift Integrity:** Every POS cash sale (`sales_invoices`) must reference an `OPEN` `pos_shifts.id` belonging to the active cashier and branch.

---

## 6. Company and Branch Data-Isolation Strategy

### 6.1 Multi-Company Isolation (Physical File Isolation + Tenant Key)
- **Primary Mechanism (Physical SQLite File Per Company):** Each company created on a device gets its own dedicated SQLite database file (`%APPDATA%/BizFlow/databases/company_<company_uuid>.sqlite`) plus its own encryption salt.
  - *Why:* Complete physical isolation prevents accidental cross-company joins, makes per-company Google Drive backup/restore trivial and self-contained, and allows an accountant managing 5 separate legal entities on one Windows PC to switch companies cleanly by swapping the active Riverpod `AppDatabase` provider instance.
- **Secondary Defense-in-Depth (`company_id` Column):** Every table still carries `company_id NOT NULL` validated by Drift DAO base queries so that if a multi-company consolidated cloud database is used later, zero schema changes are required.

### 6.2 Multi-Branch & Multi-Warehouse Isolation (Within a Company)
- **Company-Wide Master Data (Shared Across Branches):** `products`, `product_variants`, `product_barcodes`, `categories`, `units_of_measure`, `customers`, `suppliers`.
- **Branch-Scoped Operational Data (Strict Branch Ownership):** `warehouses`, `stock_balances`, `inventory_movements`, `pos_shifts`, `sales_invoices`, `purchase_invoices`, `cashboxes`, `financial_transactions`.
- **Disconnected Branch Autonomy Rule:**
  - A terminal is bound to an active `branch_id` and default `warehouse_id`.
  - When Branch A is offline, it can only sell from and mutate stock in Branch A's warehouses.
  - Branch A never assumes real-time visibility into Branch B's live inventory while disconnected; inter-branch stock queries display a clear `Last Synced At: <timestamp>` indicator.
  - Invoice numbering uses deterministic branch prefixes (`BR01-2026-000001` vs `BR02-2026-000001`) so offline invoice numbers never collide during central synchronization.

---

## 7. Offline-First Architecture Proposal

### 7.1 Local SQLite as the Primary System of Record
1. **Zero Network Dependency in UI & Domain Paths:** All Presentation controllers and Domain UseCases read and write exclusively against local Drift repositories. A network call is **never** placed inside the critical path of a POS sale, purchase entry, or stock adjustment.
2. **ACID Transactional Outbox Pattern:**
   Whenever a UseCase mutates business state (e.g., `CompletePosSaleUseCase`), a single `db.transaction(() async { ... })` atomically executes:
   - Step 1: Insert `sales_invoices` and `sales_invoice_lines`.
   - Step 2: Insert `inventory_movements` (`SALE`) and decrement `stock_balances`.
   - Step 3: Insert `financial_transactions` (`SALE_RECEIPT`) and increment `cashboxes.current_balance_minor`.
   - Step 4: Insert a serialized change event into `sync_outbox` with a unique `event_id` (UUIDv7) and `idempotency_key`.
   *If any step fails (e.g., power loss or constraint violation), SQLite rolls back all 4 steps automatically.*

---

## 8. Synchronization Architecture Proposal (Optional Multi-Branch Sync)

When a company operates a single branch, the Sync Engine remains dormant (`SyncMode.disabled`), consuming zero background resources. When multi-branch synchronization is enabled (`SyncMode.optionalCentralServer`):

### 8.1 Push / Pull Delta Protocol
- **Outbox Push (Client -> Central Server):**
  - A background worker (`OutboxWorker`) triggers when connectivity is available or on manual "Sync Now".
  - Reads `sync_outbox` rows ordered by `created_at ASC` in batches of 100.
  - Sends `POST /api/v1/sync/push` with `X-Idempotency-Key: <batch_id>`.
  - Each event carries `event_id`, `company_id`, `branch_id`, `entity_type`, `entity_id`, `operation` (`UPSERT` | `APPEND_LEDGER`), `payload_json`, and `hlc_timestamp` (Hybrid Logical Clock).
  - Server processes the batch idempotently (`INSERT ... ON CONFLICT (event_id) DO NOTHING`), applies ledger appends, and returns acknowledged `event_id`s.
  - Client marks acknowledged rows as `SYNCED` and prunes old synced outbox entries after 30 days.
- **Delta Pull (Central Server -> Client):**
  - Client sends `GET /api/v1/sync/pull?company_id=<id>&since_cursor=<last_server_seq>`.
  - Server returns ordered changes from other branches and headquarters (e.g., new products, price updates, incoming `IN_TRANSIT` stock transfers).
  - Client applies incoming changes inside a local Drift transaction and advances `sync_state.last_server_seq`.

### 8.2 Deterministic Conflict Resolution Matrix
Because BizFlow separates **Master Catalog Entities** from **Append-Only Operational Ledgers**, 95% of multi-branch write conflicts are eliminated by design:

| Data Category | Conflict Scenario | Resolution Strategy |
| :--- | :--- | :--- |
| **Sales, Purchases, Inventory Movements, Financial Transactions** | Two branches record sales/movements for the same product while offline. | **Append-Only Ledger Union (Zero Conflict):** Transactions are immutable facts with UUIDv7 keys and branch-prefixed invoice numbers. Both events are appended; warehouse stock balances are independent per `warehouse_id`. |
| **Inter-Branch Stock Transfers** | Branch A dispatches stock while Branch B is offline. | **Two-Phase State Machine:** Branch A deducts its own stock immediately (`TRANSFER_OUT`) and creates a transfer in `IN_TRANSIT`. Branch B's stock is only incremented (`TRANSFER_IN`) when Branch B explicitly accepts the transfer after syncing. |
| **Product Catalog & Prices** | Two managers edit a product's name or sale price offline. | **Field-Level Last-Write-Wins (LWW) via HLC + Audit Log:** Authority defaults to Headquarters / Owner role; colliding concurrent edits record the losing payload in `sync_conflicts_log` for manager review. |
| **Customer Credit Limit Exceeded Offline** | A customer buys on credit at Branch A and Branch B simultaneously while offline. | **Allow Local Checkout + Flag Exception:** Local sale succeeds so the cashier queue is never blocked; upon sync, if combined AR balance exceeds `credit_limit_minor`, the customer is auto-flagged `CREDIT_HOLD` and an alert is raised for the Branch Manager. |

---

## 9. Backup and Restore Strategy (Local + Optional Encrypted Google Drive)

### 9.1 Consistent Snapshot Creation
Never copy a live `.sqlite` file directly from the OS filesystem while WAL mode is active (risk of missing `-wal` frames or corrupt pages).
1. Execute `PRAGMA wal_checkpoint(TRUNCATE);` or preferably `VACUUM INTO '<temp_dir>/snapshot.sqlite';` via Drift. `VACUUM INTO` creates a guaranteed transactionally consistent, defragmented single-file SQLite database even while the app is open.
2. Compute the `SHA-256` checksum of `snapshot.sqlite`.
3. Create a `manifest.json` containing:
   - `backup_id`, `company_id`, `company_name`, `branch_id`, `schema_version`, `app_version`, `created_at_utc`, `sha256_checksum`, `record_counts` (invoices, products, movements).
4. Bundle `snapshot.sqlite` + `manifest.json` into a compressed archive, then encrypt using **AES-256-GCM**:
   - Key Derivation: Master Backup Passphrase -> **Argon2id** (or PBKDF2-HMAC-SHA256 with 210,000 iterations + 16-byte random salt) -> 256-bit key.
   - Output file format: `<unencrypted_header_json_len><header_json><12_byte_nonce><ciphertext><16_byte_gcm_auth_tag>` saved as `bizflow_<company_code>_<YYYYMMDD_HHMMSS>.bfbak`.

### 9.2 Local & Optional Google Drive Destinations
- **Local / External USB / Network Share Backup:** Works 100% offline. Automatic daily local rolling backup on shift close (retaining last 14 snapshots).
- **Optional Google Drive Cloud Backup:**
  - Uses OAuth 2.0 User Consent (`drive.file` scope — accesses only files created by BizFlow).
  - Uploads the encrypted `.bfbak` archive via resumable upload API.
  - **Architectural Rule Enforced:** Google Drive is strictly a cold/warm archive store for `.bfbak` snapshots—never used for live database queries or multi-branch synchronization.

### 9.3 Safe Atomic Restore Procedure
1. User selects a `.bfbak` file (from local disk or Google Drive list) and enters the Backup Passphrase.
2. App decrypts into a staging directory and verifies the **AES-GCM authentication tag** and **`SHA-256` checksum** against `manifest.json`.
3. App opens the staged SQLite file read-only and executes `PRAGMA integrity_check;` and verifies `schema_version <= current_app_schema_version`.
4. **Safety Pre-Restore Backup:** Before replacing the active database, BizFlow automatically creates an emergency backup of the current live database (`pre_restore_safety_<timestamp>.bfbak`).
5. App closes active Drift connections, atomically swaps the verified `.sqlite` file into the active database path, runs any pending forward Drift schema migrations, logs `BACKUP_RESTORED` in `audit_logs`, and reloads the application state.

---

## 10. Security and Authorization Plan

1. **Password & PIN Storage:**
   - Plaintext passwords or PINs are **never** stored in SQLite, shared preferences, or logs.
   - User passwords use **Argon2id** (memory-hard hashing) or **PBKDF2-HMAC-SHA256** (210,000 iterations) with a unique 16-byte cryptographic salt per user.
   - Cashier supervisor override PINs (6 digits) are hashed with a separate salt and rate-limited (5 failed attempts locks PIN override for 15 minutes and records a security event in `audit_logs`).
2. **Role-Based Access Control (RBAC) + Branch Scoping:**
   - Every Domain UseCase checks permissions via `PermissionGuard` before executing a transaction.
   - Built-in roles (`COMPANY_OWNER`, `BRANCH_MANAGER`, `ACCOUNTANT`, `CASHIER`, `WAREHOUSE_CLERK`) map to granular capabilities:
     - Cashiers cannot view cost prices (`cost_price_scaled`), profit margins, or other branches' sales.
     - Cashiers cannot apply discounts exceeding `max_discount_bps` or void a completed invoice without a Manager PIN override (`verify_supervisor_pin`).
3. **Immutable Audit Trail (`audit_logs`):**
   - Any destructive or sensitive action (voiding a sale, manual stock adjustment, price change below minimum price, changing user permissions, opening cash drawer without sale, restoring backup) writes an append-only record with `user_id`, `authorizer_user_id`, `before_json`, `after_json`, and timestamp.
4. **Local Secrets Protection:**
   - OAuth refresh tokens and optional sync server JWTs are stored exclusively in `flutter_secure_storage` (Windows DPAPI / Credential Manager & Android Hardware-backed Keystore).

---

## 11. Testing Strategy

1. **Domain & Financial Math Unit Tests (Target: 95%+ Coverage):**
   - Pure Dart tests for invoice totals, line-level + header-level discounts, VAT inclusive/exclusive calculations, multi-unit conversion factors, and Weighted Average Cost recalculation on purchase and return.
2. **Drift In-Memory SQLite Repository & Transaction Tests (Target: 90%+ Coverage):**
   - Uses `NativeDatabase.memory()` in `flutter test` to verify foreign keys, ACID rollback when an exception occurs mid-checkout, negative stock prevention rules, and migration scripts (`v1 -> v2`).
3. **Sync & Backup Determinism Tests:**
   - Simulates duplicate batch submission (`idempotency_key` replay) to prove stock and cash balances are never double-counted.
   - Simulates corrupt byte injection into a `.bfbak` file to verify AES-GCM tag rejection and safe abort before touching the live SQLite file.
4. **RTL & Responsive Widget Tests:**
   - Golden and widget tests rendered in both `Locale('ar')` (RTL) and `Locale('en')` (LTR) at Windows Desktop (`1366x768`, `1920x1080`) and Android (`800x1280` tablet, `390x844` handheld) viewports.

---

## 12. Implementation Risks and Mitigation Measures

| # | Risk Description | Severity | Mitigation Measure |
| :--- | :--- | :--- | :--- |
| **R1** | **Floating-Point Rounding Drift** causing 0.01 discrepancies in invoice totals or tax summaries. | High | Store all monetary values as integer minor units (`BIGINT`) and use the `decimal` package for intermediate division/percentage math. |
| **R2** | **SQLite Database Corruption** due to sudden power cut on a desktop POS without a UPS. | Critical | Enable `PRAGMA journal_mode = WAL;`, `PRAGMA synchronous = NORMAL;` (or `FULL` on POS commits), and trigger automatic local `.bfbak` snapshots on every shift close. |
| **R3** | **Stock Balance Desynchronization** between `stock_balances` and `inventory_movements`. | High | Prohibit direct `UPDATE stock_balances` outside `InventoryLedgerDao.recordMovement()`, which wraps both inserts/updates in a single SQLite transaction. |
| **R4** | **Duplicate Sales or Stock Deduction** during flaky mobile network retries when syncing. | High | Assign deterministic client-generated `UUIDv7` primary keys and `idempotency_key`s to every invoice and outbox event; server enforces `UNIQUE(idempotency_key)`. |
| **R5** | **Windows Multi-Instance File Locking** if a user double-clicks the BizFlow desktop shortcut twice. | Medium | Enforce a Windows named mutex (`BizFlow_SingleInstance_Mutex`) in the runner so a second launch focuses the existing window instead of opening a second write connection. |
| **R6** | **Arabic Thermal Receipt Font Rendering Issues** (disconnected Arabic letters on ESC/POS printers). | Medium | Render receipt into a high-DPI monochrome raster image using Flutter's native HarfBuzz text shaper (`printing` / `pdf`) before sending raster bytes to thermal printers, ensuring 100% accurate Arabic ligatures on any printer model. |

---

## 13. Sprint-by-Sprint Implementation Plan & Acceptance Criteria

### Sprint 0: Architecture, Database Blueprint & Project Skeleton *(Current Sprint)*
- **Scope:** PRD, Clean Architecture structure, package selection, relational SQLite schema, data isolation, offline/sync/backup architecture, security plan, and Sprint roadmap.
- **Acceptance Criteria:** Architecture documentation reviewed and all pending architectural decisions signed off by stakeholder before Sprint 1 coding begins.

### Sprint 1: Core Kernel, Drift Database Engine, Multi-Company/Branch Setup & Auth/RBAC
- **Scope:**
  - Initialize Flutter Windows + Android project, localization (`ar` RTL default + `en` LTR), adaptive theme, and GoRouter guards.
  - Implement Drift database tables, WAL pragma setup, UUIDv7 utilities, and physical company DB switcher.
  - Implement First-Run Onboarding Wizard (Create Company -> Create Main Branch -> Create Main Warehouse -> Create Owner Account with Argon2id/PBKDF2 password hash).
  - Implement Login screen, User/Role management, and Manager PIN verification dialog.
- **Acceptance Criteria:**
  1. User can create two separate companies and switch between them with zero data leakage.
  2. Passwords and PINs are verified hashed in SQLite (`SELECT password_hash FROM users` shows salted hash).
  3. App defaults to Arabic RTL and switches dynamically to English LTR without restart.
  4. All unit tests for `PasswordHasher`, `PermissionGuard`, and Drift company isolation pass.

### Sprint 2: Master Catalog, Multi-Unit Barcodes & Opening Inventory Ledger
- **Scope:**
  - Categories, Units of Measure, Products, Product Variants (Size/Color), and Multi-Unit Barcodes (e.g., Piece vs Box of 12).
  - Transactional `InventoryLedgerDao`: Opening stock entry, Stock Adjustment (damage/audit), and current Stock Balances grid with search and barcode filtering.
- **Acceptance Criteria:**
  1. Scanning a box barcode resolves to the parent product with `conversion_factor = 12`.
  2. Every stock adjustment atomically inserts an `inventory_movements` row and updates `stock_balances`.
  3. Attempting a simulated failure mid-transaction leaves `stock_balances` unchanged.

### Sprint 3: Purchasing, Suppliers, Weighted Average Costing & Inter-Warehouse Transfers
- **Scope:**
  - Supplier CRUD and supplier account statement.
  - Purchase Invoice & Purchase Return workflows (updating stock and recalculating Weighted Average Cost).
  - Two-step Inter-Warehouse Stock Transfers (`DISPATCHED` -> `IN_TRANSIT` -> `RECEIVED`).
- **Acceptance Criteria:**
  1. Purchasing 10 units at 10.00 and 10 units at 20.00 updates `weighted_avg_cost_scaled` to exactly 15.0000.
  2. Dispatching a transfer deducts stock from Source Warehouse immediately and only increments Destination Warehouse upon explicit receipt.

### Sprint 4: Offline-First Point of Sale (POS), Shifts, Customers & Treasury
- **Scope:**
  - Cashier Shift lifecycle (`OPEN` with opening float -> `CLOSE` with blind cash count & Z-report variance).
  - High-speed POS Checkout UI (Windows keyboard shortcuts F1–F12 + Android touch/camera/HID barcode mode).
  - Hold/Recall carts, split payments (Cash / Card / Customer Credit), Sales Returns, and 80mm Arabic/English thermal receipt generation.
  - Customer directory, credit limit checks, and Cashbox/Expense vouchers.
- **Acceptance Criteria:**
  1. Barcode scan to cart addition completes in `< 50ms` with 50,000 products in SQLite.
  2. Disconnecting Wi-Fi/Ethernet mid-shift has zero impact on checkout speed or receipt printing.
  3. Voiding a line or applying an excess discount prompts for a Manager PIN and logs an entry in `audit_logs`.

### Sprint 5: Operational Reports, Encrypted Backups (Local + Google Drive) & Sync Outbox
- **Scope:**
  - Reports: Daily Sales & Shift Z-Report, Inventory Valuation, Low-Stock Alerts, Customer/Supplier Statements, Cashbox Ledger.
  - Encrypted Backup & Restore engine (`VACUUM INTO` + `AES-256-GCM` `.bfbak` local file export/import + optional Google Drive upload/download).
  - Transactional `sync_outbox` worker, Dio idempotency interceptors, and delta pull client.
- **Acceptance Criteria:**
  1. Exporting a backup creates an encrypted `.bfbak` file that fails decryption if 1 byte of ciphertext is modified.
  2. Restoring a `.bfbak` file creates an automatic pre-restore safety snapshot and restores all records accurately.
  3. Replaying the same `sync_outbox` batch 3 times against the mock sync endpoint produces zero duplicate invoices or stock deductions.

---

## 14. Architectural Decisions Requiring Approval Before Sprint 1

Please review and approve (or request adjustments to) the following **7 key architectural decisions** before we proceed to Sprint 1 implementation:

1. **ADR-01 — Physical Database Isolation Per Company:**
   - *Proposal:* Store each Company in its own isolated SQLite file (`company_<uuid>.sqlite`) while also retaining `company_id` on every table.
   - *Confirm:* Do you approve physical file-per-company isolation as the default for local multi-company operation?
2. **ADR-02 — Monetary & Quantity Precision Representation:**
   - *Proposal:* Store currency amounts as 64-bit integers (`minor units` / cents / halalas) and unit costs/quantities scaled by `10,000` (4 decimal places) to prevent floating-point rounding bugs.
   - *Confirm:* Is 4-decimal precision (`0.0001`) sufficient for all unit costs and fractional weights/quantities in MVP v1.0?
3. **ADR-03 — Negative Stock Policy at POS Checkout:**
   - *Proposal:* Make `"Allow Negative Stock on POS Sale"` a configurable setting per Company/Branch (defaulting to **Warn Cashier & Allow** so physical checkout isn't blocked when a purchase invoice hasn't been entered yet, with an option for **Strict Block**).
   - *Confirm:* Do you approve this configurable policy (Warn & Allow by default vs Strict Block)?
4. **ADR-04 — Inventory Costing Method for MVP v1.0:**
   - *Proposal:* Standardize MVP v1.0 on **Perpetual Weighted Average Cost (WAC)** per warehouse, deferring FIFO batch-layer costing to v1.1.
   - *Confirm:* Do you approve Weighted Average Cost as the sole costing method for MVP v1.0?
5. **ADR-05 — Inter-Branch Stock Transfer Workflow:**
   - *Proposal:* Enforce a mandatory **Two-Step Transfer** (`DISPATCHED / IN_TRANSIT` at sending branch -> `RECEIVED` at receiving branch) rather than instant single-click cross-branch deduction.
   - *Confirm:* Do you approve the two-step transfer state machine?
6. **ADR-06 — Backup Encryption & Passphrase Recovery Policy:**
   - *Proposal:* Encrypt all `.bfbak` backups with **AES-256-GCM** using a user-supplied Backup Passphrase derived via Argon2id/PBKDF2 (zero-knowledge: if the owner loses the passphrase, the encrypted Google Drive backup cannot be decrypted without it).
   - *Confirm:* Do you approve strict zero-knowledge passphrase encryption for backups?
7. **ADR-07 — State Management Standardization (Riverpod 2.x):**
   - *Proposal:* Per your project technology requirements, standardize exclusively on **Riverpod (`flutter_riverpod` + `AsyncNotifier`)** across all Presentation controllers and dependency injection providers.
   - *Confirm:* Do you approve proceeding to Sprint 1 with this exact package and folder blueprint?
