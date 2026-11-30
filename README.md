# Edged (Flutter & Dart — Android & iOS)

A 1:1 Flutter/Dart port of **Edged** from `edge.ai` — your private, offline on-device AI assistant.

## Features Implemented
- **Phone Biometric / Device PIN App Lock** (`local_auth` via `USE_BIOMETRIC`, enabled by default when a screen lock is configured) + optional local **Profile** (`Name`, `Phone`, `Email` in Settings via `flutter_secure_storage`).
- **7 On-Device Model Tiers** (Lite / Standard / Pro) with HuggingFace GGUF + `mmproj` downloads, device-aware **Best for Device** recommendation, pause/resume, auto-resume on foreground return, disk-full detection, `prompter_model_meta.json`, and 99%-size orphan self-healing.
- **5-Tab Adaptive Navigation**: `Chats`, `Knowledge`, `Scan`, `Agents`, and `Settings` (with adaptive `NavigationRail` on tablets `>= 700dp` and `/proactive` accessible from the Chats AppBar bell icon).
- **AI Chat + Hands-Free Offline Voice**: SQLite persistence (`edge_chat.db` v4), real-time chat search, dismissible **Undo** swipe-to-delete, markdown & copyable code-block rendering, smart auto-scroll, conditional **Continue** button on max-token truncation, live `t/s` speed indicator, local profile personalization, safe `2.2 chars/token` context guard, on-device English Speech-to-Text (`speech_to_text`), sentence-buffered Text-to-Speech (`flutter_tts`), optional **Hands-Free Voice Loop**, and real-time barge-in stop.
- **Offline Knowledge Base (True BM25 RAG + Inline Multi-Turn Q&A)**: Multi-document `.txt`, `.md`, `.docx`, and `.pdf` indexing (up to 10 MB, parsed in a background `Isolate` with batched SQLite inserts), Okapi BM25 IDF retrieval with plural normalization, relevance cutoff + overview-query fallback, tappable `[filename §chunk]` excerpt sheets, and inline multi-turn follow-up Q&A right in the Knowledge window.
- **5-Script Offline Scan & Image OCR**: Camera & gallery capture powered by on-device ML Kit OCR across **Latin, Devanagari, Chinese, Japanese, and Korean** (`google_mlkit_text_recognition`) for any photo, visiting card, document, note, screenshot, or receipt—with inline multi-turn follow-up Q&A and **Run Agent on Scan / Send to Agent**.
- **Proactive Local Assistant (`/proactive`)**: On-device Daily Briefing generator (`OVERVIEW`, `HIGHLIGHTS`, `NEXT ACTIONS`), scheduled offline reminders with custom **Pick Date & Time** (cancelling scheduled tasks on completion), and 24-hour background briefings (`workmanager` + `flutter_local_notifications`).
- **Unified Agents + A2A Chaining + Smart Auto-Router**: 11 focused predefined Agents (**Scheduled Email**, **Scheduled WhatsApp**, **Card to Email**, **Calendar Event**, **Save Contact**, **Action & Reminder**, **Daily Briefing**, **Code Explainer** with photo OCR, **Summarizer**, **Translator**, **Writing & Grammar**), **Hybrid Smart Auto-Router** with voice quick capture, optional **Attach Knowledge Base (RAG)** toggle, recent run history, custom Agent builder (`CustomAgentEntity`), and multi-step A2A handoffs.
- **Offline JSON Backup & Restore**: Export via Android's native **Save As** (`ACTION_CREATE_DOCUMENT`) and restore all 9 SQLite user tables + local profile with schema & column validation (`BackupService`).
- **Android & iOS Native Channels** (`com.edgedai.app/device` for RAM/storage probing, notification permissions, `ACTION_OPEN_DOCUMENT` / `ACTION_CREATE_DOCUMENT`, and zero-permission `ACTION_INSERT` Calendar & Contact intents). `android:allowBackup="false"` keeps local data off cloud backups.

## Getting Started

```bash
flutter pub get
flutter test
flutter run
```

> **Note on Native GGUF Inference**: On Android, `ChatEngine` uses `llama_flutter_android` (`llama.cpp`) for on-device GGUF inference, and falls back to an offline preview streamer on platforms without a linked native backend.

## Android Packaging (`android-pack.ps1`)

Use [android-pack.ps1](android-pack.ps1) on Windows PowerShell to build signed Android packages into `dist/`:

```powershell
# Build signed release APK -> dist\Edged-v1.0.0-release.apk
.\android-pack.ps1

# Build signed release APK + Play Store AAB -> dist\Edged-v1.0.0-release.aab
.\android-pack.ps1 -AppBundle

# Build signed release APK, install via ADB, and launch on connected phone
.\android-pack.ps1 -Install

# Build debug APK -> dist\Edged-debug.apk (can combine with -Install)
.\android-pack.ps1 -Debug
.\android-pack.ps1 -Debug -Install
```

### Flags
- `-Debug`: Builds a debug APK instead of a release APK.
- `-Install`: Runs `adb install -r` on the built APK and launches `com.edgedai.app/.MainActivity`.
- `-AppBundle`: Also runs `flutter build appbundle --release` and copies `dist\Edged-v1.0.0-release.aab` for Google Play Store upload (ignored when `-Debug` is set).

### Release Signing
Release builds (`APK` and `AAB`) are signed using `android/key.properties` (pointing to `android/upload-keystore.jks`) when present, or fall back to the debug keystore if `android/key.properties` is missing.

## Open-Source Libraries & Credits

### On-Device AI, Voice, OCR & Background
- **`llama_flutter_android`** (`llama.cpp` Android bindings) — On-device GGUF LLM inference
- **`speech_to_text`** — On-device English Speech-to-Text
- **`flutter_tts`** — Local Text-to-Speech synthesis
- **`google_mlkit_text_recognition`** — On-device 5-script ML Kit OCR (Latin, Devanagari, Chinese, Japanese, Korean) for Scan & Agents
- **`workmanager`** — Offline periodic background tasks
- **`flutter_local_notifications`** — Local reminder & daily briefing notifications

### Storage, Networking, Documents & Platform
- **`flutter_riverpod`** — State management & dependency injection
- **`go_router`** — Declarative navigation & route guards
- **`sqflite`**, **`path`**, **`path_provider`** — Local SQLite database (`edge_chat.db`) & file paths
- **`local_auth`** — Phone biometric & device PIN/pattern App Lock
- **`flutter_secure_storage`** — Encrypted local App Lock & optional Profile storage
- **`dio`** — Resumable HTTP model downloads (`.part` Range support)
- **`syncfusion_flutter_pdf`** — Offline PDF text extraction *(Syncfusion Community License)*
- **`archive`**, **`xml`** — Offline `.docx` (`word/document.xml`) extraction
- **`file_picker`**, **`image_picker`** — Document & Photo Picker / camera integration
- **`device_info_plus`**, **`battery_plus`**, **`wakelock_plus`** — Device RAM/battery probing & download wakelock
- **`google_fonts`**, **`intl`**, **`uuid`**, **`url_launcher`**, **`cupertino_icons`** — Typography, formatting, IDs, links & icons

### Open-Weight Models (User-Downloaded)
- **Qwen3.5** (Alibaba / Unsloth & ggml-org GGUF quantizations)
- **Phi-4-mini** (Microsoft / Unsloth GGUF quantization)
- **Gemma 3n** (Google / Unsloth GGUF quantizations)
