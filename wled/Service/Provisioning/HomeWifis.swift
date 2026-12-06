import Foundation

/// Where a home WiFi goes in the lantern's list.
enum HomeWifiSlot: Equatable {
    /// The lantern already knows this WiFi; only its password is replaced.
    case update(Int)
    /// A free place in the list.
    case add(Int)

    var index: Int {
        switch self {
        case .update(let index), .add(let index): return index
        }
    }
}

/// The home WiFis a lantern remembers (WLED's `nw.ins`).
///
/// WLED 0.15 keeps up to `max` and, after a power-up or a lost connection, joins the one in range with the
/// strongest signal, so a lantern moved between places it knows reconnects by itself. Writing the list
/// (`POST /json/cfg`) changes only the places that are sent: a place sent without a password keeps its
/// password, and nothing can be removed. A place sent without its static address loses it, so every place is
/// sent back with its own. The first place must always hold a WiFi: WLED treats a lantern whose first place is
/// empty as not set up. Older firmware keeps only one WiFi.
enum HomeWifis {
    static let max = 3
    /// WLED's placeholder for "no WiFi set".
    private static let unsetSsid = "Your_Network"

    private static func entries(_ cfg: [String: Any]) -> [[String: Any]] {
        ((cfg["nw"] as? [String: Any])?["ins"] as? [Any] ?? []).compactMap { $0 as? [String: Any] }
    }

    private static func ssid(of entry: [String: Any]) -> String? {
        guard let ssid = entry["ssid"] as? String,
              !ssid.trimmingCharacters(in: .whitespaces).isEmpty, ssid != unsetSsid else { return nil }
        return ssid
    }

    /// The WiFi names the lantern remembers, in its order.
    static func saved(_ cfg: [String: Any]) -> [String] {
        entries(cfg).compactMap { ssid(of: $0) }
    }

    /// Whether firmware `version` (e.g. "0.15.3") keeps several home WiFis.
    static func supportsSeveral(_ version: String?) -> Bool {
        let parts = (version ?? "").split(whereSeparator: { $0 == "." || $0 == "-" }).compactMap { Int($0) }
        guard let major = parts.first else { return false }
        let minor = parts.count > 1 ? parts[1] : 0
        return major > 0 || minor >= 15
    }

    /// Where `ssid` goes: its own place if the lantern knows it, else the first free one (the first place when
    /// it holds no WiFi). Nil when all `max` places hold other WiFis: the user picks one to replace.
    /// With `several` false (older firmware) it is always the first place.
    static func slot(for ssid: String, in cfg: [String: Any], several: Bool = true) -> HomeWifiSlot? {
        let list = several ? entries(cfg) : Array(entries(cfg).prefix(1))
        if let known = list.firstIndex(where: { self.ssid(of: $0) == ssid }) { return .update(known) }
        if !several { return .add(0) }
        if let free = list.firstIndex(where: { self.ssid(of: $0) == nil }) { return .add(free) }
        return list.count < max ? .add(list.count) : nil
    }

    /// `nw.ins` for `POST /json/cfg` with `ssid` and `password` at `index`; every other place is sent back as it
    /// is (no password, so it keeps its own). A WiFi moved into a place another one held uses an automatic
    /// address.
    static func ins(
        _ cfg: [String: Any], index: Int, ssid: String, password: String, several: Bool = true
    ) -> [[String: Any]] {
        let list = several ? entries(cfg) : Array(entries(cfg).prefix(1))
        return (0..<Swift.max(list.count, index + 1)).map { position in
            let entry = position < list.count ? list[position] : nil
            var out: [String: Any] = [:]
            if position == index {
                out["ssid"] = ssid
                out["psk"] = password
            } else {
                out["ssid"] = entry.flatMap { self.ssid(of: $0) } ?? ""
            }
            if let entry, position != index || self.ssid(of: entry) == ssid {
                for key in ["ip", "gw", "sn"] {
                    if let value = entry[key] as? [Any] { out[key] = value }
                }
            }
            return out
        }
    }
}
