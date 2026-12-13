import SwiftUI

// MARK: - Offer on the list and the Add screen

/// A hint with a button that starts Demo Mode, on the empty list, at the end of the lantern list
/// and on the Add screen. App Store reviewers have no Sinag lantern, so this is how they reach every screen.
/// Only offered, never turned on by itself.
struct DemoModeOffer: View {
    @ObservedObject private var demoMode = DemoMode.shared
    @State private var failed = false
    var hint: LocalizedStringKey = "No lantern yet? Try a simulated Parol to explore the app."
    /// Called after the demo lantern is in the list, e.g. to close the Add screen.
    var onStarted: () -> Void = {}

    var body: some View {
        if !demoMode.isOn {
            VStack(spacing: 8) {
                Text(hint)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                Button {
                    Task {
                        if await demoMode.turnOn() {
                            onStarted()
                        } else {
                            failed = true
                        }
                    }
                } label: {
                    if demoMode.isBusy {
                        ProgressView()
                    } else {
                        Label("Try Demo Mode", systemImage: "sparkles")
                    }
                }
                .buttonStyle(.bordered)
                .disabled(demoMode.isBusy)
            }
            .alert("Demo Mode couldn't start. Close other apps and try again.", isPresented: $failed) {
                Button("OK", role: .cancel) {}
            }
        }
    }
}

// MARK: - Settings toggle

/// Demo Mode on or off, in Settings.
struct DemoModeSettingsSection: View {
    @ObservedObject private var demoMode = DemoMode.shared
    @State private var failed = false

    var body: some View {
        Section {
            Toggle(isOn: Binding(
                get: { demoMode.isOn },
                set: { isOn in
                    if isOn {
                        Task { failed = !(await demoMode.turnOn()) }
                    } else {
                        demoMode.turnOff()
                    }
                }
            )) {
                Label("Demo Mode", systemImage: "sparkles")
            }
            .disabled(demoMode.isBusy)
        } footer: {
            Text("No lantern yet? Try a simulated Parol to explore the app.")
        }
        .alert("Demo Mode couldn't start. Close other apps and try again.", isPresented: $failed) {
            Button("OK", role: .cancel) {}
        }
    }
}

// MARK: - Live parol preview

/// The demo lantern drawn as a parol, lit like the demo lantern is right now.
/// It follows every change made in the controls below it.
struct ParolPreviewView: View {
    @ObservedObject private var demoMode = DemoMode.shared
    @State private var start = Date()

    private static let lightCount = 60
    private static let nightSky = Color(red: 0x0E / 255, green: 0x1B / 255, blue: 0x3D / 255)

    var body: some View {
        let preview = demoMode.preview
        VStack(spacing: 4) {
            TimelineView(.animation) { timeline in
                Canvas { context, size in
                    ParolDrawing(preview: preview, seconds: timeline.date.timeIntervalSince(start))
                        .draw(in: &context, size: size, lightCount: Self.lightCount)
                }
            }
            .frame(height: 150)
            Text("Demo Mode · \(preview.effectName)")
                .font(.caption)
                .foregroundStyle(.white)
        }
        .padding(8)
        .frame(maxWidth: .infinity)
        .background(Self.nightSky, in: RoundedRectangle(cornerRadius: 16))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(accessibilityText(preview)))
    }

    private func accessibilityText(_ preview: DemoPreview) -> String {
        let state = preview.isOn ? String(localized: "On") : String(localized: "Off")
        let percent = Int((preview.brightness * 100).rounded())
        return String(localized: "Demo Parol preview: \(state), \(percent)% brightness, effect \(preview.effectName)")
    }
}

/// Draws the star, its glow, its tails and the lights along its outline.
private struct ParolDrawing {
    let preview: DemoPreview
    let seconds: Double

    private let starPoints = 5
    private let innerRadius = 0.42
    private let starSize = 0.38
    private let glowSize = 0.95
    private let tailLength = 0.28
    private let tailSpread = 0.12
    private let lightRadius = 3.2
    private let outline = 2.0
    private let offGrey = 0x3A4466

    func draw(in context: inout GraphicsContext, size: CGSize, lightCount: Int) {
        let minSide = min(size.width, size.height)
        let radius = minSide * starSize
        let center = CGPoint(x: size.width / 2, y: size.height / 2 - radius * tailLength / 2)
        let glow = color(ParolColors.glow(preview))
        if preview.isOn {
            let glowRadius = minSide * glowSize / 2
            let rect = CGRect(x: center.x - glowRadius, y: center.y - glowRadius, width: glowRadius * 2, height: glowRadius * 2)
            context.fill(
                Path(ellipseIn: rect),
                with: .radialGradient(
                    Gradient(colors: [glow.opacity(0.55), .clear]),
                    center: center, startRadius: 0, endRadius: glowRadius
                )
            )
        }
        let corners = starCorners(center: center, radius: radius)
        var star = Path()
        star.addLines(corners)
        star.closeSubpath()
        let frame = preview.isOn ? glow : color(offGrey)
        context.stroke(star, with: .color(frame.opacity(0.5)), lineWidth: outline)
        for tail in 0..<3 {
            let x = center.x + CGFloat(tail - 1) * radius * tailSpread
            let top = center.y + radius * innerRadius
            var line = Path()
            line.move(to: CGPoint(x: x, y: top))
            line.addLine(to: CGPoint(x: x, y: top + radius + radius * tailLength))
            context.stroke(line, with: .color(frame), style: StrokeStyle(lineWidth: outline, lineCap: .round))
        }
        for (index, point) in pointsAlong(corners, count: lightCount).enumerated() {
            let dot = ParolColors.dot(preview, index: index, count: lightCount, seconds: seconds)
            let rect = CGRect(x: point.x - lightRadius, y: point.y - lightRadius, width: lightRadius * 2, height: lightRadius * 2)
            context.fill(Path(ellipseIn: rect), with: .color(color(dot == 0 ? offGrey : dot)))
        }
    }

    /// Outer and inner corners alternating, starting at the top point.
    private func starCorners(center: CGPoint, radius: CGFloat) -> [CGPoint] {
        (0..<(starPoints * 2)).map { index in
            let distance = index.isMultiple(of: 2) ? radius : radius * innerRadius
            let angle = -Double.pi / 2 + Double(index) * 2 * Double.pi / Double(starPoints * 2)
            return CGPoint(x: center.x + distance * cos(angle), y: center.y + distance * sin(angle))
        }
    }

    /// `count` points evenly spaced along the closed outline through `corners`.
    private func pointsAlong(_ corners: [CGPoint], count: Int) -> [CGPoint] {
        let edges = corners.indices.map { (corners[$0], corners[($0 + 1) % corners.count]) }
        let lengths = edges.map { hypot($0.1.x - $0.0.x, $0.1.y - $0.0.y) }
        let step = lengths.reduce(0, +) / CGFloat(count)
        return (0..<count).map { number in
            var distance = CGFloat(number) * step
            var edge = 0
            while edge < edges.count - 1 && distance > lengths[edge] {
                distance -= lengths[edge]
                edge += 1
            }
            let (from, to) = edges[edge]
            let fraction = lengths[edge] == 0 ? 0 : distance / lengths[edge]
            return CGPoint(x: from.x + (to.x - from.x) * fraction, y: from.y + (to.y - from.y) * fraction)
        }
    }

    private func color(_ rgb: Int) -> Color {
        Color(
            red: Double((rgb >> 16) & 0xFF) / 255,
            green: Double((rgb >> 8) & 0xFF) / 255,
            blue: Double(rgb & 0xFF) / 255
        )
    }
}

#Preview {
    VStack {
        ParolPreviewView()
        DemoModeOffer()
    }
    .padding()
}
