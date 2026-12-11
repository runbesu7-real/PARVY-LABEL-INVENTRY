# Parvy Pharma - RDA (Rate Difference Adjustment) & Label Inventory App

## About

**Parvy Pharma RDA** (`v1.0.0+1`) is a Flutter mobile and web application with a Python/Gemini AI backend (**Sai**) built for **Parvy Pharma** to manage label inventory, record Rate Difference Adjustments (RDA) and deductions, and sync entries directly to Google Sheets with real-time catalog search and offline caching.

---

## 📱 Release APK (`v1.0.0+1`)

The compiled Android release APK is included in this repository:

- **File**: `Parvy-Pharma-RDA.apk` (also output at `build\app\outputs\flutter-apk\app-release.apk`)
- **Version**: `1.0.0+1`
- **File size**: ~53.8 MB
- **Package name**: `com.parvypharma.rda.rda_app`
- **App Name**: `Parvy Pharma`
- **App Icon**: Parvy brand logo ("QUALITY THROUGH EXCELLENCE")

### How to Install on Android
1. Download `Parvy-Pharma-RDA.apk` from this repository (or transfer it to your Android device).
2. Tap the `.apk` file on your phone.
3. If prompted, allow "Install from unknown sources" or "Install unknown apps".
4. Tap **Install** and open **Parvy Pharma**.

---

## ✨ Features

- **Custom Parvy Branding**: Official Parvy logo launcher icons, in-app headers, and snappy 800ms startup animation.
- **Smart Google Sheet Integration**:
  - Connects to Google Sheets via Google Apps Script Web App API (`doGet` / `doPost`).
  - Auto-verifies sheet connectivity and displays active spreadsheet name.
- **Deduction Recording**:
  - 101 Parvy pharmaceutical products preloaded with instant search and filtering.
  - Bill No, Bill Date, Invoice Value, Deduction Type, Rate Difference, Deduction Amount, Party/Party Code, and remarks.
- **Sai AI Assistant**:
  - Unified conversational AI assistant behaving naturally like ChatGPT.
  - Multi-turn context understanding with operational transaction memory.
  - 3-Layer Memory: Conversation memory (sliding window), Persistent memory (user preferences in SQLite/SharedPreferences), and Operational memory (pending deductions).
  - Multimodal inputs: natural text, image attachment/camera capture, and voice messages.
  - Strict Google Apps Script permissions: Read-only inventory/analysis access, write access strictly confined to `Batch Deduction Log` with lock protection and idempotency keys.
  - Terminal interactive CLI (`cli.py`) for live interaction and memory inspection.
- **Smooth Telegram-Style Fluid UI**:
  - Smooth page transitions and snappy micro-interactions.
  - Cached offline draft entries and instant submission feedback.
- **Multi-Platform**: Compiles to Android APK and Web.

---

## 🤖 Sai Conversational AI Assistant

Sai replaces all legacy multi-agent pipelines with a single unified, natural conversational copilot.

### Running Sai in Terminal
```powershell
# Interactive CLI
.venv\Scripts\python.exe cli.py

# Available commands in CLI:
# /memory       - List saved user preferences
# /remember k=v - Store a user preference
# /forget k     - Delete a saved preference
# /clear        - Start a fresh conversation
# /exit         - Exit CLI
```

### Running Test Suites
```powershell
# Run the 12-test comprehensive suite covering inventory, security, and deduction workflows:
.venv\Scripts\python.exe -m unittest tests/test_sai_unified_assistant.py

# Run memory and sliding window test suite:
.venv\Scripts\python.exe -m unittest tests/test_memory.py

# Run Flutter static analysis (zero errors/warnings/lints):
flutter analyze lib
```

---

## 🚀 How to Preview or Deploy the Build
1. Local Preview
To serve and test the static production files locally:
```powershell
# Using Python:
python -m http.server 8080 -d build/web
# Or using Node:
npx serve build/web
```
2. Web Hosting / Deployment
The entire contents of `build/web/` are static assets ready for deployment to Firebase Hosting, Cloudflare Pages, Vercel, or any static web server.