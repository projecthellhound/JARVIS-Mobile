<div align="center">

<img src="android/app/src/main/res/drawable-nodpi/blue_mark.png" alt="Jarvis" width="240">

# Jarvis

### An open-source voice assistant for Android

[![Flutter 3.24 or newer](https://img.shields.io/badge/Flutter-3.24%2B-02569B)](#build-from-source)
[![Platform](https://img.shields.io/badge/Platform-Android-3DDC84)](#installation)
[![License](https://img.shields.io/badge/License-GPLv3-97ca00)](LICENSE)
[![Version](https://img.shields.io/badge/Version-1.3.0-fe7d37)](pubspec.yaml)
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

**[Jarvis 1.3.0](https://github.com/projecthellhound/JARVIS-Mobile/releases/tag/v1.3.0)**

- Ask naturally in English, Tamil or Malayalam. Your selected model decides which supported task fits the request. Each request includes a model call for routing.
- The briefing, clock display and Android agenda use 12-hour time. Turn animation sounds on or off in Settings.
- Google account linking for inbox summaries requires Google OAuth configuration. See [Gmail setup](#gmail-setup).
- Review optional microphone, calendar and approximate location access on first launch or in **Settings → Permissions**.
- Ask about rain and current conditions in a named city without sharing your location. Jarvis reads the forecast aloud.
- Rotate the hologram with one finger and pinch with two. Panel brightness changes smoothly as the suit turns.
- The blue launcher icon sits on a black background. The Android app name is **Jarvis**.
- The spoken briefing starts during boot. When Jarvis announces system readiness, the cyan armour assembles around the front reactor. Touching a control ends the automatic sequence.
- Pull the core down for a multiline composer. Drag it up to return to voice. The microphone waits briefly for final words after release.
- English, Tamil and Malayalam share the configured Fish Audio voice. When Fish is unavailable, Jarvis displays the answer without switching voices. Pronunciation varies by voice and language.

## Try a command

| Say or type | What happens |
| --- | --- |
| “Search the web for why the sky is blue” | Jarvis explains the search excerpts aloud and shows links to the original results. |
| “Will it rain in Coimbatore today?” | Hear the rain outlook and expected high. Ask “Weather in Coimbatore” for current conditions. “Weather here” asks before using approximate location. |
| “Wikipedia Chennai” | Read or listen to an article introduction and open the source. |
| “My agenda tomorrow” | Read visible Android calendars after granting access. Enable calendar speech to hear event titles and 12-hour times in your Jarvis voice. |
| “Add event Team lunch” | Review the suggested title, set the time and save it in Calendar. |
| “Navigate to Kochi” | Open directions in Maps or a browser. |
| “Open calculator” | Launch a supported Android app. Clock and phone settings also work. |

Search answers depend on the available excerpts. Check the linked sources for context. The power level is part of the hologram animation.

---

## Architecture

Direct Bring-Your-Own-Key (BYOK) client with no intermediary backend. Token streaming, phrase chunking, and live PCM playback overlap in parallel while one core state drives the UI.

```mermaid
flowchart TD
    U["Operator · Android"] -->|"Hold to talk / Text"| V["VoiceService & STT"]
    V -->|"Current request"| R["Model chooses a task"]
    R -->|"Allowed tool"| T["Android, web or Gmail"]
    T -->|"Spoken answer"| FS
    R -->|"Chat + history"| M["NvidiaApiService (SSE)"]
    M -->|"Visible Tokens"| UI["Transcript & Live Captions"]
    M -->|"Phrase Chunks"| FS["FishAudioStreamService (Live WSS)"]
    FS -->|"24 kHz PCM"| P["PcmPlayer (SoLoud)"]
    FS -. "Socket refused" .-> FR["Fish Audio REST"]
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

Your configured model chooses a task from a fixed list for each request. App launches and sharing location require confirmation. Search results and email previews cannot launch actions. If the routing request fails, Jarvis continues in chat.

---

## Installation

**On 1.1.0 or 1.2.0?** [Download the universal APK once](https://github.com/projecthellhound/JARVIS-Mobile/releases/latest/download/jarvis.apk), open it and choose **Update**. The Download button in some 1.1.0 installations cannot open a browser. Keep Jarvis installed to preserve your keys and conversations.

**From 1.2.1 onward**, use **Settings → Check for updates → Download**. Jarvis shows progress and verifies the size, SHA-256 digest, package, version and signer. Choose **Install** when ready. If Android asks, allow installs from Jarvis, return and tap **Install** again. Confirm **Update** in Android. In-app downloads stay in private cache.

Ask “What permissions do you have?” to check the current Android grants, or “Can you see my calendar and tell me what is my schedule?” to read today’s visible events. Jarvis checks Android directly. Calendar speech requires your permission to send event titles and times to Fish Audio.

Download **[jarvis.apk](https://github.com/projecthellhound/JARVIS-Mobile/releases/latest/download/jarvis.apk)** from [GitHub Releases](https://github.com/projecthellhound/JARVIS-Mobile/releases/latest). Use the universal package if you are unsure which CPU architecture your phone uses. Per-ABI builds (`jarvis-arm64-v8a.apk`, `jarvis-armeabi-v7a.apk`, `jarvis-x86_64.apk`) are smaller.

To share a downloaded APK, open **Downloads**, select the APK and tap **Share**. An `adb install` alone does not place a copy in Downloads.

### Gmail setup

**Settings → Gmail → Link Gmail** uses Google’s read-only authorization screen. Ask “Can you catch me up on unread mail?” and approve each summary. Jarvis reads up to five recent or unread inbox previews. It sends sender names, subjects and snippets to your model, then sends the summary to Fish Audio if speech is enabled. It does not mark mail read, send messages, download attachments or sync in the background. Revoke access through **Manage Google access**.

**For maintainers** — Enable the Gmail API, configure the OAuth consent screen and create an [Android OAuth client](https://developer.android.com/identity/authorization) for `com.projecthellhound.jarvis` and the signing certificate’s SHA-1. Add test users during development. Google requires verification for public distribution using the [restricted gmail.readonly scope](https://developers.google.com/workspace/gmail/api/auth/scopes). A signed APK alone does not grant access. Gmail remains optional and requires Google Play services.

### Connect your keys

1. Review the optional permissions or select **Continue to Jarvis** to decide later. Open **Settings** using the gear icon in the upper right and pick your hosted model provider (**NVIDIA NIM** is the default).
2. Use the key buttons to open your provider dashboard and [Fish Audio](https://fish.audio/app/developers/api-keys/). Paste one key from each service into Settings. Both save automatically. Provider charges and usage limits may apply.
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
| Microphone | Hold until **Listening** appears. Release to send or slide up to cancel. Holding again interrupts playback. |
| Core | Drag down to type, sideways to reposition the docked core, or up to return to voice. |
| Keyboard | Compose up to five visible lines and send with the arrow. |
| Helmet at bottom right | Open the armour, drag to rotate, pinch to zoom and tap to dismiss. The reactor is visible only from the front. |
| Jarvis title | Replay the introduction. Enable spoken replies and raise the volume to hear it. |
| Gear at top right | Choose a language, provider, voice, speaking rate and preferred name. |

Say “Call me Alex” or “Switch to Tamil” to change preferences. PCM gain starts at 100% and can reach 200%. Android media volume is separate. Voice previews and briefings can use Fish Audio credits.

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

- Jarvis stores credentials through `flutter_secure_storage`. Chat history and preferences use local app storage. Sharing the APK does not transfer your data.
- Chat requests include the system prompt and recent history. Fish Audio receives text for speech. Android speech recognition may use the network depending on device settings.
- Web queries go to Bing and, for news, Google News. The selected model receives the search question and excerpts for summarization. Wikipedia lookups use Wikimedia services.
- Weather uses [Open-Meteo](https://open-meteo.com/). Local weather and location lookups ask before sharing approximate coordinates. Directions and map queries use Google Maps.
- Agenda and permission results stay out of saved conversation history and the routing request. Fish Audio receives spoken permission status and, with calendar speech enabled, event titles and times. Android asks for read permission on the first agenda request. New events are saved by the user in Calendar.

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
