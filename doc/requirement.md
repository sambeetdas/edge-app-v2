# System & Product Requirements — Edged (Flutter)

## 1. Functional Requirements

### FR-1: Device Authentication & Optional Profile
- **FR-1.1**: On launch (`LoadingScreen`), prompt the phone's native authentication (`local_auth` with `biometricOnly: false` for fingerprint, face unlock, or device PIN/pattern) when `App Lock` is enabled (enabled by default if a screen lock is configured).
- **FR-1.2**: Gracefully allow access if no screen lock is configured on the device (`isDeviceLockSupported() == false`) so unlocked test/review devices are not blocked.
- **FR-1.3**: Users can toggle **App Lock** and trigger **Lock App** from `SettingsScreen`.
- **FR-1.4**: Users can optionally save local-only **Name**, **Phone**, and **Email** (`UserProfile`) in `SettingsScreen`, persisted in `FlutterSecureStorage`.

### FR-2: Model Management & Compatibility
- **FR-2.1**: Display all 7 `ModelTier.availableTiers` grouped by `Lite`, `Standard`, and `Pro`, dynamically highlighting **`Best for Device`** based on usable RAM and free storage (`ModelSelectionScreen`).
- **FR-2.2**: Probe device RAM and available storage via `MethodChannel('com.edgedai.app/device')`. Enforce 1.5 GB OS RAM headroom (`effectiveRamGb = totalRamGb - 1.5`) and 200 MB storage buffer.
- **FR-2.3**: Stream model and optional `mmproj` downloads from HuggingFace using `Dio` with `.part` resume support, `WakelockPlus`, pause/cancel, automatic resume on `AppLifecycleState.resumed`, and disk-full error classification.
- **FR-2.4**: Persist `prompter_model_meta.json` and self-heal missing/corrupt metadata if a known GGUF file exists at `>= 99%` of expected size.

### FR-3: Shell Navigation
- **FR-3.1**: `Settings` is always visible (`MainShellScreen`), switching to an adaptive `NavigationRail` on screens `>= 700dp`.
- **FR-3.2**: `Chats`, `Knowledge`, `Scan`, and `Agents` tabs unlock when a model is downloaded.
- **FR-3.3**: `/proactive` (`ProactiveScreen`) is accessible from the `Chats` AppBar.

### FR-4: AI Chat & Offline Voice Mode
- **FR-4.1**: Create, search, list, swipe-delete (with dismissible Undo snackbar), and auto-title chat sessions in SQLite (`edge_chat.db` v4), keeping tabs synchronized via `dataRefreshProvider`.
- **FR-4.2**: Stream serialized tokens via `llama_flutter_android` with ~80 ms UI throttling, markdown & copyable code-block rendering, smart auto-scroll, conditional **Continue** button on max-token truncation, live `t/s` speed indicator, 10s "Still thinking…" indicator, 45s inactivity timeout, and user-triggered Stop.
- **FR-4.3**: Trim conversation history with a safe `2.2 chars/token` budget to prevent `n_ctx` overflows and enrich the system prompt with live device info (`DeviceService.buildDeviceContextString`) and optional local `UserProfile.name`.
- **FR-4.4**: Support on-device English Speech-to-Text (`speech_to_text` with `onDevice: true`), sentence-buffered local Text-to-Speech (`flutter_tts`), optional **Hands-Free Voice Loop**, and real-time barge-in cancellation (`VoiceService`).

### FR-5: Unified Agents, Smart Auto-Router & A2A Chaining
- **FR-5.1**: Provide 11 focused predefined Agents: 7 action/automation Agents (`scheduled_email`, `scheduled_whatsapp`, `card_to_email`, `calendar_event`, `contact_saver`, `action_reminder`, `daily_briefing`) and 4 utility Agents (`code_explainer` with photo OCR, `summarizer`, `translator`, `writing_assistant` as Writing & Grammar).
- **FR-5.2**: Support Hybrid Smart Auto-Routing (`AgentService.routePrompt`) with voice quick capture, optional **Attach Knowledge Base (RAG)** toggle per run, custom Date/Time scheduling, recent run history, and creating/deleting custom Agents in `CustomAgentEntity` (SQLite) with selectable tools (`llm`, `rag`, `ocr`, `email`, `whatsapp`, `reminder`, `calendar`, `contact`).
- **FR-5.3**: Support sequential A2A handoff chains (`AgentOrchestrator`, max 4 hops) persisted in `AgentRunEntity` / `AgentMessageEntity`, with auto-`To:` email extraction, profile sign-off, scheduled Email (`mailto:`) / WhatsApp (`wa.me`) notifications, and zero-permission native Calendar & Contact insert intents.

### FR-6: Offline Knowledge Base (RAG + Citations)
- **FR-6.1**: Support `.txt`, `.md`, `.docx` (ZIP `word/document.xml` parsing), and `.pdf` (text extraction via `syncfusion_flutter_pdf`) up to 10 MB, streamed via `ACTION_OPEN_DOCUMENT` to a local cache file on Android.
- **FR-6.2**: Parse documents in a background `Isolate`, chunk and batch-insert into `KnowledgeDocumentEntity` / `KnowledgeChunkEntity`, retrieve top matching chunks with Okapi BM25 IDF + plural normalization + relevance cutoff (`KnowledgeService.searchChunks`), display structured answers (`StructuredResponseCard`) with tappable `[filename §chunk]` excerpt sheets, and support inline multi-turn follow-up Q&A.

### FR-7: Multi-Script Scan & Image OCR
- **FR-7.1**: Allow camera capture and Android Photo Picker selection via `image_picker` (without `READ_MEDIA_IMAGES`), extract text offline via 5-script `google_mlkit_text_recognition` (Latin, Devanagari, Chinese, Japanese, Korean), stream structured answers (`SUMMARY` / `DETAILS`), and support inline multi-turn follow-up Q&A and **Run Agent on Scan / Send to Agent**.

### FR-8: Proactive Local Assistant & Offline Backup
- **FR-8.1**: Generate structured on-device Daily Briefings (`OVERVIEW`, `HIGHLIGHTS`, `NEXT ACTIONS`) from local chats, Knowledge Base docs, and pending reminders.
- **FR-8.2**: Schedule and manage offline local reminders with preset delays or custom **Pick Date & Time** (`ProactiveReminderEntity`, `flutter_local_notifications`, cancelling tasks when marked complete) and optional 24-hour periodic briefings (`workmanager`).
- **FR-8.3**: Export via Android's native **Save As** (`ACTION_CREATE_DOCUMENT`) and restore all 9 SQLite user tables and `UserProfile` with schema & column validation (`BackupService`) from `SettingsScreen`.

## 2. Non-Functional Requirements
- **NFR-1 (Privacy / Offline-First)**: Zero network calls except user-initiated HuggingFace model downloads.
- **NFR-2 (Concurrency)**: Single-flight mutex in `ChatEngine` serializes model load, unload, and generation.
- **NFR-3 (Platform Support)**: Android API 26+ (`minSdk = 26`, `compileSdk = 37`, core library desugaring) and iOS 15.0+ (`arm64`).
- **NFR-4 (UI/UX)**: Material 3 light & dark themes, structured response cards, responsive layouts, and clipboard copy on AI responses.
