import Foundation
import Testing
@testable import TuyaLAN

struct LampGradientTests {
    private let orange = LampColor(hue: 25, saturation: 950, value: 0)
    private let pink = LampColor(hue: 330, saturation: 750, value: 0)

    /// Accepted by the real lamp, which showed pink at the top blending into orange.
    @Test func stillGradient() throws {
        let gradient = try #require(LampGradient(colors: [pink, orange], brightness: 431))
        #expect(gradient.points == ["21": .string("colour"), "61": .string("AAMBFAAAGQO2Aa8BSgLuAa8=")])
    }

    /// Accepted by the real lamp, on which the colors flowed.
    @Test func movingGradient() throws {
        let gradient = try #require(LampGradient(colors: [orange, pink], brightness: 431, speed: 50))
        #expect(gradient.points == ["21": .string("scene"), "51": .string("AckKMjIAAAArABlfAWVVAUpLAWVV")])
    }

    @Test func threeColors() throws {
        let colors = [(150, 850), (215, 800), (280, 750)].map { LampColor(hue: $0, saturation: $1, value: 0) }
        let gradient = try #require(LampGradient(colors: colors.reversed(), brightness: 100))
        #expect(gradient.points["61"] == .string("AAMBFAAAlgNSAGQA1wMgAGQBGALuAGQ="))
        #expect(LampGradient.loop(colors).map(\.hue) == [150, 182, 215, 247, 280, 247, 215, 182])
    }

    @Test func limits() throws {
        #expect(LampGradient(colors: [orange], brightness: 500) == nil)
        #expect(LampGradient(colors: [orange, pink, orange, pink], brightness: 500) == nil)
        #expect(LampGradient(colors: [orange, pink], brightness: 500, speed: 400)?.speed == 100)
        #expect(LampGradient(colors: [orange, pink], brightness: 500, speed: 0)?.speed == 1)
        let dark = try #require(LampGradient(colors: [orange, pink], brightness: 5, speed: 1))
        guard case .string(let text) = dark.points["51"], let data = Data(base64Encoded: text) else {
            Issue.record("no scene")
            return
        }
        #expect(data[8] == 1)
        #expect(dark.with(brightness: 700).brightness == 700)
        #expect(dark.with(brightness: 700).speed == 1)
    }

    @Test(arguments: [(350, 20, 5), (20, 350, 5), (0, 90, 45), (300, 60, 0)])
    func blendsTheShortWay(first: Int, second: Int, middle: Int) {
        let first = LampColor(hue: first, saturation: 1000, value: 0), second = LampColor(hue: second, saturation: 500, value: 0)
        #expect(first.blended(with: second, part: 0.5) == LampColor(hue: middle, saturation: 750, value: 0))
    }

    @Test func whiteTakesTheOtherHue() {
        let white = LampColor(hue: 200, saturation: 0, value: 0)
        #expect(white.blended(with: orange, part: 0.5).hue == 25)
        #expect(orange.blended(with: white, part: 0.5).hue == 25)
    }

    @Test func gradientIsKeptUntilTheLampReportsSomethingElse() throws {
        let color = LampColor(hue: 6, saturation: 839, value: 300)
        let still = LampState(isOn: true, mode: .color, color: color, gradient: LampGradient(colors: [orange, pink], brightness: 400))
        let moving = LampState(
            isOn: true, mode: .scene, color: color, gradient: LampGradient(colors: [orange, pink], brightness: 400, speed: 30))
        #expect(still.brightness == 400)
        #expect(LampState(isOn: true, mode: .color, color: color).keepingGradient(of: still) == still)
        #expect(LampState(isOn: false, mode: .color, color: color).keepingGradient(of: still).gradient == still.gradient)
        #expect(LampState(isOn: true, mode: .scene, color: color).keepingGradient(of: moving) == moving)
        for (mode, value) in [(LampMode.color, 301), (.white, 300), (.scene, 300)] {
            #expect(LampState(isOn: true, mode: mode, color: color.with(value: value)).keepingGradient(of: still).gradient == nil)
        }
        #expect(LampState(isOn: true, mode: .color, color: color).keepingGradient(of: moving).gradient == nil)
        #expect(LampState(isOn: true, mode: .color, color: color).keepingGradient(of: nil).gradient == nil)
    }

    /// The app reads states that it saved before gradients existed.
    @Test func readsStatesWithoutGradient() throws {
        let old = #"{"isOn":true,"mode":"colour","color":{"hue":6,"saturation":839,"value":300}}"#
        #expect(try JSONDecoder().decode(LampState.self, from: Data(old.utf8)).gradient == nil)
        let state = LampState(isOn: true, mode: .scene, color: orange, gradient: LampGradient(colors: [orange, pink], brightness: 400, speed: 30))
        #expect(try JSONDecoder().decode(LampState.self, from: JSONEncoder().encode(state)) == state)
    }
}
