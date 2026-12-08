# J.A.R.V.I.S. Mobile

> **Companion app of the J.A.R.V.I.S. desktop app:** [https://github.com/projecthellhound/JARVIS](https://github.com/projecthellhound/JARVIS)  
> While the desktop J.A.R.V.I.S. system is a comprehensive autonomous OSINT toolkit and intelligence engine, this mobile application is a lightweight conversational chat companion designed for tactical mobility with zero OSINT or world-telemetry capabilities.

---

## Overview

J.A.R.V.I.S. Mobile provides:
- **Free Frontier Intelligence:** Connects directly to NVIDIA's free hosted NIM endpoints (via standard OpenAI-compatible completions API) with no paid subscriptions, no Groq, and no third-party tracking.
- **Conversational By Default:** Every turn is answered by `nvidia/nemotron-3.5-bolt-e4b` — the fastest free model that still holds the J.A.R.V.I.S. persona (~0.30s to first token, ~0.52s to first spoken sentence). There is no keyword routing; the model itself decides how much depth a question deserves. The `nvidia/nemotron-3-ultra-550b-a55b` frontier model remains available on demand via the Deep toggle or Settings.
- **Desktop-Matched Request Shape:** Matching temperature (0.5), top_p (0.9), max_tokens (4096), low-latency SSE streaming, and `<think>` reasoning filter.
- **Full Voice Loop:** Voice-first HUD interface with hold-to-talk speech recognition, live partial transcript, slide-to-cancel, and pause-tolerant continuous listening.
- **Neural Voice & Fallback:** Streaming Fish Audio REST TTS (`POST https://api.fish.audio/v1/tts`) using the desktop voice ID (`05b36da8574341d0803391491850db20`) and model (`s2.1-pro-free`), with automatic fallback to native Android speech (`flutter_tts`) when keys are omitted, credits deplete, or daily caps are reached.
- **Barge-In Support:** Instant interruption on mic tap or stop button to immediately cut off speech and clear playback buffers.
- **Model Speed Test:** Benchmark the free NVIDIA chat models available to your key, measuring Time to First Token (TTFT) and Time to First Sentence (TTFS), with automatic retries for models requiring different settings and clear indication for retired endpoints.
- **Holographic HUD Interface:** Near-black background (`#000005`) with cyan (`#00F0FF`) and orange (`#FF9D2E`) glowing accents matching the desktop console design.

---

## Install

Grab `jarvis.apk` and tap it on your phone (you will need to allow installs from
unknown sources), or `adb install -r jarvis.apk`. Android 5.0+.

To build it yourself:

```sh
./build_apk.sh            # dist/jarvis.apk       — one file, installs on any phone
./build_apk.sh --split    # dist/jarvis-<abi>.apk — ~18MB each, per architecture
```

> **Note:** release builds are currently signed with the Android debug key, which is
> fine for sideloading but not suitable for Play Store distribution.

---

## Bring-Your-Own-Key Setup

The app operates on a free Bring-Your-Own-Key (BYOK) model:

1. **NVIDIA NIM (Required for LLM):** Obtain a free key from [build.nvidia.com](https://build.nvidia.com/explore/discover).
2. **Fish Audio (Optional for Voice):** Obtain a free key from [fish.audio/app/developers](https://fish.audio/app/developers). If omitted, the app automatically uses your phone's built-in system voice.
3. Open **Settings** in J.A.R.V.I.S. Mobile.
4. Paste your keys into the masked input fields.
5. Keys are stored locally on your device in the Android Keystore via `flutter_secure_storage`. Keys are never logged, never transmitted to third parties, and never included in error messages.

> **Notice:** NVIDIA's free hosted endpoints and Fish Audio's free tiers are subject to their respective rate limits, availability, and terms of service.

---

## Legal Disclaimer

J.A.R.V.I.S. Mobile is intended for authorized research, educational exploration, and personal assistance only.

By using this application you agree that:
- You will use this tool responsibly and in accordance with all applicable laws and regulations.
- You are solely responsible for how you use this tool and any prompts or content processed through it.
- The authors and Project Hellhound accept no liability for misuse.
- Use of third-party hosted endpoints is subject to their respective terms of service and acceptable use policies.

**Use responsibly. Stay authorized.**

---

## Third-Party Notices & Dependencies

For third-party software licenses and API terms, see [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md).

---

## License

This project is licensed under the [GNU General Public License v3 (GPLv3)](LICENSE).
