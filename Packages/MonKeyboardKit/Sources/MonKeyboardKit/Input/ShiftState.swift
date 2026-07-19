import Foundation

public enum ShiftState: Equatable, Sendable {
    case lowercase
    /// One-shot shift; reverts to lowercase after the next letter.
    case shifted
    /// Engaged by double-tapping shift; stays until tapped again.
    case capsLock

    public var isUppercased: Bool { self != .lowercase }
}
