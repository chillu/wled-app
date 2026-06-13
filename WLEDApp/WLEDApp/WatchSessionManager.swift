import WatchConnectivity
import Foundation
import WLEDShared

class WatchSessionManager: NSObject, ObservableObject, WCSessionDelegate {
    static let shared = WatchSessionManager()
    
    @Published var isWatchReachable: Bool = false
    
    private var onTriggerEffect: ((WLEDOneOffEffect) async -> Void)?
    
    private override init() {
        super.init()
        if WCSession.isSupported() {
            let session = WCSession.default
            session.delegate = self
            session.activate()
        }
    }
    
    func setEffectTriggerHandler(_ handler: @escaping (WLEDOneOffEffect) async -> Void) {
        self.onTriggerEffect = handler
    }
    
    func syncEffectList(_ effects: [WLEDOneOffEffect]) {
        guard WCSession.default.activationState == .activated else { return }
        let context: [String: Any] = [
            "effects": effects.map { $0.name }
        ]
        do {
            try WCSession.default.updateApplicationContext(context)
        } catch {
            print("Failed to update application context: \(error.localizedDescription)")
        }
    }
    
    // MARK: - WCSessionDelegate
    
    func session(_ session: WCSession, didReceiveMessage message: [String : Any], replyHandler: @escaping ([String : Any]) -> Void) {
        guard let action = message["action"] as? String else {
            replyHandler(["status": "error", "message": "Missing action"])
            return
        }
        
        switch action {
        case "triggerEffect":
            if let effectId = message["effectId"] as? String,
               let effect = WLEDOneOffEffect.all.first(where: { $0.id.uuidString == effectId }) {
                Task {
                    await onTriggerEffect?(effect)
                    replyHandler(["status": "success", "message": "\(effect.name) triggered"])
                }
            } else {
                replyHandler(["status": "error", "message": "Effect not found"])
            }
        default:
            replyHandler(["status": "error", "message": "Unknown action"])
        }
    }
    
    func sessionReachabilityDidChange(_ session: WCSession) {
        DispatchQueue.main.async {
            self.isWatchReachable = session.isReachable
        }
    }
    
    func session(_ session: WCSession, activationDidCompleteWith activationState: WCSessionActivationState, error: Error?) { }
    
    #if os(iOS)
    func sessionDidBecomeInactive(_ session: WCSession) { }
    func sessionDidDeactivate(_ session: WCSession) { }
    #endif
}
