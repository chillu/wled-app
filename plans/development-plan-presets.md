# Development Plan: Data Model, Persistence & Generative Presets

> **Status:** Draft  
> **Last updated:** 2026-05-17  
> **Scope:** SwiftData persistence, effect catalog, generative preset creation/refinement.  
> **Supersedes:** Phase 2 of `development-plan.md` (Patterns & Presets). Phases 1, 3–6 remain unchanged.

---

## Overview

This plan covers the transition from the Phase 1 "Hello LED" proof of concept to a generative preset system. The app will:

1. Detect the LED installation's topology (1D strip vs 2D matrix) and capabilities at runtime.
2. Maintain a two-layer effect catalog: hand-crafted rich descriptions (bundled) merged with runtime-discovered effect lists from the WLED device.
3. Use SwiftData to persist user-created presets (patterns, one-off effects, sequences).
4. Provide a creation flow where users describe moods via text or voice, receive multiple LLM-generated variations, preview them on the physical LEDs, and save their choice.
5. Provide a refinement flow where existing presets are iteratively evolved through follow-up prompts.
6. Manage timed sequences (playlists) at the app level rather than using WLED's native preset-based playlist API.

---

## Phase 2.1: SwiftData Infrastructure

### 2.1.1 Enable SwiftData
- Add `SwiftData` framework to the project.
- Configure `ModelContainer` in `WLEDApp.swift` for the app's main model group.
- For now, **do not enable CloudKit sync** — local storage only. CloudKit is a one-line toggle (`cloudKitDatabase: .automatic`) when we're ready later.

### 2.1.2 Model Container Setup
```swift
let container = try! ModelContainer(
    for: AppState.self, UserPreset.self,
    configurations: ModelConfiguration()
)
```

### 2.1.3 Model Actor / Threading
- Use `@Model` objects directly in SwiftUI views (they're `@Observable` in iOS 17+).
- Background LLM calls and API requests run on `Task` or dedicated actors, but model writes should happen on the `@MainActor` or via `modelContext.insert()` / `modelContext.save()`.

---

## Phase 2.2: App State Model

### 2.2.1 `AppState` Model

```swift
@Model
class AppState {
    var wledDeviceAddress: String
    var detectedTopology: LEDTopology
    var totalLEDCount: Int
    var firmwareVersion: String
    var lastConnectedAt: Date?
    
    init(address: String = "", topology: LEDTopology = .strip1D, ledCount: Int = 0, version: String = "") {
        self.wledDeviceAddress = address
        self.detectedTopology = topology
        self.totalLEDCount = ledCount
        self.firmwareVersion = version
        self.lastConnectedAt = nil
    }
}

enum LEDTopology: String, Codable {
    case strip1D
    case matrix2D
}
```

### 2.2.2 Topology Detection

**Auto-detect from WLED API:**

On connection, fetch `/json/info`:

| Field | How to infer topology |
|-------|---------------------|
| `leds.maxseg` | If > 1 and 2D segment fields exist, likely matrix |
| `fxdata` flags | If many effects have flag `2` (2D-only), suggests matrix |
| Firmware version | 0.14+ supports 2D; earlier versions are strip-only |

**Fallback:** If auto-detection is ambiguous, default to `.strip1D` and expose a manual override toggle in Settings.

### 2.2.3 Device Connection State
- Store connection metadata in `AppState` so the LLM prompt builder knows what topology to filter by.
- On reconnection, re-fetch `/json/info` + `/json/eff` + `/json/fxdata` to update the runtime catalog.

---

## Phase 2.3: Effect Catalog

### 2.3.1 Bundled Static Catalog

**Source:** Parse the HTML at `kno.wled.ge/features/effects/` and `/features/palettes/`.

**Output:** A bundled `effects-catalog.json` file containing structured entries for all built-in effects:

```json
{
  "effects": [
    {
      "id": 43,
      "name": "Rain",
      "description": "Like Fireworks, but the blobs move downward like falling rain drops.",
      "flags": ["1", "2"],
      "colors": ["Fx", "Bg"],
      "parameters": [
        { "key": "sx", "label": "Speed", "description": "Fall speed of rain drops" },
        { "key": "ix", "label": "Spawning rate", "description": "How frequently new drops appear" }
      ],
      "palette": true,
      "defaults": { "sx": 128, "ix": 128 }
    }
  ],
  "palettes": [
    { "id": 9, "name": "Ocean", "description": "Blue-green gradients evoking ocean waves." }
  ]
}
```

**Process:** One-time extraction. Can be done by:
- Copy-pasting the HTML into an LLM prompt asking for structured JSON output
- Or a Python/JS script parsing the DOM
- The result is checked into the repo and bundled with the app

**Rationale:** The HTML docs have rich human descriptions ("individual LEDs drop downward like falling rain") that `/json/fxdata` does not provide. The LLM needs these descriptions to reason visually.

### 2.3.2 Runtime Catalog Merge

On device connection:
1. Fetch `/json/eff` → array of effect names
2. Fetch `/json/pal` → array of palette names
3. Fetch `/json/fxdata` → parameter/flag metadata strings
4. Fetch `/json/info` → `fxcount`, `palcount`, firmware version

**Merge logic:**
- Match runtime effect IDs to bundled entries by ID
- If an effect exists in both: use bundled description + runtime name (in case names differ)
- If runtime has an effect not in the bundle (custom effect): include with name only, description = "Custom effect, no description available"
- Filter out effects with name `RSVD` or `-` (unsupported in this build)
- Filter out effects whose flags are incompatible with `detectedTopology` (e.g., flag `2` only for matrix when user has a strip)

**Result:** A runtime `AnnotatedCatalog` object used to build LLM system prompts.

### 2.3.3 Catalog Update Strategy
- The bundled JSON is versioned with the app (e.g., `catalog-v0.14.json`).
- If the connected WLED device reports a newer firmware version than the bundled catalog, log a warning but still use the bundled catalog (effect IDs are generally stable across versions).
- Custom effects from the device are appended to the runtime catalog but lack rich descriptions.

---

## Phase 2.4: User Preset Data Model

### 2.4.1 `UserPreset` Model

```swift
@Model
class UserPreset {
    var id: UUID
    var title: String
    var userPrompt: String
    var type: PresetType
    var configuration: PresetConfiguration
    var audioAssetName: String?
    var createdAt: Date
    var updatedAt: Date
    
    init(title: String, userPrompt: String, type: PresetType, configuration: PresetConfiguration, audioAssetName: String? = nil) {
        self.id = UUID()
        self.title = title
        self.userPrompt = userPrompt
        self.type = type
        self.configuration = configuration
        self.audioAssetName = audioAssetName
        self.createdAt = Date()
        self.updatedAt = Date()
    }
}

enum PresetType: String, Codable {
    case pattern       // Persistent mood
    case effect        // One-off event (stored for reuse)
    case oneOff        // Ephemeral trigger (e.g., lightning)
}
```

**Removed from earlier draft (explicitly not included):**
- `isFavorite` — not needed for MVP
- `catalogVersion` — overkill; we'll handle catalog compatibility at the prompt level
- `llmProvider` / `responseSnapshot` — audit trail is future work
- `generationHistory` — simplified; only store `userPrompt`

### 2.4.2 `PresetConfiguration` Enum

```swift
enum PresetConfiguration: Codable {
    case simple(WLEDState)                        // Single effect on segment 0
    case sequence([TimedState])                     // App-managed timed playlist
}

struct TimedState: Codable {
    var state: WLEDState
    var duration: TimeInterval?                    // nil = indefinite (for last step or base layer)
    var transition: Int                            // WLED transition frames (100ms units)
}
```

**Why `sequence` instead of WLED native playlists:**
- Native WLED playlists (`/json/playlist`) require referencing preset IDs (1–250) that must already be saved on the device. This is too indirect for a generative flow where presets are created dynamically.
- App-managed sequences send state updates directly via `/json/state` on a timer. Simpler, more flexible, and no need to pollute the WLED device's preset slots.
- Trade-off: the app must stay active (or use background tasks) to advance the sequence. Acceptable for MVP.

### 2.4.3 `WLEDState` and `WLEDSegment` Updates

The existing `WLEDState` and `WLEDSegment` structs in `WLEDState.swift` are mostly fine but need to be expanded to support the full segment model:

- Add `start`, `stop`, `startY`, `stopY` to `WLEDSegment` (for segment bounds)
- Add `c1`, `c2`, `c3`, `o1`, `o2`, `o3` (custom parameters from effect metadata)
- Keep `Codable` for JSON serialization to WLED API

These are **API structs** (not `@Model`), so they stay lightweight.

---

## Phase 2.5: Topology-Aware LLM Prompts

### 2.5.1 System Prompt Builder

A `PromptBuilder` service that assembles the system prompt from:
1. **Static instructions:** "You are an LED lighting designer. The user describes a mood. You select effects and parameters from the catalog below."
2. **Topology context:** "The user's installation is a {strip/matrix} of {N} LEDs. Only suggest effects compatible with this topology."
3. **Filtered effect catalog:** Only effects whose flags match the detected topology (flag `1` for strip, `2` for matrix, or both).
4. **Palette list:** Available color palettes with descriptions.

### 2.5.2 Two Prompt Modes

| Mode | Purpose | System Prompt Focus |
|------|---------|---------------------|
| **Creation** | Generate from a raw description | "Given this catalog, create a configuration that matches the user's description. Return 2–4 variations." |
| **Refinement** | Modify an existing preset | "Here is the current WLED state and the user's change request. Modify only what's needed to fulfill the request." |

### 2.5.3 LLM Response Format

Require structured JSON from the LLM:

```json
{
  "variations": [
    {
      "title": "Gentle Elfgarden",
      "description": "Soft green twinkle with occasional warm sparkles",
      "state": { "on": true, "bri": 180, "seg": [{"id": 0, "fx": 51, "sx": 80, "ix": 120, "pal": 10, "col": [[0,255,100]]}] }
    },
    {
      "title": "Mystic Elfgarden",
      "description": "Deeper emerald with faster twinkle rate",
      "state": { "on": true, "bri": 160, "seg": [{"id": 0, "fx": 51, "sx": 140, "ix": 180, "pal": 10, "col": [[0,200,80]]}] }
    }
  ]
}
```

For sequences, `state` can be replaced with a `sequence` array:

```json
{
  "variations": [
    {
      "title": "Rain with Lightning",
      "sequence": [
        { "state": { ...rain effect... }, "duration": 25, "transition": 0 },
        { "state": { ...lightning effect... }, "duration": 2, "transition": 0 }
      ]
    }
  ]
}
```

---

## Phase 2.6: Creation Flow

### 2.6.1 UI: Create New Preset
- **Text input** with placeholder: "Describe the mood... (e.g., 'Elfgarden in the rain')"
- **Microphone button** for voice dictation (system `Speech` framework or keyboard mic)
- **Suggested prompt chips** below the input: "Starry night", "Cyberpunk alley", "Warm campfire"
  - Static curated list initially; can become dynamic later

### 2.6.2 LLM Request
- User submits prompt → app shows loading indicator
- `PromptBuilder` assembles system prompt with topology + filtered catalog
- Send to LLM (OpenAI-compatible API initially; Apple Intelligence abstracted behind same protocol)
- Request 2–4 variations with `temperature` > 0 for diversity

### 2.6.3 Variation Selection UI
- LLM returns variations → present as cards/sheets
- Each card shows: auto-generated title, description, and a **"Preview on LEDs"** button
- User taps preview → app immediately sends the WLED state to the device
- User swipes between variations, previews each
- **"Save"** button on the chosen variation → creates `UserPreset` and stores in SwiftData
- **"Try Another"** button → re-prompts LLM with same description (different seed/variations)

### 2.6.4 Preset Storage on Save
```swift
let preset = UserPreset(
    title: variation.title,
    userPrompt: originalUserPrompt,
    type: .pattern,
    configuration: .simple(variation.state)
)
modelContext.insert(preset)
try? modelContext.save()
```

---

## Phase 2.7: Refinement Flow

### 2.7.1 Entry Point
- Long-press or "Edit" button on a saved preset opens refinement mode
- UI shows: current title, current state preview (active on LEDs), text input for change request

### 2.7.2 Refinement Prompt
The LLM receives:
1. The original `userPrompt`
2. The current WLED state (or sequence)
3. The user's new change request: "more green", "slower pulse", "add lightning"

System prompt: "You are modifying an existing LED configuration. Make minimal changes to fulfill the user's request. Preserve the overall mood unless explicitly asked to change it."

### 2.7.3 Result Handling
- LLM returns a single updated variation (not multiple — refinement should feel focused)
- Preview on LEDs
- User chooses:
  - **Save** → overwrites `UserPreset.configuration` and updates `updatedAt`
  - **Save as New** → creates a new `UserPreset` with a new title
  - **Discard** → reverts to previous state

---

## Phase 2.8: Preset Management UI

### 2.8.1 Preset List
- Grid or list view of all `UserPreset`s
- Section headers: **Patterns** (`.pattern`), **Effects** (`.effect` / `.oneOff`)
- Tap a pattern → activate immediately (send state to WLED)
- Tap an effect → trigger one-off (save current state, play effect, restore)
- Swipe to delete
- Pull to refresh (re-fetches device state to ensure sync)

### 2.8.2 Active State Indicator
- Show which preset is currently active
- For sequence presets: show current step and progress
- Stop button to halt a sequence

### 2.8.3 Sequence Execution
```swift
class SequencePlayer {
    private var steps: [TimedState]
    private var currentIndex: Int = 0
    private var timer: Timer?
    
    func play() async {
        for (index, step) in steps.enumerated() {
            currentIndex = index
            try? await client.updateState(step.state)
            if let duration = step.duration {
                try? await Task.sleep(for: .seconds(duration))
            } else {
                break // Indefinite last step
            }
        }
    }
}
```

---

## Phase 2.9: One-Off Effects (Integration with Phase 3)

The existing Phase 3 plan (One-Off Effects) is updated to use the same data model:

- One-off effects are stored as `UserPreset` with `type: .oneOff`
- Triggering an effect:
  1. Save current WLED state
  2. Apply the effect's `configuration`
  3. If it's a `.simple` state with no duration: user manually dismisses
  4. If it's a `.sequence` with one step and a duration: auto-restore after duration
  5. Restore saved state

This unifies patterns and effects under one model, simplifying the codebase.

---

## Phase 2.10: Audio Integration Prep

**Not implementing audio in this phase, but model is ready:**
- `UserPreset.audioAssetName: String?` exists
- Audio assets will be bundled MP3s named by theme ("rain-ambient", "thunder-clap", "forest-wind")
- The `AudioManager` (already partially built) will be wired up in Phase 4

---

## Technical Decisions & Trade-Offs

| Decision | Rationale |
|----------|-----------|
| **SwiftData over Core Data** | iOS 17+ target, less boilerplate, SwiftUI-native, CloudKit ready |
| **App-managed sequences over WLED native playlists** | Native playlists require preset slot IDs; too indirect for generative flow |
| **Bundled catalog + runtime merge** | Rich descriptions only available in HTML docs; runtime API only gives terse metadata |
| **Two system prompts (creation vs refinement)** | Refinement needs different context (existing state + change request vs. blank slate + description) |
| **Single `UserPreset` model for patterns and effects** | Unified model reduces duplication; `PresetType` enum distinguishes behavior |
| **No `isFavorite` / `catalogVersion` / audit trail** | Simpler model; can add later without migration since SwiftData handles schema evolution |

---

## What We Explicitly Decided NOT To Do

| Item | Reason |
|------|--------|
| **Effect overlay via overlapping segments** | WLED 16.0+ supports it, but requires multi-segment config and overlay mode selection. Adds complexity. Defer to future phase. |
| **WLED native `/json/playlist` API** | Requires saving presets to numbered slots (1–250) on the device first. App-managed timing is simpler and more flexible. |
| **iCloud sync** | SwiftData supports it with one line, but not enabling until Phase 6. Keeps local-only for now. |
| **Shell scripts to fetch `/json/eff` etc.** | Using HTML doc parsing for initial catalog instead. Runtime API used for merge/verification only. |
| **Per-LED control / manual color wheels / hex input** | Explicitly out of scope per PRD non-goals. The app is generative-only. |
| **Custom audio upload / audio generation via LLM** | Phase 6 feature. Phase 4 will use bundled clips only. |
| **Apple Intelligence as primary LLM** | Starting with OpenAI-compatible API. Apple Intelligence abstraction layer is in place but not the default yet. |
| **Preset versioning / undo / diff history** | Removed `generationHistory`, `llmProvider`, `responseSnapshot` from model as overkill for MVP. |

---

## Success Criteria

- [ ] App detects LED topology on connection and filters the effect catalog accordingly.
- [ ] User can create a new preset by typing a description, receive 2–4 variations, preview each on the physical LEDs, and save one.
- [ ] Saved presets persist across app restarts in SwiftData.
- [ ] User can refine a saved preset with a follow-up prompt, preview the result, and save or discard.
- [ ] Presets can be simple single-effect configurations or timed sequences.
- [ ] The effect catalog includes rich descriptions from the bundled JSON, merged with runtime-discovered effects.
- [ ] LLM system prompts correctly exclude effects incompatible with the detected topology.

---

## Appendix: Model Diagram

```
AppState (SwiftData)
├── wledDeviceAddress: String
├── detectedTopology: LEDTopology (.strip1D / .matrix2D)
├── totalLEDCount: Int
├── firmwareVersion: String
└── lastConnectedAt: Date?

UserPreset (SwiftData)
├── id: UUID
├── title: String
├── userPrompt: String           ← Original description (for refinement context)
├── type: PresetType
│   ├── .pattern                  ← Persistent mood
│   ├── .effect                   ← Stored one-off (reusable)
│   └── .oneOff                   ← Ephemeral trigger
├── configuration: PresetConfiguration
│   ├── .simple(WLEDState)       ← Single effect on segment 0
│   └── .sequence([TimedState])   ← App-managed timed playlist
├── audioAssetName: String?      ← Optional audio (Phase 4)
├── createdAt: Date
└── updatedAt: Date

WLEDState (Codable, API struct)
├── on: Bool?
├── bri: Int?
├── transition: Int?
└── seg: [WLEDSegment]

WLEDSegment (Codable, API struct)
├── id, start, stop, startY, stopY
├── fx, sx, ix, c1, c2, c3, o1, o2, o3, pal
└── col: [[Int]]?

TimedState (Codable)
├── state: WLEDState
├── duration: TimeInterval?      ← nil = indefinite
└── transition: Int
```

---

*This document is intended to be updated as implementation progresses. Changes here should be reflected in the PRD if they alter product behavior.*
