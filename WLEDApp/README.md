# WLED iOS App — Phase 1

A minimal SwiftUI app that connects to a pre-configured WLED device over your local Wi-Fi network.

## What This App Does (Phase 1)

- Save the IP address or hostname (e.g., `wled.local`) of your WLED device
- Test the connection and read current state
- Toggle the LED strip on/off
- Adjust brightness (0–255)
- Show WLED firmware version when connected

## Prerequisites

- macOS with Xcode installed (15+)
- iPhone running iOS 17+ (or Simulator)
- A WLED device already configured and reachable on your local network

## Project Setup

Since Xcode project files aren't tracked in source control, this repo includes a `project.yml` for [XcodeGen](https://github.com/yonaskolb/XcodeGen). You have two options:

### Option A: Use XcodeGen (Recommended)

```bash
cd WLEDApp

# Install xcodegen if you don't have it
brew install xcodegen

# Generate the .xcodeproj
xcodegen generate

# Open in Xcode
open WLEDApp.xcodeproj
```

### Option B: Manual Xcode Project

1. Open Xcode → File → New → Project
2. Select **iOS App** template
3. Name it **WLEDApp**, set interface to **SwiftUI**
4. Drag the `WLEDApp/` source folder into your project
5. Replace the auto-generated `ContentView.swift` and app entry file with the ones from this repo

## Running on Your iPhone

1. **Select your device** as the run target in Xcode (not Simulator).
2. **Configure Signing:** Go to the project settings → Signing & Capabilities → select your Apple ID team.
3. **Build and Run** (`Cmd+R`).
4. Make sure your iPhone is on the **same Wi-Fi network** as your WLED device.
5. Enter the WLED device address — either its IP (e.g., `192.168.1.42`) or hostname (e.g., `wled.local`).
6. Hit **Test Connection**, then try toggling the LEDs!

## Architecture

| File | Purpose |
|------|---------|
| `WLEDApp.swift` | App entry point |
| `ContentView.swift` | Main UI (Form with IP field, toggle, slider, status) |
| `WLEDClient.swift` | Async/await wrapper around WLED JSON API |
| `WLEDState.swift` | Codable models for API requests/responses |
| `Info.plist` | Standard iOS bundle metadata |

## WLED API Reference

This app uses the [WLED JSON API](https://kno.wled.ge/interfaces/json-api/):

- `GET /json/state` — Read current on/off, brightness, effect, etc.
- `POST /json/state` — Update state
- `GET /json/info` — Read device info (version, name, LED count)

## Next Steps (Phase 2)

Once you've proven this works on real hardware:

1. Add pattern presets (save/activate WLED states)
2. Integrate OpenAI to generate WLED state JSON from natural language descriptions
3. Add one-off effects that restore the previous pattern

## Troubleshooting

- **"Invalid address"**: Make sure you entered just the address (e.g., `192.168.1.42` or `wled.local`) without `http://`
- **"Connection failed"**: Check that your iPhone and WLED device are on the same network
- **Simulator won't work**: WLED is on your local network; the Simulator can't reach it unless you use special network bridging
