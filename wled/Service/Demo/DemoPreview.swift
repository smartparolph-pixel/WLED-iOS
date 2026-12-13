import Foundation

/// How the on-screen parol animates: a rough family of the effect playing on the demo lantern.
enum DemoAnimation: Sendable, Equatable {
    case solid, blink, breathe, rainbow, chase, twinkle, fire, colorCycle

    private static let keywords: [(DemoAnimation, [String])] = [
        (.blink, ["blink", "strobe", "lightning", "flash"]),
        (.breathe, ["breath", "fade", "heartbeat", "candle"]),
        (.rainbow, ["rainbow", "colorloop", "pride", "aurora"]),
        (.twinkle, ["twinkle", "sparkle", "glitter", "starburst", "fireworks", "dissolve", "halloween"]),
        (.fire, ["fire", "flame", "lava"]),
        (.chase, ["chase", "wipe", "scan", "running", "theater", "comet", "sweep", "larson", "train"]),
    ]

    /// Picks the family from the effect's name, e.g. "Rainbow Runner" → `.rainbow`.
    static func forEffect(id: Int, name: String) -> DemoAnimation {
        if id == 0 { return .solid }
        let lower = name.lowercased()
        return keywords.first { _, words in words.contains { lower.contains($0) } }?.0 ?? .colorCycle
    }
}

/// What the demo lantern shows, for the parol drawn above its controls.
struct DemoPreview: Sendable, Equatable {
    var isOn: Bool
    /// 0 (dark) to 1 (full).
    var brightness: Double
    /// The segment's three colors as 0xRRGGBB.
    var colors: [Int]
    var effectName: String
    var animation: DemoAnimation
    /// Effect speed, 0 to 1.
    var speed: Double

    static let off = DemoPreview(isOn: false, brightness: 0, colors: [], effectName: "Solid", animation: .solid, speed: 0.5)

    init(isOn: Bool, brightness: Double, colors: [Int], effectName: String, animation: DemoAnimation, speed: Double) {
        self.isOn = isOn
        self.brightness = brightness
        self.colors = colors
        self.effectName = effectName
        self.animation = animation
        self.speed = speed
    }

    init(state: [String: Any], catalog: DemoLantern.Catalog) {
        let segment = (state["seg"] as? [Any])?.first as? [String: Any] ?? [:]
        let effect = DemoLantern.int(segment["fx"]) ?? 0
        let name = catalog.effects.indices.contains(effect) ? catalog.effects[effect] : (catalog.effects.first ?? "Solid")
        let segmentBrightness = Double(DemoLantern.int(segment["bri"]) ?? 255) / 255
        self.init(
            isOn: DemoLantern.bool(state["on"]) == true && DemoLantern.bool(segment["on"]) != false,
            brightness: Double(DemoLantern.int(state["bri"]) ?? 0) / 255 * segmentBrightness,
            colors: (segment["col"] as? [Any] ?? []).map { color in
                guard let rgb = DemoLantern.rgb(color) else { return 0 }
                return (rgb[0] << 16) | (rgb[1] << 8) | rgb[2]
            },
            effectName: name,
            animation: DemoAnimation.forEffect(id: effect, name: name),
            speed: Double(DemoLantern.int(segment["sx"]) ?? 128) / 255
        )
    }
}

/// Colors of the lights drawn around the demo parol, so the preview moves like the effect playing.
/// A loose imitation per effect family, not WLED's exact effect.
enum ParolColors {
    private static let dim = 0.22
    private static let gamma = 0.6

    /// - Parameters:
    ///   - index: Which light, 0 until `count`, clockwise from the top point.
    ///   - seconds: Time since the preview appeared.
    /// - Returns: 0xRRGGBB, scaled by brightness (black when the lantern is off).
    static func dot(_ preview: DemoPreview, index: Int, count: Int, seconds: Double) -> Int {
        guard preview.isOn, preview.brightness > 0 else { return 0 }
        return scale(effectColor(preview, index: index, count: count, seconds: seconds), pow(preview.brightness, gamma))
    }

    /// The parol's own glow: its main color, or black when off.
    static func glow(_ preview: DemoPreview) -> Int {
        guard preview.isOn else { return 0 }
        return scale(preview.colors.first ?? 0, pow(preview.brightness, gamma))
    }

    private static func effectColor(_ preview: DemoPreview, index: Int, count: Int, seconds: Double) -> Int {
        let primary = preview.colors.first ?? 0
        let second = preview.colors.count > 1 ? preview.colors[1] : 0
        let secondary = second != 0 ? second : scale(primary, dim)
        let progress = seconds * (0.3 + 2.5 * preview.speed)
        let position = Double(index) / Double(count)
        switch preview.animation {
        case .solid:
            return primary
        case .blink:
            return Int(floor(progress * 2)) % 2 == 0 ? primary : secondary
        case .breathe:
            return scale(primary, 0.3 + 0.7 * pow(sin(progress), 2))
        case .rainbow:
            return hue(fraction(position + progress * 0.15))
        case .chase:
            let head = fraction(progress * 8 / Double(count))
            return fraction(position - head + 1) < 0.25 ? primary : secondary
        case .twinkle:
            return random(index, Int(floor(progress * 4))) < 0.18 ? primary : scale(primary, dim)
        case .fire:
            return mix(0xFF2A00, 0xFFC000, abs(sin(progress * 6 + Double(index) * 2.1)))
        case .colorCycle:
            return cycle(preview.colors, at: fraction(position + progress * 0.12))
        }
    }

    private static func cycle(_ colors: [Int], at value: Double) -> Int {
        let usable = colors.filter { $0 != 0 }
        guard let first = usable.first else { return 0xFF0000 }
        if usable.count == 1 { return mix(first, scale(first, dim), abs(sin(value * 2 * .pi))) }
        let scaled = value * Double(usable.count)
        let from = Int(floor(scaled)) % usable.count
        return mix(usable[from], usable[(from + 1) % usable.count], scaled - floor(scaled))
    }

    private static func fraction(_ value: Double) -> Double { value - floor(value) }

    private static func random(_ index: Int, _ step: Int) -> Double {
        var hash = UInt32(truncatingIfNeeded: index &* 374_761_393 &+ step &* 668_265_263)
        hash = (hash ^ (hash >> 8)) &* 1_274_126_177
        return Double(hash % 1000) / 1000
    }

    /// Fully saturated color at `value` (0..1) around the color wheel.
    private static func hue(_ value: Double) -> Int {
        let scaled = value * 6
        let rising = Int((scaled - floor(scaled)) * 255)
        let falling = 255 - rising
        switch Int(floor(scaled)) % 6 {
        case 0: return rgb(255, rising, 0)
        case 1: return rgb(falling, 255, 0)
        case 2: return rgb(0, 255, rising)
        case 3: return rgb(0, falling, 255)
        case 4: return rgb(rising, 0, 255)
        default: return rgb(255, 0, falling)
        }
    }

    static func mix(_ from: Int, _ to: Int, _ amount: Double) -> Int {
        let amount = min(max(amount, 0), 1)
        func channel(_ shift: Int) -> Int {
            let start = (from >> shift) & 0xFF
            let end = (to >> shift) & 0xFF
            return start + Int(Double(end - start) * amount)
        }
        return rgb(channel(16), channel(8), channel(0))
    }

    static func scale(_ color: Int, _ factor: Double) -> Int { mix(0, color, factor) }

    private static func rgb(_ red: Int, _ green: Int, _ blue: Int) -> Int { (red << 16) | (green << 8) | blue }
}
