import Foundation

/// A simulated Parol lantern for Demo Mode: answers like WLED 0.15.3 does, so every screen of the app
/// (list, control page, presets, playlists, schedules, time zone, WiFi, firmware info) works without hardware.
///
/// Holds the lantern's state, configuration (cfg.json) and presets (presets.json). Not thread safe:
/// `DemoLanternServer` only uses it from its own queue.
///
/// The control page is WLED's own, unmodified, from WLED v0.15.3 (`wled00/data`), bundled as
/// `DemoLantern-*.htm/css/js` (EUPL 1.2, see `DemoLantern-LICENSE-WLED.txt`). `DemoLantern-effects.json`
/// holds WLED v0.15.3's effect names, effect slider data and palette names. Refresh them from the same
/// release tag when `ApprovedFirmware` changes.
final class DemoLantern {
    typealias JSON = [String: Any]

    static let mac = "de00de00ca7e"
    static let version = "0.15.3"
    static let defaultName = "Demo Parol"
    static let buildId = 2_508_020
    static let ledCount = 165
    private static let maxMilliamps = 850
    private static let idleMilliamps = 55

    /// Effect names, effect slider data and palette names, in id order.
    struct Catalog: Sendable {
        let effects: [String]
        let effectData: [String]
        let palettes: [String]

        static let empty = Catalog(effects: ["Solid"], effectData: [""], palettes: ["Default"])

        static func parse(_ data: Data) -> Catalog? {
            guard let root = try? JSONSerialization.jsonObject(with: data) as? JSON else { return nil }
            func list(_ key: String) -> [String] { root[key] as? [String] ?? [] }
            return Catalog(effects: list("effects"), effectData: list("fxdata"), palettes: list("palettes"))
        }

        /// The catalog bundled with the app.
        static func bundled() -> Catalog {
            guard let url = Bundle.main.url(forResource: "DemoLantern-effects", withExtension: "json"),
                  let data = try? Data(contentsOf: url) else { return .empty }
            return parse(data) ?? .empty
        }
    }

    let catalog: Catalog
    private(set) var state: JSON
    private(set) var config: JSON
    private(set) var presets: JSON = ["0": JSON()]
    private let startedAt = Date()

    init(catalog: Catalog, saved: Data? = nil) {
        self.catalog = catalog
        state = Self.defaultState()
        config = Self.defaultConfig()
        if let saved, let root = try? JSONSerialization.jsonObject(with: saved) as? JSON {
            if let savedState = root["state"] as? JSON { state = savedState }
            if let savedConfig = root["cfg"] as? JSON { config = savedConfig }
            if let savedPresets = root["presets"] as? JSON { presets = savedPresets }
        }
    }

    var name: String {
        (config["id"] as? JSON)?["name"] as? String ?? Self.defaultName
    }

    var preview: DemoPreview { DemoPreview(state: state, catalog: catalog) }

    func info(webSocketClients: Int = 0) -> JSON {
        [
            "ver": Self.version,
            "vid": Self.buildId,
            "cn": "Kōsen",
            "release": "ESP32",
            "repo": "wled/WLED",
            "leds": [
                "count": Self.ledCount, "pwr": estimatedMilliamps(), "fps": 42, "maxpwr": Self.maxMilliamps,
                "maxseg": 32, "bootps": 0, "seglc": [1], "lc": 1, "rgbw": false, "wv": 0, "cct": 0,
            ] as JSON,
            "str": false,
            "name": name,
            "udpport": 21_324,
            "simplifiedui": false,
            "live": false,
            "liveseg": -1,
            "lm": "",
            "lip": "",
            "ws": webSocketClients,
            "fxcount": catalog.effects.count,
            "palcount": catalog.palettes.count,
            "cpalcount": 0,
            "maps": [["id": 0]],
            "wifi": ["bssid": "DE:00:DE:00:CA:7E", "rssi": -52, "signal": 96, "channel": 6, "ap": false] as JSON,
            "fs": ["u": 12, "t": 983, "pmt": 0],
            "ndc": 0,
            "arch": "esp32",
            "core": "v3.3.6-16-gcc5440f6a2",
            "clock": 240,
            "flash": 4,
            "lwip": 0,
            "freeheap": 180_000,
            "uptime": Int(Date().timeIntervalSince(startedAt)),
            "opt": 79,
            "brand": "WLED",
            "product": "FOSS",
            "mac": Self.mac,
            "ip": "127.0.0.1",
            "deviceId": "demo-parol",
        ]
    }

    /// Handles a `POST /json/state` (or WebSocket) body the way WLED does. Returns true if anything changed.
    @discardableResult
    func applyState(_ body: JSON) -> Bool {
        let before = snapshot()
        if let id = Self.int(body["pdel"]) { presets.removeValue(forKey: String(id)) }
        if let id = Self.int(body["psave"]) {
            savePreset(id: id, body: body)
        } else if let id = Self.int(body["ps"]), id > 0, presets[String(id)] != nil {
            applyPreset(id: id)
        } else {
            applyFields(body, manual: true)
        }
        return !before.isEqual(snapshot())
    }

    /// Handles a `POST /json/cfg` body: fields present replace the ones saved, the others are kept.
    func mergeConfig(_ body: JSON) {
        config = Self.deepMerge(config, body)
    }

    /// `POST /upload`: WLED's backup restore, used to install preset packs.
    func upload(fileName: String, content: Data) -> Bool {
        guard let parsed = try? JSONSerialization.jsonObject(with: content) as? JSON else { return false }
        switch fileName.hasPrefix("/") ? String(fileName.dropFirst()) : fileName {
        case "presets.json": presets = parsed
        case "cfg.json": config = parsed
        default: return false
        }
        return true
    }

    /// Everything worth keeping between app launches.
    func save() -> Data {
        (try? JSONSerialization.data(withJSONObject: ["state": state, "cfg": config, "presets": presets])) ?? Data()
    }

    // MARK: - State changes

    private func snapshot() -> NSDictionary {
        NSDictionary(dictionary: ["state": state, "cfg": config, "presets": presets])
    }

    private static let saveOnlyKeys: Set<String> = ["psave", "o", "v", "time", "ib", "sb"]
    private static let lightKeys: Set<String> = ["on", "bri", "seg"]
    private static let fixedSegmentKeys: Set<String> = ["id", "start", "stop", "len", "i"]

    private func savePreset(id: Int, body: JSON) {
        var content: JSON
        if Self.bool(body["o"]) == true {
            content = body.filter { !Self.saveOnlyKeys.contains($0.key) }
        } else {
            content = [
                "on": Self.bool(state["on"]) ?? true,
                "bri": Self.int(state["bri"]) ?? 160,
                "transition": Self.int(state["transition"]) ?? 7,
                "mainseg": 0,
                "seg": state["seg"] ?? [Any](),
            ]
            if let name = body["n"] as? String { content["n"] = name }
            if let quickLoad = body["ql"] as? String { content["ql"] = quickLoad }
        }
        presets[String(id)] = content
        state["ps"] = id
    }

    private func applyPreset(id: Int) {
        guard let preset = presets[String(id)] as? JSON else { return }
        let first = ((preset["playlist"] as? JSON)?["ps"] as? [Any])?.first.flatMap { Self.int($0) }
        if let first, first != id, let firstPreset = presets[String(first)] as? JSON {
            applyFields(firstPreset, manual: false)
            state["pl"] = id
        } else {
            applyFields(preset, manual: false)
            state["pl"] = -1
        }
        state["ps"] = id
    }

    private func applyFields(_ body: JSON, manual: Bool) {
        if let on = body["on"] as? String, on == "t" {
            state["on"] = !(Self.bool(state["on"]) ?? false)
        } else if let on = Self.bool(body["on"]) {
            state["on"] = on
        }
        if let brightness = Self.int(body["bri"]) { state["bri"] = min(max(brightness, 0), 255) }
        if let transition = Self.int(body["transition"]) { state["transition"] = transition }
        if let nightlight = body["nl"] as? JSON {
            state["nl"] = Self.deepMerge(state["nl"] as? JSON ?? [:], nightlight)
        }
        if let segments = body["seg"] { state["seg"] = [mergeSegment(segments)] }
        if manual && !Self.lightKeys.isDisjoint(with: body.keys) {
            state["ps"] = -1
            state["pl"] = -1
        }
    }

    private func mergeSegment(_ incoming: Any) -> JSON {
        var segment = (state["seg"] as? [Any])?.first as? JSON ?? Self.defaultSegment()
        let changes: [JSON]
        if let single = incoming as? JSON {
            changes = [single]
        } else {
            changes = (incoming as? [Any] ?? []).compactMap { $0 as? JSON }.filter { (Self.int($0["id"]) ?? 0) == 0 }
        }
        for change in changes {
            for (key, value) in change {
                switch key {
                case "col": segment["col"] = colors(value, current: segment["col"])
                case "fx": if let effect = Self.int(value) { segment["fx"] = catalog.effects.indices.contains(effect) ? effect : 0 }
                case _ where Self.fixedSegmentKeys.contains(key): break
                default: if segment[key] != nil, !(value is NSNull) { segment[key] = value }
                }
            }
        }
        return segment
    }

    private func colors(_ value: Any, current: Any?) -> [[Int]] {
        let old = (current as? [Any] ?? []).map { Self.rgb($0) ?? [0, 0, 0] }
        let new = value as? [Any] ?? []
        return (0..<3).map { slot in
            (slot < new.count ? Self.rgb(new[slot]) : nil) ?? (slot < old.count ? old[slot] : [0, 0, 0])
        }
    }

    /// `[r, g, b]`, `[r, g, b, w]` or `"RRGGBB"` → `[r, g, b]`; an empty array keeps the color.
    static func rgb(_ color: Any) -> [Int]? {
        if let parts = color as? [Any] {
            let numbers = parts.compactMap { int($0) }
            return numbers.count >= 3 ? Array(numbers.prefix(3)) : nil
        }
        if let hex = color as? String, hex.count == 6, let value = Int(hex, radix: 16) {
            return [(value >> 16) & 0xFF, (value >> 8) & 0xFF, value & 0xFF]
        }
        return nil
    }

    private func estimatedMilliamps() -> Int {
        guard Self.bool(state["on"]) == true else { return Self.idleMilliamps }
        return Self.idleMilliamps + (Self.int(state["bri"]) ?? 0) * (Self.maxMilliamps - Self.idleMilliamps) / 255
    }

    // MARK: - Helpers

    /// JSON numbers (and true/false, as 1/0) as Int.
    static func int(_ value: Any?) -> Int? {
        (value as? NSNumber)?.intValue
    }

    static func bool(_ value: Any?) -> Bool? {
        (value as? NSNumber).map { $0.intValue != 0 }
    }

    /// Replaces the fields present in `patch`; nested objects are merged, everything else replaced.
    static func deepMerge(_ base: JSON, _ patch: JSON) -> JSON {
        var result = base
        for (key, value) in patch {
            if let old = result[key] as? JSON, let new = value as? JSON {
                result[key] = deepMerge(old, new)
            } else {
                result[key] = value
            }
        }
        return result
    }

    // MARK: - Defaults

    private static func defaultState() -> JSON {
        [
            "on": true,
            "bri": 160,
            "transition": 7,
            "ps": -1,
            "pl": -1,
            "ledmap": 0,
            "nl": ["on": false, "dur": 60, "mode": 1, "tbri": 0, "rem": -1] as JSON,
            "udpn": ["send": false, "recv": true, "sgrp": 1, "rgrp": 1] as JSON,
            "lor": 0,
            "mainseg": 0,
            "seg": [defaultSegment()],
        ]
    }

    private static func defaultSegment() -> JSON {
        [
            "id": 0, "start": 0, "stop": ledCount, "len": ledCount, "grp": 1, "spc": 0, "of": 0, "on": true,
            "frz": false, "bri": 255, "cct": 127, "set": 0, "n": "",
            "col": [[255, 170, 0], [0, 0, 0], [0, 0, 0]],
            "fx": 0, "sx": 128, "ix": 128, "pal": 0, "c1": 128, "c2": 128, "c3": 16, "sel": true, "rev": false,
            "mi": false, "o1": false, "o2": false, "o3": false, "si": 0, "m12": 0,
        ]
    }

    private static func defaultConfig() -> JSON {
        [
            "id": ["mdns": "demo-parol", "name": defaultName],
            "nw": ["ins": [["ssid": "Demo Home WiFi", "pskl": 0] as JSON]],
            "ap": ["ssid": "WLED-AP", "pskl": 8, "chan": 1, "hide": 0, "behav": 0] as JSON,
            "if": [
                "ntp": [
                    "en": true, "host": "0.wled.pool.ntp.org", "tz": 19, "offset": 0, "ampm": false, "ln": 0, "lt": 0,
                ] as JSON,
            ],
            "hw": ["led": ["total": ledCount, "maxpwr": maxMilliamps]],
            "timers": ["ins": [Any]()],
        ]
    }
}
