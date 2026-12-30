import Foundation
import Testing
@testable import TuyaLAN

struct LampStateTests {
    /// Values seen on the real lamp.
    @Test(arguments: [
        ("00060347012c", LampColor(hue: 6, saturation: 839, value: 300)),
        ("000003e803e8", LampColor(hue: 0, saturation: 1000, value: 1000)),
        ("00f003e803e8", LampColor(hue: 240, saturation: 1000, value: 1000)),
        ("0000000003e8", LampColor(hue: 0, saturation: 0, value: 1000)),
    ])
    func colorDataPoint(text: String, color: LampColor) {
        #expect(LampColor(dataPoint: text) == color)
        #expect(color.dataPoint == text)
    }

    @Test(arguments: ["", "00060347012", "00060347012c0", "+00603470123", "zzzz03e803e8", "é0603e803e8"])
    func rejectsInvalidColor(text: String) {
        #expect(LampColor(dataPoint: text) == nil)
    }

    @Test func clampsColor() {
        #expect(LampColor(hue: 400, saturation: 2000, value: -5) == LampColor(hue: 360, saturation: 1000, value: 0))
    }

    @Test func readsStateFromStatusReply() throws {
        let points = try #require(try Vectors.shared.reply("status").dps)
        let state = try #require(LampState(points))
        #expect(state.isOn)
        #expect(state.mode == .color)
        #expect(state.color == LampColor(hue: 6, saturation: 839, value: 300))
        #expect(state.brightness == 300)
    }

    @Test func brightnessKeepsColorButStaysWhiteInWhiteMode() {
        var state = LampState(isOn: true, mode: .color, color: LampColor(hue: 6, saturation: 839, value: 300))
        #expect(state.color(withBrightness: 500) == LampColor(hue: 6, saturation: 839, value: 500))
        #expect(state.color(withBrightness: 0).value == LampClient.minimumBrightness)
        state.mode = .white
        #expect(state.color(withBrightness: 500) == LampColor(hue: 6, saturation: 0, value: 500))
    }

    @Test func partialReportIsNotAState() {
        #expect(LampState(["20": .bool(true)]) == nil)
    }
}

struct LocalKeyTests {
    @Test(arguments: ["", "short", "0123456789abcdef0", "0123456789abcde€"])
    func rejectsInvalidKeys(text: String) {
        #expect(throws: TuyaError.invalidLocalKey) { try LocalKey(text) }
    }

    @Test func neverPrintsItsValue() throws {
        let text = Vectors.shared.key
        let key = try LocalKey(text)
        var output = "\(key) \(String(reflecting: key)) "
        dump(key, to: &output)
        dump([key], to: &output)
        #expect(!output.contains(text))
    }
}
