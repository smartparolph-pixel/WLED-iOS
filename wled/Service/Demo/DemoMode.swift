import CoreData
import Foundation
import OSLog

/// Demo Mode: a simulated Parol lantern inside the app, for App Store reviewers and anyone without a lantern
/// yet. Turning it on starts the `DemoLanternServer` on this iPhone and adds "Demo Parol" to the lantern list;
/// every screen then works with it as with a real lantern. Turning it off removes it.
///
/// The demo lantern's settings, presets and schedules are kept between launches in Application Support.
@MainActor
final class DemoMode: ObservableObject {
    static let shared = DemoMode()

    /// A fixed port, so the saved address stays valid between launches.
    static let port: UInt16 = 47_823
    static let address = "\(DemoLanternServer.loopback):\(port)"

    static func isDemo(_ device: Device) -> Bool { device.macAddress == DemoLantern.mac }

    /// True while the demo lantern is running and in the list.
    @Published private(set) var isOn = false
    @Published private(set) var isBusy = false
    /// What the demo lantern shows, for the parol drawn on its screen.
    @Published private(set) var preview: DemoPreview

    private let logger = Logger(subsystem: Bundle.main.bundleIdentifier ?? "com.sinagtechlabs.sinag", category: "DemoMode")
    private let persistence: PersistenceController
    private var server: DemoLanternServer?

    private nonisolated static var saveURL: URL? {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first?
            .appendingPathComponent("demo-lantern.json")
    }

    init(persistence: PersistenceController = .shared) {
        self.persistence = persistence
        let saved = Self.saveURL.flatMap { try? Data(contentsOf: $0) }
        preview = DemoLantern(catalog: .empty, saved: saved).preview
    }

    /// At app start: keeps the demo lantern answering if it was left on.
    func resumeIfOn() {
        guard !isOn, demoDevice() != nil else { return }
        isOn = startServer()
    }

    /// Starts the demo lantern and adds it to the list. - Returns: false if it couldn't start.
    @discardableResult
    func turnOn() async -> Bool {
        guard !isBusy else { return false }
        isBusy = true
        defer { isBusy = false }
        guard startServer() else { return false }
        isOn = true
        // The listener needs a moment before its first connection.
        for attempt in 0..<5 {
            do {
                _ = try await DeviceFirstContactService(persistenceController: persistence)
                    .fetchAndUpsertDevice(rawAddress: Self.address)
                return true
            } catch {
                logger.debug("Demo lantern not ready (attempt \(attempt)): \(error.localizedDescription)")
                try? await Task.sleep(nanoseconds: 300_000_000)
            }
        }
        return false
    }

    /// Removes the demo lantern from the list and stops it. Its settings stay saved for next time.
    func turnOff() {
        if let device = demoDevice() {
            let context = persistence.container.viewContext
            context.delete(device)
            try? context.save()
        }
        server?.stop()
        server = nil
        isOn = false
    }

    private func startServer() -> Bool {
        if let server { return server.start(port: Self.port) }
        let saved = Self.saveURL.flatMap { try? Data(contentsOf: $0) }
        let lantern = DemoLantern(catalog: .bundled(), saved: saved)
        let server = DemoLanternServer(api: DemoLanternAPI(lantern: lantern)) { preview, data in
            Self.write(data)
            Task { @MainActor in DemoMode.shared.preview = preview }
        }
        guard server.start(port: Self.port) else { return false }
        self.server = server
        preview = server.current().0
        return true
    }

    private func demoDevice() -> Device? {
        let request = Device.fetchRequest()
        request.predicate = NSPredicate(format: "macAddress == %@", DemoLantern.mac)
        request.fetchLimit = 1
        return try? persistence.container.viewContext.fetch(request).first
    }

    private nonisolated static func write(_ data: Data) {
        guard let url = saveURL else { return }
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? data.write(to: url, options: .atomic)
    }
}
