# BizFlow ERP & POS — Running, Testing, Building & Recovery Guide (Release Candidate v1.0.0)

This guide covers building, running, testing, deploying, and recovering the **BizFlow** offline-first multi-company, multi-branch ERP & POS system across **Windows Desktop**, **Android**, and the **Central Synchronization Backend**.

---

## 1. Prerequisites

### Client (Flutter Desktop & Android)
- **Flutter SDK**: `>= 3.22.0` (Dart `>= 3.4.0 < 4.0.0`)
- **Windows Desktop Target**:
  - Windows 10 or Windows 11 (64-bit)
  - Visual Studio 2022 with **"Desktop development with C++"** workload
- **Android Target**:
  - Android Studio / Android SDK (compileSdkVersion 34, minSdkVersion 24)
  - JDK 17

### Central Sync Server (Optional for Multi-Branch Synchronization)
- **Python**: `>= 3.10`
- **Database**: PostgreSQL 14+ (production) or SQLite WAL (local testing/single-node evaluation)
- **TLS Reverse Proxy**: Nginx / Caddy / Traefik configured with HTTPS certificates

---

## 2. Running Automated Tests

### A. Central Backend & SQLite Stress/Validation Tests (Python)
From the repository root:
```bash
python3 -m unittest discover -s backend/tests -v
```
This runs:
- `test_sprint10_backend_sync.py` (8 multi-branch synchronization, RBAC, device revocation, conflict, and idempotency tests)
- `test_sprint11_mvp_validation_and_stress.py` (3 release-candidate validation tests: repository-wide secret scan, schema v9 immutability trigger/restore verification, and realistic 1,000-product / 2,500-sale dataset performance & 200-op batch sync stress test)

### B. Flutter Client Unit & Integration Tests (Dart)
On a machine with the Flutter SDK installed:
```bash
flutter pub get
flutter test
```
This executes all client test suites (`sprint1` through `sprint11_mvp_release_candidate_test.dart`).

---

## 3. Release Build Commands

### A. Windows Desktop Release Build
Run on a Windows 10/11 build host with Visual Studio C++ tools installed:
```powershell
flutter config --enable-windows-desktop
flutter pub get
flutter build windows --release
```
- **Output Directory**: `build\windows\x64\runner\Release\`
- Contains `bizflow_erp.exe`, `flutter_windows.dll`, `sqlite3.dll`, and bundled assets (`assets/locales/`, fonts).

### B. Android APK Release Build
Run on any host with the Android SDK and JDK 17 configured:
```bash
flutter pub get
flutter build apk --release --split-per-abi
```
Or for a universal fat APK:
```bash
flutter build apk --release
```
- **Output Directory**: `build/app/outputs/flutter-apk/app-release.apk`

---

## 4. Installation Instructions

### A. Installing on Windows POS / Back-Office Terminals
1. Copy the entire contents of `build\windows\x64\runner\Release\` to `C:\Program Files\BizFlowERP\`.
2. Ensure the Windows user account running BizFlow has read/write access to `%APPDATA%\com.bizflow\bizflow_erp\` (where the SQLite WAL database `bizflow_core.sqlite` and local backups are stored).
3. Launch `bizflow_erp.exe`. On first launch, the First-Run Setup Wizard initializes the company, main branch, primary warehouse, and `SUPER_ADMIN` user completely offline.

### B. Installing on Android Tablets / Handheld POS Devices
1. Transfer the signed `app-release.apk` to the Android device (Android 7.0 / API 24 or higher).
2. Install the APK.
3. Launch **BizFlow ERP (بيز فلو)**. The SQLite database is automatically initialized inside the app's private document directory.

### C. Deploying the Central Synchronization Server (Multi-Branch Mode)
1. Copy `backend/.env.example` to `backend/.env` and set production values:
   - `BIZFLOW_DATABASE_URL=postgresql://bizflow_user:STRONG_PASSWORD@db-host:5432/bizflow_central`
   - `BIZFLOW_SECRET_KEY=<64-char-random-hex-secret>`
   - `BIZFLOW_REQUIRE_HTTPS=true`
2. Install backend dependencies and start Uvicorn behind an HTTPS reverse proxy:
   ```bash
   cd backend
   pip install -r requirements.txt
   uvicorn app.main:app --host 127.0.0.1 --port 8080 --proxy-headers
   ```
3. In the BizFlow Flutter client (`الإعدادات -> المزامنة السحابية والربط بين الفروع`), register each branch terminal using the Central Server HTTPS URL and administrator credentials.

---

## 5. Backup and Disaster Recovery Instructions

### A. Creating a Consistent Local or Encrypted Backup
1. Navigate to **الإعدادات (Settings) -> النسخ الاحتياطي والاستعادة (Backup & Restore)**.
2. Optional: Enter an encryption passphrase (uses PBKDF2-HMAC-SHA256 with 60,000 iterations + AES-256-GCM authenticated encryption).
   - **CRITICAL WARNING**: Encryption passphrases are never stored in the database or uploaded to Google Drive. Store your passphrase in a company password vault.
3. Click **إنشاء نسخة احتياطية الآن (Create Backup Now)**.
   - BizFlow executes `VACUUM INTO` to snapshot the live SQLite WAL database without locking concurrent POS operations, computes the SHA-256 checksum, and writes a `.bzbkp` manifest bundle (or `.bzbkp.enc` if encrypted).

### B. Optional Google Drive Offsite Upload
1. Configure `BIZFLOW_GOOGLE_OAUTH_CLIENT_ID` via `--dart-define` at build time.
2. Connect a Google account in the Backup screen (`drive.file` scope only) and click the cloud upload icon next to any verified local backup.
3. BizFlow verifies the remote file's size and MD5/SHA-256 metadata before marking the upload `UPLOADED`.

### C. Restoring from a Backup (Disaster Recovery)
1. Open **الإعدادات -> النسخ الاحتياطي والاستعادة**.
2. Select a local backup from the history list (or download a backup from Google Drive first).
3. Click **استعادة (Restore)**.
4. If the backup is encrypted (`.bzbkp.enc`), enter the decryption passphrase.
5. Type the mandatory confirmation phrase **`أؤكد استعادة البيانات`** to confirm replacing active local data.
6. **What happens automatically during restore**:
   - BizFlow validates the backup bundle's SHA-256 digest and runs `PRAGMA integrity_check` and `PRAGMA foreign_key_check` on the staged SQLite file before touching your live database.
   - BizFlow creates an automatic **Pre-Restore Safety Snapshot** (`PRE_RESTORE_SAFETY`) of your current live database.
   - Inside an atomic SQLite transaction, BizFlow temporarily suspends immutability triggers, replaces all domain and sync records cleanly, re-installs all 11 financial/audit immutability triggers, and records an `AUDIT_LOG` entry (`BACKUP_RESTORE_COMPLETED`).
   - If any step fails, the transaction rolls back immediately and the live database remains untouched.
