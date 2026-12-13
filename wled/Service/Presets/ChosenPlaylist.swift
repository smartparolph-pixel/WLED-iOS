import Foundation

/// The playlist picked in "Presets & Playlists". It plays when power comes back (WLED's boot preset,
/// `def.ps`) and when a "Turn on" schedule fires.
///
/// WLED 0.15 stops a running playlist whenever a preset is applied, schedules included. A "Turn on" schedule
/// that only switched the lights on ("Schedule: On") therefore left the lantern on the last effect of the
/// night before. "Turn on" schedules now start the chosen playlist itself.
enum ChosenPlaylist {
    /// Presets that mean "Turn on" in a schedule: the lights-on-only "Schedule: On" preset and the current
    /// power-on playlist. A schedule set to any other preset is the user's choice and is left alone.
    static func turnOnPresetIds(cfg: [String: Any], presets: [String: Any]) -> Set<Int> {
        var ids = Set<Int>()
        if let scheduleOn = presets.first(where: { ($0.value as? [String: Any])?["n"] as? String == SchedulePresets.onName }),
           let id = Int(scheduleOn.key) {
            ids.insert(id)
        }
        let powerOn = PowerOn.bootPreset(cfg)
        if PowerOn.playlistIds(presets).contains(powerOn) { ids.insert(powerOn) }
        return ids
    }

    /// `timers.ins` with every "Turn on" schedule starting `playlistId`; nil when none needs changing.
    static func retargetedTimers(cfg: [String: Any], presets: [String: Any], playlistId: Int) -> [Any]? {
        guard let ins = (cfg["timers"] as? [String: Any])?["ins"] as? [Any] else { return nil }
        let turnOn = turnOnPresetIds(cfg: cfg, presets: presets).subtracting([playlistId])
        var changed = false
        let updated: [Any] = ins.map { timer in
            guard var entry = timer as? [String: Any],
                  let macro = (entry["macro"] as? NSNumber)?.intValue, turnOn.contains(macro) else { return timer }
            entry["macro"] = playlistId
            changed = true
            return entry
        }
        return changed ? updated : nil
    }

    /// Body for `POST /json/cfg`: `playlistId` plays at power-up with the lights on (at `brightness` if
    /// given, unchanged otherwise), and "Turn on" schedules start it. Every other schedule is sent back as
    /// it was, so the device keeps the full list.
    static func configJSON(
        cfg: [String: Any], presets: [String: Any], playlistId: Int, brightness: Int? = nil
    ) throws -> Data {
        var def: [String: Any] = ["ps": playlistId, "on": true]
        if let brightness { def["bri"] = brightness }
        var payload: [String: Any] = ["def": def]
        if let timers = retargetedTimers(cfg: cfg, presets: presets, playlistId: playlistId) {
            payload["timers"] = ["ins": timers]
        }
        return try JSONSerialization.data(withJSONObject: payload, options: [.sortedKeys])
    }
}
