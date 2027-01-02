<div align="center">

<img src="android/app/src/main/res/drawable-nodpi/blue_mark.png" alt="Jarvis" width="240">

# Jarvis

### An open-source voice assistant for Android

[![Flutter 3.24 or newer](https://img.shields.io/badge/Flutter-3.24%2B-02569B)](#build-from-source)
[![Platform](https://img.shields.io/badge/Platform-Android-3DDC84)](#installation)
[![License](https://img.shields.io/badge/License-GPLv3-97ca00)](LICENSE)
[![Version](https://img.shields.io/badge/Version-1.7.3-fe7d37)](pubspec.yaml)
[![Model providers](https://img.shields.io/badge/Model_Providers-8%2B-8b1995)](#model-setup)
<br>
[![GitHub stars](https://img.shields.io/github/stars/projecthellhound/JARVIS-Mobile?style=social)](https://github.com/projecthellhound/JARVIS-Mobile/stargazers)

**“At your service.”**

Ask a question, hear an explanation, and open the sources if you want to read further. Jarvis is the Android companion to [J.A.R.V.I.S. Desktop](https://github.com/projecthellhound/JARVIS). It connects directly to the services you choose.

**[⚡ Install Jarvis](#installation) · [🔑 Connect Keys](#connect-your-keys) · [🏗️ Build from Source](#build-from-source)**

[What's New](#whats-new) • [Architecture](#architecture) • [Voice & Touch](#voice-and-touch) • [Models](#model-setup) • [Privacy](#privacy) • [Legal](#legal-disclaimer)

**Owned & developed by Project Hellhound**

</div>

---

<div align="center">

## Follow Our Social Accounts

[![Join our Discord](https://img.shields.io/badge/Discord-Join-5865F2?style=for-the-badge&logo=discord&logoColor=white)](https://discord.gg/f67Mzsp5a)
[![Follow Project Hellhound on GitHub](https://img.shields.io/badge/GitHub-Follow_Us-0969da?style=for-the-badge&logo=github&logoColor=white)](https://github.com/projecthellhound)

</div>

---

## What's New

**1.7.3** · Tap **Live voice** to talk hands-free. You can interrupt an answer with a follow-up, tap the centre stop button to cut a reply short, or tap **End Live** to close the mic.

Choose **Alert anyway** for a reminder that should play during quiet hours. Android silent mode, notification volume and Do Not Disturb still apply.

The introduction, replies and Live share a default speed of **0.95×**. Choose the full briefing, a short systems check or no briefing in Settings. Replay **Guided setup** at any time.

[Connect Gmail](GMAIL.md)

---

## Architecture

Direct Bring-Your-Own-Key (BYOK) client with no intermediary backend. Token streaming, phrase chunking, and live PCM playback overlap in parallel while one core state drives the UI.

```mermaid
flowchart TD
    U["Operator · Android"] -->|"Live / Hold to talk / Text"| V["VoiceService & STT"]
    V -->|"Current request"| R["Model chooses a task"]
    R -->|"Allowed tool"| T["Android, web or Gmail"]
    T -->|"Spoken answer"| FS
    R -->|"Chat + history"| M["NvidiaApiService (SSE)"]
    M -->|"Visible Tokens"| UI["Transcript & Live Captions"]
    M -->|"Phrase Chunks"| FS["Speech provider"]
    FS -->|"Offline"| OFF["Android Speech Aloud"]
    OFF --> P
    FS -->|"English"| EL["ElevenLabs or Fish Audio"]
    EL --> P
    P["PcmPlayer (SoLoud)"]
    EL -. "Fish socket refused" .-> FR["Fish Audio REST"]
    FR --> P
    P -->|"RMS Energy"| C["Amber Core & Hologram"]
    V -. "Mic Level / Barge-in" .-> C
    classDef dark fill:#17191d,stroke:#9ca3af,color:#f9fafb
    classDef amber fill:#92400e,stroke:#ff9d2e,color:#fff
    classDef light fill:#f3f4f6,stroke:#6b7280,color:#111827
    class U,UI,P dark
    class M,FS,C amber
    class V,FR light
```

Your configured model chooses a task from a fixed list for each request. App launches and sharing location require confirmation. Search results and email previews cannot launch actions. If the provider is unavailable, a few exact requests for local information and controls still work. Use the grid for offline controls.

---

## Installation

**On 1.1.0 or 1.2.0?** [Download the universal APK once](https://github.com/projecthellhound/JARVIS-Mobile/releases/latest/download/jarvis.apk), open it and choose **Update**. The Download button in some 1.1.0 installations cannot open a browser. Keep Jarvis installed to preserve your keys and conversations.

**From 1.2.1 onward**, use **Settings → Check for updates → Download**. Jarvis shows progress and verifies the size, SHA-256 digest, package, version and signer. Choose **Install** when ready. If Android asks, allow installs from Jarvis, return and tap **Install** again. Confirm **Update** in Android. In-app downloads stay in private cache.

Ask “What permissions do you have?” to check the current Android grants, or “Can you see my calendar and tell me what is my schedule?” to read today’s visible events. Jarvis checks Android directly. Calendar speech requires your permission to send event titles and times to your chosen speech provider.

Download **[jarvis.apk](https://github.com/projecthellhound/JARVIS-Mobile/releases/latest/download/jarvis.apk)** from [GitHub Releases](https://github.com/projecthellhound/JARVIS-Mobile/releases/latest). Use the universal package if you are unsure which CPU architecture your phone uses. Per-ABI builds (`jarvis-arm64-v8a.apk`, `jarvis-armeabi-v7a.apk`, `jarvis-x86_64.apk`) are smaller.

To share a downloaded APK, open **Downloads**, select the APK and tap **Share**. An `adb install` alone does not place a copy in Downloads.

### Connect your keys

1. Pick a provider and paste its key into the welcome screen. Select **Save and continue** for the tour or **Start chatting** for quick setup. You can also **Continue without key** and use **Settings → AI connection** later.
2. Local voices need no voice API key. To change them or install more, open **Settings → Speech provider**. Review optional permissions in **Settings → Permissions**.
3. Grant microphone permission when prompted. Hold the mic button to speak, release to send, or slide up to cancel. Hold again during playback to interrupt.

<details>
<summary><strong>Install via ADB</strong></summary>

```sh
adb install -r dist/jarvis.apk
```

</details>

<details id="build-from-source">
<summary><strong>Build from source</strong></summary>

Requires **Flutter 3.24+** (Dart 3.5+) and the Android SDK. Configure your release keystore in a local, untracked `android/key.properties`. Builds without `android/key.properties` fall back to the Android debug key and should only be used locally.

```sh
./build_apk.sh            # dist/jarvis.apk       — universal APK
./build_apk.sh --split    # dist/jarvis-<abi>.apk — per-ABI APKs
```

</details>

---

## Voice and Touch

| Control | Action |
| --- | --- |
| Live voice | Speak naturally and pause to send. Interrupt a reply by speaking. Tap **End Live** to close the microphone. |
| Microphone | Hold until **Listening** appears. Release to send or slide up to cancel. Holding again interrupts playback. |
| Core | Drag down to type, sideways to reposition the docked core, or up to return to voice. |
| Keyboard | Compose up to five visible lines and send with the arrow. |
| Helmet at bottom right | Drag the armour to rotate it, pinch to zoom and tap to dismiss. Dragging during the briefing keeps the projection open. |
| Jarvis title | Replay the introduction. Enable spoken replies and raise the volume to hear it. |
| Grid | Open reminders, system status, clock, calendar, permissions, timers, alarms or deep reasoning. |
| Gear at top right | Choose a language, provider, voice, speaking rate and preferred name. |

Say “Call me Alex” or “Switch to Tamil” to change preferences. PCM gain starts at 100% and can reach 200%. Android media volume is separate. For cloud English, select [ElevenLabs](https://elevenlabs.io/app/settings/api-keys) or [Fish Audio](https://fish.audio/app/developers/api-keys/). Cloud English replies and briefings go to the selected provider. Fish defaults to [S3 Pro Free](https://docs.fish.audio/developer-guide/models-pricing/models/s3-pro) for development under fair-use limits. In Advanced settings, Auto can spend available API credit. Pro requests paid speech and retries on Free if access is denied. Quota failures fall back to local speech.

Speech Aloud uses downloaded Android voices. Selecting ElevenLabs or Fish Audio overrides English only. If a saved voice is removed, reinstall it or choose a replacement in Jarvis.

---

## Model Setup

Each hosted provider has a separate key in secure storage. To get started with NVIDIA, open the [NVIDIA key dashboard](https://build.nvidia.com/settings/keys).

| Provider | Default Model | Notes |
| --- | --- | --- |
| **NVIDIA NIM (free)** | `nvidia/nemotron-3.5-lightning-30b-a3b` | **Auto** routing uses Lightning and automatically falls back to Ultra (`nvidia/nemotron-3-ultra-550b-a55b`) on timeout/failure. |
| **OpenAI** | `gpt-4o-mini` | Standard OpenAI chat completions. |
| **Groq (free tier)** | `llama-3.3-70b-versatile` | Fast hosted inference. |
| **OpenRouter** | `meta-llama/llama-3.3-70b-instruct` | Multi-model routing. |
| **DeepSeek** | `deepseek-chat` | DeepSeek API v1. |
| **Mistral** | `mistral-small-latest` | Mistral API v1. |
| **Together AI** | `meta-llama/Llama-3.3-70B-Instruct-Turbo` | Together inference endpoint. |
| **Ollama (local network)** | `llama3.2` | Requires a reachable endpoint. Android release builds block cleartext HTTP. |
| **Custom OpenAI-compatible** | Operator-specified | Supply any compatible base URL and model ID. |

- **Model picker and speed test** — Refreshing models under NVIDIA probes candidate chat models with up to two short prompts and lists only responsive chat models. Use **Model speed test** in Settings to benchmark TTFT, TTFS, and tokens/sec.
- **Provider availability** — Access, rate limits, quotas, and any usage charges depend on your selected provider account.

---

## Privacy

- **Live voice** listens during replies and sends recognised speech to your AI provider after a pause. It stops when you switch to chat, leave the app, or go 90 seconds without a recognised turn. Android recognition can miss words or pick up nearby voices.
- Jarvis reads phone status on request. If you use a cloud voice, that provider receives the spoken report. System results are omitted from saved chat and model context.
- Quiet hours are optional and follow local device time. Jarvis checks again when an alert arrives. During quiet hours it saves up to 50 held updates on this phone. Review or dismiss them in Reminders. The next briefing after quiet hours can announce a count without reading the contents. Opening Jarvis during quiet hours skips the automatic briefing.
- Review each reminder before scheduling. When spoken delivery is enabled, Jarvis renders the phrase through your chosen provider at setup and keeps a private audio clip until delivery or cancellation. It can play while locked. Silent mode and Do Not Disturb suppress speech. Long reminders use a shorter spoken notice. Android may delay alarms without precise timing access.
- The optional [Gmail watch](GMAIL.md) requests matching message IDs. An alert means a possible update. Read the original email for the actual decision.

- Jarvis stores credentials through `flutter_secure_storage`. Chat history and preferences use local app storage. Sharing the APK does not transfer your data.
- Chat requests include the system prompt and recent history. Your selected speech provider receives text for speech. Android speech recognition may use the network depending on device settings.
- Web queries go to Bing and, for news, Google News. The selected model receives the search question and excerpts for summarization. Wikipedia lookups use Wikimedia services.
- Weather uses [Open-Meteo](https://open-meteo.com/). Local weather and location lookups ask before sharing approximate coordinates. Directions and map queries use Google Maps.
- Search summaries and links are saved with chat. Calendar, Gmail and permission results are shown during the session and replaced by placeholders in storage and model history. Your selected speech provider receives spoken permission status and, with calendar speech enabled, event titles and times. Android asks for read permission on the first agenda request. New events are saved by the user in Calendar.

---

## Legal Disclaimer

Jarvis is intended for authorized research, educational exploration, and personal assistance only.

By using this application you agree to the following terms.

- You will use this tool responsibly and in accordance with all applicable laws and regulations.
- You are solely responsible for how you use this tool and any prompts or content processed through it.
- The authors and Project Hellhound accept no liability for misuse.
- Use of third-party hosted endpoints is subject to their respective terms of service and acceptable use policies.

**Use responsibly. Stay authorized.**

---

## License

This project is licensed under the [GNU General Public License v3 (GPLv3)](LICENSE).

---

## Owned & Developed By

<div align="center">

**Jarvis is owned and developed by Project Hellhound.**

[![Visit Hellhound](https://img.shields.io/badge/Visit-Hellhound-cb1628?style=for-the-badge)](https://hellhound.triopsecurity.com)

</div>

---

<p align="center"><a href="#jarvis">↑ Back to top</a></p>
