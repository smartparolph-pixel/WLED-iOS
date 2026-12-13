import CryptoKit
import Foundation
import Network
import OSLog

/// Serves the `DemoLanternAPI` on this iPhone only (127.0.0.1), over plain HTTP and WebSocket like a real
/// lantern. The app then talks to the demo lantern exactly as to a real one: no other code needs to know.
///
/// Everything, including the `DemoLantern`, runs on one serial queue.
final class DemoLanternServer: @unchecked Sendable {
    static let loopback = "127.0.0.1"

    private let queue = DispatchQueue(label: "DemoLanternServer")
    private let logger = Logger(subsystem: Bundle.main.bundleIdentifier ?? "com.sinagtechlabs.sinag", category: "DemoLanternServer")
    private let api: DemoLanternAPI
    /// Called on the server's queue after every change, with what to show and what to save.
    private let onChange: @Sendable (DemoPreview, Data) -> Void
    private var listener: NWListener?
    private var sockets: [ObjectIdentifier: NWConnection] = [:]

    private static let maxRequestBytes = 512 * 1024
    private static let websocketGUID = "258EAFA5-E914-47DA-95CA-C5AB0DC85B11"

    init(api: DemoLanternAPI, onChange: @escaping @Sendable (DemoPreview, Data) -> Void) {
        self.api = api
        self.onChange = onChange
    }

    /// What the lantern shows and what to save, read on the server's queue.
    func current() -> (DemoPreview, Data) {
        queue.sync { (api.lantern.preview, api.lantern.save()) }
    }

    /// Starts listening. - Returns: false if the port can't be used.
    func start(port: UInt16) -> Bool {
        queue.sync {
            if listener != nil { return true }
            guard let nwPort = NWEndpoint.Port(rawValue: port) else { return false }
            let parameters = NWParameters.tcp
            parameters.requiredLocalEndpoint = .hostPort(host: NWEndpoint.Host(Self.loopback), port: nwPort)
            parameters.acceptLocalOnly = true
            parameters.allowLocalEndpointReuse = true
            do {
                let listener = try NWListener(using: parameters)
                listener.newConnectionHandler = { [weak self] connection in self?.accept(connection) }
                listener.stateUpdateHandler = { [weak self] state in
                    if case .failed(let error) = state {
                        self?.logger.error("Demo lantern stopped: \(error.localizedDescription)")
                        self?.stopOnQueue()
                    }
                }
                listener.start(queue: queue)
                self.listener = listener
                return true
            } catch {
                logger.error("Can't listen on \(port): \(error.localizedDescription)")
                return false
            }
        }
    }

    func stop() {
        queue.sync { stopOnQueue() }
    }

    private func stopOnQueue() {
        listener?.cancel()
        listener = nil
        sockets.values.forEach { $0.cancel() }
        sockets.removeAll()
    }

    // MARK: - HTTP

    private func accept(_ connection: NWConnection) {
        connection.start(queue: queue)
        receiveRequest(connection, buffer: Data())
    }

    private func receiveRequest(_ connection: NWConnection, buffer: Data) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 64 * 1024) { [weak self] data, _, isComplete, error in
            guard let self else { return }
            var buffer = buffer
            if let data { buffer.append(data) }
            if let request = HTTPRequest(buffer) {
                self.respond(to: request, on: connection)
            } else if isComplete || error != nil || buffer.count > Self.maxRequestBytes {
                connection.cancel()
            } else {
                self.receiveRequest(connection, buffer: buffer)
            }
        }
    }

    private func respond(to request: HTTPRequest, on connection: NWConnection) {
        if request.headers["upgrade"]?.lowercased() == "websocket" {
            upgrade(connection, request: request)
            return
        }
        let (response, changed) = api.handle(
            method: request.method,
            target: request.target,
            body: request.body,
            contentType: request.headers["content-type"],
            webSocketClients: sockets.count
        )
        var message = Data(
            """
            HTTP/1.1 \(response.status) \(response.status == 200 ? "OK" : "Error")\r
            Content-Type: \(response.contentType)\r
            Content-Length: \(response.body.count)\r
            Cache-Control: no-store\r
            Access-Control-Allow-Origin: *\r
            Connection: close\r
            \r

            """.utf8
        )
        if request.method != "HEAD" { message.append(response.body) }
        connection.send(content: message, completion: .contentProcessed { _ in connection.cancel() })
        if changed { notifyChange() }
    }

    private func notifyChange() {
        let message = api.stateAndInfo(webSocketClients: sockets.count)
        sockets.values.forEach { send(message, opcode: 0x1, on: $0) }
        onChange(api.lantern.preview, api.lantern.save())
    }

    // MARK: - WebSocket (RFC 6455), text messages only, which is all WLED uses

    private func upgrade(_ connection: NWConnection, request: HTTPRequest) {
        guard let key = request.headers["sec-websocket-key"] else {
            connection.cancel()
            return
        }
        let digest = Insecure.SHA1.hash(data: Data((key + Self.websocketGUID).utf8))
        let accept = Data(digest).base64EncodedString()
        let handshake = "HTTP/1.1 101 Switching Protocols\r\nUpgrade: websocket\r\nConnection: Upgrade\r\n" +
            "Sec-WebSocket-Accept: \(accept)\r\n\r\n"
        connection.send(content: Data(handshake.utf8), completion: .contentProcessed { _ in })
        let id = ObjectIdentifier(connection)
        sockets[id] = connection
        connection.stateUpdateHandler = { [weak self] state in
            switch state {
            case .failed, .cancelled: self?.sockets.removeValue(forKey: id)
            default: break
            }
        }
        send(api.stateAndInfo(webSocketClients: sockets.count), opcode: 0x1, on: connection)
        receiveFrames(connection, buffer: Data(), message: Data())
    }

    private func receiveFrames(_ connection: NWConnection, buffer: Data, message: Data) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 64 * 1024) { [weak self] data, _, isComplete, error in
            guard let self else { return }
            var buffer = buffer
            var message = message
            if let data { buffer.append(data) }
            while let parsed = WebSocketFrame.parse(buffer) {
                let (frame, used) = parsed
                buffer.removeFirst(used)
                switch frame.opcode {
                case 0x8:
                    self.close(connection)
                    return
                case 0x9:
                    self.send(frame.payload, opcode: 0xA, on: connection)
                case 0x0, 0x1:
                    message.append(frame.payload)
                    if frame.isFinal {
                        self.handleMessage(String(bytes: message, encoding: .utf8) ?? "", from: connection)
                        message.removeAll()
                    }
                default:
                    break
                }
            }
            if isComplete || error != nil || buffer.count > Self.maxRequestBytes {
                self.close(connection)
            } else {
                self.receiveFrames(connection, buffer: buffer, message: message)
            }
        }
    }

    private func handleMessage(_ text: String, from connection: NWConnection) {
        let (reply, changed) = api.handleSocketMessage(text, webSocketClients: sockets.count)
        if let reply { send(reply, opcode: 0x1, on: connection) }
        if changed { notifyChange() }
    }

    private func close(_ connection: NWConnection) {
        sockets.removeValue(forKey: ObjectIdentifier(connection))
        connection.cancel()
    }

    /// Sends one whole frame (servers never mask).
    private func send(_ payload: Data, opcode: UInt8, on connection: NWConnection) {
        var frame = Data([0x80 | opcode])
        switch payload.count {
        case ..<126:
            frame.append(UInt8(payload.count))
        case ...0xFFFF:
            frame.append(126)
            frame.append(UInt8(payload.count >> 8))
            frame.append(UInt8(payload.count & 0xFF))
        default:
            frame.append(127)
            for shift in stride(from: 56, through: 0, by: -8) { frame.append(UInt8((payload.count >> shift) & 0xFF)) }
        }
        frame.append(payload)
        connection.send(content: frame, completion: .contentProcessed { _ in })
    }
}

/// One complete HTTP request; nil while more bytes are needed.
struct HTTPRequest {
    let method: String
    let target: String
    /// Lower-case names.
    let headers: [String: String]
    let body: Data

    init?(_ buffer: Data) {
        guard let headerEnd = buffer.range(of: Data("\r\n\r\n".utf8)) else { return nil }
        let head = String(bytes: buffer[buffer.startIndex..<headerEnd.lowerBound], encoding: .utf8) ?? ""
        var lines = head.components(separatedBy: "\r\n")
        let requestLine = lines.removeFirst().split(separator: " ")
        guard requestLine.count >= 2 else { return nil }
        var headers: [String: String] = [:]
        for line in lines {
            guard let colon = line.firstIndex(of: ":") else { continue }
            let name = line[..<colon].trimmingCharacters(in: .whitespaces).lowercased()
            headers[name] = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
        }
        let length = Int(headers["content-length"] ?? "") ?? 0
        let bodyStart = headerEnd.upperBound
        guard buffer.endIndex - bodyStart >= length else { return nil }
        method = requestLine[0].uppercased()
        target = String(requestLine[1])
        self.headers = headers
        body = Data(buffer[bodyStart..<(bodyStart + length)])
    }
}

struct WebSocketFrame {
    let isFinal: Bool
    let opcode: UInt8
    let payload: Data

    /// A complete frame at the start of `buffer` and how many bytes it used; nil while more bytes are needed.
    static func parse(_ buffer: Data) -> (WebSocketFrame, Int)? {
        let bytes = [UInt8](buffer.prefix(14))
        guard bytes.count >= 2 else { return nil }
        var length = Int(bytes[1] & 0x7F)
        var offset = 2
        if length == 126 {
            guard bytes.count >= 4 else { return nil }
            length = Int(bytes[2]) << 8 | Int(bytes[3])
            offset = 4
        } else if length == 127 {
            guard bytes.count >= 10 else { return nil }
            length = (2..<10).reduce(0) { $0 << 8 | Int(bytes[$1]) }
            offset = 10
        }
        let masked = bytes[1] & 0x80 != 0
        let maskOffset = offset
        if masked { offset += 4 }
        guard length >= 0, buffer.count >= offset + length, bytes.count >= min(offset, 14) else { return nil }
        let start = buffer.startIndex + offset
        var payload = [UInt8](buffer[start..<(start + length)])
        if masked {
            let all = [UInt8](buffer.prefix(offset))
            let mask = Array(all[maskOffset..<maskOffset + 4])
            for index in payload.indices { payload[index] ^= mask[index % 4] }
        }
        return (WebSocketFrame(isFinal: bytes[0] & 0x80 != 0, opcode: bytes[0] & 0x0F, payload: Data(payload)), offset + length)
    }
}
