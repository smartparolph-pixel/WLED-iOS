import Foundation
import Testing
@testable import WLED

struct HomeWifisTests {

    private func entry(_ ssid: String, ip: [Int] = [0, 0, 0, 0]) -> [String: Any] {
        ["ssid": ssid, "pskl": 8, "ip": ip, "gw": [0, 0, 0, 0], "sn": [255, 255, 255, 0]]
    }

    private func cfg(_ entries: [String: Any]...) -> [String: Any] {
        ["nw": ["ins": entries]]
    }

    @Test func savedSkipsWledsPlaceholder() {
        #expect(HomeWifis.saved(cfg(entry("Your_Network"))).isEmpty)
        #expect(HomeWifis.saved(cfg(entry("Home"), entry("Beach"))) == ["Home", "Beach"])
    }

    @Test func aNewLanternGetsItsFirstWifiInTheFirstPlace() {
        #expect(HomeWifis.slot(for: "Home", in: cfg(entry("Your_Network"))) == .add(0))
        #expect(HomeWifis.slot(for: "Home", in: [:]) == .add(0))
    }

    @Test func aKnownWifiKeepsItsPlaceAndANewOneIsAdded() {
        let two = cfg(entry("Home"), entry("Beach"))
        #expect(HomeWifis.slot(for: "Beach", in: two) == .update(1))
        #expect(HomeWifis.slot(for: "Office", in: two) == .add(2))
        #expect(HomeWifis.slot(for: "D", in: cfg(entry("A"), entry("B"), entry("C"))) == nil)
    }

    @Test func olderFirmwareAlwaysUsesTheFirstPlace() {
        #expect(HomeWifis.slot(for: "Beach", in: cfg(entry("Home")), several: false) == .add(0))
        let ins = HomeWifis.ins(cfg(entry("Home")), index: 0, ssid: "Beach", password: "pw123456", several: false)
        #expect(ins.count == 1)
        #expect(ins[0]["ssid"] as? String == "Beach")
        #expect(ins[0]["psk"] as? String == "pw123456")
        #expect(ins[0]["ip"] == nil)
    }

    @Test func addingSendsTheOthersBackWithoutPasswordsAndWithTheirAddresses() {
        let ins = HomeWifis.ins(cfg(entry("Home", ip: [192, 168, 1, 50])), index: 1, ssid: "Beach", password: "pw123456")
        #expect(ins.count == 2)
        #expect(ins[0]["ssid"] as? String == "Home")
        #expect(ins[0]["psk"] == nil)
        #expect(ins[0]["ip"] as? [Int] == [192, 168, 1, 50])
        #expect(ins[1]["ssid"] as? String == "Beach")
        #expect(ins[1]["psk"] as? String == "pw123456")
    }

    @Test func replacingAPlaceDropsTheOldStaticAddressButUpdatingKeepsIt() {
        let config = cfg(entry("A"), entry("B", ip: [10, 0, 0, 9]), entry("C"))
        #expect(HomeWifis.ins(config, index: 1, ssid: "D", password: "pw123456")[1]["ip"] == nil)
        #expect(HomeWifis.ins(config, index: 1, ssid: "B", password: "new12345")[1]["ip"] as? [Int] == [10, 0, 0, 9])
    }

    @Test func severalWifisStartWithFirmware015() {
        #expect(HomeWifis.supportsSeveral("0.15.3"))
        #expect(HomeWifis.supportsSeveral("0.16.0-b1"))
        #expect(HomeWifis.supportsSeveral("16.0.1"))
        #expect(!HomeWifis.supportsSeveral("0.14.4"))
        #expect(!HomeWifis.supportsSeveral(nil))
    }

    @Test func wifiConfigJSONSendsTheWholeListWhenGiven() throws {
        let list: [[String: Any]] = [["ssid": "Home"], ["ssid": "Beach", "psk": "pw123456"]]
        let data = try ProvisioningPayloads.wifiConfigJSON(ssid: "Beach", password: "pw123456", ins: list)
        let text = try #require(String(data: data, encoding: .utf8))
        #expect(text == #"{"nw":{"ins":[{"ssid":"Home"},{"psk":"pw123456","ssid":"Beach"}]}}"#)
    }
}
