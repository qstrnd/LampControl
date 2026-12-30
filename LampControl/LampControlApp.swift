import SwiftUI
import os

@main
struct LampControlApp: App {
    @State private var home = LampHome.forLaunch()

    var body: some Scene {
        WindowGroup {
            HomeScreen(home: home)
        }
    }
}

private extension LampHome {
    static func forLaunch() -> LampHome {
        #if DEBUG
        if ProcessInfo.processInfo.environment["LAMP_DEMO"] != nil { return .demo() }
        // tools/run_simulator.py passes an import code, which is used but never stored.
        if let code = ProcessInfo.processInfo.environment["LAMP_IMPORT"], let lamps = try? LampImport(code: code) {
            let home = LampHome(store: LampStore(defaults: nil, keys: TemporaryKeys()))
            try? home.add(lamps)
            return home
        }
        #endif
        return LampHome()
    }
}

#if DEBUG
/// Keeps keys only in memory.
final class TemporaryKeys: KeyStoring {
    private let keys = OSAllocatedUnfairLock<[String: String]>(initialState: [:])

    func key(for id: String) -> String? { keys.withLock { $0[id] } }
    func setKey(_ key: String, for id: String) { keys.withLock { $0[id] = key } }
    func deleteKey(for id: String) { keys.withLock { $0[id] = nil } }
}
#endif
