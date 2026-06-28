# Development Plan: Data Model, Persistence & Generative Scenes

> **Status:** In progress
> **Last updated:** 2026-06-28
> **Scope:** SwiftData persistence, WLED device preset import, multi-segment effect overlay, LLM-driven scene generation.
> **Supersedes:** Phase 2 of `development-plan.md` (Patterns & Presets). Phases 1, 3–6 remain unchanged.

---

## Overview

The app turns natural-language mood descriptions into WLED JSON state. The earlier draft assumed the app would own both the LED layout (segment boundaries, reverse flags, spacing) **and** the effects layered on top. In practice that duplicates work the WLED web UI already does well, and exposing a full segment configurator in the app is far too much UI surface for an MVP.

The revised model splits the two concerns:

1. **WLED Device Presets** (configured in the WLED web UI) are the source of truth for the physical LED layout — segment `start`/`stop`, `rev`, names, grouping/spacing. The app imports them read-only and can activate them by slot ID via `{"ps": N}`.
2. **Scenes** (app-defined, SwiftData-persisted) layer creative choices on top of a layout. A Scene references a WLED preset for layout, then optionally overlays per-segment effect assignments (`fx`, `col`, `sx`, `ix`, `bri`) without touching boundaries.

This keeps the WLED web UI as the physical-wiring editor and the iPhone app as the creative/LLM-driven layer, with no segment-configuration UI in the app.

The app will:

1. Detect the LED installation's topology (1D strip vs 2D matrix) and capabilities at runtime.
2. Maintain a two-layer effect catalog: hand-crafted rich descriptions (bundled) merged with runtime-discovered effect lists from the WLED device.
3. Import WLED device presets on connect as `Scene` rows of kind `.devicePreset` (baseline scenes that just send `{"ps": N}`).
4. Use SwiftData to persist user-created Scenes (`.composite`) that combine a layout preset with per-segment effect overlays.
5. Provide a creation flow where users describe moods via text or voice, the LLM picks an appropriate layout from imported device presets and proposes effect/color assignments per segment, and the user saves the result.
6. Provide a refinement flow where existing Scenes are iteratively evolved through follow-up prompts.

---

## Phase 2.1: SwiftData Infrastructure

### 2.1.1 Enable SwiftData
- `SwiftData` framework is linked and `ModelContainer` is created in `WLEDApp.swift`.
- **CloudKit sync is intentionally disabled** (local storage only). CloudKit is a one-line toggle (`cloudKitDatabase: .automatic`) when we're ready later.

### 2.1.2 Model Container Setup

The container is created via `createModelContainer()` in `WLEDApp.swift`. If the existing on-disk SwiftData store is schema-incompatible (e.g. after a model rename or field change), the store files are deleted and a fresh container is created. This avoids silent save failures during development.

```swift
private func createModelContainer() -> ModelContainer {
    do {
        return try ModelContainer(for: [AppState.self, Scene.self])
    } catch {
        deleteStoreFiles()   // wipe default.store / -.wal / -.shm
        do {
            return try ModelContainer(for: [AppState.self, Scene.self])
        } catch {
            fatalError("Could not create ModelContainer even after resetting store: \(error)")
        }
    }
}
```

### 2.1.3 Model Actor / Threading
- `@Model` objects are used directly in SwiftUI views (they're `@Observable` in iOS 17+).
- Background LLM calls and API requests run on `Task`; model inserts and `modelContext.save()` happen via the `@MainActor`-bound `modelContext` from the environment.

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

    init(address: String = "", topology: LEDTopology = .strip1D,
         ledCount: Int = 0, version: String = "")
}
```

`LEDTopology` lives in `WLEDShared` (`WLEDCore.swift`) so both the iOS app and the watchOS app can use it.

### 2.2.2 Topology Detection

On connection, the client fetches `/json/info`, `/json/eff`, `/json/fxdata`. Detection order (see `WLEDClient.detectTopology()`):

| Signal | Inference |
|-------|-----------|
| Firmware version | 0.14+ supports 2D; earlier versions are strip-only |
| `fxdata` flags | Many effects with flag `2` suggests matrix |
| LED count | Perfect square or common matrix size (64/128/256/512/1024) suggests matrix |

**Fallback:** ambiguous → `.strip1D`, manual override in Settings later.

### 2.2.3 Device Connection State
- Connection metadata persists in `AppState` so the LLM prompt builder knows what topology to filter by.
- On reconnection, re-fetch `/json/info` + `/json/eff` + `/json/fxdata` to update the runtime catalog, and re-import device presets (see 2.4.3).

---

## Phase 2.3: Effect Catalog

### 2.3.1 Bundled Static Catalog

**Source:** `scripts/parse_wled_catalog.py` scrapes `kno.wled.ge/features/effects/` and `/features/palettes/`, producing `WLEDApp/effects-catalog.json`.

```json
{
  "effects": [
    {
      "id": 43,
      "name": "Rain",
      "description": "Like Fireworks, but the blobs move downward like falling rain drops.",
      "flags": ["1", "2"],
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

**Rationale:** the HTML docs have rich human descriptions ("individual LEDs drop downward like falling rain") that `/json/fxdata` does not provide. The LLM needs these descriptions to reason visually.

### 2.3.2 Runtime Catalog Merge

On device connection:
1. Fetch `/json/eff` → array of effect names
2. Fetch `/json/pal` → array of palette names
3. Fetch `/json/fxdata` → parameter/flag metadata strings
4. Fetch `/json/info` → `fxcount`, `palcount`, firmware version

**Merge logic (see `EffectCatalog` in `WLEDShared`):**
- Match runtime effect IDs to bundled entries by ID
- Both have entry: use bundled description + runtime name
- Runtime-only (custom effect): name only, description = stub
- Filter out `RSVD`/`-` names and topology-incompatible flags

### 2.3.3 Catalog Update Strategy
- The bundled JSON is versioned with the app (e.g. `catalog-v0.14.json`).
- If the device firmware is newer than the bundled catalog, log a warning but keep using the bundled catalog — effect IDs are generally stable across versions.
- Custom effects from the device are appended to the runtime catalog but lack rich descriptions.

---

## Phase 2.4: Scene Data Model

### 2.4.1 Domain Split: Device Preset vs Scene

**WLED Device Preset** — a snapshot stored on the ESP32 in `/presets.json` and managed via the WLED web UI. Contains the full physical layout (segment `start`/`stop`, `rev`, `grp`, `spc`, names) plus whatever effects/colors the user last tuned. Activated via `{"ps": N}` to `/json/state`.

**Scene** — an app-level SwiftData row that either:
- mirrors a WLED device preset (kind `.devicePreset`), so it's selectable from the app as a baseline, or
- composites a layout preset with per-segment effect overlays (kind `.composite`) generated by the LLM.

The two `SceneKind` cases are mutually exclusive and drive activation behavior (see 2.4.4).

### 2.4.2 `Scene` Model

```swift
enum SceneKind: String, Codable {
    case devicePreset    // imported from WLED; activating sends {"ps": N}
    case composite       // app-created; activates preset then overlays per-segment effects
}

@Model
class Scene {
    var id: UUID
    var title: String
    var userPrompt: String                // LLM input or "Imported from WLED device"
    var kind: SceneKind

    /// WLED preset slot ID. For `.devicePreset` this is the source slot.
    /// For `.composite` this is the layout the LLM/user chose.
    var presetId: Int?

    /// Optional per-segment effect overlay applied AFTER the preset is loaded.
    /// Always nil for `.devicePreset`. May be nil for `.composite` if the scene
    /// only wants to activate the preset's own effects.
    var segmentEffects: [SegmentEffectAssignment]?

    /// Natural-language description of what this preset's layout is good for,
    /// e.g. "Zigzag raindrop strands, good for directional rain effects".
    /// Used as context for the LLM when choosing a layout for new composite scenes.
    var layoutDescription: String?

    var audioAssetName: String?
    var sourceDeviceAddress: String?      // device a `.devicePreset` was imported from
    var createdAt: Date
    var updatedAt: Date
}
```

**Removed from earlier draft (explicitly not included):**
- `UserPreset` class (renamed to `Scene`)
- `PresetType` enum (replaced by `SceneKind`)
- `PresetConfiguration` enum (`.simple`/`.sequence` removed — Scenes use `presetId` + `segmentEffects` instead of storing a full `WLEDState`)
- `TimedState` (app-managed sequences are deferred; see 2.10)
- `isFavorite`, `catalogVersion`, `llmProvider`, `responseSnapshot`, `generationHistory` — overkill for MVP

### 2.4.3 `SegmentEffectAssignment`

```swift
public struct SegmentEffectAssignment: Codable, Identifiable {
    public let id: UUID
    public let segmentId: Int           // which WLED segment this overlays
    public let effectId: Int            // WLED fx ID
    public let color: [[Int]]?          // optional [R,G,B] triples
    public let speed: Int?              // sx
    public let intensity: Int?          // ix
    public let brightness: Int?         // per-segment bri
}
```

When a `.composite` Scene is activated, the app:
1. Sends `{"ps": presetId}` to load the layout (boundaries, `rev`, names come from the device preset)
2. Sends `{"seg": [{...}, ...]}` with one entry per `SegmentEffectAssignment`, including only `fx`/`col`/`sx`/`ix`/`bri` — never `start`/`stop`/`rev` (those stay as the preset defined)

This decouples physical wiring (on the device) from creative choices (in the app).

### 2.4.4 Activation Flow

| Scene kind | Step 1 | Step 2 |
|------------|--------|--------|
| `.devicePreset` | `client.activatePreset(presetId)` | — (effects come from the preset) |
| `.composite` with `segmentEffects == nil` | `client.activatePreset(presetId)` | — (effect overlay intentionally empty) |
| `.composite` with `segmentEffects == [...]` | `client.activatePreset(presetId)` | `client.applySegmentEffects(segmentEffects)` |

Implemented in `ContentView.activateScene(_:)` and `WLEDClient.activatePreset(_:)` / `WLEDClient.applySegmentEffects(_:)`.

### 2.4.5 Importing WLED Device Presets

On each successful connection, `loadPresetsFromDevice()` fetches `/presets.json` and:

1. Decodes the JSON object keyed by slot ID (string → int).
2. For each entry, decodes a `WLEDPreset` (name + state) **individually** so one malformed entry doesn't fail the whole import. Playlist-style entries (no decodable state, or with `ps` as an array) are skipped and reported via `PresetFetchDiagnostics`.
3. Looks up an existing `Scene` by `(sourceDeviceAddress, presetId)`; if found, updates its title. Otherwise inserts a new `Scene` with `kind: .devicePreset`.
4. Skipped/playlist keys are surfaced in the status bar for debugging.

This means imported scenes are **idempotent** across reconnects: they don't duplicate, they just refresh title/state. The `presetId` + `sourceDeviceAddress` pair is the de-duplication key.

### 2.4.6 `WLEDState`, `WLEDSegment`, `WLEDPreset` Updates

`WLEDState` and `WLEDSegment` in `WLEDShared/WLEDCore.swift` round-trip the full WLED JSON shape now:

- `WLEDState.ps: Int?` — activates a preset by slot ID on POST
- `WLEDSegment` adds `rev`, `mi`, `sel`, `n`, `len`, `grp`, `spc`, `of` (previously dropped)
- Custom `init(from:)` provides safe defaults for `id`/`fx`/`sx`/`ix`/`pal` so minimal segment entries in `presets.json` don't fail decoding
- `WLEDPreset` decodes `name` + top-level state fields but deliberately omits `ps` (playlist presets use `ps` as an array; we use the outer slot ID, never the inner `ps`)

These are **API structs** (not `@Model`), shared between iOS and watchOS via the `WLEDShared` framework.

---

## Phase 2.5: Topology-Aware LLM Prompts

### 2.5.1 System Prompt Builder

A `PromptBuilder` service assembles the system prompt from:
1. **Static instructions:** "You are an LED lighting designer. The user describes a mood. You select a layout and effects from the catalog below to produce a Scene."
2. **Topology context:** "The user's installation is a {strip/matrix} of {N} LEDs. Only suggest effects compatible with this topology."
3. **Available layouts (imported device presets):** Each device-preset Scene's `title` + `layoutDescription`, plus its `presetId`. The LLM picks one as the layout for the new scene.
4. **Filtered effect catalog:** Only effects whose flags match the detected topology (flag `1` for strip, `2` for matrix, or both).
5. **Palette list:** Available color palettes with descriptions.

### 2.5.2 Two Prompt Modes

| Mode | Purpose | System Prompt Focus |
|------|---------|---------------------|
| **Creation** | Generate from a raw description | "Given these layouts and this catalog, pick the best layout and propose per-segment effect assignments. Return 2–4 variations." |
| **Refinement** | Modify an existing Scene | "Here is the current Scene (presetId + segment effects) and the user's change request. Modify only what's needed to fulfill the request." |

### 2.5.3 LLM Response Format

For a `.composite` scene the LLM returns:

```json
{
  "variations": [
    {
      "title": "Blue Rain",
      "description": "Steady blue raindrops, slower fall speed",
      "presetId": 2,
      "segmentEffects": [
        { "segmentId": 0, "effectId": 0,  "color": [[255,255,255]] },
        { "segmentId": 1, "effectId": 43, "color": [[0,0,255]],   "speed": 80 },
        { "segmentId": 2, "effectId": 43, "color": [[0,0,255]],   "speed": 80 }
      ]
    }
  ]
}
```

`presetId` references one of the imported `.devicePreset` Scenes; `segmentEffects` overlays per-segment choices on top of that layout.

For a `.devicePreset`-only scene (no overlay), the LLM can return just `{ "presetId": N }` — the app activates the WLED preset as-is.

---

## Phase 2.6: Creation Flow

### 2.6.1 UI: Create New Scene
- **Text input** with placeholder: "Describe the mood... (e.g., 'Elfgarden in the rain')"
- **Microphone button** for voice dictation (system `Speech` framework or keyboard mic)
- **Suggested prompt chips** below the input: "Starry night", "Cyberpunk alley", "Warm campfire"
  - Static curated list initially; can become dynamic later

### 2.6.2 LLM Request
- User submits prompt → app shows loading indicator
- `PromptBuilder` assembles system prompt with topology + filtered catalog + imported device-preset layouts
- Send to LLM (OpenAI-compatible API initially; Apple Intelligence abstracted behind same protocol)
- Request 2–4 variations with `temperature` > 0 for diversity

### 2.6.3 Variation Selection UI
- LLM returns variations → present as cards/sheets
- Each card shows: auto-generated title, description, chosen layout name, and a **"Preview on LEDs"** button
- User taps preview → app calls `activateScene` with the candidate (presetId + segmentEffects)
- User swipes between variations, previews each
- **"Save"** button on the chosen variation → creates a `Scene` with `kind: .composite` and stores in SwiftData
- **"Try Another"** button → re-prompts LLM with same description (different seed/variations)

### 2.6.4 Scene Storage on Save
```swift
let scene = Scene(
    title: variation.title,
    userPrompt: originalUserPrompt,
    kind: .composite,
    presetId: variation.presetId,
    segmentEffects: variation.segmentEffects
)
modelContext.insert(scene)
try? modelContext.save()
```

---

## Phase 2.7: Refinement Flow

### 2.7.1 Entry Point
- Long-press or "Edit" button on a saved `.composite` Scene opens refinement mode
- UI shows: current title, current layout (preview on LEDs), text input for change request

### 2.7.2 Refinement Prompt
The LLM receives:
1. The original `userPrompt`
2. The current Scene's `presetId` + `segmentEffects` (as JSON)
3. The user's new change request: "more green", "slower pulse", "add lightning to the hat"

System prompt: "You are modifying an existing LED configuration. Make minimal changes to fulfill the user's request. Preserve the overall mood and the chosen layout unless explicitly asked to change it."

### 2.7.3 Result Handling
- LLM returns a single updated variation (not multiple — refinement should feel focused)
- Preview on LEDs
- User chooses:
  - **Save** → overwrites the Scene's `segmentEffects` and updates `updatedAt`
  - **Save as New** → creates a new `Scene` with a new title
  - **Discard** → reverts to previous state

---

## Phase 2.8: Scene Management UI

### 2.8.1 Scene List

`ContentView` shows two sections, filtered by `Scene.kind`:

**"Device Presets"** (`.devicePreset`, imported from WLED)
- Title + preset ID (or `layoutDescription` if set)
- Tap play → `activateScene` (sends `{"ps": N}` only)
- Not swipeable to delete (source of truth lives on the WLED device)
- Refreshed automatically on each connection via `loadPresetsFromDevice()`

**"My Scenes"** (`.composite`, app-created)
- Title + the original `userPrompt` as a subtitle
- Tap play → `activateScene` (sends `{"ps": N}` then `{"seg": [...]}`)
- Swipe to delete
- "Create New Scene…" button opens `CreatePresetView`

### 2.8.2 Active State Indicator
- Show which Scene is currently active (compare against the last-sent state)
- Highlight currently-active row

### 2.8.3 Layout Descriptions (future)
- Tapping a `.devicePreset` row could open an editor for `layoutDescription` (free text)
- Default to empty for now; the user can add descriptive context for the LLM later

---

## Phase 2.9: One-Off Effects (Integration with Phase 3)

One-off effects (`WLEDOneOffEffect` in `WLEDShared`) remain a separate concept from Scenes — they're ephemeral triggers (lightning, strobe) with save/restore, not persistent moods.

- Stored as static `WLEDOneOffEffect.all` (no SwiftData row)
- Triggered from the "One-Off Effects" section in `ContentView`
- Triggering flow (unchanged from Phase 3):
  1. Save current WLED state (segment 0 fx/speed/intensity + brightness)
  2. Send the one-off effect to segment 0
  3. Sleep for the effect duration
  4. Restore the saved state

No changes to the data model for one-off effects in this phase.

---

## Phase 2.10: Deferred: App-Managed Sequences

App-managed timed sequences (the earlier `TimedState` / `PresetConfiguration.sequence` concept) are **deferied**. When implemented:

- Scenes gain an optional `sequence: [TimedSceneStep]?` field
- `TimedSceneStep` contains a `SegmentEffectAssignment` snapshot + duration + transition
- A `SequencePlayer` actor advances through steps via `client.applySegmentEffects`
- Layout (presetId) is activated once before the sequence starts

This is additive to the existing `Scene` model and shouldn't require a rename.

---

## Phase 2.11: Audio Integration Prep

**Not implementing audio in this phase, but model is ready:**
- `Scene.audioAssetName: String?` exists
- Audio assets will be bundled MP3s named by theme ("rain-ambient", "thunder-clap", "forest-wind")
- The `AudioManager` (already built) will be wired up in Phase 4

---

## Technical Decisions & Trade-Offs

| Decision | Rationale |
|----------|-----------|
| **SwiftData over Core Data** | iOS 17+ target, less boilerplate, SwiftUI-native, CloudKit ready |
| **WLED device presets as layouts; app Scenes as composites** | Physical wiring is fiddly and belongs in the WLED web UI; the app shouldn't duplicate a segment configurator. Keeping layout on the device also means WLED-native fine-tuning (e.g. the rain preset) stays usable as a baseline. |
| **`SceneKind` enum instead of separate tables** | One SwiftData model, simpler queries, easy to split UI by `kind` filter. Device presets and composites share `title`/`userPrompt`/`audioAssetName` fields. |
| **`presetId: Int?` + optional `segmentEffects`** | A `.devicePreset` Scene only needs the slot ID; a `.composite` Scene layers `SegmentEffectAssignment`s on top. This avoids storing a full `WLEDState` snapshot per scene and lets WLED remain the source of truth for segment boundaries. |
| **`layoutDescription` for LLM context** | Lets the user tag imported presets in natural language ("good for chases", "zigzag raindrops") so the LLM can pick a layout for new scenes without the app having to infer physical topology from raw segments. |
| **Auto-reset SwiftData store on schema mismatch** | Avoids silent save failures during iterative development; the app just gets a fresh start on breaking schema changes. |
| **Robust `fetchPresets` with per-entry decode and diagnostics** | WLED `presets.json` commonly mixes regular state presets, empty placeholder slots, and playlist entries. Decoding each entry separately and reporting skipped keys keeps the import resilient across firmware versions. |
| **Bundled catalog + runtime merge** | Rich descriptions only available in HTML docs; runtime API only gives terse metadata |
| **Two system prompts (creation vs refinement)** | Refinement needs different context (existing state + change request vs. blank slate + description) |
| **No `isFavorite` / `catalogVersion` / audit trail** | Simpler model; can add later without migration since SwiftData handles schema evolution |
| **App-managed sequences deferred** | Earlier draft proposed them; the simpler `presetId + segmentEffects` model covers the MVP. Sequences can be added later as an optional `sequence` field on `Scene`. |

---

## What We Explicitly Decided NOT To Do

| Item | Reason |
|------|--------|
| **Segment configurator UI in the app** | Far too much surface area (start/stop/rev/grp/spc/of/mirror). The WLED web UI is already an excellent editor for this; the app stays focused on the creative/LLM layer. |
| **Effect overlay via overlapping segments** | WLED 16.0+ supports it, but requires multi-segment config and overlay mode selection. Adds complexity. Defer to future phase. |
| **WLED native `/json/playlist` API** | Requires saving presets to numbered slots (1–250) on the device first. App-managed sequences (when implemented) are simpler and more flexible. |
| **iCloud sync** | SwiftData supports it with one line, but not enabling until Phase 6. Keeps local-only for now. |
| **Per-LED control / manual color wheels / hex input** | Explicitly out of scope per PRD non-goals. The app is generative-only. |
| **Custom audio upload / audio generation via LLM** | Phase 6 feature. Phase 4 will use bundled clips only. |
| **Apple Intelligence as primary LLM** | Starting with OpenAI-compatible API. Apple Intelligence abstraction layer is in place but not the default yet. |
| **Persisting a full `WLEDState` on composite scenes** | Stores too much device-specific state that drifts when segments change. `presetId` + `segmentEffects` stays minimal. |
| **Preset versioning / undo / diff history** | Removed `generationHistory`, `llmProvider`, `responseSnapshot` from model as overkill for MVP. |

---

## Success Criteria

- [x] App detects LED topology on connection and filters the effect catalog accordingly.
- [x] WLED device presets are imported as `.devicePreset` Scenes on connect and shown in the UI.
- [x] Tapping a device-preset Scene activates it (`{"ps": N}`) on the WLED device.
- [x] Composite Scenes can layer per-segment effects on top of an activated layout preset.
- [ ] User can create a new Scene by typing a description, the LLM picks a layout and proposes effect/color assignments, preview each on the physical LEDs, and save one.
- [ ] Saved Scenes persist across app restarts in SwiftData.
- [ ] User can refine a saved composite Scene with a follow-up prompt, preview the result, and save or discard.
- [x] The effect catalog includes rich descriptions from the bundled JSON, merged with runtime-discovered effects.
- [x] LLM system prompts correctly exclude effects incompatible with the detected topology.

---

## Appendix: Model Diagram

```
AppState (SwiftData)
├── wledDeviceAddress: String
├── detectedTopology: LEDTopology (.strip1D / .matrix2D)
├── totalLEDCount: Int
├── firmwareVersion: String
└── lastConnectedAt: Date?

Scene (SwiftData)
├── id: UUID
├── title: String
├── userPrompt: String                 ← original description (for refinement context)
├── kind: SceneKind
│   ├── .devicePreset                  ← imported from WLED, activates {"ps": N}
│   └── .composite                     ← app-created, layout + per-segment overlay
├── presetId: Int?                     ← WLED slot ID (layout source)
├── segmentEffects: [SegmentEffectAssignment]?  ← optional overlay (nil for .devicePreset)
├── layoutDescription: String?         ← natural-language context for LLM
├── audioAssetName: String?            ← optional audio (Phase 4)
├── sourceDeviceAddress: String?       ← device a .devicePreset was imported from
├── createdAt: Date
└── updatedAt: Date

SegmentEffectAssignment (Codable, in WLEDShared)
├── id: UUID
├── segmentId: Int                     ← which WLED segment to overlay
├── effectId: Int                      ← WLED fx ID
├── color: [[Int]]?                    ← optional [R,G,B] triples
├── speed: Int?                        ← sx
├── intensity: Int?                    ← ix
└── brightness: Int?                   ← per-segment bri

WLEDState (Codable, API struct in WLEDShared)
├── on: Bool?
├── bri: Int?
├── transition: Int?
├── tt: Int?
├── ps: Int?                           ← activates a preset by slot ID on POST
└── seg: [WLEDSegment]?

WLEDSegment (Codable, API struct in WLEDShared)
├── id, start, stop, len, startY, stopY
├── grp, spc, of
├── fx, sx, ix, c1, c2, c3, o1, o2, o3, pal
├── col, bri, on, cct
├── rev, mi, sel, n                    ← reverse / mirror / selected / name
└── frz, m12, si                       ← effect-specific flags

WLEDPreset (Decodable, in WLEDShared; from /presets.json)
├── name: String?                      ← display name ("n" key)
├── state: WLEDState?                  ← nil for playlist-only entries
└── slotId: Int?                       ← populated by fetchPresets() for diagnostics
```

---

*This document is intended to be updated as implementation progresses. Changes here should be reflected in the PRD if they alter product behavior.*