import Foundation
import Testing
import TuyaLAN
@testable import LampControl

/// Two lamps in the living room, one in the bedroom, all on. The app is not on screen and has no connection yet.
@MainActor
struct LampCommandTests {
    private let network = FakeNetwork()
    private let home: LampHome

    init() async throws {
        let network = network
        home = LampHome(store: LampStore(defaults: nil, keys: TemporaryKeys()), finder: network) { host, _ in
            FakeClient(host: host, network: network)
        }
        let places = [("TV Left", "Living Room", "10.0.0.1"), ("TV Right", "Living Room", "10.0.0.2"), ("Bed", "Bedroom", "10.0.0.3")]
        for (index, (name, room, host)) in places.enumerated() {
            await network.place(key: "key-of-lamp-no-\(index)", at: host)
            try home.update(SavedLamp(name: name, room: room, host: host), newKey: "key-of-lamp-no-\(index)")
        }
    }

    private func lamp(_ host: String) async throws -> LampState { try await #require(network.lamp(at: host)).state }
    private func id(_ name: String) throws -> String { try #require(home.entries.first { $0.lamp.name == name }).id }

    // MARK: - Commands

    @Test func changesSeveralRoomsAndLeavesOthersAlone() async throws {
        let missing = try await home.perform([RoomStep(roomID: "Living Room", isOn: true, presetID: "sunset", brightness: 200)])
        #expect(missing.isEmpty)
        #expect(try await lamp("10.0.0.1").color == LampColor(hue: 25, saturation: 950, value: 200))
        #expect(try await lamp("10.0.0.2").color == LampColor(hue: 330, saturation: 750, value: 200))
        #expect(try await lamp("10.0.0.3").color == LampColor(hue: 6, saturation: 839, value: 300))

        try await home.perform([
            RoomStep(roomID: "Living Room", isOn: false), RoomStep(roomID: "Bedroom", isOn: true, brightness: 700),
        ])
        #expect(try await lamp("10.0.0.1").isOn == false)
        #expect(try await lamp("10.0.0.3").color == LampColor(hue: 6, saturation: 839, value: 700))
    }

    @Test func turningOnKeepsColorAndBrightness() async throws {
        try await home.perform([RoomStep(roomID: "Bedroom", isOn: false)])
        try await home.perform([RoomStep(roomID: "Bedroom", isOn: true)])
        #expect(try await lamp("10.0.0.3").isOn)
        #expect(try await lamp("10.0.0.3").color == LampColor(hue: 6, saturation: 839, value: 300))
    }

    @Test func aDeletedPresetKeepsTheColors() async throws {
        home.update(LampCommand(name: "Movie", steps: [RoomStep(roomID: "Bedroom", isOn: true, presetID: "sunset", brightness: 500)]))
        home.delete(try #require(home.presets.first { $0.id == "sunset" }))
        let steps = try #require(home.commands.first).steps
        #expect(steps == [RoomStep(roomID: "Bedroom", isOn: true, brightness: 500)])
        try await home.perform(steps)
        #expect(try await lamp("10.0.0.3").color == LampColor(hue: 6, saturation: 839, value: 500))
    }

    @Test func namesTheLampThatDoesNotAnswer() async throws {
        await network.remove("10.0.0.2")
        let missing = try await home.perform([RoomStep(roomID: "Living Room", isOn: false)])
        #expect(missing == ["TV Right"])
        #expect(try await lamp("10.0.0.1").isOn == false)
        #expect(await network.searches.isEmpty)  // the rest of the room doesn't wait for it
    }

    @Test func searchesWhenARoomHasMoved() async throws {
        await network.remove("10.0.0.3")
        await network.place(key: "key-of-lamp-no-2", at: "10.0.0.9")
        try await home.perform([RoomStep(roomID: "Bedroom", isOn: false)])
        #expect(try await lamp("10.0.0.9").isOn == false)
    }

    @Test func aLampThatWasNeverFoundDelaysNothing() async throws {
        try home.update(SavedLamp(name: "Sofa", room: "Study"), newKey: "key-of-sofa-lamp")
        let missing = try await home.perform(home.rooms.map { RoomStep(roomID: $0.id, isOn: false) })
        #expect(missing.isEmpty)
        #expect(await network.searches.isEmpty)
    }

    @Test func explainsWhyNothingHappened() async throws {
        await #expect(throws: CommandError.nothingToDo) { try await home.perform([RoomStep(roomID: "Attic", isOn: true)]) }
        await network.remove("10.0.0.3")
        await #expect(throws: CommandError.noAnswer) { try await home.perform([RoomStep(roomID: "Bedroom", isOn: true)]) }
        await network.fail(with: .localNetworkDenied)
        await #expect(throws: CommandError.noLocalNetwork) { try await home.perform([RoomStep(roomID: "Bedroom", isOn: true)]) }
    }

    // MARK: - Toggling everything

    @Test func toggleTurnsOnOnlyWhatWasOnLast() async throws {
        try await home.perform([RoomStep(roomID: "Bedroom", isOn: false)])
        let off = try await home.performToggle()
        #expect(off.roomsOn.isEmpty && off.missing.isEmpty)
        #expect(try await lamp("10.0.0.1").isOn == false)

        let on = try await home.performToggle()
        #expect(on.roomsOn == ["Living Room"])
        #expect(try await lamp("10.0.0.1").isOn)
        #expect(try await lamp("10.0.0.2").isOn)
        #expect(try await lamp("10.0.0.3").isOn == false)
    }

    @Test func toggleRemembersSingleLamps() async throws {
        await home.refresh()
        let left = try #require(home.entries.first { $0.lamp.name == "TV Left" })
        left.model.setPower(false)
        home.lampsOnChanged()
        home.toggleAll()
        #expect(!home.isOn)
        home.toggleAll()
        #expect(home.lampsOn == [try id("TV Right"), try id("Bed")])
    }

    @Test func toggleRemembersARoomThatWasTurnedOffByItself() async throws {
        try await home.perform([RoomStep(roomID: "Living Room", isOn: false)])
        try await home.perform([RoomStep(roomID: "Bedroom", isOn: false)])
        #expect(try await home.performToggle().roomsOn == ["Bedroom"])
    }

    @Test func toggleRemembersLampsTurnedOffByAnotherApp() async throws {
        await home.refresh()
        for host in ["10.0.0.1", "10.0.0.2", "10.0.0.3"] { _ = try await network.lamp(at: host)?.setPower(false) }
        await home.refresh()
        #expect(!home.isOn)
        home.toggleAll()
        #expect(home.lampsOn.count == 3)
    }

    @Test func toggleTurnsNothingElseOnWhenTheLastLampIsGone() async throws {
        try await home.perform([RoomStep(roomID: "Living Room", isOn: false)])
        try await home.perform([RoomStep(roomID: "Bedroom", isOn: false)])
        await network.remove("10.0.0.3")
        await #expect(throws: CommandError.noAnswer) { try await home.performToggle() }
        #expect(!home.canToggleAll)
        #expect(try await lamp("10.0.0.1").isOn == false)
        try home.remove(#require(home.entries.first { $0.lamp.name == "Bed" }))
        #expect(try await home.performToggle().roomsOn == ["Living Room"])
    }

    @Test func showsWhetherAnyLampIsOn() async throws {
        var shown: [Bool] = []
        home.showState = { if shown.last != $0 { shown.append($0) } }
        _ = try await home.performToggle()
        #expect(shown == [true, false])
        _ = try await home.performToggle()
        #expect(shown == [true, false, true])
        for host in ["10.0.0.1", "10.0.0.2", "10.0.0.3"] { await network.remove(host) }
        await home.refresh()
        #expect(shown == [true, false, true])  // away from home, the last known state stays
    }

    @Test func recognizesTakenCommandNames() {
        let movie = LampCommand(name: "Movie Night", synonyms: ["Film"])
        home.update(movie)
        #expect(home.takenCommandName(of: movie) == nil)
        #expect(home.takenCommandName(of: LampCommand(name: "film")) == "film")
        #expect(home.takenCommandName(of: LampCommand(name: "Sleep", synonyms: ["Movie night"])) == "Movie night")
    }

    // MARK: - Rooms

    @Test func renamingKeepsLampsAndCommands() async throws {
        home.update(LampCommand(name: "Sleep", steps: [RoomStep(roomID: "Bedroom", isOn: false)]))
        home.update(SavedRoom(id: "Bedroom", name: "Guest Room"), lamps: [try id("Bed")])
        #expect(home.rooms.map(\.name) == ["Living Room", "Guest Room"])
        try await home.perform(home.commands[0].steps)
        #expect(try await lamp("10.0.0.3").isOn == false)
    }

    @Test func movesLampsBetweenRooms() throws {
        let study = SavedRoom(name: "Study")
        home.update(study, lamps: [try id("Bed"), try id("TV Left")])
        #expect(home.rooms.map(\.name) == ["Living Room", "Study"])
        #expect(home.savedRooms.map(\.name) == ["Living Room", "Bedroom", "Study"])  // the empty one stays
        #expect(home.rooms[1].entries.map(\.lamp.name) == ["Bed", "TV Left"])
        home.update(study, lamps: [try id("Bed")])
        #expect(home.rooms.map(\.name) == ["Living Room", "Study", "Other"])
    }

    @Test func deletingARoomKeepsItsLamps() throws {
        home.update(LampCommand(name: "Off", steps: ["Living Room", "Bedroom"].map { RoomStep(roomID: $0, isOn: false) }))
        home.delete(SavedRoom(id: "Bedroom", name: "Bedroom"))
        #expect(home.rooms.map(\.name) == ["Living Room", "Other"])
        #expect(home.entries.count == 3)
        #expect(home.commands[0].steps.map(\.roomID) == ["Living Room"])
    }

    @Test func recognizesTakenNames() {
        #expect(home.isRoomNameTaken("bedroom", by: "Living Room"))
        #expect(!home.isRoomNameTaken("bedroom", by: "Bedroom"))
    }

    @Test func importPutsLampsIntoTheRenamedRoom() throws {
        home.update(SavedRoom(id: "Bedroom", name: "Guest Room"), lamps: [try id("Bed")])
        try home.add(LampImport(code: """
            {"type":"lampcontrol","version":1,"lamps":[{"id":"N","key":"0123456789abcdeF","name":"Bedroom | New"},
            {"id":"M","key":"1123456789abcdeF","name":"guest room | More"}]}
            """))
        #expect(home.rooms.map(\.name) == ["Living Room", "Guest Room"])
        #expect(home.rooms[1].entries.count == 3)
    }
}
