import SwiftUI
import TuyaLAN

/// Controls all lamps of a room together, and manages the presets.
struct RoomScreen: View {
    let home: LampHome
    let room: LampRoom
    @State private var naming: Naming?
    @State private var name = ""
    @ScaledMetric(relativeTo: .caption) private var bubbleWidth: CGFloat = 72

    /// What the entered name is for.
    private enum Naming {
        case new
        case rename(Preset)
    }

    var body: some View {
        // Not a List: there, the menu of any preset would belong to the whole row and act on the first one.
        ScrollView {
            VStack(alignment: .leading, spacing: 28) {
                if !room.reachable.isEmpty {
                    colors
                    section("Presets") {
                        presets
                        Text("Shared by all rooms. Touch and hold a preset to rename, change or delete it.")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                            .padding(.top, 8)
                            .padding(.horizontal, 16)
                    }
                }
                section("Lamps") {
                    VStack(spacing: 16) {
                        ForEach(room.entries) { entry in
                            NavigationLink(value: Route.lamp(entry.id)) {
                                HStack {
                                    LampRow(entry: entry, isSearching: home.isSearching)
                                    Image(systemName: "chevron.right").font(.footnote.bold()).foregroundStyle(.tertiary)
                                }
                                .contentShape(.rect)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .glassCard()
                }
            }
            .padding(16)
        }
        .background { LitBackground(lights: room.lights) }
        .navigationTitle(room.name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if !room.reachable.isEmpty {
                Toggle("Power", systemImage: "power", isOn: Binding(get: { room.isOn }, set: room.setPower))
                    .tint(.primary)
                    .sensoryFeedback(.impact, trigger: room.isOn)
            }
        }
        .refreshable {
            await home.refresh()
            await home.search()
        }
        .alert(isRenaming ? "Rename Preset" : "Save Preset", isPresented: Binding(
            get: { naming != nil }, set: { if !$0 { naming = nil } }
        ), presenting: naming) { naming in
            TextField("Name", text: $name)
            Button("Cancel", role: .cancel) {}
            Button("Save") { save(naming) }
        }
    }

    private func section(_ title: String, @ViewBuilder content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title)
                .font(.headline)
                .foregroundStyle(.secondary)
                .padding(.horizontal, 16)
                .accessibilityAddTraits(.isHeader)
            content()
        }
    }

    private var colors: some View {
        VStack(spacing: 20) {
            ColorWheel(handles: handles) { room.setTint($1, at: $0) }
                .opacity(room.isOn ? 1 : 0.35)
                .background { LightRings(lights: room.lights, size: 260, reach: 52) }
                .frame(width: 260)
                .padding(.vertical, 44)
            HStack(spacing: 12) {
                if room.reachable.count > 1 {
                    Button("Swap", systemImage: "arrow.left.arrow.right", action: room.swapColors)
                }
                Button("Surprise Me", systemImage: "shuffle", action: room.surprise)
            }
            .buttonStyle(GlassCapsule())
            BrightnessBar(brightness: room.brightness, lights: room.lights, isGlass: true, onChange: room.setBrightness)
        }
        .frame(maxWidth: .infinity)
    }

    private var handles: [ColorWheel.Handle] {
        let names = room.reachable.map(\.lamp.name)
        let initials = LampRoom.initials(names)
        return zip(room.tints, names.indices).map { tint, index in
            ColorWheel.Handle(tint: tint, name: names[index], initial: names.count > 1 ? initials[index] : "")
        }
    }

    private var presets: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: bubbleWidth), alignment: .top)], spacing: 16) {
            ForEach(home.presets) { preset in
                PresetBubble(preset: preset, room: room)
                    .contentShape(.contextMenuPreview, .rect(cornerRadius: 20))
                    .contextMenu {
                        Button("Rename", systemImage: "pencil") { ask(.rename(preset), suggestion: preset.name) }
                        Button("Use Current Colors", systemImage: "paintpalette") { home.update(preset, from: room) }
                        Button("Delete", systemImage: "trash", role: .destructive) { home.delete(preset) }
                    }
            }
            if !home.presets.contains(where: { $0.matches(room.tints) }) {
                Button { ask(.new, suggestion: "") } label: {
                    VStack(spacing: 8) {
                        Image(systemName: "plus")
                            .font(.title3.weight(.semibold))
                            .frame(width: 48, height: 48)
                            .glassEffect(in: .circle)
                            .padding(5)
                        Text("Save").font(.caption)
                    }
                    .frame(width: bubbleWidth)
                }
                .buttonStyle(PressedScale())
                .accessibilityLabel("Save Colors")
            }
        }
    }

    private var isRenaming: Bool {
        if case .rename = naming { true } else { false }
    }

    private func ask(_ naming: Naming, suggestion: String) {
        name = suggestion
        self.naming = naming
    }

    private func save(_ naming: Naming) {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        switch naming {
        case .new: home.addPreset(named: name.isEmpty ? "My Colors" : name, from: room)
        case .rename(let preset): if !name.isEmpty { home.rename(preset, to: name) }
        }
    }
}

/// One lamp in its room's list.
private struct LampRow: View {
    let entry: LampHome.Entry
    let isSearching: Bool

    var body: some View {
        HStack(spacing: 14) {
            Image(systemName: "lamp.floor.fill")
                .font(.system(size: 17))
                .foregroundStyle(isOn ? .black.opacity(0.7) : .secondary)
                .frame(width: 40, height: 40)
                .background(isOn ? AnyShapeStyle(light) : AnyShapeStyle(.quaternary), in: .circle)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(entry.lamp.name)
                Text(status).font(.subheadline).foregroundStyle(.secondary)
            }
            Spacer()
            if entry.model.isReachable {
                Toggle(entry.lamp.name, isOn: Binding(get: { isOn }, set: { entry.model.setPower($0) }))
                    .labelsHidden()
            }
        }
        // One element that opens the lamp, with the switch as an extra action.
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(entry.lamp.name)
        .accessibilityValue(status)
        .accessibilityActions {
            if entry.model.isReachable {
                Button(isOn ? "Turn Off" : "Turn On") { entry.model.setPower(!isOn) }
            }
        }
    }

    private var isOn: Bool { entry.model.isReachable && entry.model.state?.isOn == true }
    private var light: Color { entry.model.state.map { Color($0.shownColor) } ?? .clear }

    private var status: String {
        if entry.model.isReachable, let state = entry.model.state {
            return state.isOn ? "On, \(state.brightness.asPercent)" : "Off"
        }
        if isSearching { return "Searching…" }
        return entry.model.isConfigured && entry.model.error == nil ? "Connecting…" : "Not found"
    }
}
