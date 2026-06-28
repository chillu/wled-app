import SwiftUI
import SwiftData
import WLEDShared

struct ContentView: View {
    @Environment(\.modelContext) private var modelContext
    
    // SwiftData queries
    @Query private var appStates: [AppState]
    @Query(sort: \Scene.createdAt, order: .reverse) private var scenes: [Scene]
    @Query private var llmSettingsList: [LLMSettings]
    
    private var deviceScenes: [Scene] {
        scenes.filter { $0.kind == .devicePreset }
    }
    private var compositeScenes: [Scene] {
        scenes.filter { $0.kind == .composite }
    }
    
    // App state (singleton pattern - first or create)
    private var appState: AppState {
        appStates.first ?? createDefaultAppState()
    }
    
    @AppStorage("audioEffectsEnabled") private var audioEffectsEnabled: Bool = false
    @AppStorage("watchGestureEffectId") private var watchGestureEffectId: String = WLEDOneOffEffect.all.first?.id.uuidString ?? ""
    
    private var watchGestureEffect: WLEDOneOffEffect {
        WLEDOneOffEffect.all.first(where: { $0.id.uuidString == watchGestureEffectId }) ?? WLEDOneOffEffect.all.first!
    }
    
    // Existing UI state
    @State private var isOn: Bool = false
    @State private var brightness: Double = 128
    @State private var isLoading: Bool = false
    @State private var statusMessage: String = "Enter device address to connect"
    @State private var isConnected: Bool = false
    @State private var wledVersion: String = ""
    @State private var showRawResponse: Bool = false
    @State private var lastRawResponse: String = ""
    @State private var selectedEffect: WLEDEffect = WLEDEffect.curatedEffects[0]
    @State private var effectSpeed: Double = 128
    @State private var effectIntensity: Double = 128
    @State private var isPlayingOneOff: Bool = false
    
    // New: Topology detection state
    @State private var detectedTopology: LEDTopology = .strip1D
    @State private var ledCount: Int = 0
    @State private var showCreateSheet: Bool = false
    @State private var showSettings: Bool = false
    @State private var hasAutoConnected: Bool = false
    @State private var selectedSceneForDetail: Scene? = nil
    
    private var client: WLEDClient? {
        let trimmed = appState.wledDeviceAddress.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty,
              let _ = URL(string: "http://\(trimmed)") else {
            return nil
        }
        return try? WLEDClient(address: trimmed)
    }
    
    var body: some View {
        NavigationStack {
            Form {
                Section("Device") {
                    HStack {
                        Text("Address")
                        Spacer()
                        TextField("192.168.1.42 or wled.local", text: Binding(
                            get: { appState.wledDeviceAddress },
                            set: { newValue in
                                appState.wledDeviceAddress = newValue
                                WatchSessionManager.shared.setDeviceAddress(newValue)
                                try? modelContext.save()
                            }
                        ))
                            .multilineTextAlignment(.trailing)
                            .keyboardType(.URL)
                            .autocorrectionDisabled()
                            .textInputAutocapitalization(.never)
                    }
                    
                    Button(action: testConnection) {
                        HStack {
                            Text(isConnected ? "Reconnect" : "Test Connection")
                            Spacer()
                            if isLoading {
                                ProgressView()
                            }
                        }
                    }
                    .disabled(appState.wledDeviceAddress.isEmpty || isLoading)
                    
                    if !wledVersion.isEmpty {
                        HStack {
                            Text("WLED Version")
                            Spacer()
                            Text(wledVersion)
                                .foregroundStyle(.secondary)
                        }
                    }
                    
                    if isConnected && ledCount > 0 {
                        HStack {
                            Text("Topology")
                            Spacer()
                            Text(detectedTopology == .strip1D ? "1D Strip (\(ledCount) LEDs)" : "2D Matrix (\(ledCount) LEDs)")
                                .foregroundStyle(.secondary)
                        }
                    }
                }
                
                Section("Controls") {
                    Toggle("Power", isOn: $isOn)
                        .disabled(!isConnected || isPlayingOneOff)
                        .onChange(of: isOn) { _, newValue in
                            Task {
                                await updateState()
                            }
                        }
                    
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Brightness: \(Int(brightness))")
                        Slider(value: $brightness, in: 0...255, step: 1)
                            .disabled(!isConnected || isPlayingOneOff)
                            .onChange(of: brightness) { _, _ in
                                Task {
                                    await updateState()
                                }
                            }
                    }
                    .disabled(!isConnected || isPlayingOneOff)
                }
                
                Section("Effects") {
                    Picker("Effect", selection: $selectedEffect) {
                        ForEach(WLEDEffect.curatedEffects) { effect in
                            Text(effect.name).tag(effect)
                        }
                    }
                    .disabled(!isConnected || isPlayingOneOff)
                    .onChange(of: selectedEffect) { _, _ in
                        Task {
                            await applyEffect()
                        }
                    }
                    
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Speed: \(Int(effectSpeed))")
                        Slider(value: $effectSpeed, in: 0...255, step: 1)
                            .disabled(!isConnected || isPlayingOneOff)
                    }
                    .disabled(!isConnected || isPlayingOneOff)
                    
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Intensity: \(Int(effectIntensity))")
                        Slider(value: $effectIntensity, in: 0...255, step: 1)
                            .disabled(!isConnected || isPlayingOneOff)
                    }
                    .disabled(!isConnected || isPlayingOneOff)
                    
                    Button(action: {
                        Task { await applyEffect() }
                    }) {
                        HStack {
                            Text("Apply Effect")
                            Spacer()
                            if isLoading {
                                ProgressView()
                            }
                        }
                    }
                    .disabled(!isConnected || isLoading || isPlayingOneOff)
                }
                
                // New: Device Presets Section (imported from WLED)
                Section("Device Presets") {
                    if deviceScenes.isEmpty {
                        Text("No device presets found. Connect to a WLED device to import.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    } else {
                        ForEach(deviceScenes) { scene in
                            HStack {
                                Button(action: {
                                    Task { await activateScene(scene) }
                                }) {
                                    HStack {
                                        VStack(alignment: .leading) {
                                            Text(scene.title)
                                                .font(.headline)
                                            if let desc = scene.layoutDescription, !desc.isEmpty {
                                                Text(desc)
                                                    .font(.caption)
                                                    .foregroundStyle(.secondary)
                                                    .lineLimit(2)
                                            } else {
                                                Text("Preset #\(scene.presetId ?? 0)")
                                                    .font(.caption)
                                                    .foregroundStyle(.secondary)
                                            }
                                        }
                                        Spacer()
                                    }
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                                Button(action: {
                                    selectedSceneForDetail = scene
                                }) {
                                    Image(systemName: "info.circle")
                                        .foregroundStyle(.secondary)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }
                
                // New: My Scenes Section (app-created composites)
                Section("My Scenes") {
                    if compositeScenes.isEmpty {
                        Text("No scenes yet. Create your first mood!")
                            .foregroundStyle(.secondary)
                    } else {
                        ForEach(compositeScenes) { scene in
                            HStack {
                                Button(action: {
                                    Task { await activateScene(scene) }
                                }) {
                                    HStack {
                                        VStack(alignment: .leading) {
                                            Text(scene.title)
                                                .font(.headline)
                                            Text(scene.userPrompt)
                                                .font(.caption)
                                                .foregroundStyle(.secondary)
                                                .lineLimit(1)
                                        }
                                        Spacer()
                                    }
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                                Button(action: {
                                    selectedSceneForDetail = scene
                                }) {
                                    Image(systemName: "info.circle")
                                        .foregroundStyle(.secondary)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .onDelete(perform: deleteScenes)
                    }
                    
                    Button("Create New Scene...") {
                        showCreateSheet = true
                    }
                    .disabled(!isConnected || client == nil)
                }
                
                Section("One-Off Effects") {
                    Toggle("Audio Effects", isOn: $audioEffectsEnabled)
                        .onChange(of: audioEffectsEnabled) { _, newValue in
                            AudioManager.shared.configure(enabled: newValue)
                        }
                    
                    ForEach(WLEDOneOffEffect.all) { effect in
                        Button(action: {
                            Task { await playOneOffEffect(effect) }
                        }) {
                            HStack {
                                Image(systemName: "bolt.fill")
                                Text(effect.name)
                                Spacer()
                                if isPlayingOneOff {
                                    ProgressView()
                                }
                            }
                        }
                        .disabled(!isConnected || isPlayingOneOff)
                    }
                }
                
                Section("Status") {
                    HStack {
                        Image(systemName: isConnected ? "checkmark.circle.fill" : "xmark.circle.fill")
                            .foregroundStyle(isConnected ? .green : .red)
                        Text(statusMessage)
                    }
                    
                    if !lastRawResponse.isEmpty {
                        Toggle("Show raw response", isOn: $showRawResponse)
                        
                        if showRawResponse {
                            Text(lastRawResponse)
                                .font(.system(.caption, design: .monospaced))
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            }
            .navigationTitle("WLED Control")
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    Button {
                        showSettings = true
                    } label: {
                        Image(systemName: "gear")
                    }
                }
            }
        }
        .preferredColorScheme(.dark)
        .onAppear {
            AudioManager.shared.configure(enabled: audioEffectsEnabled)
            ensureAppStateExists()
            ensureLLMSettingsExist()
            WatchSessionManager.shared.setDeviceAddress(appState.wledDeviceAddress)
            
            // Sync current effect list and gesture effect to watch
            WatchSessionManager.shared.syncWatchContext(effects: WLEDOneOffEffect.all, gestureEffect: watchGestureEffect)
            
            // Auto-connect on launch if a device address is saved
            if !hasAutoConnected && !appState.wledDeviceAddress.isEmpty && !isConnected {
                hasAutoConnected = true
                testConnection()
            }
        }
        .sheet(isPresented: $showCreateSheet) {
            if let client = client {
                CreatePresetView(topology: detectedTopology, client: client, isPresented: $showCreateSheet)
            }
        }
        .sheet(isPresented: $showSettings) {
            SettingsView()
        }
        .sheet(item: $selectedSceneForDetail) { scene in
            PresetDetailView(scene: scene)
        }
    }
    
    // MARK: - SwiftData Helpers
    
    private func createDefaultAppState() -> AppState {
        let state = AppState()
        modelContext.insert(state)
        try? modelContext.save()
        return state
    }
    
    private func ensureAppStateExists() {
        if appStates.isEmpty {
            createDefaultAppState()
        }
    }
    
    private func ensureLLMSettingsExist() {
        if llmSettingsList.isEmpty {
            let settings = LLMSettings()
            modelContext.insert(settings)
            try? modelContext.save()
        }
    }
    
    // MARK: - Scene Management
    
    private func deleteScenes(at offsets: IndexSet) {
        for index in offsets {
            modelContext.delete(scenes[index])
        }
        try? modelContext.save()
    }
    
    private func activateScene(_ scene: Scene) async {
        guard let client = client, isConnected else { return }
        
        do {
            // Step 1: Activate the WLED preset to load the segment layout
            if let presetId = scene.presetId {
                try await client.activatePreset(presetId)
            }
            
            // Step 2: If the scene has per-segment effect overlays, apply them on top
            if let segmentEffects = scene.segmentEffects, !segmentEffects.isEmpty {
                try await client.applySegmentEffects(segmentEffects)
            }
            
            await MainActor.run {
                statusMessage = "Activated: \(scene.title)"
            }
        } catch {
            await MainActor.run {
                statusMessage = "Failed to activate: \(error.localizedDescription)"
            }
        }
    }
    
    private func loadPresetsFromDevice() async {
    guard let client = client, isConnected else { return }

    let diagnostics = PresetFetchDiagnostics()

    do {
        let devicePresets = try await client.fetchPresets(diagnostics: diagnostics)
        let address = appState.wledDeviceAddress

        // Build a lookup of existing imported scenes by preset slot ID
        let existingBySlot = scenes.reduce(into: [Int: Scene]()) { result, scene in
            if let slotId = scene.presetId,
               scene.sourceDeviceAddress == address {
                result[slotId] = scene
            }
        }

        var importedCount = 0
        var updatedCount = 0
        var skippedPlaylistCount = 0

        for (slotId, preset) in devicePresets {
            // Skip presets that have no decodable state (likely playlists)
            guard preset.state != nil else {
                skippedPlaylistCount += 1
                continue
            }

            let title = preset.name?.trimmingCharacters(in: .whitespaces) ?? "Preset \(slotId)"

            if let existing = existingBySlot[slotId] {
                existing.title = title
                existing.updatedAt = Date()
                updatedCount += 1
            } else {
                let imported = Scene(
                    title: title,
                    userPrompt: "Imported from WLED device",
                    kind: .devicePreset,
                    presetId: slotId,
                    segmentEffects: nil,
                    sourceDeviceAddress: address
                )
                modelContext.insert(imported)
                importedCount += 1
            }
        }

        do {
            try modelContext.save()
        } catch {
            await MainActor.run {
                statusMessage = "Scene save failed: \(error.localizedDescription)"
            }
            return
        }

        await MainActor.run {
            if importedCount > 0 || updatedCount > 0 {
                var msg = "Loaded \(importedCount) new scene(s), updated \(updatedCount) from device"
                if !diagnostics.skippedKeys.isEmpty {
                    msg += " (skipped: \(diagnostics.skippedKeys.joined(separator: ", ")))"
                }
                statusMessage = msg
            } else if !diagnostics.skippedKeys.isEmpty {
                statusMessage = "Fetched \(devicePresets.count) device presets (skipped \(diagnostics.skippedKeys.count): \(diagnostics.skippedKeys.joined(separator: ", ")))"
            } else if !diagnostics.playlistKeys.isEmpty {
                statusMessage = "All \(devicePresets.count) presets are playlists (no state presets) — keys: \(diagnostics.playlistKeys.joined(separator: ", "))"
            } else {
                statusMessage = "Fetched \(devicePresets.count) presets, all already imported"
            }
        }
    } catch {
        await MainActor.run {
            statusMessage = "Scenes load failed: \(error.localizedDescription)"
        }
    }
}
    
    // MARK: - Connection
    
    private func testConnection() {
        let trimmed = appState.wledDeviceAddress.trimmingCharacters(in: .whitespaces)
        
        guard !trimmed.isEmpty else {
            statusMessage = "Please enter a device address"
            isConnected = false
            return
        }
        
        let isIPAddress = trimmed.allSatisfy { $0.isNumber || $0 == "." }
        
        if isIPAddress {
            let octets = trimmed.split(separator: ".", omittingEmptySubsequences: false)
            guard octets.count == 4,
                  octets.allSatisfy({
                      guard let num = Int($0), num >= 0, num <= 255 else { return false }
                      return true
                  }) else {
                statusMessage = "Invalid IP address format (expected: 192.168.1.42)"
                isConnected = false
                return
            }
        } else {
            guard trimmed.contains(".") else {
                statusMessage = "Invalid hostname (expected: wled.local)"
                isConnected = false
                return
            }
            
            let allowedChars = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: ".-"))
            guard trimmed.unicodeScalars.allSatisfy({ allowedChars.contains($0) }) else {
                statusMessage = "Hostname contains invalid characters"
                isConnected = false
                return
            }
        }
        
        guard let client = client else {
            statusMessage = "Invalid address"
            isConnected = false
            return
        }
        
        isLoading = true
        statusMessage = "Connecting..."
        lastRawResponse = ""
        
        Task {
            do {
                // Detect topology
                let (topology, count) = try await client.detectTopology()
                let info = try await client.fetchInfo()
                let state = try await client.fetchState()
                
                await MainActor.run {
                    detectedTopology = topology
                    ledCount = count
                    
                    // Save to app state
                    appState.detectedTopology = topology
                    appState.totalLEDCount = count
                    appState.firmwareVersion = info.ver
                    appState.lastConnectedAt = Date()
                    try? modelContext.save()
                    
                    wledVersion = info.ver
                    isOn = state.on ?? false
                    brightness = Double(state.bri ?? 128)
                    
                    if let segment = state.seg?.first,
                       let matched = WLEDEffect.curatedEffects.first(where: { $0.id == segment.fx }) {
                        selectedEffect = matched
                        effectSpeed = Double(segment.sx)
                        effectIntensity = Double(segment.ix)
                    }
                    
                    isConnected = true
                    statusMessage = "Connected to \(info.name) (\(topology == .strip1D ? "Strip" : "Matrix"))"
                    isLoading = false
                }
                
                // Load saved presets from the device after connecting
                await loadPresetsFromDevice()
            } catch let error as WLEDError {
                await MainActor.run {
                    isConnected = false
                    wledVersion = ""
                    statusMessage = error.localizedDescription
                    
                    if case .decodingFailed(let details) = error {
                        lastRawResponse = details
                    }
                    
                    isLoading = false
                }
            } catch {
                await MainActor.run {
                    isConnected = false
                    wledVersion = ""
                    statusMessage = "Unexpected error: \(error.localizedDescription)"
                    isLoading = false
                }
            }
        }
    }
    
    private func updateState() async {
        guard let client = client, isConnected else { return }
        
        let state = WLEDState(
            on: isOn,
            bri: Int(brightness)
        )
        
        do {
            try await client.updateState(state)
            await MainActor.run {
                statusMessage = "Updated successfully"
            }
        } catch let error as WLEDError {
            await MainActor.run {
                statusMessage = "Update failed: \(error.localizedDescription)"
            }
        } catch {
            await MainActor.run {
                statusMessage = "Update failed: \(error.localizedDescription)"
            }
        }
    }
    
    private func applyEffect() async {
        guard let client = client, isConnected else { return }
        
        isLoading = true
        
        do {
            try await client.setEffect(
                selectedEffect.id,
                brightness: Int(brightness),
                speed: Int(effectSpeed),
                intensity: Int(effectIntensity)
            )
            await MainActor.run {
                statusMessage = "Effect set: \(selectedEffect.name)"
                isLoading = false
            }
        } catch let error as WLEDError {
            await MainActor.run {
                statusMessage = "Effect failed: \(error.localizedDescription)"
                isLoading = false
            }
        } catch {
            await MainActor.run {
                statusMessage = "Effect failed: \(error.localizedDescription)"
                isLoading = false
            }
        }
    }
    
    private func playOneOffEffect(_ effect: WLEDOneOffEffect) async {
        guard let client = client, isConnected else { return }
        
        let savedEffect = selectedEffect
        let savedBrightness = brightness
        let savedSpeed = effectSpeed
        let savedIntensity = effectIntensity
        let savedOn = isOn
        
        await MainActor.run {
            isPlayingOneOff = true
            statusMessage = "Playing \(effect.name)..."
        }
        
        AudioManager.shared.play(for: effect.name)
        
        do {
            try await client.setEffect(
                effect.effectId,
                brightness: effect.brightness,
                speed: effect.speed,
                intensity: effect.intensity,
                tt: effect.triggerTransition
            )
            
            try await Task.sleep(nanoseconds: UInt64(effect.duration * 1_000_000_000))
            
            try await client.setEffect(
                savedEffect.id,
                brightness: Int(savedBrightness),
                speed: Int(savedSpeed),
                intensity: Int(savedIntensity),
                tt: effect.restoreTransition,
                on: nil
            )
            
            if !savedOn {
                try await client.updateState(WLEDState(on: false, bri: Int(savedBrightness)))
            }
            
            await MainActor.run {
                isPlayingOneOff = false
                statusMessage = "Returned to \(savedEffect.name)"
            }
        } catch {
            await MainActor.run {
                isPlayingOneOff = false
                statusMessage = "One-off effect failed: \(error.localizedDescription)"
            }
        }
    }
}

#Preview {
    ContentView()
}
