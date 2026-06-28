# WLED Controller — Product Requirements Document

> **Status:** Draft  
> **Last updated:** 2026-06-28 (updated with LLM integration, effect tags, and OpenAI-compatible provider)  
> **Purpose:** Define *what* we are building and *why*, independent of implementation timeline.

---

## 1. Product Vision

A native iOS app that transforms the experience of controlling addressable LED strips from a technical chore into an expressive, ambient medium. Instead of fiddling with color wheels and effect IDs, users describe the *mood* they want — "starry night," "jungle canopy," "thunderstorm rolling in" — and the app translates that into living light. The result should feel more like a creative instrument or a scene controller than a traditional remote.

---

## 2. Target User

**Primary:** iPhone owners who have (or want) a WLED-based LED installation in their home — bedroom accents, living room ambient lighting, creative projects — and value aesthetics and atmosphere over granular technical control.

**Not the target:** Professional lighting designers or users who want pixel-perfect manual control over every LED. This app is opinionated about reducing complexity.

---

## 3. Core Value Proposition

1. **Describe, don't configure.** Natural language replaces parameter tweaking.
2. **Iterate, don't restart.** Presets can be refined and evolved through follow-up prompts rather than starting from scratch each time.
3. **Compose, don't settle.** The LLM intelligently combines multiple real WLED effects into layered atmospheres — rain with occasional lightning, a base glow with random sparkles — rather than forcing a single effect to do everything.
4. **Presets over sessions.** Patterns are saved, named, and reusable. The app becomes a personal library of atmospheres.
5. **Two modes of interaction:** persistent *moods* (patterns) and spontaneous *events* (effects) that play once and gracefully restore the previous mood.
6. **Atmosphere is audio-visual.** Sound is not an afterthought — looping ambient tracks for moods, one-shot sound effects for events.
7. **Playful, not toy-like.** Clean, modern UI with dynamic, color-reactive backgrounds. 

---

## 4. Key Concepts

### 4.1 Patterns (Moods)
- **Definition:** Persistent LED configurations that loop continuously once activated.
- **Creation:** Generated from a natural language description via LLM interpretation into WLED instruction sets.
- **Storage:** Saved locally as presets. Each preset stores the original description, an auto-generated short title (editable), and the resulting WLED state.
- **Selection:** Tapping a pattern activates it and keeps it running until another pattern is chosen or the LEDs are turned off.
- **Examples:** "Starry night with slow twinkling," "Warm campfire glow," "Neon cyberpunk pulse."

### 4.2 Effects (Events)
- **Definition:** One-off, time-bound LED sequences that play once and then stop.
- **Behavior:** Before triggering an effect, the current pattern state is remembered. After the effect completes, the previous pattern is automatically restored.
- **Exception:** If no pattern was active (LEDs were off or inactive), the LEDs return to that inactive state.
- **UI Treatment:** Distinct from patterns — action buttons rather than selectable cards. Positioned for quick access (e.g., bottom of screen).
- **Examples:** "Lightning flash," "Strobe for 5 seconds," "Color burst."

### 4.3 Sound Layer
- **Pattern Audio:** Looping ambient soundtracks that accompany active patterns (rain, forest, ocean, etc.). Optional per pattern.
- **Effect Audio:** One-shot sound effects synchronized to effect triggers (thunderclap with lightning, etc.).
- **Source:** Initially a bundled library of copyright-free audio clips. Long-term: generated on-demand via multimodal LLM based on the same description used for the visual pattern.

### 4.4 Variations
- When generating a new pattern or effect, the LLM returns not one but **multiple candidate configurations** for the same description.
- The user can preview each variation and choose the one they want to save.
- This turns generation from a single shot into a curated selection process.

### 4.5 Effect Catalog as LLM Context
- The app maintains a catalog of all **built-in WLED effects** (and palettes) with:
  - The effect name (e.g., "Raindrops", "Twinkle")
  - A rich visual description of what the effect looks like (e.g., "individual LEDs drop downward like falling rain")
  - The available tunable parameters (speed, intensity, color, etc.) and what each parameter controls
  - **Effect tags** (e.g., `motion_directional`, `sparkle_random`, `simulation_natural`, `game_2d`, `text_image`) that describe the behaviour category of each effect
- This catalog is injected into the LLM's **system prompt** so the model reasons about real, available effects rather than hallucinating configurations.
- Tags are used to **filter effects out of the LLM context** when they are inappropriate for the installation (e.g., `game_2d` and `text_image` effects are hidden by default for 1D strip installs).
- Example: if a user asks for "spaghetti popcorn party," the LLM might select the "Twinkle" effect with red and yellow colors, knowing those parameters exist because the catalog told it so.

### 4.6 Playlists & Multi-Effect Presets (Advanced)
- A preset is not limited to a single effect. It can be a **playlist** or **layered composition** of multiple effects.
- **Sequential playlist:** Effect A runs for a duration, then transitions to Effect B, then back (e.g., gentle rain for 30s, then lightning flash, then rain again).
- **Overlay / base + event:** A base effect runs continuously (e.g., slow green twinkle for "elf garden"), while occasional one-off effects fire on top (e.g., lightning flash every random 10–30s).
- The LLM constructs these playlists by referencing multiple entries from the effect catalog, assigning each a role, duration, and transition behavior.
- Playlists are stored as structured presets and sent to WLED using its built-in preset/playlist system where possible, or managed by the app if WLED's native playlist support is insufficient.

### 4.7 Refinement (Edit / Fine-Tune)
- Any saved preset can be opened for refinement.
- The user describes what they want changed (e.g., "more green," "rain more prominent," "slower pulse") via another LLM prompt.
- This uses a **different system prompt** optimized for modifying an existing WLED state rather than creating from scratch.
- The LLM returns the updated state, which the user can preview before choosing to overwrite the original or save as a new preset.

### 4.8 Visual Backgrounds
- The app's own UI background should react to the currently active pattern.
- Future: A real-time simulated LED strip preview inline in the UI.

---

## 5. Feature Requirements

### 5.1 Onboarding & Connectivity
- **FR-C1:** The app must connect to WLED devices over local Wi-Fi.
- **FR-C2:** A pairing/discovery flow guides the user to connect to the WLED device's Wi-Fi network or enter its IP address/hostname.
- **FR-C3:** Device address must be persisted so the user does not re-enter it every session.
- **FR-C4:** Connection state must be clearly surfaced in the UI.

### 5.2 Pattern & Effect Creation
- **FR-P1:** Users can create a new pattern or effect by typing a natural language description into a text input.
- **FR-P1b:** The text input must support voice dictation / speech-to-text transcription so users can describe what they want verbally.
- **FR-P2:** The app displays **suggested prompts** as tappable chips or cards (e.g., "Elfgarden in the rain," "Starry night," "Cyberpunk alley") so users can generate something instantly without composing a prompt.
- **FR-P3:** When the user submits a description (typed, dictated, or tapped from suggestions), the app sends it to an LLM with a system prompt instructing it to return multiple valid WLED JSON state configurations for the same concept.
- **FR-P4:** The LLM returns a set of **variations** (e.g., 2–4 options) rather than a single state. Each variation is displayed as a selectable option.
- **FR-P5:** The user can preview/activate any variation on the physical LEDs before deciding which one to save.
- **FR-P6:** Once a variation is chosen, it is stored as a preset. A preset contains:
  - A short title (auto-generated by LLM, user-editable in future)
  - The original full description
  - Either a **single WLED state** or a **structured playlist** (sequence/overlay of multiple effects with timing and transition rules)
  - The effect catalog version used at creation time (for future compatibility)
- **FR-P7:** Presets (patterns and effects) are displayed in a browsable collection (grid or list).
- **FR-P8:** Tapping a pattern activates it immediately.
- **FR-P9:** Presets can be deleted.
- **FR-P10:** The creation flow must allow activation/preview both before and after saving.

### 5.3 Refinement & Editing
- **FR-RE1:** Any saved preset can be opened in an **Edit / Refine** mode.
- **FR-RE2:** In refinement mode, the user sees the current preset's state and can submit a follow-up natural language prompt describing desired changes.
- **FR-RE3:** The follow-up prompt is sent to the LLM with a **different system prompt** optimized for modifying an existing WLED state (e.g., "make it more green," "increase rain prominence," "slow down the pulse").
- **FR-RE4:** The LLM returns the updated state, which the user can preview on the LEDs.
- **FR-RE5:** After previewing, the user can choose to:
  - **Save** — overwrite the original preset with the refined version.
  - **Save as New** — create a new preset while keeping the original.
  - **Discard** — abandon the changes and return to the original.

### 5.4 Effect Management
- **FR-E1:** Users can create or select one-off effects similar to patterns but tagged as effects.
- **FR-E2:** Effects are visually distinct from patterns and positioned for quick trigger access.
- **FR-E3:** Triggering an effect saves the current LED state, plays the effect, then restores the previous state.
- **FR-E4:** Effects should have a defined duration or completion signal.
- **FR-E5:** Effects can be triggered even when LEDs are inactive/off, in which case they return to off after playing.

### 5.5 Refinement Controls
- **FR-R1:** Global brightness control (applies to all patterns and effects).
- **FR-R2:** Speed control for patterns (maps to WLED speed parameter).
- **FR-R3 (future):** Intensity/saturation control — adjusting whether colors are pastel or vivid.
- **FR-R4 (future):** Per-pattern refinement overrides.

### 5.6 Audio Integration
- **FR-A1:** Ability to assign a looping audio track to a pattern.
- **FR-A2:** Ability to assign a one-shot sound effect to an effect.
- **FR-A3:** Audio plays in sync with visual activation.
- **FR-A4:** Audio can be muted globally.
- **FR-A5 (future):** Audio generation from pattern descriptions.

### 5.7 LLM Integration
- **FR-L1:** The LLM interface is abstracted so the provider can be swapped without changing business logic.
- **FR-L2:** The current implementation uses an **OpenAI-compatible API** (user-provided API key and configurable base URL) as the default provider. Apple Intelligence remains a future option.
- **FR-L3:** LLM settings are stored securely: API key in the iOS Keychain, provider/model/tag preferences in SwiftData.
- **FR-L4:** System prompts must be **versioned and tunable** to improve WLED state generation quality over time.
- **FR-L5:** There must be **at least two distinct system prompts**:
  - **Creation prompt:** For generating new patterns/effects from a raw description.
  - **Refinement prompt:** For modifying an existing WLED state based on a change request.
- **FR-L6:** The LLM returns a **single generated scene** in the first release. Multiple variations remain a future enhancement.
- **FR-L7:** Fine-tuning capability: the system should allow iterative prompt tuning (e.g., adjusting system prompt text or model choice) to improve output quality without code changes.
- **FR-L8:** The system prompt must include a **complete, structured catalog of all available WLED effects** with:
  - Effect ID, name, human-readable visual description, and behaviour tags.
  - Available parameters (speed `sx`, intensity `ix`, colors `col`, etc.) and what each parameter controls for that specific effect.
- **FR-L9:** The catalog must also include **available color palettes** with descriptions so the LLM can choose contextually appropriate palettes (e.g., "ocean" palette for a beach scene).
- **FR-L10:** The LLM must reason about **playlists and multi-effect compositions** where a single user description maps to a sequence or overlay of multiple catalog effects, not just one.
- **FR-L11:** The app must be able to update the effect catalog when WLED firmware versions change (new effects added, parameters changed), ideally by fetching and parsing the effect list from the connected device.
- **FR-L12:** The LLM must choose an appropriate **device preset layout** based on the preset name and its segment structure (e.g., alternating Up/Down strands for sparkle effects, continuous strands for chase effects).
- **FR-L13:** The LLM must assign **different effects to different named segments** where it enhances the scene (e.g., "Hat" segment gets a sparkle while strand segments get rain).
- **FR-L14:** LLM settings (provider base URL, model name, reasoning effort, API key, excluded effect tags) must be configurable in a dedicated settings screen.

### 5.8 Apple Watch Companion
- **FR-W1:** A dedicated watchOS app called **"WLED Effects"** that provides quick access to one-off effects.
- **FR-W2:** The watch app is **effects-only** for this release. It does not show or activate patterns.
- **FR-W3:** The watch acts as a proxy to the paired iPhone. It does not connect to the WLED device directly. All WLED API calls happen on the iPhone via `WatchConnectivity`.
- **FR-W4:** The watch receives the current effect list from the iPhone via application context sync.
- **FR-W5:** Tapping an effect row triggers it immediately via the iPhone.
- **FR-W6:** The focused effect row supports the **double-tap gesture** (thumb + index finger) via `handGestureShortcut(.primaryAction)` on watchOS 11+.
- **FR-W7:** No creation, editing, or persistence on the watch. The watch is a stateless trigger surface.

---

## 6. User Experience Principles

1. **Clean and atmospheric.** The UI itself should feel like part of the ambient experience. Dynamic backgrounds, generous spacing, minimal chrome.
2. **Content-first.** Patterns and effects should take up most of the screen. Controls should be accessible but not dominant.
3. **Immediate feedback.** Tapping something should feel instant. Connection status and errors should be clear but not alarmist.
4. **Progressive disclosure.** Advanced or future features (color intensity, custom audio upload, preview simulation) should not clutter the primary flow.
5. **Accessible input.** Support both typing and voice dictation for pattern creation.
6. **Curated choice, not single-shot.** When generating, present multiple options rather than forcing the user to accept the first output.
7. **Evolution over replacement.** Refining an existing preset should feel as natural as creating a new one.

---

## 7. Platform & Technical Context

| Aspect | Requirement |
|--------|-------------|
| **Platform** | iOS 17+ (SwiftUI) |
| **Watch** | watchOS 11+ (SwiftUI, effects-only companion) |
| **Hardware** | WLED-compatible LED controllers over local Wi-Fi |
| **Protocol** | WLED JSON API (HTTP) |
| **AI** | Apple Intelligence (preferred) + OpenAI-compatible fallback |
| **Audio** | AVFoundation, bundled clips initially |
| **Persistence** | Local device storage (patterns, device address, settings) |
| **Cloud (future)** | iCloud sync for patterns across devices |

---

## 8. Phased Product Vision (Strategic)

This is *not* an implementation schedule — it describes how the product experience evolves in the user's hands.

### Phase A: Core Control
The app connects to WLED, turns LEDs on/off, adjusts brightness, and applies basic built-in effects. This proves the hardware link and gives immediate utility.

### Phase B: Generative Patterns
Users can describe moods in natural language — by typing, dictating, or tapping a suggested prompt. The LLM reasons over a rich catalog of available WLED effects and parameters, returning multiple candidate variations. Each variation is a real, valid WLED configuration (single effect or multi-effect composition). Users preview and save their favorite. The app shifts from "remote control" to "atmosphere library."

### Phase C: Effects & Audio
One-off effects with automatic state restoration, plus synchronized sound. The experience becomes multi-sensory.

### Phase D: Ambient Intelligence
Dynamic UI backgrounds, visual previews of patterns, and smarter LLM integration (Apple Intelligence, generated audio). Preset refinement via follow-up prompts unlocks iterative creative control — users evolve presets rather than starting over. The app feels alive and responsive.

### Phase E: Ecosystem
iCloud sync and sharing. The watch companion (effects-only) shipped earlier as a dedicated release. Future watch expansion may include pattern activation. The experience extends beyond the phone.

---

## 9. Success Metrics

- **Adoption:** Number of patterns created per user (indicates the generative feature is valuable).
- **Retention:** Frequency of app opens for ambient control (not just initial setup).
- **Engagement:** Ratio of pattern usage vs. manual effect tweaking (indicates the mood-first approach is working).
- **Refinement rate:** Percentage of saved presets that are later edited/refined (indicates iterative value).
- **Variation selection:** How often users choose a non-first variation (indicates the multi-option model is useful).
- **Error rate:** LLM-generated WLED states that fail to apply (indicates prompt/system quality).
- **Qualitative:** "Does this feel magical?" — user feedback on the describe-to-light experience.

---

## 10. Explicit Non-Goals

These are intentionally out of scope to maintain focus:

- **Manual per-LED control or custom animation sequencing.** We delegate animation complexity to WLED's built-in effects and palettes.
- **Color wheels, RGB sliders, or hex color input.** Colors emerge from descriptions and pattern generation, not manual picking.
- **Cloud-hosted pattern storage or social sharing in V1.** Everything is local-first.
- **Music-reactive or microphone-driven visuals.** WLED supports this; the app does not need to manage it.
- **Android or cross-platform support.** iOS-only for now.
- **Automated WLED device setup or Wi-Fi provisioning.** Assumes WLED is already on the network.

---

## 11. Open Questions & Decisions

| # | Question | Status | Notes |
|---|----------|--------|-------|
| 1 | How do we visually represent patterns in the UI before real-time preview exists? | Open | Color strips? Gradients? Abstract generative art? |
| 2 | Should patterns include audio by default, or is audio opt-in per pattern? | Open | Leaning toward opt-in to keep creation flow fast. |
| 3 | What is the exact LLM abstraction layer in Swift? | Resolved | Custom `LLMClient` actor with a provider-agnostic request/response shape. OpenAI-compatible chat completions are implemented first. |
| 4 | How do we handle LLM-generated states that are invalid or crash WLED? | Open | Need validation layer + graceful error messaging. |
| 5 | Should there be a "favorites" or "quick access" subset of patterns? | Open | Could reduce scrolling for users with many presets. |
| 6 | What happens if the WLED device goes offline mid-session? | Open | Reconnect logic, error state, or local queue? |
| 7 | How many LLM variations should we request per generation? | Resolved | Single generation for the first release. Multi-variation support is a future enhancement. |
| 8 | Should refinement always overwrite, or always prompt "save vs. save as new"? | Open | Overwrite is faster; "save as new" is safer. Maybe default to overwrite with undo? |
| 9 | How do we surface voice dictation UI — inline mic button, full-screen dictation, or system keyboard mic? | Open | Inline mic is most seamless. |
| 10 | Where do suggested prompts come from — static curated list, LLM-generated based on user history, or both? | Open | Static is fast; dynamic is more personal. Could start static. |
| 11 | How do we discover and keep the effect catalog in sync with the WLED device firmware version? | Resolved | The bundled catalog is enriched at runtime with device effect/palette lists from `/json/eff`, `/json/pal`, and `/json/fxdata`. |
| 12 | How do we describe 100+ WLED effects to the LLM without exceeding token limits? | Resolved | Flat, denormalised prose list with inline tags and parameters. Tags let the model reason by category. |
| 13 | Does WLED's native preset/playlist system support randomized timing and overlays, or does the app need to orchestrate that? | Open | Need to research WLED's playlist API limits. App-level orchestration is a fallback. |
| 14 | How do we represent a playlist in the UI for editing/refinement? | Open | Show timeline? List of steps? Abstract description? |
| 15 | Should the LLM be allowed to invent effect descriptions for effects it hasn't seen, or strictly constrained to the catalog? | Resolved | Strictly constrained to the catalog. Effects not in the bundled catalog fall back to "No description available" but are still listed. |
| 16 | Should the watch app ever support patterns, or remain effects-only? | Open | Effects-only keeps the watch UI minimal. Pattern activation may be added later. |
| 17 | How do we handle double-tap on watch when the iPhone app is in the background? | Resolved | WatchConnectivity `sendMessage` wakes the iPhone app via the session. The iPhone app must handle the trigger in the background. |
| 18 | How should effect categories (tags) be maintained and extended? | Open | Current taxonomy is heuristic-based. May need manual curation or user overrides for best results. |
| 19 | Should palette selection be applied per segment, or only via explicit RGB colours? | Open | `SegmentEffectAssignment` currently lacks a palette field; palette support would require updating the shared model. |

---

## 12. Appendix: Terminology

| Term | Definition |
|------|------------|
| **Pattern** | A persistent, looping LED configuration saved as a preset. |
| **Effect** | A one-off, temporary LED sequence that restores the previous pattern when done. |
| **Preset** | A saved pattern or effect, including its title, description, and WLED state. |
| **WLED State** | The JSON payload sent to the WLED controller defining on/off, brightness, effect, colors, speed, etc. |
| **Effect Catalog** | A structured list of all built-in WLED effects and palettes with descriptions, parameter metadata, and behaviour tags, provided to the LLM as context. |
| **Effect Tags** | Behaviour categories (e.g., `motion_directional`, `sparkle_random`, `game_2d`) assigned to each effect so the LLM can reason by category and so the app can filter inappropriate effects. |
| **Layout Preset** | A device-stored WLED preset that defines the physical segment layout (e.g., Hat + alternating strands). The LLM chooses one per generated scene. |
| **Playlist** | A preset composed of multiple effects arranged sequentially or as overlays, potentially with randomized timing. |
| **Variation** | One of multiple candidate presets (single effect or playlist) generated by the LLM for a single description. |
| **Refinement** | The process of modifying an existing preset via a follow-up LLM prompt. |
| **Suggestion** | A pre-written, tappable prompt that generates a preset without requiring user composition. |

### 13. Resources

Effects: https://kno.wled.ge/features/effects/
JSON API: https://kno.wled.ge/interfaces/json-api/