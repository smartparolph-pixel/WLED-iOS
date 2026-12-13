//
//  EmptyDeviceListView.swift
//  wled
//
//  Created by Christophe Gagnier on 2026-01-05.
//

import SwiftUI

struct EmptyDeviceListView: View {
    @Binding var addDeviceButtonActive: Bool
    @Binding var showHiddenDevices: Bool
    var hasHiddenDevices: Bool

    private let imageSize: CGFloat = 96

    var body: some View {
        VStack {
            Spacer()

            VStack {
                Image(.sinagAppIcon)
                    .resizable()
                    .scaledToFit()
                    .frame(width: imageSize)
                    .accessibilityHidden(true)

                Text("You don't have any visible devices")
                    .font(.title2)
                    .multilineTextAlignment(.center)
            }
            // This allows the "Pull to Refresh" drag gesture to pass through
            // these views and reach the underlying List.
            .allowsHitTesting(false)

            Button("Add a Parol by IP Address", systemImage: "plus") {
                addDeviceButtonActive = true
            }
            .buttonStyle(.borderedProminent)

            // A Parol set up on another phone and missing here: what to check.
            CantSeeParolButton()
                .padding(.top, 8)

            // App Store reviewers have no Sinag lantern: Demo Mode lets them try every screen.
            DemoModeOffer()
                .padding(.top, 24)

            if hasHiddenDevices && !showHiddenDevices {
                VStack {
                    Text("Some of your devices are hidden")
                        .font(.subheadline)
                        .foregroundColor(.secondary)

                    Button {
                        withAnimation {
                            showHiddenDevices = true
                        }
                    } label: {
                        Label("Show Hidden Devices", systemImage: "eye")
                    }
                    .buttonStyle(.borderless)
                }
                .padding(.top, 32)
            }

            Spacer()
        }
        .padding()
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

#Preview {
    ZStack {
        EmptyDeviceListView(
            addDeviceButtonActive: .constant(false),
            showHiddenDevices: .constant(false),
            hasHiddenDevices: true
        )
    }
}
