# J.A.R.V.I.S. Mobile

> **Companion app of the J.A.R.V.I.S. desktop app:** [https://github.com/project-hellhound-org/JARVIS](https://github.com/project-hellhound-org/JARVIS)  
> While the desktop J.A.R.V.I.S. system is a comprehensive autonomous OSINT toolkit and intelligence engine, this mobile application is a lightweight conversational chat and voice companion designed for tactical mobility with zero OSINT or world-telemetry capabilities.

---

## Overview

J.A.R.V.I.S. Mobile provides:
- **Free Frontier Intelligence:** Connects directly to NVIDIA's free hosted NIM endpoints (via standard OpenAI-compatible completions API) with no paid subscriptions, no Groq, and no third-party tracking.
- **Desktop-Matched Defaults:** Pre-configured with `nvidia/nemotron-3-ultra-550b-a55b` (desktop default model), matching temperature (0.5), top_p (0.9), max_tokens (4096), low-latency SSE streaming, and `<think>` reasoning filter.
- **Voice-Ready Cadence:** Built-in sentence boundary and clause streaming detection for real-time speech synthesis dispatch.
- **Model Speed Test:** Benchmark candidate models (including Nemotron 550B, Nemotron Mini 4B, Gemma 3n 2B, Nemotron Nano 9B, and Mistral Nemotron) measuring Time to First Token (TTFT) and Time to First Sentence (TTFS).
- **Holographic HUD Interface:** Near-black background (`#000005`) with cyan (`#00F0FF`) and orange (`#FF9D2E`) glowing accents matching the desktop console design.

---

## Bring-Your-Own-Key Setup

The app operates on a free Bring-Your-Own-Key (BYOK) model:

1. Obtain a free NVIDIA API key from [build.nvidia.com](https://build.nvidia.com/explore/discover).
2. Open **Settings** in J.A.R.V.I.S. Mobile.
3. Paste your key into the masked API key field and tap **Test connection**.
4. Keys are stored locally on your device in the Android Keystore via `flutter_secure_storage`. Keys are never logged, never transmitted to third parties, and never included in error messages.

> **Notice:** NVIDIA's free hosted endpoints are trial services subject to NVIDIA's rate limits, availability, and terms of service. Free endpoints may change over time.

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
