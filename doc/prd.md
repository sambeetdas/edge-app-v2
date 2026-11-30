# Product Requirements Document (PRD) — Edged (Flutter)

## 1. Product Vision
**Edged** (`com.edgedai.app`) puts a capable AI assistant **entirely on the user's Android or iOS phone**. After a one-time GGUF model download, every feature works **100% offline and privately** — prompts, voice, documents, receipts/photos, reminders, and chat history never leave the device.

## 2. Target Users
| Segment | Core Need |
|---|---|
| Privacy-conscious users | Zero cloud telemetry; prompts, voice, and files stay on-device. |
| Low / expensive connectivity users | Full offline operation after one-time model download. |
| Students & knowledge workers | Query personal PDFs/DOCX/MD/TXT with inline citations, summarize, translate, and explain code. |
| Mobile productivity users | Scan receipts/images with offline OCR, speak hands-free with barge-in, and receive local daily briefings & reminders. |
| AI enthusiasts & power users | Choose Lite/Standard/Pro GGUF tiers matched to device RAM/storage and author custom skills. |

## 3. Scope & Feature Pillars
1. **Device-Native Authentication & Optional Profile**: Uses the phone's built-in biometric or device PIN (`local_auth`, enabled by default when a screen lock is configured) with no custom login wall, plus optional local-only Name, Phone, and Email fields in Settings (`flutter_secure_storage`).
2. **Device-Aware Model Tier Management**: 7 curated GGUF model tiers (Lite, Standard, Pro) with **Best for Device** RAM/storage recommendation, resumable `.part` downloads (`Dio`), foreground auto-resume, `WakelockPlus` protection, and orphaned-file metadata self-healing.
3. **5-Tab Adaptive Navigation + Proactive Route**: Displays `Chats`, `Knowledge`, `Scan`, `Agents`, and `Settings` (switching to `NavigationRail` on screens `>= 700dp`), with `/proactive` (`ProactiveScreen`) accessible from the Chats AppBar.
4. **Offline AI Chat + Hands-Free Voice Mode**: Multi-session SQLite-persisted conversations with real-time search, dismissible Undo swipe-to-delete, markdown & copyable code-block rendering, smart auto-scroll, conditional **Continue** button on max-token truncation, live `t/s` speed indicator, local profile personalization, `llama_flutter_android` serialized token streaming, 10s "Still thinking…" indicator, 45s inactivity timeout, on-device English Speech-to-Text (`speech_to_text`), sentence-buffered Text-to-Speech (`flutter_tts`), optional **Hands-Free Voice Loop**, and real-time barge-in stop.
5. **Offline Knowledge Base (BM25 RAG + Inline Multi-Turn Q&A)**: Multi-document `.txt`, `.md`, `.docx`, and `.pdf` indexing (≤ 10 MB, background `Isolate` parsing + batched SQLite inserts) with Okapi BM25 IDF retrieval, plural normalization, relevance cutoff + overview-query fallback, structured `StructuredResponseCard` answers, tappable `[filename §chunk]` excerpt sheets, and inline multi-turn follow-up Q&A.
6. **Offline 5-Script Scan & Image OCR**: Camera capture and Android Photo Picker (`image_picker`) using on-device ML Kit OCR across **Latin, Devanagari, Chinese, Japanese, and Korean** (`google_mlkit_text_recognition`) for any photo, visiting card, note, screenshot, document, or receipt—with inline multi-turn follow-up Q&A and **Run Agent on Scan / Send to Agent**.
7. **Proactive Local Assistant (`/proactive`)**: On-device Daily Briefing (`OVERVIEW`, `HIGHLIGHTS`, `NEXT ACTIONS`), local scheduled reminders with custom **Pick Date & Time** (`ProactiveReminderEntity`), and 24-hour background briefings (`workmanager` + `flutter_local_notifications`).
8. **Unified Agents, Smart Auto-Router & A2A Chaining**: 11 focused predefined Agents (**Scheduled Email**, **Scheduled WhatsApp**, **Card to Email**, **Calendar Event**, **Save Contact**, **Action & Reminder**, **Daily Briefing**, **Code Explainer** with photo OCR, **Summarizer**, **Translator**, **Writing & Grammar**), Hybrid Smart Auto-Router with voice quick capture, optional **Attach Knowledge Base (RAG)** toggle, recent run history, custom SQLite Agents (`CustomAgentEntity`), and sequential A2A handoffs.
9. **Settings, Backup & Onboarding**: Active model storage management, first-time **"Why 100% Offline?"** onboarding card, theme switching, App Lock toggle & Lock App button, optional local Profile, **Local Backup & Restore** (offline JSON export/import), and "Built by Sambeet Das" attribution (`Edged v1.0.0`).

## 4. Model Tiers Catalogue
| Tier | Model | Approx. Size | Min RAM | Scan OCR | Knowledge RAG | Format |
|---|---|---:|---:|:---:|:---:|---|
| Lite | Qwen3.5 0.8B | ~0.5 GB | 4 GB | Yes | No (1k ctx) | ChatML (`/no_think`) |
| Standard | **Qwen3.5 2B** | ~1.2 GB | 4 GB | Yes | Yes (4k ctx) | ChatML (`/no_think`) |
| Standard | Phi-4-mini Instruct | ~2.3 GB | 6 GB | Yes | Yes (8k ctx) | Phi3 |
| Standard | Gemma 3n E2B IT | ~2.8 GB | 6 GB | Yes | Yes (4k ctx) | Gemma |
| Standard | Qwen3.5 4B | ~2.8 GB | 6 GB | Yes | Yes (8k ctx) | ChatML (`/no_think`) |
| Pro | Gemma 3n E4B IT | ~4.2 GB | 8 GB | Yes | Yes (8k ctx) | Gemma |
| Pro | Qwen3.5 9B | ~5.3 GB | 10 GB | Yes | Yes (8k ctx) | ChatML (`/no_think`) |

## 5. Technical Architecture & Verified Status
- **Native GGUF Runtime**: `ChatEngine` uses `llama_flutter_android` (`llama.cpp`) on Android and an offline deterministic preview streamer on platforms without a linked native backend.
- **On-Device OCR**: `VisionEngine` uses `google_mlkit_text_recognition` across 5 scripts (`latin`, `devanagiri`, `chinese`, `japanese`, `korean`) for offline text extraction before querying `ChatEngine` or Agents.
- **Verification**: `dart analyze --no-fatal-warnings` (0 errors), `flutter test --no-pub` (17/17 unit tests passing), signed release `.apk` (98.69 MB) / `.aab` (79.96 MB) built via `android-pack.ps1`, and verified on physical Android hardware (`ZD222XK2FC`).
