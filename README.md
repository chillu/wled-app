# WLED App

A native iOS + watchOS app for controlling [WLED](https://kno.wled.ge/) addressable LED setups over Wi-Fi. Define a mood in plain language and the app translates it into a fully configured WLED JSON state — no manual sliders needed.

## What It Does Now

**iOS app (iPhone, iOS 17+)**
- Connect to any WLED device on your local network via IP/hostname
- Auto-detect LED topology (1D strip vs 2D matrix)
- On/off toggle, brightness slider, 10 curated effects (Solid, Rainbow, Strobe, Fireworks, etc.)
- One-off effects (Lightning, Strobe) with automatic state save/restore and synchronized audio
- Create and save presets in SwiftData
- Trigger effects from the Apple Watch companion app

**watchOS app (Apple Watch, watchOS 11+)**
- Simple list of effects you can trigger from your wrist
- Fallback queuing when the iPhone isn't reachable
- Haptic feedback on success/failure

## What's Planned

| Phase | Status | Features |
|-------|--------|----------|
| 1 — Hello LED | Done | Connectivity, on/off, brightness |
| 2 — Patterns & Presets | In progress | LLM-powered preset generation from natural language, timed sequences |
| 3 — One-Off Effects | Done | Lightning/Strobe with save/restore |
| 4 — Audio | Partial | Audio playback for effects; looping soundtracks planned |
| 5 — Visual Polish | Planned | WASM-based LED effect preview rendered in-app |
| 6 — Intelligence | Planned | Apple Intelligence fallback, iCloud sync, pattern sharing |

Key upcoming features:
- **Natural language generation**: Describe a mood like "Elf garden in the rain" and get a complete WLED preset (LLM integration is stubbed, awaiting user-provided API key)
- **Effect preview**: Real-time WASM render of WLED's C++ effects engine, compiled to WebAssembly and running natively in-app
- **Timed sequences**: Multi-step preset playback with per-step durations and transitions
- **Preset refinement**: Iterate on generated presets with follow-up prompts ("more green", "slower")

## Project Structure

```
├── WLEDApp/                  iOS app + XcodeGen project config
│   ├── project.yml           XcodeGen spec (run `xcodegen generate` here)
│   └── WLEDApp/              iOS source
│       ├── ContentView.swift     Main UI
│       ├── Views/CreatePresetView.swift  Preset creation modal
│       ├── AudioManager.swift    Audio playback
│       ├── WatchSessionManager.swift  iPhone-side WCSessionDelegate
│       └── Models/AppState.swift   SwiftData models
├── WLEDShared/              Shared framework (API client, models, effect catalog)
│   ├── WLEDClient.swift     Async actor HTTP client for WLED JSON API
│   ├── WLEDCore.swift       WLED API types, effect/segment models
│   └── EffectCatalog.swift  Effect catalog loader + LLM prompt builder
├── WLEDWatch/               watchOS companion app
│   ├── ContentView.swift        Effect trigger list
│   ├── WatchSessionManager.swift  watch-side WCSessionDelegate
│   └── WLEDWatchApp.swift      @main entry point
├── scripts/                 Utility scripts
│   └── parse_wled_catalog.py    Scraped WLED docs to build effects-catalog.json
└── plans/                   Design docs (PRD, development phases)
```

**Targets:** WLEDShared (framework) → WLEDApp (iOS) depends on it. WLEDWatch (watchOS) compiles WLEDShared sources directly; iPhone–Watch communication happens via WatchConnectivity.

## Getting Started

**Prerequisites:** Xcode 16+, iOS 17+ device, a WLED controller on the same Wi-Fi network.

```bash
# 1. Install XcodeGen (one time)
brew install xcodegen

# 2. Generate the Xcode project
cd WLEDApp
xcodegen generate

# 3. Open and run
open WLEDApp.xcodeproj
```

Select the **WLEDApp** scheme, pick your iPhone, and build. The app uses a free Apple Developer account for personal deployment — no paid membership needed.

For the watch app, switch to the **WLEDWatch** scheme and select your Apple Watch.

### XcodeGen vs Xcode — how they relate

`WLEDApp/project.yml` is the **source of truth** for project config. XcodeGen consumes it one-way to produce `WLEDApp.xcodeproj/project.pbxproj`, which Xcode (and `xcodebuild`) then build:

```
project.yml  --[xcodegen generate]-->  WLEDApp.xcodeproj  --[Xcode / xcodebuild]-->  .app
```

The flow is **one-directional**: XcodeGen *writes* the `.xcodeproj` but never reads it back; Xcode only *consumes* it to build. This means a `xcodegen generate` will silently overwrite any project-config tweak you made in the Xcode GUI. Treat `project.yml` as canonical:

- **Don't** change build settings, target config, or schemes in the Xcode GUI — those edits live only in `project.pbxproj` and get clobbered on regeneration.
- **Do** edit `project.yml` when you need a new setting, source file, or dependency, then re-run `xcodegen generate`.
- Editing Swift source files in Xcode (or any editor) is always safe — those aren't part of the project-config contract.

Once `WLEDApp.xcodeproj` exists you don't need to run `xcodegen generate` again for normal development — just open the project in Xcode (or use `xcodebuild`) and build/run. Only re-generate after changing `project.yml`.

**Dependencies:** Zero third-party packages. Built entirely on SwiftUI, SwiftData, AVFoundation, WatchConnectivity, and Foundation.

## WLED API Support

The app uses the WLED [JSON API](https://kno.wled.ge/interfaces/json-api/) — no realtime protocols (DDP/UDP) yet. Supported endpoints:
- `GET /json/state` — full device state
- `POST /json/state` — update state
- `GET /json/info` — device metadata and capabilities
- `GET /json/eff` — effect list
- `GET /json/pal` — palette list
- `GET /json/fxdata` — effect metadata (used for topology detection)
