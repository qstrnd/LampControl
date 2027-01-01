import Foundation

/// Which presets each room was left on with, to show the ones in use lately first.
///
/// A preset earns a point for every day it stayed on for a while, and points fade with time. Nothing has to run
/// meanwhile: only the time at which a preset came on is noted, and looked at the next time the app runs.
struct PresetHistory: Codable, Equatable {
    struct Stay: Codable, Equatable {
        let preset: Preset.ID
        let since: Date
    }

    struct Score: Codable, Equatable {
        /// What the points were worth at `date`, the time of the last one.
        var points: Double
        var date: Date

        func points(at now: Date) -> Double {
            points * pow(0.5, now.timeIntervalSince(date) / PresetHistory.halfLife)
        }
    }

    /// Shorter stays are just trying out.
    static let minimumStay: TimeInterval = 10 * 60
    /// The time after which a point is worth half.
    static let halfLife: TimeInterval = 7 * 24 * 60 * 60

    /// What every room shows as far as known, if it is a preset.
    private(set) var stays: [LampRoom.ID: Stay] = [:]
    private var scores: [LampRoom.ID: [Preset.ID: Score]] = [:]

    init() {}

    /// Takes over the numbers of taps that earlier versions counted, as the order to start with.
    init(uses: [LampRoom.ID: [Preset.ID: Int]], now: Date) {
        // A day ago, so that today can still earn a point.
        let date = now.addingTimeInterval(-24 * 60 * 60)
        scores = uses.mapValues { uses in
            let most = Double(max(uses.values.max() ?? 1, 1))
            return uses.mapValues { Score(points: Double($0) / most, date: date) }
        }
    }

    func points(of preset: Preset.ID, in room: LampRoom.ID, at now: Date) -> Double {
        scores[room]?[preset]?.points(at: now) ?? 0
    }

    /// To be called whenever the room is known to show this preset, or none.
    mutating func show(_ preset: Preset.ID?, in room: LampRoom.ID, at now: Date) {
        settle(room, at: now)
        if let stay = stays[room], stay.preset == preset, stay.since <= now {
            // Once today is another day, a new stay starts, as every day counts.
            let isSettled = now.timeIntervalSince(stay.since) >= Self.minimumStay
            if !isSettled || Self.day(of: stay.since) == Self.day(of: now) { return }
        }
        stays[room] = preset.map { Stay(preset: $0, since: now) }
    }

    /// Gives the points for all stays that were long enough. They date from when the preset came on,
    /// so it doesn't matter how much later this happens, or how often.
    mutating func settle(at now: Date) {
        for room in stays.keys { settle(room, at: now) }
    }

    private mutating func settle(_ room: LampRoom.ID, at now: Date) {
        guard let stay = stays[room], now.timeIntervalSince(stay.since) >= Self.minimumStay else { return }
        let score = scores[room]?[stay.preset]
        if let score, Self.day(of: score.date) >= Self.day(of: stay.since) { return }
        scores[room, default: [:]][stay.preset] = Score(points: (score?.points(at: stay.since) ?? 0) + 1, date: stay.since)
    }

    /// Days start at 4 in the morning, so that a late evening is not two days.
    private static func day(of date: Date) -> Date {
        Calendar.current.startOfDay(for: date.addingTimeInterval(-4 * 60 * 60))
    }

    mutating func remove(preset: Preset.ID) {
        stays = stays.filter { $0.value.preset != preset }
        for room in scores.keys { scores[room]?[preset] = nil }
    }

    mutating func remove(room: LampRoom.ID) {
        stays[room] = nil
        scores[room] = nil
    }
}
