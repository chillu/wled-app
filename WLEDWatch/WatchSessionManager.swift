import WatchConnectivity
import Foundation
import Combine
import OSLog

/// watchOS-side sender that forwards "triggerEffect" requests to the paired iPhone via
/// WatchConnectivity. Sends immediately when reachable, otherwise queues via transferUserInfo.
/// The actual WLED HTTP work is done on the iPhone side.
///
/// Paired with `WLEDApp/WLEDApp/WatchSessionManager.swift` which is the receiver counterpart on iOS.
public class WatchSessionManager: NSObject, ObservableObject, WCSessionDelegate {
    public static let shared = WatchSessionManager()
    
    @Published public var isConnected: Bool = false
    @Published public var gestureEffect: WLEDOneOffEffect? = WLEDOneOffEffect.all.first
    
    private let logger = Logger(
        subsystem: Bundle.main.bundleIdentifier ?? "WLEDWatch",
        category: "WatchSession"
    )
    
    private override init() {
        super.init()
    }
    
    public func activate() {
        guard WCSession.isSupported() else { return }
        let session = WCSession.default
        session.delegate = self
        session.activate()
    }
    
    public func trigger(_ effect: WLEDOneOffEffect, completion: @escaping (Result<String, Error>) -> Void) {
        guard WCSession.isSupported() else {
            complete(.failure(WatchError.notSupported), completion: completion)
            return
        }
        
        let session = WCSession.default
        let payload = triggerPayload(for: effect)
        
        guard session.activationState == .activated else {
            logger.error("Cannot trigger effect because WatchConnectivity is not activated. effect=\(effect.name, privacy: .public) effectId=\(effect.effectId)")
            complete(.failure(WatchError.notActivated), completion: completion)
            return
        }
        
        if session.isReachable {
            sendImmediateTrigger(payload, effect: effect, completion: completion)
        } else {
            queueTrigger(payload, effect: effect, completion: completion)
        }
    }
    
    // MARK: - WCSessionDelegate
    
    public func session(_ session: WCSession, activationDidCompleteWith activationState: WCSessionActivationState, error: Error?) {
        DispatchQueue.main.async {
            self.isConnected = session.isReachable
        }
        
        if let error {
            logger.error("WCSession activation failed: \(error.localizedDescription, privacy: .public)")
        }
    }
    
    public func sessionReachabilityDidChange(_ session: WCSession) {
        DispatchQueue.main.async {
            self.isConnected = session.isReachable
        }
    }

#if os(iOS)
    public func sessionDidBecomeInactive(_ session: WCSession) { }

    public func sessionDidDeactivate(_ session: WCSession) {
        session.activate()
    }
#endif
    
    public func session(_ session: WCSession, didReceiveApplicationContext applicationContext: [String : Any]) {
        if let gestureDict = applicationContext["gestureEffect"] as? [String: Any],
           let effectId = gestureDict["effectId"] as? Int,
           let effect = WLEDOneOffEffect.all.first(where: { $0.effectId == effectId }) {
            DispatchQueue.main.async {
                self.gestureEffect = effect
            }
        }
    }
    
    // MARK: - Private Helpers
    
    private func triggerPayload(for effect: WLEDOneOffEffect) -> [String: Any] {
        [
            "action": "triggerEffect",
            "effectId": effect.effectId,
            "effectName": effect.name,
            "requestedAt": Date().timeIntervalSince1970
        ]
    }
    
    private func sendImmediateTrigger(
        _ payload: [String: Any],
        effect: WLEDOneOffEffect,
        completion: @escaping (Result<String, Error>) -> Void
    ) {
        logger.info("Sending immediate triggerEffect message. effect=\(effect.name, privacy: .public) effectId=\(effect.effectId)")
        
        WCSession.default.sendMessage(
            payload,
            replyHandler: { reply in
                let replyDescription = String(describing: reply)
                self.logger.info("Received triggerEffect reply: \(replyDescription, privacy: .public)")
                
                if let status = reply["status"] as? String,
                   let message = reply["message"] as? String,
                   status == "success" {
                    self.complete(.success(message), completion: completion)
                } else {
                    let errorMsg = reply["message"] as? String ?? "Unknown error"
                    self.logger.error("triggerEffect failed. message=\(errorMsg, privacy: .public) reply=\(replyDescription, privacy: .public)")
                    self.complete(.failure(WatchError.serverError(errorMsg)), completion: completion)
                }
            },
            errorHandler: { error in
                self.logger.error("WCSession sendMessage failed. Queueing triggerEffect instead. error=\(error.localizedDescription, privacy: .public)")
                self.queueTrigger(payload, effect: effect, completion: completion)
            }
        )
    }
    
    private func queueTrigger(
        _ payload: [String: Any],
        effect: WLEDOneOffEffect,
        completion: @escaping (Result<String, Error>) -> Void
    ) {
        logger.info("Queueing triggerEffect transfer. effect=\(effect.name, privacy: .public) effectId=\(effect.effectId)")
        WCSession.default.transferUserInfo(payload)
        complete(.success("\(effect.name) queued for iPhone"), completion: completion)
    }
    
    private func complete(_ result: Result<String, Error>, completion: @escaping (Result<String, Error>) -> Void) {
        DispatchQueue.main.async {
            completion(result)
        }
    }
}

public enum WatchError: Error, LocalizedError {
    case notSupported
    case notActivated
    case serverError(String)
    
    public var errorDescription: String? {
        switch self {
        case .notSupported:
            return "WatchConnectivity is not available on this device."
        case .notActivated:
            return "Apple Watch is still connecting. Try again in a moment."
        case .serverError(let message):
            return "Failed to trigger effect: \(message)"
        }
    }
}
