import SwiftUI
import CoreData

struct DeviceListView: View {

    // MARK: - Properties
    @StateObject private var viewModel: DeviceWebsocketListViewModel

    @Environment(\.horizontalSizeClass) var horizontalSizeClass
    @Environment(\.scenePhase) private var scenePhase
    @State private var selection: DeviceWithState?

    @State private var addDeviceButtonActive: Bool = false
    @State private var provisionDeviceActive: Bool = false
    @State private var showSettingsSheet: Bool = false
    @State private var columnVisibility = NavigationSplitViewVisibility.doubleColumn

    @AppStorage("lastSelectedDeviceMac") private var lastSelectedDeviceMac: String = ""

    /// The devices shown in the list, for the bottom shortcut bar.
    private var shortcutDevices: [DeviceWithState] {
        viewModel.onlineDevices + (viewModel.showOfflineDevices ? viewModel.offlineDevices : [])
    }

    private var hasHiddenDevices: Bool {
        viewModel.allDevicesWithState.contains { $0.device.isHidden }
    }

    // MARK: - init

    // Allow injecting a specific context (defaulting to shared for the actual app)
    init(
        context: NSManagedObjectContext = PersistenceController.shared.container.viewContext,
        clientFactory: ((Device) -> WebsocketClient)? = nil
    ) {
        let viewModel = DeviceWebsocketListViewModel(context: context)
        if let clientFactory = clientFactory {
            viewModel.makeClient = clientFactory
        }
        _viewModel = StateObject(wrappedValue: viewModel)
    }

    // MARK: - Body

    var body: some View {
        NavigationSplitView(columnVisibility: $columnVisibility) {
            list
                .safeAreaInset(edge: .bottom) {
                    DeviceShortcutBar(devices: shortcutDevices)
                }
                .toolbar { toolbar }
                .sheet(isPresented: $addDeviceButtonActive) {
                    DeviceAddView()
                }
                .sheet(isPresented: $provisionDeviceActive) {
                    ProvisionView()
                }
                .sheet(isPresented: $showSettingsSheet) {
                    Settings(
                        showHiddenDevices: $viewModel.showHiddenDevices,
                        showOfflineDevices: $viewModel.showOfflineDevices
                    )
                }
                .navigationBarTitleDisplayMode(.inline)
        } detail: {
            detailView
        }
        .navigationSplitViewStyle(.balanced)
        .onAppear(perform: appearAction)
        .onChange(of: scenePhase) { newPhase in
            switch newPhase {
            case .active:
                viewModel.onResume()
            case .background:
                viewModel.onPause()
            case .inactive:
                break // Don't disconnect during transient gestures (app switcher, notifications)
            @unknown default:
                break
            }
        }
        .onChange(of: viewModel.allDevicesWithState) { devices in
            restoreLastSelection(from: devices)
        }
        .onChange(of: selection) { newSelection in
            if let mac = newSelection?.device.macAddress {
                lastSelectedDeviceMac = mac
            }
        }
        // Listen for layout changes (e.g. iPad rotation or window resizing)
        // If the user expands the window, we want to fill the empty space immediately.
        .onChange(of: horizontalSizeClass) { newSizeClass in
            print(
                "changed horizontalSizeClass, \(horizontalSizeClass, default: "unknown") -> \(newSizeClass, default: "unknown")"
            )
            // newSizeClass needs to be passed because the actual sizeClass is
            // not changed just yet.
            restoreLastSelection(
                from: viewModel.allDevicesWithState,
                currentSizeClass: newSizeClass
            )
        }
    }

    var list: some View {
        ZStack {
            List(selection: $selection) {
                if viewModel.localNetworkDenied {
                    Section {
                        LocalNetworkWarningView(
                            onOpenSettings: viewModel.openSettings
                        )
                        .listRowBackground(Color.clear)
                        .listRowInsets(EdgeInsets())
                        .listRowSeparator(.hidden)
                    }
                }

                if !viewModel.onlineDevices.isEmpty {
                    deviceRows(for: viewModel.onlineDevices)
                }

                // Offline Devices
                if !viewModel.offlineDevices.isEmpty && viewModel.showOfflineDevices {
                    Section(header: Text("Offline Devices")) {
                        deviceRows(for: viewModel.offlineDevices)
                    }
                }

                // A Parol set up on another phone and missing here: what to check.
                if !viewModel.onlineDevices.isEmpty || !viewModel.offlineDevices.isEmpty {
                    CantSeeParolButton()
                        .frame(maxWidth: .infinity)
                        .padding(.top, 16)
                        .listRowBackground(Color.clear)
                        .listRowSeparator(.hidden)
                }

                // Keep "Try Demo Mode" reachable once real lanterns fill the list (the empty view
                // that also offers it is gone by then). Hidden while Demo Mode is on.
                if !viewModel.onlineDevices.isEmpty || !viewModel.offlineDevices.isEmpty {
                    DemoModeOffer(hint: "No lantern nearby? Try a simulated Parol.")
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 24)
                        .listRowBackground(Color.clear)
                        .listRowSeparator(.hidden)
                }
            }
            .listStyle(.plain)
            .refreshable(action: refreshList)
            .animation(.default, value: viewModel.localNetworkDenied)

            if viewModel.onlineDevices.isEmpty && viewModel.offlineDevices.isEmpty && !viewModel.localNetworkDenied {
                EmptyDeviceListView(
                    addDeviceButtonActive: $addDeviceButtonActive,
                    showHiddenDevices: $viewModel.showHiddenDevices,
                    hasHiddenDevices: hasHiddenDevices
                )
                .transition(.opacity)
            }
        }
        .animation(.default, value: viewModel.onlineDevices)
        .animation(.default, value: viewModel.offlineDevices)
        .animation(.easeInOut, value: viewModel.showHiddenDevices)
        .navigationTitle("Device List")
    }
        
    @ViewBuilder
    private func deviceRows(for devices: [DeviceWithState]) -> some View {
        ForEach(devices) { device in
            DeviceListItemView(
                device: device,
                isSelected: selection == device,
                onTogglePower: { isOn in
                    viewModel.setDevicePower(for: device, isOn: isOn)
                },
                onChangeBrightness: { brightness in
                    viewModel.setBrightness(for: device, brightness: brightness)
                }
            )
            .onTapGesture {
                withAnimation {
                    selection = device
                }
            }
            .listRowBackground(Color.clear)
            .listRowInsets(EdgeInsets())
            .listRowSeparator(.hidden)
            .buttonStyle(.plain)
            .swipeActions(allowsFullSwipe: true) {
                Button(role: .destructive) {
                    // Removing a lantern is a settings change: with App Lock "Settings Only" it asks first.
                    settingsAction {
                        withAnimation {
                            deleteItems(device: device.device)
                            let remainingDevices = devices.filter { $0 != device }
                            // Call restore in case the selected item was deleted, this
                            // will select another device (most likely the first one)
                            restoreLastSelection(from: remainingDevices)
                        }
                    }
                } label: {
                    Label("Delete", systemImage: "trash.fill")
                }
            }
        }
    }

    @ViewBuilder
    private var detailView: some View {
        if let device = selection {
            NavigationStack {
                DeviceView(device: device)
            }
        } else {
            Text("Select A Device")
                .font(.title2)
        }
    }

    // MARK: - Toolbar

    @ToolbarContentBuilder
    private var toolbar: some ToolbarContent {
        ToolbarItem(placement: .principal) {
            // Color lockup in light mode, reversed lockup in dark mode (see the asset's appearances).
            Image(.sinagLockup)
                .resizable()
                .scaledToFit()
                .frame(height: 50)
                .accessibilityLabel("Sinag")
        }
        ToolbarItemGroup(placement: .primaryAction) {
            // 1. Add Button (Direct Access)
            Menu {
                Button {
                    settingsAction { provisionDeviceActive = true }
                } label: {
                    Label("Set Up a New Parol", systemImage: "wifi.router")
                }
                Button {
                    settingsAction { addDeviceButtonActive = true }
                } label: {
                    Label("Add a Parol by IP Address", systemImage: "network")
                }
            } label: {
                Label("Add Parol", systemImage: "plus")
            }

            // 2. Settings Button
            Button {
                settingsAction { showSettingsSheet = true }
            } label: {
                Label("Settings", systemImage: "ellipsis.circle")
            }
        }
    }

    var addButton: some View {
        Button {
            addDeviceButtonActive.toggle()
        } label: {
            Label("Add New Device", systemImage: "plus")
        }
    }

    var visibilityButton: some View {
        Button {
            withAnimation {
                viewModel.showHiddenDevices.toggle()
            }
        } label: {
            if viewModel.showHiddenDevices {
                Label("Hide Hidden Devices", systemImage: "eye.slash")
            } else {
                Label("Show Hidden Devices", systemImage: "eye")
            }
        }
    }

    var hideOfflineButton: some View {
        Button {
            withAnimation {
                viewModel.showOfflineDevices.toggle()
            }
        } label: {
            if viewModel.showOfflineDevices {
                Label("Hide Offline Devices", systemImage: "wifi")
            } else {
                Label("Show Offline Devices", systemImage: "wifi.slash")
            }
        }
    }

    // MARK: - Actions

    @Sendable
    private func refreshList() async {
        viewModel.startDiscovery()
        viewModel.refreshOfflineDevices()
    }

    private func appearAction() {
        viewModel.load()
        viewModel.onResume()
        viewModel.startDiscovery()
    }

    /// Runs an action that opens or changes settings, after Face ID, Touch ID or the passcode when App Lock
    /// is set to Settings Only.
    private func settingsAction(_ action: @escaping @MainActor () -> Void) {
        Task {
            if await AppLock.shared.requireSettingsUnlock() { action() }
        }
    }

    private func deleteItems(device: Device) {
        if selection?.device == device {
            selection = nil
        }
        viewModel.deleteDevice(device)
    }

    // MARK: - Automatic device selection

    private func restoreLastSelection(
        from devices: [DeviceWithState],
        currentSizeClass: UserInterfaceSizeClass? = nil
    ) {
        // Use the passed-in class if available, otherwise use the environment value
        let sizeClass = currentSizeClass ?? horizontalSizeClass
        // Only run if we are in a wide layout (Split View is active)
        // This prevents auto-navigation on iPhone or iPad narrow multitasking.
        guard sizeClass == .regular else { return }
        // IMPORTANT: Only try to restore if NOTHING is currently selected.
        // This prevents us from overriding a device the user just clicked on,
        // while ensuring we fill the "empty" screen if it appears.
        guard selection == nil else { return }
        // Ensure there are devices to select
        guard !devices.isEmpty else { return }

        // Try to find the last selected device by MAC address
        if let lastDevice = devices.first(where: { $0.device.macAddress == lastSelectedDeviceMac }) {
            selection = lastDevice
        }
        // Fallback: Auto-select the first device
        else if let firstDevice = devices.first {
            selection = firstDevice
        }
    }
}

#Preview {
    // Ensure some data exists in the preview context
    // swiftlint:disable redundant_discardable_let
    let _ = PreviewData.onlineDevice
    let _ = PreviewData.offlineDevice
    let _ = PreviewData.deviceWithUpdate
    let _ = PreviewData.hiddenDevice
    // swiftlint:enable redundant_discardable_let

    DeviceListView(
        context: PreviewData.viewContext,
        clientFactory: { device in
            MockWebsocketClient(device: device)
        }
    )
    .environment(\.managedObjectContext, PreviewData.viewContext)
}
