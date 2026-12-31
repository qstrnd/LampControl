import Testing
import TuyaLAN
@testable import LampControl

/// Two lamps in the living room, one in the bedroom, all on and found.
@MainActor
struct LampRoomTests {
    private let network = FakeNetwork()
    private let home: LampHome
    private static let keys = ["10.0.0.1": "tv-left-key-0016", "10.0.0.2": "tv-right-key-016", "10.0.0.3": "bedroom-key-0016"]

    init() async throws {
        let network = network
        home = LampHome(store: LampStore(defaults: nil, keys: TemporaryKeys()), finder: network) { host, _ in
            FakeClient(host: host, network: network)
        }
        let places = [("TV Left", "Living Room", "10.0.0.1"), ("TV Right", "Living Room", "10.0.0.2"), ("Bed", "Bedroom", "10.0.0.3")]
        for (name, room, host) in places {
            let key = try #require(Self.keys[host])
            await network.place(key: key, at: host)
            try home.update(SavedLamp(name: name, room: room, host: host), newKey: key)
        }
        await home.refresh()
    }

    private var living: LampRoom { home.rooms.first { $0.id == "Living Room" }! }
    private var bedroom: LampRoom { home.rooms.first { $0.id == "Bedroom" }! }
    private let sunset = Preset(name: "Sunset", tints: [.init(hue: 25, saturation: 950), .init(hue: 330, saturation: 750)])

    /// Waits until everything has been sent and returns what the lamp itself then has.
    private func lamp(_ host: String) async throws -> LampState {
        await home.suspend()
        return try await #require(network.lamp(at: host)).state
    }

    @Test func presetGivesEachLampItsColorAndKeepsBrightness() async throws {
        living.setBrightness(420)
        living.apply(sunset)
        #expect(living.isShowing(sunset))
        #expect(try await lamp("10.0.0.1").color == LampColor(hue: 25, saturation: 950, value: 420))
        #expect(try await lamp("10.0.0.2").color == LampColor(hue: 330, saturation: 750, value: 420))
        #expect(try await lamp("10.0.0.3").color == LampColor(hue: 6, saturation: 839, value: 300))
    }

    @Test func presetTurnsTheRoomOn() async throws {
        living.setPower(false)
        #expect(!living.isOn)
        living.apply(sunset)
        #expect(living.isOn)
        #expect(try await lamp("10.0.0.1").isOn)
        #expect(try await lamp("10.0.0.2").isOn)
    }

    @Test func swapExchangesColorsAndKeepsThePreset() async throws {
        living.apply(sunset)
        living.swapColors(at: [0, 1])
        #expect(living.isShowing(sunset))
        #expect(try await lamp("10.0.0.1").color.hue == 330)
        #expect(try await lamp("10.0.0.2").color.hue == 25)
    }

    @Test func brightnessAppliesToTheWholeRoomOnly() async throws {
        living.setBrightness(800)
        #expect(living.brightness == 800)
        #expect(try await lamp("10.0.0.1").brightness == 800)
        #expect(try await lamp("10.0.0.2").brightness == 800)
        #expect(try await lamp("10.0.0.3").brightness == 300)
    }

    @Test func onlyThisRoom() async throws {
        living.setPower(false)
        home.turnOnOnly(living)
        #expect(living.isOn && !bedroom.isOn)
        #expect(try await lamp("10.0.0.2").isOn)
        #expect(try await lamp("10.0.0.3").isOn == false)
    }

    @Test func allOff() async throws {
        home.turnAllOff()
        #expect(home.rooms.allSatisfy { !$0.isOn })
        for host in Self.keys.keys { #expect(try await lamp(host).isOn == false) }
    }

    @Test func draggingOneHandleChangesOneLamp() async throws {
        living.setTint(.init(hue: 200, saturation: 500), at: [1])
        #expect(try await lamp("10.0.0.1").color.hue == 6)
        #expect(try await lamp("10.0.0.2").color == LampColor(hue: 200, saturation: 500, value: 300))
    }

    @Test func draggingAHandleTurnsTheWholeRoomOn() async throws {
        living.setPower(false)
        living.setTint(.init(hue: 200, saturation: 500), at: [1])
        #expect(try await lamp("10.0.0.1").isOn)
        #expect(try await lamp("10.0.0.2").color.hue == 200)
    }

    @Test func lampsThatDoNotAnswerTakeNoColor() async throws {
        await network.remove("10.0.0.1")
        await home.refresh()
        #expect(living.reachable.count == 1 && living.failing.count == 1)
        living.apply(sunset)
        #expect(try await lamp("10.0.0.2").color.hue == 25)
    }

    @Test func presetsAreSharedAndEditable() throws {
        living.apply(sunset)
        home.addPreset(named: "Mine", from: living)
        let preset = try #require(home.presets.last)
        #expect(preset.name == "Mine" && preset.looks == sunset.looks)
        bedroom.apply(preset)
        #expect(bedroom.isShowing(preset))

        living.apply(Preset(name: "", tints: [.init(hue: 100, saturation: 1000)]))
        home.rename(preset, to: "Ours")
        home.update(preset, from: living)
        #expect(home.presets.last?.name == "Ours")
        #expect(home.presets.last?.looks.flatMap(\.tints).map(\.hue) == [100, 100])
        home.delete(preset)
        #expect(home.presets == Preset.starters)
    }

    @Test(arguments: Mood.allCases) func moodsGiveDifferentColors(mood: Mood) {
        for count in 1...6 {
            for _ in 0..<50 {
                let tints = mood.tints(count: count)
                #expect(Set(tints.map(\.hue)).count == count)
                #expect(tints.allSatisfy { (0...360).contains($0.hue) && (500...1000).contains($0.saturation) })
            }
        }
    }

    @Test func relaxingStaysWarm() {
        for _ in 0..<50 { #expect(Mood.relaxing.tints(count: 4).allSatisfy { (5...48).contains($0.hue) }) }
    }

    @Test func presetMatching() {
        #expect(sunset.matches(sunset.looks + sunset.looks))
        #expect(sunset.matches(sunset.looks.reversed()))
        #expect(!sunset.matches([sunset.looks[0], sunset.looks[0]]))
        #expect(!sunset.matches([]))
        let white = Preset(name: "White", tints: [.init(hue: 0, saturation: 0)])
        #expect(white.matches([Look([.init(hue: 89, saturation: 0)]), Look([.init(hue: 0, saturation: 0)])]))
    }

    // MARK: - Gradients

    private let orange = Preset.Tint(hue: 25, saturation: 950), pink = Preset.Tint(hue: 330, saturation: 750)
    private let blue = Preset.Tint(hue: 205, saturation: 800)

    @Test func gradientMatching() {
        let still = Preset(name: "", looks: [Look([orange, pink])])
        #expect(still.matches([Look([orange, pink]), Look([pink, orange])]))
        #expect(!still.matches([Look([orange, pink]), Look([orange, blue])]))
        #expect(!still.matches([Look([orange, pink], speed: 50)]))
        #expect(!still.matches([Look([orange])]))
        #expect(!still.matches(sunset.looks) && !sunset.matches([Look([orange, pink])]))
        #expect(Preset(name: "", looks: [Look([orange, pink], speed: 50)]).matches([Look([orange, pink], speed: 80)]))
    }

    @Test func colorsBecomeAGradientAndBack() async throws {
        living.apply(sunset)
        living.setKind(.gradient)
        #expect(living.kind == .gradient && living.isUniform)
        #expect(living.looks == [Look([orange, pink]), Look([orange, pink])])
        living.setKind(.moving)
        #expect(living.looks == [Look([orange, pink], speed: 50), Look([orange, pink], speed: 50)])
        living.setSpeed(80)
        #expect(living.looks.map(\.speed) == [80, 80])
        living.setKind(.gradient)
        #expect(living.looks == [Look([orange, pink]), Look([orange, pink])])
        living.setKind(.solid)
        #expect(living.looks == sunset.looks)
        #expect(try await lamp("10.0.0.1").color.hue == 25)
        #expect(try await lamp("10.0.0.2").color.hue == 330)
    }

    @Test func oneColorGetsASecondOneForAGradient() {
        bedroom.setKind(.moving)
        #expect(bedroom.kind == .moving && bedroom.looks[0].tints.count == 2)
        #expect(bedroom.looks[0].tints[0].hue == 6)
        #expect(bedroom.looks[0].tints[0] != bedroom.looks[0].tints[1])
        bedroom.setKind(.solid)
        #expect(bedroom.looks[0].tints.map(\.hue) == [6])
    }

    @Test func eachLampCanHaveItsOwnGradient() async throws {
        living.setBrightness(500)
        living.apply(Preset(name: "", looks: [Look([orange, pink])]))
        living.setTint(blue, point: 1, at: [1])
        #expect(living.looks == [Look([orange, pink]), Look([orange, blue])] && !living.isUniform)
        living.swapColors(at: [1])
        #expect(living.looks == [Look([orange, pink]), Look([blue, orange])])
        living.setKind(.moving)
        #expect(living.looks.map(\.tints) == [[orange, pink], [blue, orange]])

        home.addPreset(named: "Two", from: living)
        let preset = try #require(home.presets.last)
        living.unify()
        #expect(living.looks == [Look([orange, pink], speed: 50), Look([orange, pink], speed: 50)])
        #expect(!living.isShowing(preset))
        living.apply(preset)
        #expect(living.isShowing(preset) && living.brightness == 500)
        _ = try await lamp("10.0.0.1")
        #expect(await network.lamp(at: "10.0.0.2")?.gradients.last == Look([blue, orange], speed: 50).gradient(brightness: 500))
    }

    @Test func addsAndRemovesColors() {
        living.apply(Preset(name: "", looks: [Look([orange, pink])]))
        living.addTint(at: [0, 1])
        #expect(living.looks[1].tints.count == 3 && living.looks[1].tints[0] == orange && living.looks[1].tints[2] == pink)
        living.addTint(at: [0, 1])
        #expect(living.looks[0].tints.count == 3)
        living.removeTint(0, at: [0])
        #expect(living.looks.map(\.tints.count) == [2, 3])
        living.removeTint(0, at: [0])
        #expect(living.looks[0].tints.count == 2)
    }

    @Test func surpriseKeepsTheKind() {
        living.apply(Preset(name: "", looks: [Look([orange, pink], speed: 20)]))
        living.surprise(.fresh)
        #expect(living.isUniform && living.looks.allSatisfy { $0.speed == 20 && $0.tints.count == 2 })
        #expect(living.looks[0].tints.allSatisfy { (85...195).contains($0.hue) })
        living.setTint(blue, at: [1])
        living.surprise(.anything)
        #expect(!living.isUniform && living.kind == .moving)
        living.apply(sunset)
        living.surprise(.romantic)
        #expect(living.kind == .solid)
    }

    @Test func handleNames() {
        #expect(LampRoom.initials(["RGB Floor Lamp TV Left", "RGB Floor Lamp TV Right"]) == ["L", "R"])
        #expect(LampRoom.initials(["Sofa Door", "Sofa Desk"]) == ["1", "2"])
        #expect(LampRoom.shortNames(["Lamp", "Lamp Two"]) == ["Lamp", "Lamp Two"])
        #expect(LampRoom.shortNames(["Lamp", "Lamp"]) == ["Lamp", "Lamp"])
    }
}
