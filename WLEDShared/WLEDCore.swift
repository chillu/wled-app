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
    public var ps: Int?
    public var seg: [WLEDSegment]?
    
    public static let `default` = WLEDState(
        on: false,
        bri: 128,
        transition: 7,
        seg: [WLEDSegment.default]
    )
    
    public init(on: Bool? = nil, bri: Int? = nil, transition: Int? = nil, tt: Int? = nil, ps: Int? = nil, seg: [WLEDSegment]? = nil) {
        self.on = on
        self.bri = bri
        self.transition = transition
        self.tt = tt
        self.ps = ps
        self.seg = seg
    }
}

public struct WLEDSegment: Codable {
    public let id: Int
    public let start: Int?
    public let stop: Int?
    public let len: Int?
    public let startY: Int?
    public let stopY: Int?
    public let grp: Int?
    public let spc: Int?
    public let of: Int?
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
    public let rev: Bool?
    public let mi: Bool?
    public let sel: Bool?
    public let n: String?

    private enum CodingKeys: String, CodingKey {
        case id, start, stop, len, startY, stopY, grp, spc, of
        case fx, sx, ix, c1, c2, c3, o1, o2, o3, pal, col, bri, on, rev, mi, sel, n
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.id = try c.decodeIfPresent(Int.self, forKey: .id) ?? 0
        self.start = try c.decodeIfPresent(Int.self, forKey: .start)
        self.stop = try c.decodeIfPresent(Int.self, forKey: .stop)
        self.len = try c.decodeIfPresent(Int.self, forKey: .len)
        self.startY = try c.decodeIfPresent(Int.self, forKey: .startY)
        self.stopY = try c.decodeIfPresent(Int.self, forKey: .stopY)
        self.grp = try c.decodeIfPresent(Int.self, forKey: .grp)
        self.spc = try c.decodeIfPresent(Int.self, forKey: .spc)
        self.of = try c.decodeIfPresent(Int.self, forKey: .of)
        // WLED sometimes omits these on minimal segment entries; default to sane values
        self.fx = try c.decodeIfPresent(Int.self, forKey: .fx) ?? 0
        self.sx = try c.decodeIfPresent(Int.self, forKey: .sx) ?? 128
        self.ix = try c.decodeIfPresent(Int.self, forKey: .ix) ?? 128
        self.c1 = try c.decodeIfPresent(Int.self, forKey: .c1)
        self.c2 = try c.decodeIfPresent(Int.self, forKey: .c2)
        self.c3 = try c.decodeIfPresent(Int.self, forKey: .c3)
        self.o1 = try c.decodeIfPresent(Bool.self, forKey: .o1)
        self.o2 = try c.decodeIfPresent(Bool.self, forKey: .o2)
        self.o3 = try c.decodeIfPresent(Bool.self, forKey: .o3)
        self.pal = try c.decodeIfPresent(Int.self, forKey: .pal) ?? 0
        self.col = try c.decodeIfPresent([[Int]].self, forKey: .col)
        self.bri = try c.decodeIfPresent(Int.self, forKey: .bri)
        self.on = try c.decodeIfPresent(Bool.self, forKey: .on)
        self.rev = try c.decodeIfPresent(Bool.self, forKey: .rev)
        self.mi = try c.decodeIfPresent(Bool.self, forKey: .mi)
        self.sel = try c.decodeIfPresent(Bool.self, forKey: .sel)
        self.n = try c.decodeIfPresent(String.self, forKey: .n)
    }

    public static let `default` = WLEDSegment(
        id: 0,
        fx: 0,
        sx: 128,
        ix: 128,
        pal: 0
    )

    public init(
        id: Int,
        start: Int? = nil,
        stop: Int? = nil,
        len: Int? = nil,
        startY: Int? = nil,
        stopY: Int? = nil,
        grp: Int? = nil,
        spc: Int? = nil,
        of: Int? = nil,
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
        on: Bool? = nil,
        rev: Bool? = nil,
        mi: Bool? = nil,
        sel: Bool? = nil,
        n: String? = nil
    ) {
        self.id = id
        self.start = start
        self.stop = stop
        self.len = len
        self.startY = startY
        self.stopY = stopY
        self.grp = grp
        self.spc = spc
        self.of = of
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
        self.rev = rev
        self.mi = mi
        self.sel = sel
        self.n = n
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encodeIfPresent(start, forKey: .start)
        try c.encodeIfPresent(stop, forKey: .stop)
        try c.encodeIfPresent(len, forKey: .len)
        try c.encodeIfPresent(startY, forKey: .startY)
        try c.encodeIfPresent(stopY, forKey: .stopY)
        try c.encodeIfPresent(grp, forKey: .grp)
        try c.encodeIfPresent(spc, forKey: .spc)
        try c.encodeIfPresent(of, forKey: .of)
        try c.encode(fx, forKey: .fx)
        try c.encode(sx, forKey: .sx)
        try c.encode(ix, forKey: .ix)
        try c.encodeIfPresent(c1, forKey: .c1)
        try c.encodeIfPresent(c2, forKey: .c2)
        try c.encodeIfPresent(c3, forKey: .c3)
        try c.encodeIfPresent(o1, forKey: .o1)
        try c.encodeIfPresent(o2, forKey: .o2)
        try c.encodeIfPresent(o3, forKey: .o3)
        try c.encode(pal, forKey: .pal)
        try c.encodeIfPresent(col, forKey: .col)
        try c.encodeIfPresent(bri, forKey: .bri)
        try c.encodeIfPresent(on, forKey: .on)
        try c.encodeIfPresent(rev, forKey: .rev)
        try c.encodeIfPresent(mi, forKey: .mi)
        try c.encodeIfPresent(sel, forKey: .sel)
        try c.encodeIfPresent(n, forKey: .n)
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

    /// Diagnostics populated by `WLEDClient.fetchPresets()` when this preset
    /// was decoded from a remote device; not part of the codable shape.
    public var slotId: Int? = nil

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

// MARK: - Segment Effect Assignment

/// Describes an effect/color assignment for a single WLED segment.
/// Used by app Scenes to overlay effects on top of a device preset layout
/// without modifying segment boundaries (`start`/`stop`/`rev`).
public struct SegmentEffectAssignment: Codable, Identifiable {
    public let id: UUID
    public let segmentId: Int
    public let effectId: Int
    public let color: [[Int]]?
    public let speed: Int?
    public let intensity: Int?
    public let brightness: Int?
    
    public init(
        segmentId: Int,
        effectId: Int,
        color: [[Int]]? = nil,
        speed: Int? = nil,
        intensity: Int? = nil,
        brightness: Int? = nil
    ) {
        self.id = UUID()
        self.segmentId = segmentId
        self.effectId = effectId
        self.color = color
        self.speed = speed
        self.intensity = intensity
        self.brightness = brightness
    }
}
