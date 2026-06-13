# Development Plan: In-App Effect Preview Engine

> **Status:** Draft  
> **Last updated:** 2026-05-17  
> **Scope:** Native iOS effect preview using the real WLED C++ effects engine compiled to WebAssembly.  
> **Supersedes:** Phase 5.2 of `development-plan.md` (LED Strip Preview). Phases 5.1, 5.3–5.5 remain unchanged.

---

## Overview

This plan replaces the original "naïve SwiftUI rectangles" preview idea with a **pixel-accurate, real-time effect preview** that runs the actual WLED firmware logic inside the iOS app. The approach compiles WLED's `FX.cpp` effects engine to WebAssembly (WASM) and executes it via a native WASM runtime (Wasm3 or WasmKit). This gives us:

1. **Exact fidelity:** The preview renders the same logic that drives the physical LEDs.
2. **Full parameter coverage:** Speed, intensity, palette, primary/secondary/tertiary colors, and custom sliders all update the preview in real time.
3. **All 180+ 1D effects:** No hand-written approximations. Every effect WLED supports is available automatically.
4. **Reasonable implementation cost:** The hardest part (compiling ESP32 Arduino C++ to a portable binary) is already solved by the open-source WLED Studio project.

The preview engine lives as a reusable Swift component that can be dropped into the preset creation flow, the preset refinement flow, and a standalone effect browser.

---

## Background: What Already Exists

### WLED Studio (`dolevbs/wledStudio`)
- An open-source browser-native WLED simulator.
- Compiles the real WLED firmware to WASM using Emscripten.
- Includes a "headless" mock HAL that stubs out Arduino/ESP32 hardware calls.
- Exports a clean C API: `wled_init`, `wled_json_command`, `wled_render_frame`, `wled_get_buffer_size`, `wled_get_last_error`.
- Has parity tests against actual WLED hardware.

### WLED+ iOS App (Pixel Heart LLC)
- Closed-source App Store app that advertises "Effect previews!" with real-time slider updates.
- We cannot inspect their implementation, but it proves the product requirement is valid.

### WASM on iOS Ecosystem
- **Wasm3** (`wasm3/wasm3`): Fast C interpreter, runs on iOS. Swift wrappers exist (`shareup/wasm-interpreter-apple`, `Skittyblock/Wasm3`).
- **WasmKit** (`swiftwasm/WasmKit`): Pure Swift WASM runtime, supports iOS 12.0+, no C dependencies.
- **WKWebView**: Supports WASM since iOS 14, but carries WebView overhead.

---

## Phase 5.1: WASM Build Pipeline & Proof of Concept

### 5.1.1 Vendor WLED Studio Build System
- Fork or vendor `dolevbs/wledStudio` into `vendor/wled-studio`.
- The critical files are:
  - `scripts/build_wasm.sh` — Dockerized Emscripten build
  - `src/headless/wled_bridge.cpp` — C API shim
  - `src/headless/Headless_Overrides.h` — mock Arduino defines
- The build script already compiles WLED, FastLED, and palettes to a `.wasm` + `.js` glue file.

### 5.1.2 Verify Local Build
```bash
cd vendor/wled-studio
make sync-wled    # pulls WLED + FastLED submodules
make wasm         # builds public/wasm/wled.wasm + wled.js
```

**Expected outputs:**
- `public/wasm/wled.wasm` (~200–400 KB depending on optimization)
- `public/wasm/wled.js` (Emscripten glue, can be discarded for native runtime)

### 5.1.3 Strip to Raw WASM
- For use in a native iOS runtime, we only need the `.wasm` binary.
- The Emscripten JS glue assumes a browser environment. We will call the WASM module directly from Swift.
- Document the exported function signatures (from `wled_bridge.cpp`):

| C Function | Signature | Purpose |
|-----------|-----------|---------|
| `wled_init` | `(int led_count) -> int` | Initialize engine with N LEDs |
| `wled_json_command` | `(char* json) -> int` | Send a JSON state command |
| `wled_render_frame` | `() -> int` | Advance one animation frame |
| `wled_get_buffer_size` | `() -> int` | Returns `led_count * 3` |
| `wled_get_last_error` | `() -> char*` | Human-readable error string |

### 5.1.4 Test in CLI WASM Runtime
- Use `wasm3` CLI or `wasmtime` to load the `.wasm` and verify the exported functions are visible.
- Feed a sample JSON command (`{"seg":[{"id":0,"fx":43,"sx":128,"ix":128}]}`) and verify no crash.

**Success criteria:** `wled.wasm` builds reproducibly, exports the five functions above, and accepts a JSON command without crashing in a standalone runtime.

---

## Phase 5.2: iOS WASM Runtime Integration

### 5.2.1 Choose Runtime

| Runtime | Type | iOS Support | Swift Package | Pros | Cons |
|---------|------|-------------|---------------|------|------|
| **Wasm3** | C interpreter | iOS 12+ | `shareup/wasm-interpreter-apple` | Fast, battle-tested, small binary | Requires bridging C memory into Swift |
| **WasmKit** | Pure Swift | iOS 12+ | `swiftwasm/WasmKit` | No C/Obj-C bridging, native Swift API | Newer, less iOS-specific documentation |
| **WKWebView** | Browser engine | iOS 14+ | Built-in | Reuse WLED Studio's web renderer | WebView overhead, harder native interop |

**Recommendation:** Start with **Wasm3** via `shareup/wasm-interpreter-apple` because the Shareup blog series documents exactly how to load modules, call functions, and read memory from Swift. We can migrate to WasmKit later if we want to drop the C dependency.

### 5.2.2 Add Swift Package Dependency
```swift
// Package.swift or Xcode SPM
dependencies: [
    .package(url: "https://github.com/shareup/wasm-interpreter-apple.git", from: "0.4.0")
]
```

### 5.2.3 Write `WLEDPreviewEngine` Actor
```swift
import WasmInterpreter
import Foundation

actor WLEDPreviewEngine {
    private let wasm: WasmInterpreter
    private let ledCount: Int
    private var bufferPointer: UnsafeMutablePointer<UInt8>?
    
    init(wasmData: Data, ledCount: Int = 60) throws {
        self.wasm = try WasmInterpreter(stackSize: 512 * 1024)
        self.ledCount = ledCount
        try wasm.load(wasmData)
        
        // Call wled_init
        _ = try wasm.call("wled_init", Int32(ledCount))
        
        // Locate the RGB buffer in WASM linear memory
        let bufferSize = try wasm.call("wled_get_buffer_size") as Int32
        // ... map bufferPointer to the memory offset returned or inferred
    }
    
    func apply(state: WLEDState) throws {
        let json = String(data: try JSONEncoder().encode(state), encoding: .utf8)!
        _ = try wasm.call("wled_json_command", json)
    }
    
    func renderFrame() throws -> Data {
        _ = try wasm.call("wled_render_frame")
        // Copy RGB bytes from WASM memory into Swift Data
        let size = ledCount * 3
        return Data(bytes: bufferPointer!, count: size)
    }
}
```

**Note:** The exact memory mapping API depends on the chosen Swift wrapper. Wasm3 exposes `m3_GetMemory` to get a pointer to the WASM linear memory. The RGB buffer lives at a fixed offset within that memory (WLED Studio writes it to a known location). We may need to add a small C helper to expose the buffer offset if it isn't statically known.

### 5.2.4 JSON Command Format
The `wled_json_command` function accepts the same JSON shape as WLED's `/json/state` API. Examples:

**Set effect + speed + intensity:**
```json
{"seg":[{"id":0,"fx":43,"sx":200,"ix":50,"pal":10}]}
```

**Set colors:**
```json
{"seg":[{"id":0,"col":[[255,170,0],[0,0,255]]}]}
```

**Set brightness + on state:**
```json
{"on":true,"bri":180}
```

### 5.2.5 Error Handling
- If `wled_json_command` returns non-zero, fetch `wled_get_last_error` and surface it in the UI.
- Wrap WASM runtime errors (bad memory access, stack overflow) in a `PreviewError` enum.

**Success criteria:** `WLEDPreviewEngine` can be instantiated, load the `.wasm`, initialize 60 LEDs, send a JSON command, and render a frame without crashing.

---

## Phase 5.3: Frame Buffer to UI Rendering

### 5.3.1 `LEDStripPreviewView` (SwiftUI)
A reusable view that takes a `Data` buffer of `R,G,B,R,G,B...` bytes and draws a row of LED "pixels."

```swift
struct LEDStripPreviewView: View {
    let rgbData: Data
    let ledCount: Int
    let ledSize: CGFloat = 12
    let ledSpacing: CGFloat = 4
    
    var body: some View {
        HStack(spacing: ledSpacing) {
            ForEach(0..<ledCount, id: \.self) { i in
                Circle()
                    .fill(colorForLED(at: i))
                    .frame(width: ledSize, height: ledSize)
                    .shadow(color: colorForLED(at: i).opacity(0.6), radius: 4, x: 0, y: 0)
            }
        }
        .padding()
        .background(Color.black.opacity(0.9))
        .cornerRadius(16)
    }
    
    private func colorForLED(at index: Int) -> Color {
        let offset = index * 3
        guard offset + 2 < rgbData.count else { return .black }
        let r = rgbData[offset]
        let g = rgbData[offset + 1]
        let b = rgbData[offset + 2]
        return Color(red: Double(r)/255, green: Double(g)/255, blue: Double(b)/255)
    }
}
```

### 5.3.2 Animation Timer
- Use `CADisplayLink` (or SwiftUI `TimelineView` at 30 Hz) to drive `renderFrame()`.
- The WASM engine advances its internal `millis()` counter each frame, so calling `renderFrame` at display refresh rate produces smooth animation.
- Target **30 TPS** (ticks per second) for the preview, matching WLED Studio's default. 60 TPS is possible but burns more CPU.

### 5.3.3 Optional: Glow / Bloom Filter
- For a more realistic LED look, apply a Core Image `CIBloom` filter to the rendered view.
- Or use a lightweight Metal compute shader that takes the RGB buffer and renders glowing circles with falloff.
- **Defer to Phase 5.5** — start with simple SwiftUI circles.

### 5.3.4 2D Matrix Preview (Future)
- WLED Studio's upstream build currently disables 2D effects (`WLED_DISABLE_2D`) to keep the binary small.
- For a 2D matrix preview, we would need to compile with 2D support enabled and map the buffer to a grid.
- **Not in scope for first pass.** The creation/refinement flows currently target 1D strips (the default topology).

**Success criteria:** A SwiftUI view renders 60 colored circles that animate smoothly when an effect is running. Changing the effect or its parameters updates the animation within 100 ms.

---

## Phase 5.4: Parameter Binding & Real-time Updates

### 5.4.1 `PreviewViewModel`
An `@Observable` view model that bridges UI controls to the WASM engine:

```swift
@Observable
class PreviewViewModel {
    private let engine: WLEDPreviewEngine
    private var displayLink: CADisplayLink?
    
    var currentFrame: Data = Data()
    var isPlaying = true
    
    // Bound to sliders
    var speed: Double = 128 {
        didSet { Task { await updateParameter(sx: Int(speed)) } }
    }
    var intensity: Double = 128 {
        didSet { Task { await updateParameter(ix: Int(intensity)) } }
    }
    var selectedPalette: Int = 0 {
        didSet { Task { await updateParameter(pal: selectedPalette) } }
    }
    
    func setEffect(_ effectId: Int) async {
        try? await engine.apply(state: WLEDState(
            seg: [WLEDSegment(id: 0, fx: effectId, sx: Int(speed), ix: Int(intensity), pal: selectedPalette)]
        ))
    }
    
    private func updateParameter(sx: Int? = nil, ix: Int? = nil, pal: Int? = nil) async {
        // Build partial JSON and send
    }
    
    func start() {
        displayLink = CADisplayLink(target: self, selector: #selector(tick))
        displayLink?.add(to: .main, forMode: .common)
    }
    
    @objc private func tick() {
        Task {
            currentFrame = try await engine.renderFrame()
        }
    }
}
```

### 5.4.2 Debounced Updates
- Sliders emit many values. Debounce WASM JSON commands by ~50 ms so we don't flood the interpreter.
- Use `ContinuouslyCurrentValueSubject` or a simple `Task.sleep` cancellation pattern.

### 5.4.3 Integration Points
| Flow | How Preview is Used |
|------|---------------------|
| **Creation Flow** | Show preview below the LLM variation cards. User scrubs speed/intensity before saving. |
| **Refinement Flow** | Preview is always visible. Changes from the LLM or manual sliders update immediately. |
| **Preset List** | Optional: a small thumbnail preview that plays the effect when cell appears. |
| **Effect Browser** | Standalone screen to browse all effects with live preview and parameter sliders. |

**Success criteria:** Moving a speed slider updates the preview animation rate in real time. Selecting a different effect switches instantly. The preview component is reusable across Creation, Refinement, and Browse screens.

---

## Phase 5.5: Optimization & Polish

### 5.5.1 Performance Targets
| Metric | Target |
|--------|--------|
| Preview frame rate | 30 FPS |
| Slider-to-preview latency | < 100 ms |
| Memory overhead | < 5 MB for engine + buffer |
| App size increase | < 3 MB (compressed `.wasm`) |

### 5.5.2 Binary Size Optimization
- The upstream WLED build includes all effects + palettes. We can strip unused features:
  - Disable 2D (`WLED_DISABLE_2D`) — already done in WLED Studio's default flags.
  - Disable Alexa, MQTT, infrared, Hue sync, OTA, etc. — already done.
- Compile with `-O3` and `-s WASM=1` (no JS glue).
- If size is still an issue, compile a minimal FX-only module excluding audio-reactive effects that require FFT.

### 5.5.3 Background / Battery
- Pause `CADisplayLink` when the preview view leaves the screen (`onDisappear`).
- Do not run the engine in the background.

### 5.5.4 Visual Polish (Deferred from 5.3)
- Replace SwiftUI circles with a `Metal` view for better glow, bloom, and diffusion.
- Add a "strip background" image (e.g., a photo of the user's actual LED installation) with LEDs overlaid on it.
- Support zoom/pan on the strip preview.

### 5.5.5 2D Matrix Support (Future)
- Re-compile `.wasm` with 2D enabled.
- Change `LEDStripPreviewView` to a grid layout.
- WLED Studio's upstream build flags show this is possible but increases binary size.

**Success criteria:** Preview runs at 30 FPS on an iPhone 12. App binary increase is < 3 MB. The component feels instant and native.

---

## Technical Decisions & Trade-Offs

| Decision | Rationale |
|----------|-----------|
| **WASM runtime instead of manual Swift port** | 180+ effects, FastLED noise, palette interpolation, and overlay modes would take months to rewrite. The WASM module gives us exact parity for ~3 MB. |
| **Wasm3 over WasmKit for first pass** | Shareup's blog series provides a complete, tested Swift → WASM3 integration guide. WasmKit is attractive for dropping the C dependency, but has less iOS-specific docs today. |
| **Raw `.wasm` instead of WKWebView** | Avoids WebView overhead, JavaScript bridging, and feels native. WKWebView is a viable fallback if we hit Wasm3 limitations. |
| **30 FPS target instead of 60** | WLED effects are designed for ~30 TPS. 60 FPS burns CPU for minimal visual gain. |
| **1D-only in first pass** | The app currently targets strip topology by default. 2D effects are cataloged but filtered out. Adding 2D later is a recompile + grid view change. |
| **JSON string commands instead of binary ABI** | WLED Studio already exposes `wled_json_command`. Using JSON avoids writing a custom C struct mapping and means we reuse the same payload we send to the physical device. |

---

## What We Explicitly Decided NOT To Do

| Item | Reason |
|------|--------|
| **Manual Swift/Metal rewrite of FX.cpp** | 180 effects × ~50 lines each = ~9,000 lines of algorithmic C++ with FastLED dependencies. Not feasible for this timeline. |
| **WKWebView-based preview** | Would work, but WebView memory overhead and async JS bridge make it feel sluggish. Re-evaluate only if WASM runtime hits a wall. |
| **Pre-rendered GIFs/MP4s per effect** | Doesn't reflect user-customized speed, palette, or colors. App size would explode (~180 × ~500 KB = 90 MB). |
| **Full 2D matrix preview in first pass** | WLED Studio disables 2D by default to save binary size. The app's default topology is 1D strip. Enable 2D in a future phase. |
| **Per-LED manual color control / hex input** | Explicitly out of scope per PRD non-goals. The app is generative-only. |
| **Audio-reactive / FFT-driven effects in preview** | These require microphone input and audio processing. The preview engine can render them with zeroed audio data, but they won't look meaningful without real audio. |
| **Run preview in app background or on Apple Watch** | Preview is a visual UI component. No value in running it off-screen. |

---

## Success Criteria

- [ ] `wled.wasm` builds reproducibly from vendored WLED Studio and is checked into the repo.
- [ ] `WLEDPreviewEngine` loads the WASM, initializes 60 LEDs, and renders a solid-color frame without crashing.
- [ ] A SwiftUI view displays the RGB buffer as a glowing LED strip that animates at 30 FPS.
- [ ] Changing speed, intensity, palette, or effect ID updates the preview in real time (< 100 ms).
- [ ] The preview component is reusable across Creation, Refinement, and Browse screens.
- [ ] App binary size increase from the WASM module is < 3 MB.
- [ ] Preview pauses when off-screen and does not drain battery.

---

## Appendix: Architecture Diagram

```
┌─────────────────────────────────────────────────────────────┐
│                     SwiftUI Views                            │
│  ┌──────────────┐  ┌──────────────┐  ┌──────────────┐      │
│  │ Creation     │  │ Refinement   │  │ Effect       │      │
│  │ Flow         │  │ Flow         │  │ Browser      │      │
│  └──────┬───────┘  └──────┬───────┘  └──────┬───────┘      │
└─────────┼─────────────────┼─────────────────┼──────────────┘
          │                 │                 │
          └─────────────────┼─────────────────┘
                            ▼
               ┌────────────────────────┐
               │   PreviewViewModel     │
               │  (@Observable)         │
               │  - speed, intensity    │
               │  - selectedPalette     │
               │  - currentFrame: Data  │
               └───────────┬────────────┘
                           │
               ┌───────────▼───────────┐
               │  WLEDPreviewEngine    │
               │  (Swift actor)        │
               │  - loads wled.wasm    │
               │  - calls wled_init    │
               │  - sends JSON commands│
               │  - reads RGB buffer     │
               └───────────┬───────────┘
                           │
               ┌───────────▼───────────┐
               │  Wasm3 Interpreter      │
               │  (shareup/wasm-         │
               │   interpreter-apple)    │
               └───────────┬───────────┘
                           │
               ┌───────────▼───────────┐
               │  wled.wasm (WLED      │
               │  C++ effects engine)  │
               │  - FX.cpp              │
               │  - Palettes            │
               │  - FastLED math         │
               └───────────────────────┘
```

### Data Flow

1. User adjusts a slider → `PreviewViewModel` debounces and formats JSON.
2. `WLEDPreviewEngine` calls `wled_json_command(json)` inside the WASM runtime.
3. `CADisplayLink` ticks → `renderFrame()` → WASM executes one effect frame.
4. Engine copies RGB bytes from WASM linear memory into a Swift `Data`.
5. `LEDStripPreviewView` reads the `Data` and draws colored circles.

---

*This document is intended to be updated as implementation progresses. Changes here should be reflected in the PRD if they alter product behavior.*
