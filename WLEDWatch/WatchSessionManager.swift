import WatchConnectivity
import Foundation

public class WatchSessionManager: NSObject, ObservableObject, WCSessionDelegate {
    public static let shared = WatchSessionManager()
    
    @Published public var isConnected: Bool = false
    
    private var triggerCompletion: ((Result<String, Error>) -> Void)?
    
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
        guard WCSession.default.isReachable else {
            completion(.failure(WatchError.notReachable))
            return
        }
        
        triggerCompletion = completion
        WCSession.default.sendMessage(
            ["action": "triggerEffect", "effectId": effect.id.uuidString],
            replyHandler: { reply in
                if let status = reply["status"] as? String,
                   let message = reply["message"] as? String,
                   status == "success" {
                    completion(.success(message))
                } else {
                    let errorMsg = reply["message"] as? String ?? "Unknown error"
                    completion(.failure(WatchError.serverError(errorMsg)))
                }
            },
            errorHandler: { error in
                completion(.failure(error))
            }
        )
    }
    
    // MARK: - WCSessionDelegate
    
    public func session(_ session: WCSession, activationDidCompleteWith activationState: WCSessionActivationState, error: Error?) {
        DispatchQueue.main.async {
            self.isConnected = session.isReachable
        }
    }
    
    public func sessionReachabilityDidChange(_ session: WCSession) {
        DispatchQueue.main.async {
            self.isConnected = session.isReachable
        }
    }
    
    public func session(_ session: WCSession, didReceiveApplicationContext applicationContext: [String : Any]) {
        // Future: receive updated effect list from iPhone
    }
}

public enum WatchError: Error, LocalizedError {
    case notReachable
    case serverError(String)
    
    public var errorDescription: String? {
        switch self {
        case .notReachable:
            return "iPhone is not reachable. Make sure the WLED app is open on your iPhone."
        case .serverError(let message):
            return "Failed to trigger effect: \(message)"
        }
    }
}
