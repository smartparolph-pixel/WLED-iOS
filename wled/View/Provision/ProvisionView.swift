import SwiftUI

struct ProvisionView: View {
    @Environment(\.dismiss) private var dismiss
    @StateObject private var viewModel = ProvisionViewModel()
    @State private var showPassword = false

    var body: some View {
        NavigationView {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    switch viewModel.step {
                    case .form(let ssidError, let errorMessage):
                        form(ssidError: ssidError, errorMessage: errorMessage)
                    case .working(let progress):
                        working(progress)
                    case .success(let deviceName, let presets, let lanternWifi):
                        success(deviceName, presets: presets, lanternWifi: lanternWifi)
                    }
                }
                .padding()
            }
            .animation(.easeInOut, value: viewModel.step)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel", systemImage: "xmark") {
                        viewModel.cancel()
                        dismiss()
                    }
                }
                if viewModel.step.isForm {
                    ToolbarItem(placement: .primaryAction) {
                        Button("Start", systemImage: "checkmark") { viewModel.start() }
                    }
                }
            }
            .navigationTitle("Set Up a New Parol")
            .navigationBarTitleDisplayMode(.inline)
        }
        .presentationDetents([.medium, .large])
        .interactiveDismissDisabled(!viewModel.step.isForm)
    }

    @ViewBuilder
    private func form(ssidError: String, errorMessage: String) -> some View {
        Text("Power on your device, then enter the WiFi network it should join. Your phone will ask permission to connect to the device's setup network.")
            .font(.callout)
        if !errorMessage.isEmpty {
            Text(errorMessage).foregroundStyle(.red).font(.callout)
        }
        VStack(alignment: .leading, spacing: 4) {
            TextField("Lantern name", text: $viewModel.deviceName)
                .textInputAutocapitalization(.words)
                .textFieldStyle(.roundedBorder)
            Text("Shown on every phone that uses this lantern.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        TextField("Home WiFi name", text: $viewModel.homeSsid)
            .textInputAutocapitalization(.never)
            .autocorrectionDisabled()
            .textFieldStyle(.roundedBorder)
        if !ssidError.isEmpty {
            Text(ssidError).foregroundStyle(.red).font(.caption.bold())
        }
        Group {
            if showPassword {
                TextField("Home WiFi password", text: $viewModel.homePassword)
            } else {
                SecureField("Home WiFi password", text: $viewModel.homePassword)
            }
        }
        .textInputAutocapitalization(.never)
        .autocorrectionDisabled()
        .textFieldStyle(.roundedBorder)
        .submitLabel(.go)
        .onSubmit { viewModel.start() }
        Toggle("Show password", isOn: $showPassword)
        setupNetworkOptions
    }

    /// Name and password of the device's own setup network. Only needed for devices flashed with a
    /// custom access point (e.g. a product name instead of WLED-AP).
    private var setupNetworkOptions: some View {
        DisclosureGroup("Setup network options") {
            VStack(alignment: .leading, spacing: 8) {
                Text("Only change these if your device's setup network is not called WLED-AP, for example on products with their own name.")
                    .font(.caption)
                let saved = viewModel.savedLanternWifis
                if !saved.isEmpty {
                    Text("Setting up a Parol again? Use its own WiFi:")
                        .font(.caption)
                    ForEach(saved, id: \.self) { choice in
                        Button {
                            viewModel.use(choice.wifi)
                        } label: {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(choice.lanternName ?? choice.wifi.ssid)
                                if choice.lanternName != nil {
                                    Text(choice.wifi.ssid).font(.caption).foregroundStyle(.secondary)
                                }
                            }
                        }
                    }
                }
                TextField("Setup network name starts with", text: $viewModel.apSsidPrefix)
                Group {
                    if showPassword {
                        TextField("Setup network password (empty if open)", text: $viewModel.apPassword)
                    } else {
                        SecureField("Setup network password (empty if open)", text: $viewModel.apPassword)
                    }
                }
            }
            .textInputAutocapitalization(.never)
            .autocorrectionDisabled()
            .textFieldStyle(.roundedBorder)
            .padding(.top, 8)
        }
    }

    private func working(_ progress: ProvisioningProgress) -> some View {
        VStack(spacing: 12) {
            ProgressView().controlSize(.large).padding()
            Text(label(for: progress))
        }
        .frame(maxWidth: .infinity)
    }

    private func success(_ name: String, presets: PackSetupResult?, lanternWifi: LanternWifiCredentials?) -> some View {
        VStack(spacing: 12) {
            Image(systemName: "checkmark.seal")
                .font(.system(size: 50))
                .foregroundStyle(.green)
                .padding()
            Text("\(name) was added")
            if let presets {
                Text(presets.setupMessage)
                    .multilineTextAlignment(.center)
            } else {
                HStack(spacing: 8) {
                    ProgressView()
                    Text("Preparing playlists…")
                }
            }
            if let lanternWifi {
                LanternWifiCard(credentials: lanternWifi)
            }
            Text("Tip: protect your device by setting a settings PIN and enabling the OTA lock under Config → Security & Updates.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
            Button("Done") { dismiss() }.buttonStyle(.borderedProminent)
        }
        .frame(maxWidth: .infinity)
    }

    private func label(for progress: ProvisioningProgress) -> LocalizedStringKey {
        switch progress {
        case .joiningSetupNetwork: return "Connecting to the device…"
        case .sendingCredentials: return "Sending WiFi details…"
        case .rebootingDevice: return "Restarting the device…"
        case .waitingForDevice: return "Looking for the device on your WiFi…"
        }
    }
}

#Preview {
    ProvisionView()
}
