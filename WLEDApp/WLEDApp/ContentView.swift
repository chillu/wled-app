import SwiftUI

struct ContentView: View {
    @AppStorage("wledDeviceAddress") private var deviceAddress: String = ""
    @AppStorage("audioEffectsEnabled") private var audioEffectsEnabled: Bool = false
    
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
    
    private var client: WLEDClient? {
        let trimmed = deviceAddress.trimmingCharacters(in: .whitespaces)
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
                        TextField("192.168.1.42 or wled.local", text: $deviceAddress)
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
                    .disabled(deviceAddress.isEmpty || isLoading)
                    
                    if !wledVersion.isEmpty {
                        HStack {
                            Text("WLED Version")
                            Spacer()
                            Text(wledVersion)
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
        }
    }
    
    private func testConnection() {
        let trimmed = deviceAddress.trimmingCharacters(in: .whitespaces)
        
        guard !trimmed.isEmpty else {
            statusMessage = "Please enter a device address"
            isConnected = false
            return
        }
        
        // Conditional validation: check if it looks like an IP or hostname
        let isIPAddress = trimmed.allSatisfy { $0.isNumber || $0 == "." }
        
        if isIPAddress {
            // Validate IP format (4 octets, 0-255 each)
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
            // Validate hostname format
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
                let info = try await client.fetchInfo()
                let state = try await client.fetchState()
                
                await MainActor.run {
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
                    statusMessage = "Connected to \(info.name)"
                    isLoading = false
                }
            } catch let error as WLEDError {
                await MainActor.run {
                    isConnected = false
                    wledVersion = ""
                    statusMessage = error.localizedDescription
                    
                    // Capture raw response preview for debugging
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
            // Trigger one-off effect (instant switch via tt)
            try await client.setEffect(
                effect.effectId,
                brightness: effect.brightness,
                speed: effect.speed,
                intensity: effect.intensity,
                tt: effect.triggerTransition
            )
            
            // Wait for the effect duration
            try await Task.sleep(nanoseconds: UInt64(effect.duration * 1_000_000_000))
            
            // Restore original effect (smooth transition via tt, preserve power state)
            try await client.setEffect(
                savedEffect.id,
                brightness: Int(savedBrightness),
                speed: Int(savedSpeed),
                intensity: Int(savedIntensity),
                tt: effect.restoreTransition,
                on: nil
            )
            
            // Restore power state if it was originally off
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
