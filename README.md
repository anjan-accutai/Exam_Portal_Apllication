# Accutai Exam Portal

A serverless, cross-platform **Flutter** application for **Android (`.apk`)**, **Windows Desktop (`.exe` / `Setup.exe`)**, and **Web**, backed directly by **Supabase PostgreSQL** (no separate backend server required).

**Current Version:** `2.0.4` (`2.0.4+6` in `app/pubspec.yaml`)  
**Repository:** https://github.com/anjan-accutai/Exam_Portal_Apllication

---

## Key Features
- **Single Full-Screen Responsive UI (`app/lib/`):** Expands edge-to-edge across Android phones, tablets, browsers, and desktop screens (and launches maximized automatically on Windows).
- **Student Portal:**
  - Sign in with **Student ID (`1050xxxxxx`)** and **Password** (your 8-digit DOB `DDMMYYYY` with no spaces, `/`, or `.`, masked as a password field; Admin student registration enters DOB via `DD/MM/YYYY` with automatic `/`).
  - Switch between **1. Exams** and **2. Previous Results**.
  - Tab-switch / focus-loss violation tracking with automatic submission when limits are reached or time expires.
  - Downloadable Student Result PDFs.
- **Admin Portal:**
  - Passcode-protected admin login (`Results`, `Students`, `Exams`, `Question Bank`, `Log out`), with full-width DataTables on desktop screens and responsive cards on mobile.
  - Student registration and exam configuration restricted to **Class 5 – Class 12** and **ICSE / CBSE** boards, strict **10-digit numeric-only** Phone Number validation, live student search by name, ID, phone, or email, and clickable **Studying / Left Institute** status toggles.
  - **Strict board isolation & multi-exam assignment:** Configure one or more exams per **Class + Board** and assign multiple exams simultaneously to a student (selecting or narrowing down to a student automatically switches Class & Board to match); ICSE students can only be assigned ICSE exams/questions and CBSE students only CBSE exams/questions (enforced in both UI and PostgreSQL RPCs).
  - **JSON Default Result Storage & Full Set Deletion:** Submitted exam results (metadata, scores, and full question/answer breakdowns) are stored as JSON in `exam_attempts.result_json` (`JSONB`) upon completion, and temporary `answers` rows are pruned. Deleting an exam set or clearing the Question Bank permanently deletes all targeted questions from `questions` while keeping student results and PDF downloads intact.
  - **Native PDF, Excel, & CSV:** Generates Student Result PDFs, Admin Exam Paper & Answer Key PDFs (from stored `result_json`), 10-column `.xlsx` Question Bank templates/uploads (`Class`, `Board`, `Chapter`, `Sub Topic`, `Question`, `Option A-D`, `Correct Answer`) with strict per-row validation and rejection reporting, and filtered CSV exports directly in Dart (with browser downloads on Web).
- **Server-Side Security (Supabase RLS + RPCs):** Direct anonymous table access is blocked by Row Level Security; all operations run through validated PostgreSQL RPC functions (`supabase/02_rpc_functions.sql`). Correct answers are never sent to the student app before or after the exam.

---

## Downloads

Download prebuilt releases from the [GitHub Releases](https://github.com/anjan-accutai/Exam_Portal_Apllication/releases) page (when attached to a release), or build them locally into `dist/` and `app/build/web/` (ignored by Git):

| Platform | File | Notes |
| --- | --- | --- |
| Android | `AccutaiExamPortal.apk` | Sideload on Android devices (enable *Install unknown apps* if prompted). |
| Windows (Installer) | `AccutaiExamPortal_Setup.exe` | Single-file Windows setup installer. |
| Windows (Portable) | `AccutaiExamPortal-Windows-Portable.zip` | Extract all files and launch `accutai_exam_portal.exe` (no install required). |
| Web | `app/build/web/` | Static bundle ready for Vercel, Netlify, Cloudflare Pages, or Firebase Hosting. |

---

## Project Structure

```text
.
├── .github/workflows/build.yml        # GitHub Actions CI for Android APK & Windows EXE
├── app/                               # Flutter cross-platform application
│   ├── assets/                        # App icon & branding assets
│   ├── lib/
│   │   ├── config/supabase_config.dart # Public Supabase URL & publishable key defaults
│   │   ├── screens/admin/             # Admin login, dashboard, exams, questions, students
│   │   ├── screens/student/           # Student login, guidelines, exam, pending, results
│   │   ├── services/                  # Supabase RPC client, PDF, Excel, CSV, file saver
│   │   ├── theme/                     # App theme
│   │   ├── utils/                     # Formatting helpers
│   │   └── widgets/                   # Shared UI & responsive shell
│   ├── packaging/                     # Windows icon & Inno Setup script
│   ├── test/                          # Widget tests
│   └── pubspec.yaml                   # Dependencies & app version
├── scripts/
│   └── setup_and_build_local.ps1      # Automated Windows toolchain setup & build script
├── supabase/
│   ├── 01_schema_and_rls.sql          # Tables, private schema, indexes & strict RLS
│   ├── 02_rpc_functions.sql           # Validated PostgreSQL RPC functions
│   └── migrate_sqlite_to_supabase.py  # Optional one-time SQLite → Supabase migration
├── .env.example                       # Environment variable template (no real secrets)
└── README.md
```

---

## Step 1: Set Up Supabase Database (One-Time)

1. Open your Supabase project Dashboard → **SQL Editor**.
2. Paste and run **`supabase/01_schema_and_rls.sql`**.
3. Open a new query tab, paste and run **`supabase/02_rpc_functions.sql`**.
4. **Security Step:** Immediately change the initial admin passcode (`admin123`) seeded by `supabase/01_schema_and_rls.sql` via Supabase **SQL Editor** (`private_portal.portal_settings` or the `admin_update_passcode` RPC).
5. *(Optional — Migrate existing data from a legacy SQLite database)*:
   ```powershell
   pip install "psycopg[binary]"
   python supabase/migrate_sqlite_to_supabase.py --pg-url "YOUR_SUPABASE_SESSION_POOLER_URI"
   ```

---

## Step 2: Clone & Build

```powershell
git clone https://github.com/anjan-accutai/Exam_Portal_Apllication.git
cd Exam_Portal_Apllication
```

### Option A: Cloud Build via GitHub Actions (No Local SDKs Required)
1. Open the **Actions** tab on GitHub → select **Build APK and Windows EXE** → click **Run workflow**.
2. Download the built artifacts:
   - `AccutaiExamPortal-Android-APK` (`app-release.apk`)
   - `AccutaiExamPortal-Windows-Setup` (`AccutaiExamPortal_Setup.exe`)
   - `AccutaiExamPortal-Windows-Portable`

### Option B: Automated Local Setup & Build on Windows
Run PowerShell **as Administrator**:
```powershell
Set-ExecutionPolicy -Scope Process Bypass
.\scripts\setup_and_build_local.ps1
```
This installs missing build tools (JDK 17, Visual Studio 2022 C++ Build Tools, Android Studio, Inno Setup, Flutter), generates runner folders and icons, builds the Android APK and Windows EXE, and packages `app\dist\AccutaiExamPortal_Setup.exe`.

### Option C: Manual Local Build
**Prerequisites:**
- **Flutter SDK** added to `PATH`.
- **For Windows `.exe`:** Visual Studio 2022 (or Build Tools) with **"Desktop development with C++"**, **Inno Setup 6+** (for `Setup.exe`), and Windows **Developer Mode** enabled.
- **For Android `.apk`:** Android Studio / Android SDK + JDK 17 (`JAVA_HOME` & `ANDROID_HOME`), then run:
  ```powershell
  flutter doctor --android-licenses
  flutter doctor -v
  ```

Platform runner folders (`app/android/`, `app/windows/`, `app/web/`) are gitignored and generated fresh with:
```powershell
cd app
flutter create . --platforms=android,windows,web --project-name accutai_exam_portal
flutter pub get
dart run flutter_launcher_icons
```

- **Build Android `.apk`:**
  ```powershell
  flutter build apk --release
  ```
  Output: `app/build/app/outputs/flutter-apk/app-release.apk`

- **Build Windows `.exe` & Installer:**
  ```powershell
  flutter build windows --release
  ```
  Compile `app/packaging/windows_installer.iss` with Inno Setup (`ISCC.exe`) → `app/dist/AccutaiExamPortal_Setup.exe`.

- **Build & Preview Web:**
  ```powershell
  flutter build web --release
  python -m http.server 8080 -d "build/web"
  ```
  Open `http://localhost:8080`, or deploy `app/build/web/` to any static host.

- **Analyze & Run Tests:**
  ```powershell
  flutter analyze --no-fatal-infos
  flutter test
  ```

---

## Configuration & Security

- Copy `.env.example` to `.env` if you store local configuration (`.env` is gitignored).
- Only the **public** Supabase Project URL and Publishable Key are used in the client app (`app/lib/config/supabase_config.dart`). **Never** commit or embed a `service_role` key or database password in client code.
- Override defaults at build time with:
  ```powershell
  flutter build apk --release --dart-define=SUPABASE_URL=https://YOUR_REF.supabase.co --dart-define=SUPABASE_ANON_KEY=YOUR_PUBLISHABLE_KEY
  ```
