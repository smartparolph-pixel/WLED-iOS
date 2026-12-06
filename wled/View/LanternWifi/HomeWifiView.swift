import SwiftUI

/// "Home WiFi" in the lantern's settings: the WiFis it joins by itself, and adding one (e.g. before or after
/// moving it). See `HomeWifis`.
@MainActor
final class HomeWifiViewModel: ObservableObject {
    @Published private(set) var loading = true
    /// The lantern's settings were read, so a WiFi can be saved.
    @Published private(set) var readable = false
    /// The WiFis the lantern remembers, in its order.
    @Published private(set) var saved: [String] = []
    @Published var ssid = ""
    @Published var password = ""
    /// The place to overwrite when all of them hold other WiFis.
    @Published var replaceIndex: Int?
    @Published private(set) var saving = false
    @Published private(set) var needsPin = false
    @Published var pin = ""
    @Published private(set) var error: String?
    /// The WiFi just saved; the screen then only shows what happens next.
    @Published private(set) var savedSsid: String?
    /// The lantern was restarted to join `savedSsid` (it was on its own WiFi).
    @Published private(set) var restarted = false

    /// The lantern keeps several WiFis (WLED 0.15 and later).
    let several: Bool
    private let address: String?
    private let direct: Bool
    private var cfg: [String: Any]?
    private let session: URLSession = {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 10
        return URLSession(configuration: configuration)
    }()

    init(address: String?, firmwareVersion: String?, direct: Bool) {
        self.address = address
        self.direct = direct
        several = HomeWifis.supportsSeveral(firmwareVersion)
    }

    /// All places hold other WiFis, so one must be picked to make room for `ssid`.
    var mustReplace: Bool {
        let name = ssid.trimmingCharacters(in: .whitespaces)
        return several && saved.count >= HomeWifis.max && !name.isEmpty && !saved.contains(name)
    }

    func load() async {
        loading = true
        error = nil
        cfg = nil
        if let url = url("/json/cfg"),
           let result = try? await session.data(from: url),
           (result.1 as? HTTPURLResponse)?.statusCode == 200 {
            cfg = (try? JSONSerialization.jsonObject(with: result.0)) as? [String: Any]
        }
        readable = cfg != nil
        saved = cfg.map(HomeWifis.saved) ?? []
        if cfg == nil {
            error = String(localized: "Couldn't reach the Parol. Check that it's online and try again.")
        }
        loading = false
    }

    /// Saves the WiFi. A lantern on its own WiFi is restarted so it joins it right away; one on a home WiFi
    /// keeps it and uses the new one when it can't find its own.
    func save() async {
        let name = ssid.trimmingCharacters(in: .whitespaces)
        guard let cfg, !saving, !name.isEmpty, let url = url("/json/cfg") else { return }
        guard let index = HomeWifis.slot(for: name, in: cfg, several: several)?.index ?? replaceIndex else {
            error = String(localized: "Choose the WiFi to replace.")
            return
        }
        var payload: [String: Any] = [
            "nw": ["ins": HomeWifis.ins(cfg, index: index, ssid: name, password: password, several: several)]
        ]
        if !pin.isEmpty { payload["pin"] = pin }
        saving = true
        error = nil
        defer { saving = false }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try? JSONSerialization.data(withJSONObject: payload)
        guard let result = try? await session.data(for: request),
              let code = (result.1 as? HTTPURLResponse)?.statusCode else {
            error = String(localized: "Couldn't reach the Parol. Check that it's online and try again.")
            return
        }
        switch code {
        case 200..<300:
            if direct { await restart() }
            needsPin = false
            restarted = direct
            savedSsid = name
        case 401:
            needsPin = true
            error = String(localized: "This Parol has a settings PIN. Enter it and try again.")
        default:
            error = String(localized: "The Parol didn't accept the change. Try again.")
        }
    }

    /// The lantern often resets before it finishes answering, so no answer is fine.
    private func restart() async {
        try? await Task.sleep(for: ProvisioningDefaults.configWriteGrace)
        guard let url = url("/json/state") else { return }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = ProvisioningPayloads.rebootJSON
        _ = try? await session.data(for: request)
    }

    private func url(_ path: String) -> URL? {
        guard let address, !address.isEmpty else { return nil }
        return URL(string: "http://\(address)\(path)")
    }
}

struct HomeWifiView: View {
    @StateObject private var viewModel: HomeWifiViewModel

    init(address: String?, firmwareVersion: String?, direct: Bool) {
        _viewModel = StateObject(
            wrappedValue: HomeWifiViewModel(address: address, firmwareVersion: firmwareVersion, direct: direct)
        )
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                if viewModel.loading {
                    ProgressView().frame(maxWidth: .infinity).padding()
                } else if let ssid = viewModel.savedSsid {
                    if viewModel.restarted {
                        Text("Saved. The Parol is restarting to join “\(ssid)”. Connect this phone to “\(ssid)” too; the Parol shows up in the list in about a minute.")
                    } else {
                        Text("Saved. When the Parol can't find its WiFi, it joins “\(ssid)” by itself.")
                    }
                } else {
                    form
                }
            }
            .padding()
        }
        .navigationTitle("Home WiFi")
        .task { await viewModel.load() }
    }

    @ViewBuilder
    private var form: some View {
        if viewModel.readable {
            Text(viewModel.several
                 ? "This Parol remembers up to 3 home WiFis and joins the one in range by itself."
                 : "This Parol remembers one home WiFi. A new one replaces it.")
            if viewModel.saved.isEmpty {
                Text("No home WiFi saved yet.")
            } else {
                Text("Remembers: \(viewModel.saved.joined(separator: ", "))")
            }
            TextField("Home WiFi name", text: $viewModel.ssid)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .textFieldStyle(.roundedBorder)
            SecureField("Home WiFi password", text: $viewModel.password)
                .textFieldStyle(.roundedBorder)
            if viewModel.mustReplace {
                Text("All 3 places are used. Choose the WiFi to replace:")
                ForEach(Array(viewModel.saved.enumerated()), id: \.offset) { index, name in
                    Button {
                        viewModel.replaceIndex = index
                    } label: {
                        Label(name, systemImage: viewModel.replaceIndex == index ? "largecircle.fill.circle" : "circle")
                    }
                }
            }
            if viewModel.needsPin {
                SecureField("Settings PIN", text: $viewModel.pin)
                    .keyboardType(.numberPad)
                    .textFieldStyle(.roundedBorder)
            }
        }
        if let error = viewModel.error {
            Text(error).foregroundStyle(.red).font(.callout)
        }
        if viewModel.readable {
            Button("Save") { Task { await viewModel.save() } }
                .buttonStyle(.borderedProminent)
                .disabled(viewModel.saving || viewModel.ssid.trimmingCharacters(in: .whitespaces).isEmpty)
        } else {
            Button("Try Again") { Task { await viewModel.load() } }
        }
    }
}
