import SwiftUI

/// "Can't see your Parol?": a link that opens `CantSeeParolHelpView` in a sheet. Shown on the empty list and
/// below the lantern list, for a Parol that was set up on another phone (iPhone or Android) and doesn't show here.
struct CantSeeParolButton: View {
    @State private var isOpen = false

    var body: some View {
        Button("Can't see your Parol?") { isOpen = true }
            .buttonStyle(.borderless)
            .font(.subheadline)
            .sheet(isPresented: $isOpen) {
                NavigationStack {
                    CantSeeParolHelpView()
                        .toolbar {
                            ToolbarItem(placement: .confirmationAction) {
                                Button("Done") { isOpen = false }
                            }
                        }
                }
                .presentationDetents([.medium, .large])
            }
    }
}

/// Explains that a Parol is not tied to one phone, and lists what stops this iPhone from finding it: Local
/// Network access, a different WiFi, another phone's hotspot, a router that keeps devices apart. Ends with the
/// Share Parol QR code, which adds the Parol by its address.
struct CantSeeParolHelpView: View {
    private let steps: [LocalizedStringKey] = [
        "Allow Local Network for Sinag: Settings > Privacy & Security > Local Network.",
        "Join the same WiFi as the Parol. Guest networks usually keep phones and lanterns apart.",
        "If the Parol was set up on another phone's hotspot, join that hotspot.",
        "Some routers stop devices from seeing each other (AP or client isolation). Turn that off in the router settings.",
        "On the phone that already has the Parol, open it and tap Share Parol. Then scan the QR code with this iPhone's Camera.",
    ]

    var body: some View {
        List {
            Section {
                Text("A Parol isn't tied to one phone. Any phone with Sinag can add it, and you don't need to remove it from the other phone first.")
            }
            Section("Check these") {
                ForEach(steps.indices, id: \.self) { index in
                    Label(steps[index], systemImage: "checkmark.circle")
                }
            }
        }
        .navigationTitle("Can't see your Parol?")
        .navigationBarTitleDisplayMode(.inline)
    }
}

#Preview {
    NavigationStack {
        CantSeeParolHelpView()
    }
}
