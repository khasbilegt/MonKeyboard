import Foundation

/// Space-bar cursor mode's engine: applies horizontal character steps and
/// vertical hard-line steps to a `TextProxy` whose visible context may be a
/// truncated window of the document.
///
/// `UITextDocumentProxy` exposes a bounded context, often cut at a sentence
/// boundary. An algorithm that trusts one snapshot mistakes the window edge
/// for a line boundary and lurches to a sentence start. When every boundary
/// a move needs is visible, it lands as a single offset (no latency); when
/// one isn't, the navigator *walks* the cursor there in window-sized hops,
/// re-reading the context between hops — `whenContextSettles` is the
/// read-after-write barrier for the real proxy's lagging context.
///
/// Vertical moves steer toward a goal column — the column where the drag
/// began — so crossing a short line doesn't lose the lane (system caret
/// behavior). Moves queue: each line step runs to completion before the
/// next starts, with horizontal steps slotting in between.
public final class LineNavigator {

    private let proxy: TextProxy
    /// The queue drained — the owner re-derives state from settled context.
    public var onIdle: (() -> Void)?
    /// True while a walk is in flight. Host-driven synchronizations should
    /// ignore the transient cursor positions walking creates.
    public private(set) var isActive = false

    /// Characters one line move may traverse before giving up and restoring
    /// the starting position — bounds latency (and teleport distance) when
    /// no hard newline is within reach, e.g. a long soft-wrapped paragraph.
    static let walkBudget = 600

    private var goalColumn: Int?
    private var pendingChars = 0
    private var pendingLines = 0

    public init(proxy: TextProxy) {
        self.proxy = proxy
    }

    /// A new cursor-mode session steers by its own column.
    public func resetGoalColumn() {
        goalColumn = nil
    }

    /// Horizontal step. Deliberate sideways motion also picks a new lane.
    public func move(chars: Int) {
        goalColumn = nil
        pendingChars += chars
        pump()
    }

    /// Vertical step: ±n hard lines, one queued move per line.
    public func move(lines: Int) {
        pendingLines += lines
        pump()
    }

    private func pump() {
        guard !isActive else { return }
        if pendingChars != 0 {
            proxy.adjustPosition(by: pendingChars)
            pendingChars = 0
        }
        guard pendingLines != 0 else {
            proxy.whenContextSettles { [weak self] in
                guard let self, !self.isActive else { return }
                self.onIdle?()
            }
            return
        }
        let direction = pendingLines > 0 ? 1 : -1
        pendingLines -= direction
        isActive = true
        proxy.whenContextSettles { [weak self] in
            guard let self else { return }
            let walk = Walk { [weak self] in
                guard let self else { return }
                self.isActive = false
                self.pump()
            }
            if direction < 0 {
                self.moveUp(walk)
            } else {
                self.moveDown(walk)
            }
        }
    }

    // MARK: - One line up / down

    /// Per-move bookkeeping: budget left, net offset applied (so an
    /// exhausted walk can restore the starting position), and the move's
    /// completion.
    private final class Walk {
        var budget = LineNavigator.walkBudget
        var net = 0
        let completion: () -> Void
        init(_ completion: @escaping () -> Void) { self.completion = completion }
    }

    private func moveUp(_ walk: Walk) {
        let before = Array(proxy.textBeforeCursor ?? "")
        if before.isEmpty { return walk.completion() } // document start
        if let newline = before.lastIndex(of: "\n") {
            let column = before.count - 1 - newline
            let goal = lockGoal(column: column)
            if let previous = before[..<newline].lastIndex(of: "\n") {
                // Both boundaries visible: land in one offset.
                let length = newline - previous - 1
                return land(walk, by: -(column + 1 + length - min(goal, length)))
            }
        }
        // Walk: to the line start (locking the column), over the "\n" to
        // the previous line's end, to *its* start (measuring the line),
        // then forward to the goal column.
        walkBackToLineStart(walk) { [weak self] column in
            guard let self else { return }
            let goal = self.lockGoal(column: column)
            if (self.proxy.textBeforeCursor ?? "").isEmpty {
                return walk.completion() // first line: clamp to document start
            }
            self.step(walk, by: -1) {
                self.walkBackToLineStart(walk) { length in
                    self.land(walk, by: min(goal, length))
                }
            }
        }
    }

    private func moveDown(_ walk: Walk) {
        guard let goal = downGoal() else {
            // The window hides the line start, so the column is unknowable
            // from here: establish it at the line start, then cross forward.
            return walkBackToLineStart(walk) { [weak self] column in
                guard let self else { return }
                self.crossDown(walk, toward: self.lockGoal(column: column))
            }
        }
        goalColumn = goal
        let after = Array(proxy.textAfterCursor ?? "")
        if let newline = after.firstIndex(of: "\n") {
            let rest = after[(newline + 1)...]
            if let terminator = rest.firstIndex(of: "\n") {
                // Next line fully visible: land in one offset.
                return land(walk, by: newline + 1 + min(goal, terminator - newline - 1))
            }
            if rest.count >= goal {
                // Enough of the next line visible to reach the goal column.
                return land(walk, by: newline + 1 + goal)
            }
        }
        crossDown(walk, toward: goal)
    }

    /// The column to steer toward, when knowable without moving: a locked
    /// goal, or the distance to a visible line boundary behind the cursor.
    private func downGoal() -> Int? {
        if let goal = goalColumn { return goal }
        let before = Array(proxy.textBeforeCursor ?? "")
        if before.isEmpty { return 0 } // document start
        guard let newline = before.lastIndex(of: "\n") else { return nil }
        return before.count - 1 - newline
    }

    /// Walks over the current line's "\n" and advances toward the goal.
    private func crossDown(_ walk: Walk, toward goal: Int) {
        walkForwardOverNewline(walk) { [weak self] crossed in
            guard let self else { return }
            guard crossed else {
                return walk.completion() // last line: the walk stopped at the document end (the clamp)
            }
            self.advance(walk, toward: goal, advanced: 0)
        }
    }

    // MARK: - Walking primitives

    /// Walks the cursor to the start of its line — just past the nearest
    /// "\n", or the document start — and reports the distance traversed:
    /// the starting column, or the line's length when entered from its end.
    private func walkBackToLineStart(
        _ walk: Walk, walked: Int = 0, _ found: @escaping (Int) -> Void
    ) {
        let before = Array(proxy.textBeforeCursor ?? "")
        if before.isEmpty { return found(walked) }
        if let newline = before.lastIndex(of: "\n") {
            let distance = before.count - 1 - newline
            if distance == 0 { return found(walked) }
            step(walk, by: -distance) { found(walked + distance) }
        } else {
            step(walk, by: -before.count) { [weak self] in
                self?.walkBackToLineStart(walk, walked: walked + before.count, found)
            }
        }
    }

    /// Walks forward past the next "\n"; reports false when the document
    /// ends first (the cursor rests at the end).
    private func walkForwardOverNewline(_ walk: Walk, _ found: @escaping (Bool) -> Void) {
        let after = Array(proxy.textAfterCursor ?? "")
        if after.isEmpty { return found(false) }
        if let newline = after.firstIndex(of: "\n") {
            step(walk, by: newline + 1) { found(true) }
        } else {
            step(walk, by: after.count) { [weak self] in
                self?.walkForwardOverNewline(walk, found)
            }
        }
    }

    /// From a line start, advances toward the goal column, stopping at the
    /// line's "\n" or the document end.
    private func advance(_ walk: Walk, toward goal: Int, advanced: Int) {
        guard advanced < goal else { return walk.completion() }
        let after = Array(proxy.textAfterCursor ?? "")
        if after.isEmpty { return walk.completion() } // document end
        let newline = after.firstIndex(of: "\n")
        let stride = min(goal - advanced, newline ?? after.count)
        if advanced + stride == goal || newline != nil {
            return land(walk, by: stride) // goal reached, or the line truly ends first
        }
        step(walk, by: stride) { [weak self] in
            self?.advance(walk, toward: goal, advanced: advanced + stride)
        }
    }

    /// One traversal hop: charge the budget, move, and wait for the context
    /// to catch up before `next` reads it. An exhausted budget ends the
    /// whole move instead, restoring the starting position.
    private func step(_ walk: Walk, by offset: Int, then next: @escaping () -> Void) {
        guard offset != 0 else { return next() }
        walk.budget -= abs(offset)
        guard walk.budget >= 0 else { return bail(walk) }
        walk.net += offset
        proxy.adjustPosition(by: offset)
        proxy.whenContextSettles(next)
    }

    /// Final positioning move — nothing re-reads context inside this move,
    /// and the next queued move settles before reading anyway.
    private func land(_ walk: Walk, by offset: Int) {
        if offset != 0 { proxy.adjustPosition(by: offset) }
        walk.completion()
    }

    /// Ran out of budget mid-walk (no newline within reach): put the cursor
    /// back and drop the queue — further steps would fail the same way.
    private func bail(_ walk: Walk) {
        pendingLines = 0
        if walk.net != 0 { proxy.adjustPosition(by: -walk.net) }
        walk.completion()
    }

    /// Vertical moves steer toward the first move's column until horizontal
    /// motion or a new session picks a new lane.
    private func lockGoal(column: Int) -> Int {
        let goal = goalColumn ?? column
        goalColumn = goal
        return goal
    }
}
