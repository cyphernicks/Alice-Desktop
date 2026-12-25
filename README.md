# Alice — Desktop Companion

A native, local-first AI companion for Apple Silicon Macs. Alice lives on the desktop as an animated character, talks hands-free, remembers explicitly saved facts, and runs a limited set of Mac commands.

<img src="Art/Alice.png" alt="Alice character" width="260">

## Features

- Hands-free speech recognition, spoken responses, interruption and echo filtering.
- Local Ollama conversation model; optional Kokoro ONNX speech, with macOS speech fallback.
- Eleven outfits automatically selected by local weekday and time, with temporary overrides.
- 2D avatar with blinking, breathing and audio-amplitude lip motion.
- Auto-hiding speech bubble and menu-bar controls.
- Local memory, optional conversational prompts, water, tea and break reminders.
- Allowlisted app launches, volume, battery, Wi-Fi and Bluetooth controls; radio changes require confirmation.
- Explicit live weather, news and Wikipedia lookups; Brave / YouTube Music integration.
- On-request accessibility text summaries of the focused external window.

## Build

Requirements: Apple Silicon Mac, macOS 15 or later, Xcode command-line tools, and Python 3 for the icon builder.

```sh
git clone https://github.com/cyphernicks/Alice-Desktop.git
cd Alice-Desktop
./build.sh
open Alice.app
```

The build is locally ad-hoc signed and is not notarized. Grant microphone and speech recognition permissions when prompted. Accessibility and Brave automation permissions are needed only for relevant features.

### Local conversation

Install Ollama from https://ollama.com and make its local service available on port 11434. The current source expects this exact model:

```sh
ollama pull huihui_ai/qwen3.5-abliterated:4B
```

Alice does not automatically download the model. To use a different installed compatible chat model, change `Local.model` in `Sources/Local.swift` and rebuild. Model and dependency licenses are separate from this project.

### Optional local voice

Alice uses macOS speech when Kokoro is unavailable. For Kokoro, install compatible `kokoro-onnx` and NumPy into a Python virtual environment at `~/Library/Application Support/Alice/Voice/env`. Place compatible `kokoro-v1.0.int8.onnx` and `voices-v1.0.bin` in the parent Voice directory. See the upstream project at https://github.com/thewh1teagle/kokoro-onnx. Model assets, voice samples and environments are not bundled.

### Usage

- Start voice from Alice's controls; say “Alice, stop” to interrupt or “Alice, stop listening” to end listening.
- “Open Calculator”, “Set volume to 40 percent”, “What time is it?”, “Weather in London”.
- “Remember my name is Alex”, “What is my name?”, “Forget my name”.
- “Wear pajamas”, “Choose your own outfit”, “What's your mood?”, “Snooze reminders”.
- “Read this window” summarizes accessible text; secret fields are filtered on a best-effort basis.

## Privacy and limitations

This public snapshot has no personal memory, credentials, custom voice recordings or private profile. Memory is stored locally in `~/Library/Application Support/Alice/Memory.json`. Live lookups and music requests use internet services; those services receive related queries. The small local model may hallucinate. Mac automation is allowlisted, not unrestricted; no autonomous messaging or social-account access. Some functions depend on macOS permissions, Brave, or optional `blueutil` installed through Homebrew. The avatar is a 2D image rather than a 3D rig, and interruptions may be filtered to avoid self-echo. Mood is simulated.

## Tests

```sh
./Tests/run.sh
# Optional live model / Kokoro check, with both installed:
ALICE_LIVE_TEST=1 ./Tests/run.sh
```

## Project status

Version 2.7.1, public source preview. No paid API or ChatGPT subscription is required for local features. This repository is publicly viewable; a redistribution license has not yet been selected. Third-party components retain their own licenses.
