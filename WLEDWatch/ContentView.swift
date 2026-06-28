import SwiftUI
import WatchConnectivity
#if canImport(WatchKit)
import WatchKit
#endif

struct ContentView: View {
    @StateObject private var session = WatchSessionManager.shared
    
    @State private var effects: [WLEDOneOffEffect] = WLEDOneOffEffect.all
    @State private var selectedEffect: WLEDOneOffEffect? = nil
    @State private var isTriggering: Bool = false
    @State private var statusMessage: String = ""
    @State private var showStatus: Bool = false
    
    private var gestureEffect: WLEDOneOffEffect? {
        session.gestureEffect
    }
    
    var body: some View {
        NavigationStack {
            List(effects) { effect in
                if isGestureEffect(effect) {
                    effectButton(for: effect)
                        .handGestureShortcut(.primaryAction)
                } else {
                    effectButton(for: effect)
                }
            }
            .navigationTitle("WLED Effects")
            .overlay {
                if showStatus, !statusMessage.isEmpty {
                    VStack {
                        Spacer()
                        Text(statusMessage)
                            .font(.caption)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 8)
                            .background(.ultraThinMaterial)
                            .cornerRadius(20)
                            .padding(.bottom, 8)
                    }
                }
            }
        }
        .onAppear {
            WatchSessionManager.shared.activate()
        }
    }

    private func effectButton(for effect: WLEDOneOffEffect) -> some View {
        Button(action: { trigger(effect) }) {
            HStack {
                Image(systemName: "bolt.fill")
                    .foregroundStyle(.yellow)
                Text(effect.name)
                    .font(.headline)
                Spacer()
                if isGestureEffect(effect) {
                    Image(systemName: "hand.tap.fill")
                        .foregroundStyle(.cyan)
                }
                if isTriggering && selectedEffect?.id == effect.id {
                    ProgressView()
                }
            }
        }
        .disabled(isTriggering)
    }
    
    private func isGestureEffect(_ effect: WLEDOneOffEffect) -> Bool {
        effect.id == gestureEffect?.id
    }
    
    private func trigger(_ effect: WLEDOneOffEffect) {
        guard !isTriggering else { return }
        
        selectedEffect = effect
        isTriggering = true
        statusMessage = ""
        showStatus = false
        
        WatchSessionManager.shared.trigger(effect) { result in
            switch result {
            case .success(let message):
                statusMessage = message
                playSuccessHaptic()
            case .failure(let error):
                statusMessage = error.localizedDescription
                playFailureHaptic()
            }
            
            showStatus = true
            isTriggering = false
            
            // Hide status after 2 seconds
            DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
                showStatus = false
            }
        }
    }

    private func playSuccessHaptic() {
        #if canImport(WatchKit)
        WKInterfaceDevice.current().play(.success)
        #endif
    }

    private func playFailureHaptic() {
        #if canImport(WatchKit)
        WKInterfaceDevice.current().play(.failure)
        #endif
    }
}
