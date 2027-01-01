import AppIntents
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
    @State private var isShowingSettings = false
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
            .navigationTitle("Lamps")  // not shown, but named by the back button
            .navigationBarTitleDisplayMode(.inline)
            .toolbar(removing: .title)
            .toolbar { toolbar }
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
        .sheet(isPresented: $isShowingSettings) { SettingsScreen(home: home) }
        .onChange(of: home.spokenNames, initial: true) { LampShortcuts.updateAppShortcutParameters() }
        .onChange(of: home.lampsOn) { home.lampsChanged() }
        .onChange(of: home.shownPresets) { home.lampsChanged() }
        .task(id: scenePhase == .background) {
            if scenePhase == .background {
                await home.suspend()
            } else {
                await home.run()
            }
        }
    }

    @ToolbarContentBuilder private var toolbar: some ToolbarContent {
        if !home.entries.isEmpty {
            ToolbarItem(placement: .topBarLeading) {
                Button("Settings", systemImage: "gearshape") { isShowingSettings = true }
            }
        }
        ToolbarItemGroup(placement: .primaryAction) {
            if home.isSearching { ProgressView().accessibilityLabel("Searching for lamps") }
            Button("Add Lamps", systemImage: "plus") { isAdding = true }
        }
    }

    private var routes: Set<Route> {
        Set(home.rooms.map { .room($0.id) } + home.entries.map { .lamp($0.id) })
    }

    private var rooms: some View {
        ScrollView {
            VStack(spacing: 20) {
                if home.searchError == .localNetworkDenied {
                    LocalNetworkNotice().glassCard()
                }
                ForEach(home.rooms) { RoomCard(home: home, room: $0) }
            }
            .padding(16)
        }
        .safeAreaBar(edge: .bottom) {
            if home.canToggleAll { AllRoomsButton(home: home).padding(.vertical, 8) }
        }
        .background { LitBackground(lights: home.rooms.flatMap(\.lights)) }
        .refreshable {
            await home.refresh()
            await home.search()
        }
    }
}

/// Turns everything off, or the lamps that were on last back on. Says which of the two it will do.
private struct AllRoomsButton: View {
    let home: LampHome

    var body: some View {
        Button(action: home.toggleAll) {
            Label(title, systemImage: "power")
                .font(.headline)
                .lineLimit(1)
                .minimumScaleFactor(0.5)
                .contentTransition(.opacity)
                .foregroundStyle(home.isOn ? AnyShapeStyle(.white) : AnyShapeStyle(.primary))
                .padding(.horizontal, 28)
                .frame(minWidth: 200, minHeight: 56)
                .contentShape(.capsule)
                .glassEffect(home.isOn ? .regular.tint(.blue).interactive() : .regular.interactive(), in: .capsule)
        }
        .buttonStyle(.plain)
        .animation(.easeInOut(duration: 0.25), value: home.isOn)
        .sensoryFeedback(.impact, trigger: home.isOn)
        .padding(.horizontal, 16)
    }

    private var title: String {
        if home.isOn { return "Turn All Off" }
        let rooms = home.roomsToTurnOn
        return rooms.count == 1 ? "Turn On \(rooms[0])" : "Turn On \(rooms.count) Rooms"
    }
}

private struct RoomCard: View {
    let home: LampHome
    let room: LampRoom

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            HStack(spacing: 18) {
                if !room.reachable.isEmpty {
                    PowerOrb(
                        name: room.name, lights: room.lights,
                        turnOnOnly: home.rooms.count > 1 ? { home.turnOnOnly(room) } : nil,
                        setPower: room.setPower
                    )
                }
                NavigationLink(value: Route.room(room.id)) {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(room.name).font(.title2.bold())
                            Text(room.status(isSearching: home.isSearching))
                                .font(.subheadline).foregroundStyle(.secondary)
                        }
                        Spacer(minLength: 0)
                        Image(systemName: "chevron.right").font(.body.weight(.semibold)).foregroundStyle(.secondary)
                    }
                    .contentShape(.rect)
                }
                .buttonStyle(PressedScale())
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(room.name)
                .accessibilityValue(room.status(isSearching: home.isSearching))
                .accessibilityAddTraits(.isButton)
            }
            if !room.reachable.isEmpty {
                BrightnessBar(brightness: room.brightness, lights: room.lights, onChange: room.setBrightness)
                ScrollView(.horizontal) {
                    HStack(spacing: 6) {
                        ForEach(home.presets(for: room)) { PresetBubble(home: home, preset: $0, room: room) }
                    }
                }
                .scrollIndicators(.hidden)
                .contentMargins(.horizontal, 12, for: .scrollContent)
                .padding(.horizontal, -18)  // scrolls up to the card's edges
            }
        }
        .glassCard()
        .clipShape(.rect(cornerRadius: 32))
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
