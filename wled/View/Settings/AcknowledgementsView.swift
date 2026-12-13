import SwiftUI

/// Credits the people whose work Sinag is built on, with their licenses.
/// Sinag is a modified version of WLED Native for iOS (GPL-3.0): this keeps its author's credit visible
/// in the app and points to Sinag's own source code.
struct AcknowledgementsView: View {
    private struct Credit: Identifiable {
        let name: String
        let authors: String
        let license: String
        let url: String
        var id: String { name }
    }

    private let originalApp = Credit(
        name: "WLED Native for iOS",
        authors: "Made by Moustachauve (Christophe Gagnier), with contributions from Robert Brune",
        license: "GPL-3.0",
        url: "https://github.com/Moustachauve/WLED-iOS"
    )

    private let sinagSource = Credit(
        name: "Sinag for iOS",
        authors: "SinagTech Labs, modified from WLED Native for iOS",
        license: "GPL-3.0",
        url: "https://github.com/smartparolph-pixel/WLED-iOS"
    )

    private let demoMode = [
        Credit(
            name: "WLED web interface",
            authors: "Christian Schwinne and individual WLED contributors",
            license: "EUPL-1.2",
            url: "https://github.com/wled/WLED"
        ),
        Credit(name: "iro.js", authors: "James Daniel", license: "MPL-2.0", url: "https://github.com/jaames/iro.js"),
        Credit(name: "RangeTouch", authors: "Sam Potts", license: "MIT", url: "https://github.com/sampotts/rangetouch"),
    ]

    private let libraries = [
        Credit(
            name: "MarkdownUI",
            authors: "Guillermo Gonzalez",
            license: "MIT",
            url: "https://github.com/gonzalezreal/swift-markdown-ui"
        ),
        Credit(
            name: "NetworkImage",
            authors: "Guillermo Gonzalez",
            license: "MIT",
            url: "https://github.com/gonzalezreal/NetworkImage"
        ),
        Credit(
            name: "swift-cmark",
            authors: "John MacFarlane and contributors",
            license: "BSD-2-Clause",
            url: "https://github.com/swiftlang/swift-cmark"
        ),
        Credit(
            name: "Swift Collections",
            authors: "Apple Inc. and the Swift project authors",
            license: "Apache-2.0",
            url: "https://github.com/apple/swift-collections"
        ),
    ]

    var body: some View {
        Form {
            Section {
                creditRow(originalApp)
            } header: {
                Text("Original App")
            } footer: {
                Text("Sinag is built on WLED Native, the open-source WLED app. Thank you to its author and contributors.")
            }

            Section {
                creditRow(sinagSource)
            } header: {
                Text("Source Code")
            } footer: {
                Text("Sinag for iOS is free software under the GNU General Public License v3. Its full source code is available at this link.")
            }

            Section("Demo Mode") {
                ForEach(demoMode) { creditRow($0) }
            }

            Section("Libraries") {
                ForEach(libraries) { creditRow($0) }
            }
        }
        .navigationTitle("Acknowledgements")
        .navigationBarTitleDisplayMode(.inline)
    }

    @ViewBuilder
    private func creditRow(_ credit: Credit) -> some View {
        if let url = URL(string: credit.url) {
            Link(destination: url) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: credit.name)
                        .foregroundStyle(.primary)
                    Text(verbatim: credit.authors)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                    Text(verbatim: credit.license)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .accessibilityElement(children: .combine)
            }
        }
    }
}

#Preview {
    NavigationStack {
        AcknowledgementsView()
    }
}
