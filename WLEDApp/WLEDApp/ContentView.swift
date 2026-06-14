import SwiftUI
import SwiftData
import WLEDShared

struct ContentView: View {
    @Environment(\.modelContext) private var modelContext
    
    // SwiftData queries
    @Query private var appStates: [AppState]
    @Query(sort: \UserPreset.createdAt, order: .reverse) private var presets: [UserPreset]
    
    // App state (singleton pattern - first or create)
    private var appState: AppState {
        appStates.first ?? createDefaultAppState()
    }
    
    @AppStorage("audioEffectsEnabled") private var audioEffectsEnabled: Bool = false
    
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
    @State private var hasAutoConnected: Bool = false
    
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
                
                // New: Presets Section
                Section("My Presets") {
                    if presets.isEmpty {
                        Text("No presets yet. Create your first mood!")
                            .foregroundStyle(.secondary)
                    } else {
                        ForEach(presets) { preset in
                            HStack {
                                VStack(alignment: .leading) {
                                    Text(preset.title)
                                        .font(.headline)
                                    Text(preset.userPrompt)
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                        .lineLimit(1)
                                }
                                Spacer()
                                Button(action: {
                                    Task { await activatePreset(preset) }
                                }) {
                                    Image(systemName: "play.fill")
                                        .foregroundStyle(Color.accentColor)
                                }
                            }
                        }
                        .onDelete(perform: deletePresets)
                    }
                    
                    Button("Create New Preset...") {
                        showCreateSheet = true
                    }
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
        }
        .preferredColorScheme(.dark)
        .onAppear {
            AudioManager.shared.configure(enabled: audioEffectsEnabled)
            ensureAppStateExists()
            WatchSessionManager.shared.setDeviceAddress(appState.wledDeviceAddress)
            
            // Sync current effect list to watch
            WatchSessionManager.shared.syncEffectList(WLEDOneOffEffect.all)
            
            // Auto-connect on launch if a device address is saved
            if !hasAutoConnected && !appState.wledDeviceAddress.isEmpty && !isConnected {
                hasAutoConnected = true
                testConnection()
            }
        }
        .sheet(isPresented: $showCreateSheet) {
            CreatePresetView(topology: detectedTopology, isPresented: $showCreateSheet)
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
    
    // MARK: - Preset Management
    
    private func deletePresets(at offsets: IndexSet) {
        for index in offsets {
            modelContext.delete(presets[index])
        }
        try? modelContext.save()
    }
    
    private func activatePreset(_ preset: UserPreset) async {
        guard let client = client, isConnected else { return }
        
        switch preset.configuration {
        case .simple(let state):
            do {
                try await client.updateState(state)
                await MainActor.run {
                    statusMessage = "Activated: \(preset.title)"
                }
            } catch {
                await MainActor.run {
                    statusMessage = "Failed to activate: \(error.localizedDescription)"
                }
            }
        case .sequence(let steps):
            // TODO: Implement sequence player
            await MainActor.run {
                statusMessage = "Sequence playback not yet implemented"
            }
        }
    }
    
    private func loadPresetsFromDevice() async {
        guard let client = client, isConnected else { return }
        
        do {
            let devicePresets = try await client.fetchPresets()
            let address = appState.wledDeviceAddress
            
            // Build a lookup of existing imported presets by slot ID
            let existingBySlot = presets.reduce(into: [Int: UserPreset]()) { result, preset in
                if let slotId = preset.sourcePresetId,
                   preset.sourceDeviceAddress == address {
                    result[slotId] = preset
                }
            }
            
            var importedCount = 0
            var updatedCount = 0
            
            for (slotId, preset) in devicePresets {
                guard let state = preset.state else {
                    // Skip playlist or empty presets for now
                    continue
                }
                
                let title = preset.name?.trimmingCharacters(in: .whitespaces) ?? "Preset \(slotId)"
                let configuration = PresetConfiguration.simple(state)
                
                if let existing = existingBySlot[slotId] {
                    existing.title = title
                    existing.configuration = configuration
                    existing.updatedAt = Date()
                    updatedCount += 1
                } else {
                    let imported = UserPreset(
                        title: title,
                        userPrompt: "Imported from WLED device",
                        type: .pattern,
                        configuration: configuration,
                        sourcePresetId: slotId,
                        sourceDeviceAddress: address
                    )
                    modelContext.insert(imported)
                    importedCount += 1
                }
            }
            
            try? modelContext.save()
            
            await MainActor.run {
                if importedCount > 0 || updatedCount > 0 {
                    statusMessage = "Loaded \(importedCount) new preset(s), updated \(updatedCount) from device"
                }
            }
        } catch {
            await MainActor.run {
                statusMessage = "Presets load failed: \(error.localizedDescription)"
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
