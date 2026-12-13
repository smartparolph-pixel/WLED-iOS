import Foundation

/// WLED's HTTP and WebSocket API for the `DemoLantern`: the routes the app and WLED's own control page use.
/// No networking here, so it can be unit tested; `DemoLanternServer` does the sockets.
final class DemoLanternAPI {
    struct Response {
        var status: Int
        var contentType: String
        var body: Data

        static func json(_ text: String, status: Int = 200) -> Response {
            Response(status: status, contentType: "application/json", body: Data(text.utf8))
        }

        static func json(_ object: Any, status: Int = 200) -> Response {
            let data = (try? JSONSerialization.data(withJSONObject: object)) ?? Data("{}".utf8)
            return Response(status: status, contentType: "application/json", body: data)
        }

        static func text(_ text: String, status: Int = 200) -> Response {
            Response(status: status, contentType: "text/plain; charset=utf-8", body: Data(text.utf8))
        }

        static func html(_ text: String, status: Int = 200) -> Response {
            Response(status: status, contentType: "text/html; charset=utf-8", body: Data(text.utf8))
        }
    }

    let lantern: DemoLantern
    private let files: (String) -> Data?

    /// - Parameter files: Reads a bundled control page file by its served name (e.g. "index.js").
    init(lantern: DemoLantern, files: @escaping (String) -> Data? = DemoLanternAPI.bundledFile) {
        self.lantern = lantern
        self.files = files
    }

    /// WLED's control page, bundled as `DemoLantern-<name>`.
    static func bundledFile(_ name: String) -> Data? {
        let base = (name as NSString).deletingPathExtension
        let ext = (name as NSString).pathExtension
        guard let url = Bundle.main.url(forResource: "DemoLantern-\(base)", withExtension: ext) else { return nil }
        return try? Data(contentsOf: url)
    }

    /// The message WLED sends to WebSocket clients: `{"state": …, "info": …}`.
    func stateAndInfo(webSocketClients: Int) -> Data {
        let object: [String: Any] = ["state": lantern.state, "info": lantern.info(webSocketClients: webSocketClients)]
        return (try? JSONSerialization.data(withJSONObject: object)) ?? Data()
    }

    /// - Returns: The response, and whether the lantern changed (to tell WebSocket clients and save).
    func handle(method: String, target: String, body: Data, contentType: String?, webSocketClients: Int) -> (Response, Bool) {
        let path = String(target.split(separator: "?", maxSplits: 1).first ?? "")
        let query = target.contains("?") ? String(target.split(separator: "?", maxSplits: 1).last ?? "") : ""
        switch method {
        case "GET", "HEAD":
            return (get(path: path, query: query, webSocketClients: webSocketClients), false)
        case "POST":
            return post(path: path, body: body, contentType: contentType, webSocketClients: webSocketClients)
        default:
            return (.text("Method not allowed", status: 405), false)
        }
    }

    /// A WebSocket text message: a state change, answered by the state when it asks with `"v": true`.
    /// - Returns: The reply for this client (or nil), and whether the lantern changed.
    func handleSocketMessage(_ text: String, webSocketClients: Int) -> (Data?, Bool) {
        guard let body = Self.object(Data(text.utf8)) else { return (nil, false) }
        let changed = lantern.applyState(body)
        let wantsState = DemoLantern.bool(body["v"]) == true && !changed
        return (wantsState ? stateAndInfo(webSocketClients: webSocketClients) : nil, changed)
    }

    private func get(path: String, query: String, webSocketClients: Int) -> Response {
        if let file = staticFile(path) { return file }
        switch path {
        case "/json", "/json/si", "/json/state", "/json/info":
            return .json(json(for: path, webSocketClients: webSocketClients))
        case "/json/eff", "/json/effects":
            return .json(lantern.catalog.effects)
        case "/json/fxdata":
            return .json(lantern.catalog.effectData)
        case "/json/pal", "/json/palettes":
            return .json(lantern.catalog.palettes)
        case "/json/palx":
            return .json(#"{"m":0,"p":{}}"#)
        case "/json/nodes":
            return .json(#"{"nodes":[]}"#)
        case "/json/net":
            return .json(#"{"networks":[]}"#)
        case "/json/cfg", "/cfg.json":
            return .json(lantern.config)
        case "/presets.json":
            return .json(lantern.presets)
        case "/edit" where query.contains("version-info.json"):
            // WLED asks once to report the upgrade to usage.wled.me: never in the demo.
            return .json(#"{"version":"\#(DemoLantern.version)","neverAsk":true}"#)
        case "/win", "/reset":
            return .text("")
        default:
            let notInDemo = ["/settings", "/edit", "/update", "/liveview", "/pixart", "/cpal"]
            return notInDemo.contains { path.hasPrefix($0) } ? .html(Self.page(Self.notInDemoMessage)) : .text("Not found", status: 404)
        }
    }

    private func staticFile(_ path: String) -> Response? {
        switch path {
        case "/", "/index.htm", "/index.html":
            return files("index.htm").map { Response(status: 200, contentType: "text/html; charset=utf-8", body: $0) }
        case "/index.css", "/skin.css":
            return Response(status: 200, contentType: "text/css", body: files(String(path.dropFirst())) ?? Data())
        case "/index.js", "/iro.js", "/rangetouch.js":
            return files(String(path.dropFirst())).map { Response(status: 200, contentType: "application/javascript", body: $0) }
        default:
            return nil
        }
    }

    private func post(path: String, body: Data, contentType: String?, webSocketClients: Int) -> (Response, Bool) {
        switch path {
        case "/json", "/json/state", "/json/si":
            guard let request = Self.object(body) else { return (.json(#"{"error":9}"#, status: 400), false) }
            let changed = lantern.applyState(request)
            let answer = DemoLantern.bool(request["v"]) == true ? json(for: path, webSocketClients: webSocketClients) : Self.success
            return (.json(answer), changed)
        case "/json/cfg":
            guard let request = Self.object(body) else { return (.json(#"{"error":9}"#, status: 400), false) }
            lantern.mergeConfig(request)
            return (.json(Self.success), true)
        case "/upload":
            guard let file = Self.firstFile(body, contentType: contentType),
                  lantern.upload(fileName: file.0, content: file.1) else {
                return (.text("Not saved", status: 400), false)
            }
            return (.text("File Uploaded!"), true)
        case "/update":
            // Firmware updates: the demo lantern pretends to install and keeps its version.
            return (.html(Self.page(Self.updateMessage)), false)
        default:
            return (.text("Not found", status: 404), false)
        }
    }

    private func json(for path: String, webSocketClients: Int) -> String {
        var object: [String: Any]
        switch path {
        case "/json/state": object = lantern.state
        case "/json/info": object = lantern.info(webSocketClients: webSocketClients)
        default:
            object = ["state": lantern.state, "info": lantern.info(webSocketClients: webSocketClients)]
            if path == "/json" {
                object["effects"] = lantern.catalog.effects
                object["palettes"] = lantern.catalog.palettes
            }
        }
        let data = (try? JSONSerialization.data(withJSONObject: object)) ?? Data()
        return String(bytes: data, encoding: .utf8) ?? ""
    }

    private static let success = #"{"success":true}"#
    private static let notInDemoMessage = "This lantern setting isn't available in Demo Mode."
    private static let updateMessage = "Demo Mode: the update was simulated. The demo lantern keeps its version."

    private static func page(_ message: String) -> String {
        """
        <!DOCTYPE html><html><head><meta name="viewport" content="width=device-width,initial-scale=1">\
        <style>body{font-family:-apple-system,sans-serif;background:#0E1B3D;color:#F5F7FB;display:flex;\
        align-items:center;justify-content:center;min-height:90vh;text-align:center;padding:24px}</style>\
        </head><body><p>\(message)</p></body></html>
        """
    }

    private static func object(_ data: Data) -> [String: Any]? {
        try? JSONSerialization.jsonObject(with: data) as? [String: Any]
    }

    /// Just enough multipart/form-data parsing for WLED's `/upload`: the first file part's name and content.
    static func firstFile(_ body: Data, contentType: String?) -> (String, Data)? {
        guard let boundary = contentType?.components(separatedBy: "boundary=").dropFirst().first?
            .trimmingCharacters(in: CharacterSet(charactersIn: "\"")), !boundary.isEmpty,
              let start = body.range(of: Data("--\(boundary)".utf8)),
              let headersEnd = body.range(of: Data("\r\n\r\n".utf8), in: start.upperBound..<body.endIndex),
              let end = body.range(of: Data("\r\n--\(boundary)".utf8), in: headersEnd.upperBound..<body.endIndex)
        else { return nil }
        let headers = String(bytes: body[start.upperBound..<headersEnd.lowerBound], encoding: .utf8) ?? ""
        guard let nameStart = headers.range(of: "filename=\"") else { return nil }
        let name = headers[nameStart.upperBound...].prefix { $0 != "\"" }
        return (String(name), Data(body[headersEnd.upperBound..<end.lowerBound]))
    }
}
