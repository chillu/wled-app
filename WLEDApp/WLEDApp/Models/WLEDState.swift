import Foundation

struct WLEDState: Codable {
    var on: Bool?
    var bri: Int?
    var transition: Int?
    var tt: Int?
    var seg: [WLEDSegment]?
    
    static let `default` = WLEDState(on: false, bri: 128, transition: 7, seg: [WLEDSegment.default])
}

struct WLEDSegment: Codable {
    let id: Int
    let fx: Int
    let sx: Int      // speed
    let ix: Int      // intensity
    let pal: Int     // palette
    let col: [[Int]]? // colors
    
    static let `default` = WLEDSegment(id: 0, fx: 0, sx: 128, ix: 128, pal: 0, col: nil)
}

struct WLEDLEDInfo: Codable {
    let count: Int
    let rgbw: Bool
}

struct WLEDInfo: Codable {
    let ver: String
    let name: String
    let leds: WLEDLEDInfo
    
    var ledCount: Int { leds.count }
}

struct WLEDEffect: Identifiable, Hashable {
    let id: Int       // WLED effect ID
    let name: String
}

extension WLEDEffect {
    static let curatedEffects: [WLEDEffect] = [
        WLEDEffect(id: 0, name: "Solid"),
        WLEDEffect(id: 2, name: "Breathe"),
        WLEDEffect(id: 9, name: "Rainbow"),
        WLEDEffect(id: 20, name: "Sparkle"),
        WLEDEffect(id: 23, name: "Strobe"),
        WLEDEffect(id: 42, name: "Fireworks"),
        WLEDEffect(id: 45, name: "Fire Flicker"),
        WLEDEffect(id: 57, name: "Lightning"),
        WLEDEffect(id: 66, name: "Fire 2012"),
        WLEDEffect(id: 78, name: "Meteor"),
    ]
}

struct WLEDOneOffEffect: Identifiable {
    let id = UUID()
    let effectId: Int
    let name: String
    let duration: Double // seconds
    let speed: Int
    let intensity: Int
    let brightness: Int
    let triggerTransition: Int? // tt (one-time transition) for instant switch
    let restoreTransition: Int? // tt for smooth restore
}

extension WLEDOneOffEffect {
    static let all: [WLEDOneOffEffect] = [
        WLEDOneOffEffect(
            effectId: 57,
            name: "Lightning",
            duration: 2.0,
            speed: 128,
            intensity: 255,
            brightness: 255,
            triggerTransition: 0,
            restoreTransition: 7
        ),
        WLEDOneOffEffect(
            effectId: 23,
            name: "2s Strobe",
            duration: 2.0,
            speed: 255,
            intensity: 255,
            brightness: 255,
            triggerTransition: 0,
            restoreTransition: 7
        )
    ]
}
