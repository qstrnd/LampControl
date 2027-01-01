import CoreGraphics
import Testing
import TuyaLAN
@testable import LampControl

actor FakeLamp: LampControlling {
    private(set) var state = LampState(isOn: true, mode: .color, color: LampColor(hue: 6, saturation: 839, value: 300))
    private(set) var colors: [LampColor] = []
    private(set) var gradients: [LampGradient] = []
    private(set) var powers: [Bool] = []
    private(set) var disconnects = 0
    private var error: TuyaError?
    private var failsChanges = false
    private var isHeld = false
    private var waiting: [CheckedContinuation<Void, Never>] = []

    func fail(with error: TuyaError?) { self.error = error }
    func failChanges() { failsChanges = true }
    func change(_ update: @Sendable (inout LampState) -> Void) { update(&state) }

    /// Makes calls wait until `release()`.
    func hold() { isHeld = true }
    func release() {
        isHeld = false
        waiting.forEach { $0.resume() }
        waiting = []
    }
    func waitForCall() async { while waiting.isEmpty { await Task.yield() } }

    private func respond() async throws {
        if isHeld { await withCheckedContinuation { waiting.append($0) } }
        if let error { throw error }
    }

    func status() async throws -> LampState {
        let answer = state
        try await respond()
        return answer
    }
    func setPower(_ isOn: Bool) async throws -> LampState {
        powers.append(isOn)
        try await respond()
        state.isOn = isOn
        return state
    }
    func setColor(_ color: LampColor) async throws -> LampState {
        colors.append(color)
        try await respond()
        if failsChanges { throw TuyaError.timeout }
        state = LampState(isOn: true, mode: .color, color: color)
        return state
    }
    /// Like the real lamp, reports the gradient only as an answer, and keeps its single color.
    func setGradient(_ gradient: LampGradient) async throws -> LampState {
        gradients.append(gradient)
        try await respond()
        state = LampState(isOn: true, mode: gradient.mode, color: state.color)
        return LampState(isOn: true, mode: gradient.mode, color: state.color, gradient: gradient)
    }
    func disconnect() { disconnects += 1 }
}

@MainActor
struct LampModelTests {
    private let lamp = FakeLamp()
    private let model: LampModel

    init() { model = LampModel(lamp: lamp) }

    @Test func showsLampState() async {
        #expect(model.state == nil)
        await model.refresh()
        #expect(await model.state == lamp.state)
        #expect(model.error == nil)
    }

    @Test func changesShowImmediatelyAndReachTheLamp() async {
        await model.refresh()
        model.setPower(false)
        #expect(model.state?.isOn == false)
        await model.suspend()
        #expect(await lamp.state.isOn == false)
        #expect(await lamp.disconnects == 1)
    }

    @Test func draggingSendsOnlyTheLatestValue() async {
        await model.refresh()
        await lamp.hold()
        model.setBrightness(400)
        await lamp.waitForCall()
        for brightness in 401...600 { model.setBrightness(brightness) }
        #expect(model.state?.brightness == 600)
        await lamp.release()
        await model.suspend()
        #expect(await lamp.colors.map(\.value) == [400, 600])
        #expect(model.state?.brightness == 600)
    }

    @Test func powerAndColorChangedTogetherAreBothSent() async {
        await model.refresh()
        model.setBrightness(500)
        model.setPower(false)
        await model.suspend()
        #expect(await lamp.state.brightness == 500)
        #expect(await lamp.state.isOn == false)
    }

    @Test func aColorTurnsTheLampOnInOneCommand() async {
        await lamp.change { $0.isOn = false }
        await model.refresh()
        model.show(Look([.init(hue: 25, saturation: 950)]), brightness: 400)
        #expect(model.state?.isOn == true)
        await model.suspend()
        #expect(await lamp.colors == [LampColor(hue: 25, saturation: 950, value: 400)])
        #expect(await lamp.powers.isEmpty)
        #expect(await lamp.state.isOn)
    }

    @Test func outdatedStatusDoesNotUndoAChange() async {
        await model.refresh()
        await lamp.hold()
        async let refresh: Void = model.refresh()
        await lamp.waitForCall()
        model.setPower(false)
        await lamp.release()
        await refresh
        #expect(model.state?.isOn == false)
        await model.suspend()
        #expect(model.state?.isOn == false)
    }

    @Test func failedChangeIsUndoneAndReported() async {
        await model.refresh()
        await lamp.fail(with: .timeout)
        model.setPower(false)
        await model.suspend()
        #expect(model.state?.isOn == true)
        #expect(model.error == .timeout)
        await lamp.fail(with: nil)
        await model.refresh()
        #expect(model.error == nil)
    }

    @Test func pickingAColorKeepsBrightness() async {
        await model.refresh()
        model.setHue(240, saturation: 1000)
        await model.suspend()
        #expect(await lamp.colors == [LampColor(hue: 240, saturation: 1000, value: 300)])
    }

    @Test func brightnessInWhiteModeStaysWhite() async {
        await lamp.change { $0.mode = .white }
        await model.refresh()
        model.setBrightness(500)
        await model.suspend()
        #expect(await lamp.colors == [LampColor(hue: 6, saturation: 0, value: 500)])
    }

    private let sunset = [Preset.Tint(hue: 25, saturation: 950), Preset.Tint(hue: 330, saturation: 750)]

    @Test func gradientStaysThoughTheLampDoesNotReportIt() async throws {
        await model.refresh()
        for speed in [nil, 30] {
            let look = Look(sunset, speed: speed)
            model.show(look, brightness: 400)
            await model.finishSending()
            model.setPower(false)
            await model.finishSending()
            model.setPower(true)
            await model.finishSending()
            await model.refresh()
            let state = try #require(model.state)
            #expect(Look(state) == look)
            #expect(state.isOn && state.brightness == 400)
            #expect(await lamp.gradients.last?.speed == speed)
        }
    }

    @Test func brightnessKeepsTheGradient() async throws {
        await model.refresh()
        model.show(Look(sunset, speed: 70), brightness: 400)
        model.setBrightness(900)
        await model.finishSending()
        #expect(await lamp.gradients.last == Look(sunset, speed: 70).gradient(brightness: 900))
        #expect(await lamp.colors.isEmpty)
        model.setHue(200, saturation: 500)
        await model.finishSending()
        #expect(await lamp.colors == [LampColor(hue: 200, saturation: 500, value: 900)])
        #expect(model.state?.gradient == nil)
    }

    @Test func anotherAppsColorReplacesTheGradient() async {
        await model.refresh()
        model.show(Look(sunset), brightness: 400)
        await model.finishSending()
        await lamp.change { $0.color = LampColor(hue: 100, saturation: 1000, value: 500) }
        await model.refresh()
        #expect(model.state?.gradient == nil && model.state?.brightness == 500)
    }

    @Test func failedGradientIsUndone() async {
        await model.refresh()
        await lamp.fail(with: .timeout)
        model.show(Look(sunset), brightness: 400)
        await model.finishSending()
        #expect(model.state?.gradient == nil && model.error == .timeout)
    }

    @Test func withoutALampNothingHappens() async {
        let model = LampModel(lamp: nil)
        await model.refresh()
        model.setPower(true)
        #expect(!model.isConfigured)
        #expect(model.state == nil && model.error == nil)
    }
}

@MainActor
struct ColorWheelTests {
    @Test(arguments: [
        (CGPoint(x: 200, y: 100), 0, 1000), (CGPoint(x: 100, y: 200), 90, 1000),
        (CGPoint(x: 50, y: 100), 180, 500), (CGPoint(x: 100, y: 0), 270, 1000),
        (CGPoint(x: 100, y: 100), 0, 0), (CGPoint(x: 900, y: 100), 0, 1000),
    ])
    func selection(point: CGPoint, hue: Int, saturation: Int) {
        #expect(ColorWheel.selection(at: point, radius: 100) == Preset.Tint(hue: hue, saturation: saturation))
    }

    @Test func brightnessBarMovesFromWhereItIs() {
        #expect(BrightnessBar.brightness(from: 300, dragged: 0.25) == 550)
        #expect(BrightnessBar.brightness(from: 300, dragged: -0.9) == 10)
        #expect(BrightnessBar.brightness(from: 300, dragged: 2) == 1000)
    }

    @Test func dragsTheNearestHandle() {
        let tints = [Preset.Tint(hue: 0, saturation: 1000), Preset.Tint(hue: 180, saturation: 1000)]
        #expect(ColorWheel.nearest(to: CGPoint(x: 160, y: 90), of: tints, radius: 100) == 0)
        #expect(ColorWheel.nearest(to: CGPoint(x: 40, y: 110), of: tints, radius: 100) == 1)
        let white = Preset.Tint(hue: 0, saturation: 0)
        #expect(ColorWheel.nearest(to: CGPoint(x: 100, y: 100), of: [white, white], radius: 100) == 1)
        #expect(ColorWheel.nearest(to: .zero, of: [], radius: 100) == nil)
    }
}
