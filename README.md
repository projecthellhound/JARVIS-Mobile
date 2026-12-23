# J.A.R.V.I.S. Mobile

> **Companion app of the J.A.R.V.I.S. desktop app:** [https://github.com/projecthellhound/JARVIS](https://github.com/projecthellhound/JARVIS)  
> While the desktop J.A.R.V.I.S. system is a comprehensive autonomous OSINT toolkit and intelligence engine, this mobile application is a lightweight conversational chat companion designed for tactical mobility with zero OSINT or world-telemetry capabilities.

---

## Install Amber

Download [jarvis.apk](https://github.com/projecthellhound/JARVIS-Mobile/releases/latest/download/jarvis.apk) from GitHub Releases. Use the universal package if you are unsure which CPU your phone has. To share it, open Downloads, select the APK and tap Share. An ADB installation alone does not put a copy in Downloads.

### Connect your keys

1. Open Settings using the gear in the upper right. Select your hosted model provider. NVIDIA is the default.
2. Enter your own provider API key and [Fish Audio key](https://fish.audio/app/developers). Both fields save automatically. No voice ID, system prompt or model tuning is required for the default setup.
3. Allow microphone access when prompted. Hold the mic to speak, release to send or slide up to cancel. Hold again during playback to interrupt.

NVIDIA automatic routing uses Lightning and can retry Ultra. Refresh in the model picker sends up to two small test prompts to your account. Only candidates that return chat text appear. Other presets require provider access to the preset model. Custom endpoints require a compatible HTTPS URL and model ID. Provider availability, quotas and charges vary.

### Voice and touch

- Tap the core or drag down for the transcript. The keyboard button docks it above the text field. Drag the docked core sideways to move it or up to return to voice.
- Choose English, Tamil or Malayalam under Speech & Address. English uses Fish. Tamil and Malayalam require Android speech recognition and text-to-speech support for the selected language. Preview voice uses the current settings and may consume Fish credits.
- PCM playback starts at 100% gain. Use the volume slider to boost quiet speech up to 200%. Peak limiting reduces clipping. The control does not change Android media volume.
- Say “Call me Alex” or edit Call me in Settings. Clear the field to skip honorifics.
- Tap the shield for the armour hologram. Drag to rotate and pinch to zoom. Tap the title to replay startup.
- Direct commands “open calculator”, “open clock” and “open phone settings” launch Android activities when available. Model output cannot launch apps.

### Privacy

Keys are stored with Flutter Secure Storage. The selected provider receives the conversation and persona. Fish receives speech text for English synthesis. Android speech services may process audio online. History and preferences remain in app storage. Sharing the signed APK does not include app data.

### Build

Configure the release signer in a local, untracked `android/key.properties`. A build without it uses a debug signer and should stay local.

```sh
./build_apk.sh
./build_apk.sh --split
```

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
