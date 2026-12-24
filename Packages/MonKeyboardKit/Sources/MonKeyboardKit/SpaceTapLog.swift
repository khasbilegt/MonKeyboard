import Foundation

/// Where fingers land on the space bar, and how often a space went missing.
///
/// iOS ends a third-party keyboard's window at the bottom of the space bar,
/// while the system's own bar goes on taking touches below its keycap. A tap
/// that falls there never reaches the keyboard, so it cannot be counted. What
/// can be is how the taps that do arrive crowd towards the edge, and how often
/// the engine finds two words run together.
///
/// Counts only: no text, no times. Shown on the app's developer screen; never
/// leaves the device, and is not part of a backup.
public struct SpaceTapLog: Codable, Equatable, Sendable {
    /// Taps by height above the bottom edge, `bandHeight` points to a band,
    /// lowest first. The last band takes everything higher.
    public private(set) var bands: [Int]
    /// Spaces put back (сайнбайна → сайн байна), and those the user undid.
    public private(set) var restored = 0
    public private(set) var takenBack = 0
    /// The keyboard these were counted on. Another size is another edge, so
    /// the counts start over.
    public private(set) var layout = ""

    public static let bandHeight = 4.0
    public static let bandCount = 12
    static let defaultsKey = "diagnostics.spaceTaps"

    public init() {
        bands = Array(repeating: 0, count: Self.bandCount)
    }

    public var taps: Int { bands.reduce(0, +) }

    /// Share of taps in the lowest band, the ones that nearly missed.
    public var shareAtEdge: Double { taps == 0 ? 0 : Double(bands[0]) / Double(taps) }

    /// How high the taps land on average, as far as they reach us.
    public var averageHeight: Double {
        guard taps > 0 else { return 0 }
        let sum = bands.enumerated().reduce(0) { $0 + (Double($1.offset) + 0.5) * Double($1.element) }
        return sum * Self.bandHeight / Double(taps)
    }

    public mutating func recordTap(aboveEdge height: Double, width: Double, keyboardHeight: Double) {
        let current = "\(Int(width.rounded()))x\(Int(keyboardHeight.rounded()))"
        if layout != current {
            self = SpaceTapLog()
            layout = current
        }
        let band = Int((max(height, 0) / Self.bandHeight).rounded(.down))
        bands[min(band, Self.bandCount - 1)] += 1
    }

    public mutating func recordMissedSpace(restored wasRestored: Bool) {
        if wasRestored { restored += 1 } else { takenBack += 1 }
    }

    // MARK: Persistence

    /// One count for each height the bar is drawn at, to compare them.
    private static func key(_ lift: SpaceBarLift) -> String {
        lift == .none ? defaultsKey : "\(defaultsKey).\(lift.rawValue)"
    }

    public static func load(from defaults: UserDefaults?, lift: SpaceBarLift) -> SpaceTapLog {
        guard let data = defaults?.data(forKey: key(lift)),
              let log = try? JSONDecoder().decode(SpaceTapLog.self, from: data),
              log.bands.count == bandCount else { return SpaceTapLog() }
        return log
    }

    public func save(to defaults: UserDefaults?, lift: SpaceBarLift) {
        guard let data = try? JSONEncoder().encode(self) else { return }
        defaults?.set(data, forKey: Self.key(lift))
    }

    public static func clear(in defaults: UserDefaults?, lift: SpaceBarLift) {
        defaults?.removeObject(forKey: key(lift))
    }
}
