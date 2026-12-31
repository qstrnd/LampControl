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
                LampHeader(state: state, setPower: model.setPower)
                Group {
                    ColorWheel(handles: [.init(tint: Look(state).tints[0], name: "Color")]) {
                        model.setHue($1.hue, saturation: $1.saturation)
                    }
                        .frame(maxWidth: 300)
                    BrightnessBar(
                        brightness: state.brightness, lights: [Light(state)], isGlass: true, onChange: model.setBrightness)
                }
                .disabled(!state.isOn)
                .opacity(state.isOn ? 1 : 0.35)
            }
            .padding(24)
            .frame(maxWidth: .infinity)
        }
        .scrollBounceBehavior(.basedOnSize)
        .background { LitBackground(lights: [Light(state)]) }
        .animation(.easeInOut(duration: 0.25), value: state.isOn)
        .animation(.default, value: model.error)
    }
}

/// Shows the light and what the lamp is doing, and switches it on and off.
private struct LampHeader: View {
    let state: LampState
    let setPower: (Bool) -> Void

    var body: some View {
        VStack(spacing: 20) {
            PowerOrb(name: "Lamp", lights: [Light(state)], size: 112, setPower: setPower)
                .padding(.top, 12)

            VStack(spacing: 4) {
                Text(state.isOn ? "On" : "Off").font(.title2.bold())
                Text(detail).font(.subheadline).foregroundStyle(.secondary)
            }
            .multilineTextAlignment(.center)
            .accessibilityElement(children: .combine)
        }
    }

    private var detail: String {
        guard state.isOn else { return "Tap to turn on" }
        if let gradient = state.gradient {
            let kind = gradient.speed == nil ? "Gradient" : "Moving gradient"
            return "\(kind), \(state.brightness.asPercent) brightness. Choosing a color replaces it."
        }
        return switch state.mode {
        case .white: "White"
        case .color: "\(state.brightness.asPercent) brightness"
        case .scene: "Playing a scene. Choosing a color stops it."
        case .music: "Following music. Choosing a color stops it."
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
        .glassEffect(in: .rect(cornerRadius: 20))
    }
}
