import Foundation
import Testing
@testable import WLED

/// Demo Mode's simulated lantern: it must answer like a real WLED 0.15.3 lantern, so every screen works
/// for App Store reviewers who have no Sinag lantern.
struct DemoLanternTests {
    private func makeAPI(saved: Data? = nil) -> (DemoLantern, DemoLanternAPI) {
        let lantern = DemoLantern(catalog: .bundled(), saved: saved)
        return (lantern, DemoLanternAPI(lantern: lantern))
    }

    private func post(_ api: DemoLanternAPI, _ path: String, _ json: String) -> (DemoLanternAPI.Response, Bool) {
        api.handle(method: "POST", target: path, body: Data(json.utf8), contentType: "application/json", webSocketClients: 0)
    }

    private func get(_ api: DemoLanternAPI, _ target: String) -> DemoLanternAPI.Response {
        api.handle(method: "GET", target: target, body: Data(), contentType: nil, webSocketClients: 0).0
    }

    private func object(_ response: DemoLanternAPI.Response) -> [String: Any] {
        (try? JSONSerialization.jsonObject(with: response.body) as? [String: Any]) ?? [:]
    }

    private func segment(_ lantern: DemoLantern) -> [String: Any] {
        (lantern.state["seg"] as? [Any])?.first as? [String: Any] ?? [:]
    }

    @Test func bundledCatalogHasWledEffectsAndPalettes() {
        let catalog = DemoLantern.Catalog.bundled()
        #expect(catalog.effects.count == 187)
        #expect(catalog.effects.first == "Solid")
        #expect(catalog.effectData.count == catalog.effects.count)
        #expect(catalog.palettes.count == 71)
    }

    @Test func stateAndInfoDecodeLikeARealLantern() throws {
        let (_, api) = makeAPI()
        let data = get(api, "/json/si").body
        let decoded = try JSONDecoder().decode(DeviceStateInfo.self, from: data)
        #expect(decoded.info.mac == DemoLantern.mac)
        #expect(decoded.info.name == DemoLantern.defaultName)
        #expect(decoded.info.version == DemoLantern.version)
    }

    @Test func runsTheApprovedFirmwareSoNoUpdateIsOffered() {
        #expect(ApprovedFirmware.update(for: DemoLantern.version) == nil)
        #expect(ApprovedFirmware.isApproved("v\(DemoLantern.version)"))
    }

    @Test func colorBrightnessAndEffectChangesShowInThePreview() {
        let (lantern, api) = makeAPI()
        let (_, changed) = post(api, "/json/state", #"{"on":true,"bri":128,"seg":[{"id":0,"col":[[255,0,0]],"fx":9}]}"#)
        #expect(changed)
        #expect(lantern.preview.isOn)
        #expect(abs(lantern.preview.brightness - 128.0 / 255) < 0.01)
        #expect(lantern.preview.colors.first == 0xFF0000)
        #expect(lantern.preview.effectName == lantern.catalog.effects[9])
        #expect(lantern.preview.animation == .rainbow)
    }

    @Test func toggleAndVerboseReply() {
        let (lantern, api) = makeAPI()
        let wasOn = DemoLantern.bool(lantern.state["on"]) ?? false
        let (response, _) = post(api, "/json/state", #"{"on":"t","v":true}"#)
        #expect(DemoLantern.bool(lantern.state["on"]) == !wasOn)
        // Like WLED: /json/state answers with the state alone, /json/si with state and info.
        #expect(DemoLantern.bool(object(response)["on"]) == !wasOn)
        let (both, _) = post(api, "/json/si", #"{"v":true}"#)
        #expect(object(both)["state"] != nil)
        #expect(object(both)["info"] != nil)
    }

    @Test func savesAppliesAndDeletesPresets() {
        let (lantern, api) = makeAPI()
        _ = post(api, "/json/state", #"{"seg":[{"col":[[0,0,255]]}]}"#)
        _ = post(api, "/json/state", #"{"psave":3,"n":"Blue"}"#)
        #expect((lantern.presets["3"] as? [String: Any])?["n"] as? String == "Blue")
        _ = post(api, "/json/state", #"{"seg":[{"col":[[255,0,0]]}]}"#)
        #expect(DemoLantern.int(lantern.state["ps"]) == -1)
        _ = post(api, "/json/state", #"{"ps":3}"#)
        #expect(DemoLantern.int(lantern.state["ps"]) == 3)
        #expect(lantern.preview.colors.first == 0x0000FF)
        _ = post(api, "/json/state", #"{"pdel":3}"#)
        #expect(lantern.presets["3"] == nil)
    }

    @Test func scheduleStylePresetKeepsOnlyItsOwnFields() {
        let (lantern, api) = makeAPI()
        _ = post(api, "/json/state", #"{"psave":20,"o":true,"n":"Off at night","on":false,"v":true,"time":1}"#)
        let preset = lantern.presets["20"] as? [String: Any] ?? [:]
        #expect(DemoLantern.bool(preset["on"]) == false)
        #expect(preset["v"] == nil)
        #expect(preset["time"] == nil)
        #expect(preset["seg"] == nil)
    }

    @Test func playlistStartsWithItsFirstPreset() {
        let (lantern, api) = makeAPI()
        _ = post(api, "/json/state", #"{"psave":1,"o":true,"n":"Red","on":true,"seg":[{"col":[[255,0,0]]}]}"#)
        _ = post(api, "/json/state", #"{"psave":2,"o":true,"n":"Show","playlist":{"ps":[1],"dur":[100],"transition":[7]}}"#)
        _ = post(api, "/json/state", #"{"ps":2}"#)
        #expect(DemoLantern.int(lantern.state["pl"]) == 2)
        #expect(lantern.preview.colors.first == 0xFF0000)
    }

    @Test func configMergesAndRenameShowsInInfo() {
        let (lantern, api) = makeAPI()
        _ = post(api, "/json/cfg", #"{"id":{"name":"Lola's Parol"},"timers":{"ins":[{"en":1,"hour":18,"min":0,"macro":1}]}}"#)
        #expect(lantern.name == "Lola's Parol")
        #expect(lantern.info()["name"] as? String == "Lola's Parol")
        let config = object(get(api, "/json/cfg"))
        #expect((config["nw"] as? [String: Any]) != nil)
        #expect(((config["timers"] as? [String: Any])?["ins"] as? [Any])?.count == 1)
    }

    @Test func uploadRestoresPresets() {
        let (lantern, api) = makeAPI()
        let boundary = "XyZ"
        let body = "--\(boundary)\r\nContent-Disposition: form-data; name=\"data\"; filename=\"/presets.json\"\r\n"
            + "Content-Type: application/json\r\n\r\n{\"0\":{},\"5\":{\"n\":\"Pack\"}}\r\n--\(boundary)--\r\n"
        let (response, changed) = api.handle(
            method: "POST", target: "/upload", body: Data(body.utf8),
            contentType: "multipart/form-data; boundary=\(boundary)", webSocketClients: 0
        )
        #expect(response.status == 200)
        #expect(changed)
        #expect((lantern.presets["5"] as? [String: Any])?["n"] as? String == "Pack")
    }

    @Test func servesTheControlPageAndNeverAsksToReportUsage() {
        let (_, api) = makeAPI()
        #expect(get(api, "/").status == 200)
        #expect(!get(api, "/").body.isEmpty)
        #expect(!get(api, "/index.js").body.isEmpty)
        let versionInfo = object(get(api, "/edit?edit=/version-info.json"))
        #expect(versionInfo["neverAsk"] as? Bool == true)
        #expect(get(api, "/settings/wifi").status == 200)
        #expect(get(api, "/nope").status == 404)
    }

    @Test func socketMessagesChangeTheLanternOrAskForState() {
        let (lantern, api) = makeAPI()
        let (reply, changed) = api.handleSocketMessage(#"{"bri":42}"#, webSocketClients: 1)
        #expect(changed)
        #expect(reply == nil)
        #expect(DemoLantern.int(lantern.state["bri"]) == 42)
        let (stateReply, _) = api.handleSocketMessage(#"{"v":true}"#, webSocketClients: 1)
        #expect(stateReply != nil)
    }

    @Test func keepsEverythingAfterARestart() {
        let (lantern, api) = makeAPI()
        _ = post(api, "/json/state", #"{"bri":77,"seg":[{"fx":2}]}"#)
        _ = post(api, "/json/state", #"{"psave":4,"n":"Saved"}"#)
        _ = post(api, "/json/cfg", #"{"id":{"name":"Kept"}}"#)
        let restored = DemoLantern(catalog: .bundled(), saved: lantern.save())
        #expect(DemoLantern.int(restored.state["bri"]) == 77)
        #expect(DemoLantern.int(segment(restored)["fx"]) == 2)
        #expect(restored.presets["4"] != nil)
        #expect(restored.name == "Kept")
    }

    @Test func previewIsDarkWhenOffAndFollowsColors() {
        let off = DemoPreview(isOn: false, brightness: 1, colors: [0xFF0000], effectName: "Solid", animation: .solid, speed: 0.5)
        #expect(ParolColors.dot(off, index: 0, count: 60, seconds: 0) == 0)
        let red = DemoPreview(isOn: true, brightness: 1, colors: [0xFF0000], effectName: "Solid", animation: .solid, speed: 0.5)
        #expect(ParolColors.dot(red, index: 0, count: 60, seconds: 0) == 0xFF0000)
    }

    @Test func animationFamiliesFromEffectNames() {
        #expect(DemoAnimation.forEffect(id: 0, name: "Solid") == .solid)
        #expect(DemoAnimation.forEffect(id: 1, name: "Blink") == .blink)
        #expect(DemoAnimation.forEffect(id: 2, name: "Breathe") == .breathe)
        #expect(DemoAnimation.forEffect(id: 66, name: "Fire 2012") == .fire)
        #expect(DemoAnimation.forEffect(id: 17, name: "Twinkle") == .twinkle)
        #expect(DemoAnimation.forEffect(id: 28, name: "Chase") == .chase)
    }
}
