import Foundation

struct WLEDState: Codable {
    var on: Bool
    var bri: Int
    var transition: Int?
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
