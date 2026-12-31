import Foundation
import Testing
import TuyaLAN
@testable import LampControl

/// A network of fake lamps by address. Keys are compared through the `accepts` closure's texts.
actor FakeNetwork: LampFinding {
    private var lamps: [String: (key: String, lamp: FakeLamp)] = [:]
    private(set) var searches: [Set<String>] = []
    private var error: TuyaError?
    private var missedSearches = 0

    func place(key: String, at host: String) { lamps[host] = (key, FakeLamp()) }
    func remove(_ host: String) async {
        await lamps[host]?.lamp.fail(with: .timeout)
        lamps[host] = nil
    }
    func fail(with error: TuyaError?) { self.error = error }
    func missNextSearch() { missedSearches = 1 }
    func lamp(at host: String) -> FakeLamp? { lamps[host]?.lamp }

    func candidates(excluding known: Set<String>) throws -> [String] {
        searches.append(known)
        if let error { throw error }
        if missedSearches > 0 { missedSearches -= 1; return [] }
        return lamps.keys.filter { !known.contains($0) }
    }
    func accepts(_ key: LocalKey, host: String) -> Bool {
        guard let text = lamps[host]?.key, let expected = try? LocalKey(text) else { return false }
        return key == expected
    }
}

/// Finds its fake lamp on every call, as a real client connects to whatever is at the address.
struct FakeClient: LampControlling {
    let host: String
    let network: FakeNetwork

    private var lamp: FakeLamp {
        get async throws {
            guard let lamp = await network.lamp(at: host) else { throw TuyaError.timeout }
            return lamp
        }
    }
    func status() async throws -> LampState { try await lamp.status() }
    func setPower(_ isOn: Bool) async throws -> LampState { try await lamp.setPower(isOn) }
    func setColor(_ color: LampColor) async throws -> LampState { try await lamp.setColor(color) }
    func setGradient(_ gradient: LampGradient) async throws -> LampState { try await lamp.setGradient(gradient) }
    func disconnect() async {}
}

@MainActor
struct LampHomeTests {
    private let network = FakeNetwork()
    private let home: LampHome
    private static let leftKey = "left-lamp-key-16", rightKey = "rightlamp-key-16"

    init() {
        let network = network
        home = LampHome(store: LampStore(defaults: nil, keys: TemporaryKeys()), finder: network) { host, _ in
            FakeClient(host: host, network: network)
        }
    }

    private func importBoth() throws {
        try home.add(LampImport(code: """
            {"type":"lampcontrol","version":1,"lamps":[
            {"id":"L","key":"\(Self.leftKey)","name":"Bedroom | Lamp Left"},
            {"id":"R","key":"\(Self.rightKey)","name":"Bedroom | Lamp Right"}]}
            """))
    }
    private func entry(_ deviceID: String) throws -> LampHome.Entry {
        try #require(home.entries.first { $0.lamp.deviceID == deviceID })
    }

    @Test func findsEachLampByItsKey() async throws {
        await network.place(key: Self.rightKey, at: "10.0.0.2")
        await network.place(key: Self.leftKey, at: "10.0.0.3")
        await network.place(key: "somebody-elses-k", at: "10.0.0.4")
        try importBoth()
        await home.search()
        #expect(try entry("L").lamp.host == "10.0.0.3")
        #expect(try entry("R").lamp.host == "10.0.0.2")
        #expect(home.entries.filter(\.model.isReachable).count == 2)
        #expect(!home.isSearching)
    }

    @Test func searchesAgainWhenALampMissedTheFirstAttempt() async throws {
        await network.place(key: Self.leftKey, at: "10.0.0.3")
        await network.missNextSearch()
        try importBoth()
        await home.search()
        #expect(try entry("L").model.isReachable)
        #expect(try entry("R").model.isConfigured == false)
    }

    @Test func followsALampToItsNewAddress() async throws {
        await network.place(key: Self.leftKey, at: "10.0.0.3")
        await network.place(key: Self.rightKey, at: "10.0.0.2")
        try importBoth()
        await home.search()
        await network.remove("10.0.0.3")
        await network.place(key: Self.leftKey, at: "10.0.0.9")
        await home.refresh()
        #expect(try entry("L").model.isReachable == false)
        await home.search()
        #expect(try entry("L").lamp.host == "10.0.0.9")
        #expect(try entry("L").model.isReachable)
        #expect(await network.searches.last == ["10.0.0.2"])  // working lamps are left alone
    }

    @Test func doesNotSearchWhenEverythingWorks() async throws {
        await network.place(key: Self.leftKey, at: "10.0.0.3")
        await network.place(key: Self.rightKey, at: "10.0.0.2")
        try importBoth()
        await home.search()
        let count = await network.searches.count
        await home.search()
        #expect(await network.searches.count == count)
    }

    @Test func reportsMissingPermission() async throws {
        try importBoth()
        await network.fail(with: .localNetworkDenied)
        await home.search()
        #expect(home.searchError == .localNetworkDenied)
        await network.fail(with: nil)
        await home.search()
        #expect(home.searchError == nil)
    }

    @Test func importingAgainKeepsNamesAndAddsNothing() throws {
        try importBoth()
        var lamp = try entry("L").lamp
        lamp.name = "Reading Light"
        try home.update(lamp, newKey: nil)
        try importBoth()
        #expect(home.entries.count == 2)
        #expect(try entry("L").lamp.name == "Reading Light")
    }

    @Test func importRecognizesALampAddedByHand() throws {
        try home.update(SavedLamp(name: "Lamp", host: "10.0.0.3"), newKey: Self.leftKey)
        try importBoth()
        #expect(home.entries.count == 2)
        let lamp = try entry("L").lamp
        #expect(lamp.name == "Lamp Left" && lamp.room == "Bedroom" && lamp.host == "10.0.0.3")
    }

    @Test func removesALamp() throws {
        try importBoth()
        try home.remove(entry("L"))
        #expect(home.entries.map(\.lamp.deviceID) == ["R"])
    }

    @Test func groupsByRoom() throws {
        for (name, room) in [("B", "Living Room"), ("X", ""), ("C 10", "Bedroom"), ("C 2", "Bedroom")] {
            try home.update(SavedLamp(name: name, room: room), newKey: Self.leftKey)
        }
        #expect(home.rooms.map(\.name) == ["Living Room", "Bedroom", "Other"])
        home.moveRooms(from: [1], to: 0)
        #expect(home.rooms.map(\.name) == ["Bedroom", "Living Room", "Other"])
        #expect(home.rooms[0].entries.map(\.lamp.name) == ["C 2", "C 10"])
    }
}

struct LampImportTests {
    @Test func theAppContainsTheInstructionsForAssistants() throws {
        let text = try #require(ConnectGuide.assistantInstructions)
        #expect(text.contains("lampcontrol"))
    }

    @Test func readsRoomFromName() throws {
        let lamps = try LampImport(code: """
            {"type":"lampcontrol","version":1,"lamps":[
            {"id":"1","key":"0123456789abcdeF","name":"Living Room | Lamp TV Left"},
            {"id":"2","key":"0\\"23456789abcde|","name":"Lamp"}]}
            """).lamps
        #expect(lamps.map(\.room) == ["Living Room", ""])
        #expect(lamps.map(\.name) == ["Lamp TV Left", "Lamp"])
        #expect(lamps[1].key == "0\"23456789abcde|")
    }

    @Test(arguments: [
        "", "https://example.com", #"{"type":"lampcontrol","version":1,"lamps":[]}"#,
        #"{"type":"lampcontrol","version":2,"lamps":[{"id":"1","key":"0123456789abcdeF","name":"A"}]}"#,
        #"{"type":"lampcontrol","version":1,"lamps":[{"id":"1","key":"short","name":"A"}]}"#,
    ])
    func rejectsOtherCodes(code: String) {
        #expect(throws: LampImport.InvalidCode.self) { try LampImport(code: code) }
    }
}

struct LampDraftTests {
    private let key = "0123456789abcdeF"
    private func draft(host: String = "", key: String = "") -> LampDraft {
        var draft = LampDraft()
        draft.host = host
        draft.key = key
        return draft
    }

    @Test(arguments: [("192.168.1.80", "192.168.1.80"), (" 10.0.0.1\n", "10.0.0.1"), ("10,0,0,1", "10.0.0.1")])
    func acceptsAddress(text: String, address: String) {
        #expect(draft(host: text, key: key).result?.lamp.host == address)
    }

    @Test(arguments: ["192.168.1", "192.168.1.256", "192.168..80", "1.2.3.4.5", "lamp.local", "+1.2.3.4"])
    func rejectsAddress(text: String) {
        #expect(draft(host: text, key: key).result == nil)
        #expect(draft(host: text).hostProblem != nil)
    }

    @Test func addressIsOptional() {
        let result = draft(key: " \(key)\n").result
        #expect(result != nil && result?.lamp.host == nil)
        #expect(result?.newKey == key)
    }

    @Test func newLampNeedsAKeyButAnExistingOneKeepsIts() {
        #expect(draft().result == nil)
        #expect(draft(key: "too short").keyProblem != nil)
        let lamp = SavedLamp(deviceID: "a", name: "Left", room: "Bedroom", host: "10.0.0.1")
        let result = LampDraft(lamp).result
        #expect(result?.lamp == lamp && result?.newKey == nil)
    }
}
