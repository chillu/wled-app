import Foundation

// MARK: - LED Topology

public enum LEDTopology: String, Codable {
    case strip1D
    case matrix2D
}

// MARK: - WLED API Types

public struct WLEDState: Codable {
    public var on: Bool?
    public var bri: Int?
    public var transition: Int?
    public var tt: Int?
    public var seg: [WLEDSegment]?
    
    public static let `default` = WLEDState(
        on: false,
        bri: 128,
        transition: 7,
        seg: [WLEDSegment.default]
    )
    
    public init(on: Bool? = nil, bri: Int? = nil, transition: Int? = nil, tt: Int? = nil, seg: [WLEDSegment]? = nil) {
        self.on = on
        self.bri = bri
        self.transition = transition
        self.tt = tt
        self.seg = seg
    }
}

public struct WLEDSegment: Codable {
    public let id: Int
    public let start: Int?
    public let stop: Int?
    public let startY: Int?
    public let stopY: Int?
    public let fx: Int
    public let sx: Int
    public let ix: Int
    public let c1: Int?
    public let c2: Int?
    public let c3: Int?
    public let o1: Bool?
    public let o2: Bool?
    public let o3: Bool?
    public let pal: Int
    public let col: [[Int]]?
    public let bri: Int?
    public let on: Bool?
    
    public static let `default` = WLEDSegment(
        id: 0,
        start: nil,
        stop: nil,
        startY: nil,
        stopY: nil,
        fx: 0,
        sx: 128,
        ix: 128,
        c1: nil,
        c2: nil,
        c3: nil,
        o1: nil,
        o2: nil,
        o3: nil,
        pal: 0,
        col: nil,
        bri: nil,
        on: nil
    )
    
    public init(
        id: Int,
        start: Int? = nil,
        stop: Int? = nil,
        startY: Int? = nil,
        stopY: Int? = nil,
        fx: Int,
        sx: Int,
        ix: Int,
        c1: Int? = nil,
        c2: Int? = nil,
        c3: Int? = nil,
        o1: Bool? = nil,
        o2: Bool? = nil,
        o3: Bool? = nil,
        pal: Int,
        col: [[Int]]? = nil,
        bri: Int? = nil,
        on: Bool? = nil
    ) {
        self.id = id
        self.start = start
        self.stop = stop
        self.startY = startY
        self.stopY = stopY
        self.fx = fx
        self.sx = sx
        self.ix = ix
        self.c1 = c1
        self.c2 = c2
        self.c3 = c3
        self.o1 = o1
        self.o2 = o2
        self.o3 = o3
        self.pal = pal
        self.col = col
        self.bri = bri
        self.on = on
    }
}

public struct WLEDLEDInfo: Codable {
    public let count: Int
    public let rgbw: Bool
    public let maxseg: Int
    public let lc: Int?
    public let seglc: [Int]?
}

public struct WLEDInfo: Codable {
    public let ver: String
    public let name: String
    public let leds: WLEDLEDInfo
    public let fxcount: Int
    public let palcount: Int
    
    public var ledCount: Int { leds.count }
    public var maxSegments: Int { leds.maxseg }
}

// MARK: - Curated Effect Types

public struct WLEDEffect: Identifiable, Hashable {
    public let id: Int
    public let name: String
    
    public init(id: Int, name: String) {
        self.id = id
        self.name = name
    }
}

public extension WLEDEffect {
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

public struct WLEDOneOffEffect: Identifiable, Codable {
    public let id: UUID
    public let effectId: Int
    public let name: String
    public let duration: Double
    public let speed: Int
    public let intensity: Int
    public let brightness: Int
    public let triggerTransition: Int?
    public let restoreTransition: Int?
    
    public init(
        effectId: Int,
        name: String,
        duration: Double,
        speed: Int,
        intensity: Int,
        brightness: Int,
        triggerTransition: Int? = nil,
        restoreTransition: Int? = nil
    ) {
        self.id = UUID()
        self.effectId = effectId
        self.name = name
        self.duration = duration
        self.speed = speed
        self.intensity = intensity
        self.brightness = brightness
        self.triggerTransition = triggerTransition
        self.restoreTransition = restoreTransition
    }
}

// MARK: - WLED Preset

/// Represents a preset returned by the WLED `/json/presets` endpoint.
/// WLED presets are keyed by numeric slot IDs and contain a display name (`n`)
/// plus the same state fields as `/json/state`.
public struct WLEDPreset: Decodable {
    public let name: String?
    public let state: WLEDState?
    
    private enum CodingKeys: String, CodingKey {
        case name = "n"
        case on, bri, transition, tt, seg
    }
    
    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.name = try container.decodeIfPresent(String.self, forKey: .name)
        
        let on = try container.decodeIfPresent(Bool.self, forKey: .on)
        let bri = try container.decodeIfPresent(Int.self, forKey: .bri)
        let transition = try container.decodeIfPresent(Int.self, forKey: .transition)
        let tt = try container.decodeIfPresent(Int.self, forKey: .tt)
        let seg = try container.decodeIfPresent([WLEDSegment].self, forKey: .seg)
        
        if on != nil || bri != nil || transition != nil || tt != nil || seg != nil {
            self.state = WLEDState(on: on, bri: bri, transition: transition, tt: tt, seg: seg)
        } else {
            self.state = nil
        }
    }
    
    public init(name: String? = nil, state: WLEDState? = nil) {
        self.name = name
        self.state = state
    }
}

public extension WLEDOneOffEffect {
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
