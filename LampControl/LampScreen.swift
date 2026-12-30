import SwiftUI
import TuyaLAN

/// Controls one lamp. `LampHome` keeps its state current.
struct LampScreen: View {
    let home: LampHome
    let entry: LampHome.Entry
    @State private var isEditing = false

    var body: some View {
        content
            .navigationTitle(entry.lamp.name)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                Button("Settings", systemImage: "gearshape") { isEditing = true }
            }
            .sheet(isPresented: $isEditing) { LampEditor(home: home, entry: entry) }
    }

    @ViewBuilder private var content: some View {
        if let state = entry.model.state {
            LampControls(model: entry.model, state: state, retry: retry)
        } else if home.isSearching {
            ProgressView("Searching…")
        } else if entry.model.isConfigured, entry.model.error == nil {
            ProgressView("Connecting…")
        } else {
            ContentUnavailableView {
                Label("Lamp Not Found", systemImage: "wifi.exclamationmark")
            } description: {
                Text(entry.model.error == .handshakeFailed
                     ? "Another device answers at its address, or its local key has changed."
                     : "Check that it has power and that this device is on the same Wi-Fi.")
            } actions: {
                Button("Search Again", action: retry).buttonStyle(.borderedProminent)
            }
        }
    }

    private func retry() {
        Task {
            await entry.model.refresh()
            if !entry.model.isReachable { await home.search() }
        }
    }
}

private struct LampControls: View {
    let model: LampModel
    let state: LampState
    let retry: () -> Void

    var body: some View {
        ScrollView {
            VStack(spacing: 28) {
                if let error = model.error {
                    ErrorBanner(error: error, retry: retry)
                }
                LampHeader(state: state) { model.setPower(!state.isOn) }
                Group {
                    ColorWheel(handles: [.init(tint: .init(state.shownColor), name: "Color")]) {
                        model.setHue($1.hue, saturation: $1.saturation)
                    }
                        .frame(maxWidth: 300)
                    BrightnessSlider(brightness: state.brightness, onChange: model.setBrightness)
                }
                .disabled(!state.isOn)
                .opacity(state.isOn ? 1 : 0.35)
            }
            .padding(24)
            .frame(maxWidth: .infinity)
        }
        .scrollBounceBehavior(.basedOnSize)
        .animation(.easeInOut(duration: 0.25), value: state.isOn)
        .animation(.default, value: model.error)
    }
}

/// Shows the light and what the lamp is doing, and switches it on and off.
private struct LampHeader: View {
    let state: LampState
    let toggle: () -> Void

    var body: some View {
        VStack(spacing: 16) {
            Button(action: toggle) {
                Image(systemName: "power")
                    .font(.system(size: 34, weight: .semibold))
                    .foregroundStyle(state.isOn ? .black.opacity(0.75) : .secondary)
                    .frame(width: 104, height: 104)
                    .background(state.isOn ? AnyShapeStyle(light) : AnyShapeStyle(.quaternary), in: .circle)
                    .shadow(color: state.isOn ? light.opacity(glow) : .clear, radius: 36)
            }
            .buttonStyle(.plain)
            .sensoryFeedback(.impact, trigger: state.isOn)
            .accessibilityLabel("Power")
            .accessibilityValue(state.isOn ? "On" : "Off")
            .accessibilityAddTraits(.isToggle)

            VStack(spacing: 4) {
                Text(state.isOn ? "On" : "Off").font(.title2.bold())
                Text(detail).font(.subheadline).foregroundStyle(.secondary)
            }
            .multilineTextAlignment(.center)
            .accessibilityElement(children: .combine)
        }
    }

    private var light: Color { Color(state.shownColor) }
    private var glow: Double { 0.25 + 0.65 * Double(state.brightness) / 1000 }

    private var detail: String {
        guard state.isOn else { return "Tap to turn on" }
        return switch state.mode {
        case .white: "White"
        case .color: "\(state.brightness.asPercent) brightness"
        case .scene: "Playing a scene. Choosing a color stops it."
        case .music: "Following music. Choosing a color stops it."
        }
    }
}

struct BrightnessSlider: View {
    let brightness: Int
    var showsTitle = true
    let onChange: (Int) -> Void

    var body: some View {
        VStack(spacing: 8) {
            if showsTitle {
                HStack {
                    Text("Brightness").font(.headline)
                    Spacer()
                    Text(brightness.asPercent).monospacedDigit().foregroundStyle(.secondary)
                }
                .accessibilityHidden(true)
            }
            Slider(
                value: Binding(get: { Double(brightness) }, set: { onChange(Int($0.rounded())) }),
                in: Double(LampClient.minimumBrightness)...1000
            ) {
                Text("Brightness")
            } minimumValueLabel: {
                Image(systemName: "sun.min").accessibilityHidden(true)
            } maximumValueLabel: {
                Image(systemName: "sun.max").accessibilityHidden(true)
            }
            .accessibilityRepresentation {
                Slider(
                    value: Binding(get: { (Double(brightness) / 10).rounded() }, set: { onChange(Int(($0 * 10).rounded())) }),
                    in: Double(LampClient.minimumBrightness) / 10...100, step: 5
                ) {
                    Text("Brightness in percent")
                }
            }
        }
    }
}

private struct ErrorBanner: View {
    let error: TuyaError
    let retry: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
            Text(error.localizedDescription).font(.subheadline).frame(maxWidth: .infinity, alignment: .leading)
            Button("Retry", action: retry).font(.subheadline.bold())
        }
        .padding(14)
        .background(.quaternary.opacity(0.6), in: .rect(cornerRadius: 14))
    }
}
