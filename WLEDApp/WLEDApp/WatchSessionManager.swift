import WatchConnectivity
import Foundation
import WLEDShared
import OSLog

/// iOS-side receiver that listens for "triggerEffect" messages from the paired watch via
/// WatchConnectivity. Receives the effect request (immediate or queued), uses WLEDClient
/// to apply the effect on the WLED device, waits for the duration, then restores prior state.
///
/// Paired with `WLEDWatch/WatchSessionManager.swift` which is the sender counterpart on watchOS.
class WatchSessionManager: NSObject, ObservableObject, WCSessionDelegate {
    static let shared = WatchSessionManager()
    
    @Published var isWatchReachable: Bool = false
    
    private let deviceAddressKey = "watchSessionWLEDDeviceAddress"
    private let logger = Logger(
        subsystem: Bundle.main.bundleIdentifier ?? "WLEDApp",
        category: "WatchSession"
    )
    
    private override init() {
        super.init()
        activate()
    }
    
    func activate() {
        guard WCSession.isSupported() else { return }
        let session = WCSession.default
        session.delegate = self
        session.activate()
    }
    
    func setDeviceAddress(_ address: String) {
        let trimmed = address.trimmingCharacters(in: .whitespacesAndNewlines)
        UserDefaults.standard.set(trimmed, forKey: deviceAddressKey)
    }
    
    func syncWatchContext(effects: [WLEDOneOffEffect], gestureEffect: WLEDOneOffEffect?) {
        guard WCSession.default.activationState == .activated else { return }
        let context: [String: Any] = [
            "effects": effects.map { [
                "effectId": $0.effectId,
                "effectName": $0.name
            ] },
            "gestureEffect": gestureEffect.map { [
                "effectId": $0.effectId,
                "effectName": $0.name
            ] } ?? [:]
        ]
        do {
            try WCSession.default.updateApplicationContext(context)
        } catch {
            logger.error("Failed to update application context: \(error.localizedDescription, privacy: .public)")
        }
    }
    
    // MARK: - WCSessionDelegate
    
    func session(_ session: WCSession, didReceiveMessage message: [String : Any], replyHandler: @escaping ([String : Any]) -> Void) {
        handleTriggerMessage(message, replyHandler: replyHandler)
    }
    
    func session(_ session: WCSession, didReceiveUserInfo userInfo: [String : Any] = [:]) {
        handleTriggerMessage(userInfo) { reply in
            let replyDescription = String(describing: reply)
            self.logger.info("Handled queued watch message: \(replyDescription, privacy: .public)")
        }
    }
    
    func sessionReachabilityDidChange(_ session: WCSession) {
        DispatchQueue.main.async {
            self.isWatchReachable = session.isReachable
        }
    }
    
    func session(_ session: WCSession, activationDidCompleteWith activationState: WCSessionActivationState, error: Error?) {
        DispatchQueue.main.async {
            self.isWatchReachable = session.isReachable
        }
        
        if let error {
            logger.error("WCSession activation failed: \(error.localizedDescription, privacy: .public)")
        }
    }
    
    #if os(iOS)
    func sessionDidBecomeInactive(_ session: WCSession) { }
    
    func sessionDidDeactivate(_ session: WCSession) {
        session.activate()
    }
    #endif
    
    // MARK: - Private Helpers
    
    private func handleTriggerMessage(_ message: [String: Any], replyHandler: @escaping ([String: Any]) -> Void) {
        let messageDescription = String(describing: message)
        logger.info("Received watch message: \(messageDescription, privacy: .public)")
        
        guard let action = message["action"] as? String else {
            logger.error("Rejecting watch message because action is missing. message=\(messageDescription, privacy: .public)")
            replyHandler(["status": "error", "message": "Missing action"])
            return
        }
        
        guard action == "triggerEffect" else {
            logger.error("Rejecting watch message because action is unknown. action=\(action, privacy: .public)")
            replyHandler(["status": "error", "message": "Unknown action"])
            return
        }
        
        guard let effectId = message["effectId"] as? Int,
              let effectName = message["effectName"] as? String,
              let effect = WLEDOneOffEffect.all.first(where: { $0.effectId == effectId && $0.name == effectName }) else {
            let effectId = message["effectId"] as? Int
            let effectName = message["effectName"] as? String ?? "missing"
            logger.error("Rejecting triggerEffect because effect was not found. effectId=\(String(describing: effectId), privacy: .public) effectName=\(effectName, privacy: .public)")
            replyHandler(["status": "error", "message": "Effect not found"])
            return
        }
        
        Task {
            do {
                logger.info("Triggering effect from watch. effect=\(effect.name, privacy: .public) effectId=\(effect.effectId)")
                try await triggerEffect(effect)
                logger.info("Finished watch effect trigger. effect=\(effect.name, privacy: .public) effectId=\(effect.effectId)")
                replyHandler(["status": "success", "message": "\(effect.name) triggered"])
            } catch {
                logger.error("Watch effect trigger failed. effect=\(effect.name, privacy: .public) error=\(error.localizedDescription, privacy: .public)")
                replyHandler(["status": "error", "message": error.localizedDescription])
            }
        }
    }
    
    private func triggerEffect(_ effect: WLEDOneOffEffect) async throws {
        let address = UserDefaults.standard.string(forKey: deviceAddressKey) ?? ""
        let trimmed = address.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            throw WatchTriggerError.missingDeviceAddress
        }
        
        AudioManager.shared.play(for: effect.name)

        let client = try WLEDClient(address: trimmed)
        let savedState = try await client.fetchState()
        
        try await client.setEffect(
            effect.effectId,
            brightness: effect.brightness,
            speed: effect.speed,
            intensity: effect.intensity,
            tt: effect.triggerTransition
        )
        
        try await Task.sleep(nanoseconds: UInt64(effect.duration * 1_000_000_000))
        
        var restoredState = savedState
        restoredState.tt = effect.restoreTransition
        try await client.updateState(restoredState)
    }
}

enum WatchTriggerError: LocalizedError {
    case missingDeviceAddress
    
    var errorDescription: String? {
        switch self {
        case .missingDeviceAddress:
            return "Open the iPhone app once and connect to a WLED device."
        }
    }
}
