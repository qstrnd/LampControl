import Foundation
import Testing
@testable import LampControl

struct PresetHistoryTests {
    /// 8 in the evening, `day` days after the first one.
    private func evening(_ day: Int, minutes: Double = 0) -> Date {
        let first = Calendar.current.date(from: DateComponents(year: 2027, month: 1, day: 4, hour: 20))!
        return Calendar.current.date(byAdding: .day, value: day, to: first)!.addingTimeInterval(minutes * 60)
    }

    private func isClose(_ value: Double, _ expected: Double) -> Bool { abs(value - expected) < 0.01 }

    /// Shows the preset on each of these evenings for an hour.
    private func use(_ preset: String, on days: Range<Int>, in history: inout PresetHistory) {
        for day in days {
            history.show(preset, in: "A", at: evening(day))
            history.show(nil, in: "A", at: evening(day, minutes: 60))
        }
    }

    @Test func onlyThePresetThatStaysCounts() {
        var history = PresetHistory()
        history.show("a", in: "A", at: evening(0))
        history.show("b", in: "A", at: evening(0, minutes: 9.9))
        history.show("c", in: "A", at: evening(0, minutes: 12))
        history.show(nil, in: "A", at: evening(0, minutes: 22))
        let points = ["a", "b", "c"].map { history.points(of: $0, in: "A", at: evening(0, minutes: 22)) }
        #expect(points[0] == 0 && points[1] == 0 && isClose(points[2], 1))
        #expect(history.points(of: "c", in: "B", at: evening(0, minutes: 22)) == 0)
    }

    /// The app may run again only days later. The point still dates from when the preset came on.
    @Test func settlingLateOrOftenMakesNoDifference() {
        var early = PresetHistory(), late = PresetHistory()
        early.show("a", in: "A", at: evening(0))
        late = early
        early.settle(at: evening(0, minutes: 5))
        #expect(early == late)
        for minutes in [10.0, 11, 300] { early.settle(at: evening(0, minutes: minutes)) }
        late.settle(at: evening(7))
        #expect(early == late)
        #expect(isClose(late.points(of: "a", in: "A", at: evening(7)), 0.5))
    }

    @Test func countsEachDayOnce() {
        var history = PresetHistory()
        // On again after midnight, which is still the same evening.
        for minutes in [0.0, 60, 300] {
            history.show("a", in: "A", at: evening(0, minutes: minutes))
            history.show(nil, in: "A", at: evening(0, minutes: minutes + 30))
        }
        #expect(isClose(history.points(of: "a", in: "A", at: evening(0)), 1))

        // Never seen off: counts for every day on which it is seen on for long enough.
        history.show("a", in: "A", at: evening(1))
        history.show("a", in: "A", at: evening(2))
        history.show("a", in: "A", at: evening(2, minutes: 15))
        #expect(isClose(history.points(of: "a", in: "A", at: evening(2)), 2.73))  // 0.82 + 0.91 + 1
        history.show("a", in: "A", at: evening(3))
        history.show(nil, in: "A", at: evening(3, minutes: 5))
        #expect(isClose(history.points(of: "a", in: "A", at: evening(2)), 2.73))
    }

    /// A new day begins at 4; a preset that came on shortly before must not lose its point.
    @Test func aStayAcrossTheStartOfADayCounts() {
        var history = PresetHistory()
        for minutes in [475.0, 483, 486] { history.show("a", in: "A", at: evening(0, minutes: minutes)) }  // 3:55, 4:03, 4:06
        #expect(isClose(history.points(of: "a", in: "A", at: evening(0, minutes: 486)), 1))
    }

    @Test func aNewFavoriteReplacesTheOldOneAfterAWeek() {
        var history = PresetHistory()
        use("old", on: 0..<100, in: &history)
        #expect(isClose(history.points(of: "old", in: "A", at: evening(99)), 10.61))
        use("new", on: 100..<106, in: &history)
        #expect(history.points(of: "new", in: "A", at: evening(106)) < history.points(of: "old", in: "A", at: evening(106)))
        use("new", on: 106..<108, in: &history)
        #expect(history.points(of: "new", in: "A", at: evening(108)) > history.points(of: "old", in: "A", at: evening(108)))
    }

    @Test func startsWithTheTapsCountedBefore() {
        var history = PresetHistory(uses: ["A": ["a": 50, "b": 10], "B": [:]], now: evening(0))
        let a = history.points(of: "a", in: "A", at: evening(0)), b = history.points(of: "b", in: "A", at: evening(0))
        #expect(a < 1 && isClose(a, b * 5))
        history.show("b", in: "A", at: evening(0))
        history.settle(at: evening(0, minutes: 10))
        #expect(history.points(of: "b", in: "A", at: evening(0)) > a)
    }

    /// The clock can be set back, for example by the user.
    @Test func aStayFromTheFutureStartsAgain() {
        var history = PresetHistory()
        history.show("a", in: "A", at: evening(5))
        history.show("a", in: "A", at: evening(0))
        #expect(history.stays["A"]?.since == evening(0))
    }
}
