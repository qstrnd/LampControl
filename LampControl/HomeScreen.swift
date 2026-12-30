import SwiftUI
import TuyaLAN

/// What can be opened from the home screen.
enum Route: Hashable {
    case room(LampRoom.ID)
    case lamp(SavedLamp.ID)
}

/// All rooms, each with the controls that are needed most.
struct HomeScreen: View {
    let home: LampHome
    @State private var isAdding = false
    @State private var path: [Route] = []
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        NavigationStack(path: $path) {
            Group {
                if home.entries.isEmpty {
                    ContentUnavailableView {
                        Label("No Lamps Yet", systemImage: "lamp.floor")
                    } description: {
                        Text("Import your lamps once. The app then finds them on your network.")
                    } actions: {
                        Button("Add Lamps") { isAdding = true }.buttonStyle(.borderedProminent)
                    }
                } else {
                    rooms
                }
            }
            .navigationTitle("Lamps")
            .toolbar {
                if home.isSearching { ProgressView().accessibilityLabel("Searching for lamps") }
                if home.rooms.contains(where: \.isOn) {
                    Button("All Off", action: home.turnAllOff)
                }
                Button("Add Lamps", systemImage: "plus") { isAdding = true }
            }
            .navigationDestination(for: Route.self) { route in
                switch route {
                case .room(let id):
                    if let room = home.rooms.first(where: { $0.id == id }) { RoomScreen(home: home, room: room) }
                case .lamp(let id):
                    if let entry = home.entries.first(where: { $0.id == id }) { LampScreen(home: home, entry: entry) }
                }
            }
        }
        .onChange(of: routes) { _, routes in
            path.removeAll { !routes.contains($0) }  // leaves the screen of a removed lamp or room
        }
        .sheet(isPresented: $isAdding) { AddLampsScreen(home: home) }
        .task(id: scenePhase == .background) {
            if scenePhase == .background {
                await home.suspend()
            } else {
                await home.run()
            }
        }
    }

    private var routes: Set<Route> {
        Set(home.rooms.map { .room($0.id) } + home.entries.map { .lamp($0.id) })
    }

    private var rooms: some View {
        ScrollView {
            VStack(spacing: 16) {
                if home.searchError == .localNetworkDenied {
                    LocalNetworkNotice().card()
                }
                ForEach(home.rooms) { RoomCard(home: home, room: $0) }
            }
            .padding(16)
        }
        .background(Color(.systemGroupedBackground))
        .refreshable {
            await home.refresh()
            await home.search()
        }
    }
}

private struct RoomCard: View {
    let home: LampHome
    let room: LampRoom

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                NavigationLink(value: Route.room(room.id)) {
                    HStack(spacing: 12) {
                        RoomLight(room: room)
                        VStack(alignment: .leading, spacing: 2) {
                            HStack(spacing: 6) {
                                Text(room.name).font(.title3.bold())
                                Image(systemName: "chevron.right").font(.footnote.bold()).foregroundStyle(.tertiary)
                            }
                            Text(room.status(isSearching: home.isSearching))
                                .font(.subheadline).foregroundStyle(.secondary)
                        }
                        Spacer(minLength: 0)
                    }
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(room.name)
                .accessibilityValue(room.status(isSearching: home.isSearching))
                .accessibilityAddTraits(.isButton)
                if !room.reachable.isEmpty { RoomSwitch(room: room) }
            }
            if !room.reachable.isEmpty {
                BrightnessSlider(brightness: room.brightness, showsTitle: false, onChange: room.setBrightness)
                ScrollView(.horizontal) {
                    HStack(spacing: 8) {
                        ForEach(home.presets) { PresetButton(preset: $0, room: room) }
                    }
                }
                .scrollIndicators(.hidden)
                .contentMargins(.horizontal, 16, for: .scrollContent)
                .padding(.horizontal, -16)  // scrolls up to the card's edges
                if home.rooms.count > 1 {
                    Button("Only \(room.name)") { home.turnOnOnly(room) }
                        .frame(maxWidth: .infinity)
                        .buttonStyle(.bordered)
                        .accessibilityHint("Turns this room on and all others off")
                }
            }
        }
        .card()
    }
}

/// The lamps of a room side by side, in the colors they shine in.
struct RoomLight: View {
    let room: LampRoom

    var body: some View {
        HStack(spacing: 5) {
            ForEach(room.reachable) { entry in
                if let state = entry.model.state {
                    Capsule()
                        .fill(state.isOn ? AnyShapeStyle(Color(state.shownColor)) : AnyShapeStyle(.quaternary))
                        .stroke(.quaternary)
                        .frame(width: 12, height: 48)
                }
            }
        }
        .animation(.easeInOut(duration: 0.25), value: room.isOn)
        .accessibilityHidden(true)
    }
}

struct RoomSwitch: View {
    let room: LampRoom

    var body: some View {
        Toggle(room.name, isOn: Binding(get: { room.isOn }, set: room.setPower))
            .labelsHidden()
            .toggleStyle(.switch)  // a toolbar would show a button
            .sensoryFeedback(.impact, trigger: room.isOn)
    }
}

struct PresetButton: View {
    let preset: Preset
    let room: LampRoom

    var body: some View {
        let isShown = room.isShowing(preset)
        Button { room.apply(preset) } label: {
            HStack(spacing: 8) {
                HStack(spacing: -6) {
                    ForEach(preset.tints.indices, id: \.self) { index in
                        Circle()
                            .fill(Color(preset.tints[index]))
                            .stroke(.gray.opacity(0.5))
                            .frame(width: 18, height: 18)
                    }
                }
                Text(preset.name).font(.subheadline).lineLimit(1)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 9)
            .background(.quaternary.opacity(0.6), in: .capsule)
            .overlay { Capsule().strokeBorder(isShown ? AnyShapeStyle(.primary) : AnyShapeStyle(.clear), lineWidth: 2) }
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isShown ? .isSelected : [])
    }
}

extension LampRoom {
    func status(isSearching: Bool) -> String {
        guard reachable.isEmpty else {
            let failing = failing.isEmpty ? "" : ", \(failing.count) not responding"
            return (isOn ? "On, \(brightness.asPercent)" : "Off") + failing
        }
        if isSearching { return "Searching…" }
        return entries.contains { $0.model.isConfigured && $0.model.error == nil } ? "Connecting…" : "Not found"
    }
}

extension View {
    func card() -> some View {
        padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color(.secondarySystemGroupedBackground), in: .rect(cornerRadius: 22))
    }
}

/// Explains a denied local network permission and leads to the setting.
struct LocalNetworkNotice: View {
    @Environment(\.openURL) private var openURL

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Local network access is turned off for this app, so it can't find your lamps.")
            Button("Open Settings") { openURL(URL(string: UIApplication.openSettingsURLString)!) }
        }
    }
}

extension LampState {
    /// White mode ignores the stored color.
    var shownColor: LampColor {
        mode == .white ? LampColor(hue: color.hue, saturation: 0, value: color.value) : color
    }
}

extension Int {
    /// 0...1000 as a percentage.
    var asPercent: String { (Double(self) / 1000).formatted(.percent.precision(.fractionLength(0)).rounded(rule: .toNearestOrAwayFromZero)) }
}
