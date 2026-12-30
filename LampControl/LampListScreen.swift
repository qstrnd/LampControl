import SwiftUI
import TuyaLAN

struct LampListScreen: View {
    let home: LampHome
    @State private var isAdding = false
    /// The lamp whose screen is open.
    @State private var path: [SavedLamp.ID] = []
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
                    list
                }
            }
            .navigationTitle("Lamps")
            .toolbar {
                if home.isSearching { ProgressView().accessibilityLabel("Searching for lamps") }
                Button("Add Lamps", systemImage: "plus") { isAdding = true }
            }
            .navigationDestination(for: SavedLamp.ID.self) { id in
                if let entry = home.entries.first(where: { $0.id == id }) {
                    LampScreen(home: home, entry: entry)
                }
            }
        }
        .onChange(of: home.entries.map(\.id)) { _, ids in
            path.removeAll { !ids.contains($0) }  // back to the list after removing a lamp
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

    private var list: some View {
        List {
            if home.searchError == .localNetworkDenied {
                Section { LocalNetworkNotice() }
            }
            ForEach(home.rooms) { room in
                Section(room.name.isEmpty ? "Other" : room.name) {
                    ForEach(room.entries) { entry in
                        NavigationLink(value: entry.id) { LampRow(entry: entry, isSearching: home.isSearching) }
                    }
                }
            }
        }
        .refreshable {
            await home.refresh()
            await home.search()
        }
    }
}

private struct LampRow: View {
    let entry: LampHome.Entry
    let isSearching: Bool

    var body: some View {
        HStack(spacing: 14) {
            Image(systemName: "lamp.floor.fill")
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
    var asPercent: String { (Double(self) / 1000).formatted(.percent.precision(.fractionLength(0))) }
}
