import SwiftUI

struct DeviceEditView: View {
    @Environment(\.managedObjectContext) private var viewContext

    @StateObject private var viewModel: DeviceEditViewModel
    @ObservedObject private var device: DeviceWithState

    init(device: DeviceWithState) {
        let context = device.device.managedObjectContext ?? PersistenceController.shared.container.viewContext
        _viewModel = StateObject(wrappedValue: DeviceEditViewModel(device: device, context: context))

        self.device = device
    }

    // MARK: - body

    var body: some View {
        ScrollView {
            VStack(spacing: 10) {
                Card {
                    DeviceInfoTwoRows(device: device)
                }
                .listRowInsets(EdgeInsets(top: 4, leading: 8, bottom: 4, trailing: 8))

                if device.isDirect {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Moved to a new place? Connect the Parol to the WiFi there.")
                            .font(.callout)
                        NavigationLink("Connect to a new WiFi") { homeWifi }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }

                VStack(alignment: .leading) {
                    Text("Lantern Name")
                    TextField("Lantern Name", text: $viewModel.lanternName)
                        .submitLabel(.done)
                        .textInputAutocapitalization(.words)
                        .textFieldStyle(RoundedBorderTextFieldStyle())
                    Text(viewModel.renameHint)
                        .font(.caption)
                        .foregroundStyle(
                            viewModel.renameStatus == .empty || viewModel.renameStatus == .tooLong ? .red : .secondary
                        )
                }

                Toggle("Hide this Device", isOn: $viewModel.hideDevice)
                    .padding(.trailing, 2)
                    .padding(.bottom)

                HStack {
                    Text("Update Channel")
                    Spacer()
                    Picker("Update Channel", selection: $viewModel.branch) {
                        ForEach(Branch.allCases.filter { $0 != .unknown }) { branch in
                            Text(LocalizedStringKey(branch.nameKey))
                                .tag(branch)
                                .padding()
                        }
                    }
                    .pickerStyle(.segmented)
                    .fixedSize()
                }
                .padding(.bottom)

                if device.stateInfo != nil {
                    Card {
                        if (device.availableUpdateVersion ?? "").isEmpty {
                            DeviceNoUpdateAvailable(
                                device: device,
                                isCheckingForUpdates: viewModel.isCheckingForUpdates
                            ) {
                                await viewModel.checkForUpdate()
                            }
                        } else {
                            DeviceUpdateAvailable(device: device)
                        }
                    }
                    .animation(.default, value: device.availableUpdateVersion)
                    .animation(.default, value: viewModel.isCheckingForUpdates)
                }

                NavigationLink {
                    TimezonePickerView(address: device.address)
                } label: {
                    Label("Set Device Time Zone", systemImage: "globe")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
                .padding(.top)

                NavigationLink {
                    homeWifi
                } label: {
                    Label("Home WiFi", systemImage: "house")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)

                NavigationLink {
                    LanternWifiView(address: device.address, mac: device.device.macAddress)
                } label: {
                    Label("Parol WiFi", systemImage: "wifi")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)

                NavigationLink {
                    PresetPacksView(device: device)
                } label: {
                    Label("Presets & Playlists", systemImage: "sparkles")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
                .padding(.bottom)

                Text("Mac Address: \(device.device.macAddress ?? "Unknown")")
                    .font(.caption)
                    .frame(maxWidth: .infinity, alignment: .leading)

                Spacer()
            }
            .padding()
            .padding(.bottom, 100)
        }
        .navigationTitle("Edit Device")
        .navigationBarTitleDisplayMode(.large)
    }

    private var homeWifi: some View {
        HomeWifiView(
            address: device.address, firmwareVersion: device.stateInfo?.info.version, direct: device.isDirect
        )
    }
}

// MARK: - Device No Update Available

struct DeviceNoUpdateAvailable: View {

    @ObservedObject var device: DeviceWithState
    let isCheckingForUpdates: Bool
    let onCheckForUpdate: () async -> Void

    var body: some View {
        Text("Your device is up to date")
        Text(
            "Version \(device.stateInfo?.info.version ?? String(localized: "unknown_version"))"
        )
        HStack {
            Button(
                action: {
                    Task {
                        await onCheckForUpdate()
                    }
                },
                label: {
                    Text(isCheckingForUpdates ? "Checking for Updates" : "Check for Update")
                }
            )
            .buttonStyle(.bordered)
            .padding(.trailing)
            .disabled(isCheckingForUpdates)
            ProgressView()
                .opacity(isCheckingForUpdates ? 1 : 0)
        }
    }
}

// MARK: - Device Update Available

struct DeviceUpdateAvailable: View {

    @ObservedObject var device: DeviceWithState

    private let unknownVersion = String(localized: "unknown_version")

    var body: some View {
        HStack {
            Image(systemName: getUpdateIconName())
                .resizable()
                .aspectRatio(contentMode: .fill)
                .frame(width: 30.0, height: 30.0)
                .padding(.trailing)
            VStack(alignment: .leading) {
                Text("Update Available")
                Text("From \(device.stateInfo?.info.version ?? unknownVersion) to \(device.availableUpdateVersion ?? unknownVersion)")
                NavigationLink {
                    DeviceUpdateDetails(device: device)
                } label: {
                    Text("See Update")
                }
            }
        }
        .buttonStyle(.borderedProminent)
    }

    private func getUpdateIconName() -> String {
        if #available(iOS 17.0, *) {
            return "arrow.down.circle.dotted"
        } else {
            return "arrow.down.circle"
        }
    }
}

#Preview {
    NavigationStack {
        DeviceEditView(device: PreviewData.onlineDevice)
    }
}
