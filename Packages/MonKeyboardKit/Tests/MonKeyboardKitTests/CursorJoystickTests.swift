import CoreGraphics
import Testing
@testable import MonKeyboardKit

@Suite struct CursorJoystickTests {
    /// Anchor in the middle of a 400 pt keyboard: 200 pt of reach each side.
    private func centred() -> CursorJoystick { CursorJoystick(anchor: 200, width: 400) }

    /// Seconds of 60 Hz ticks with the finger held at `x`.
    private func hold(_ stick: inout CursorJoystick, at x: CGFloat, for seconds: CGFloat) -> Int {
        var total = stick.moveFinger(to: x).steps
        for _ in 0..<Int(seconds * 60) { total += stick.advance(by: 1.0 / 60) }
        return total
    }

    @Test func restsInTheDeadZone() {
        var stick = centred()
        #expect(hold(&stick, at: 205, for: 2) == 0)
        #expect(hold(&stick, at: 192, for: 2) == 0)
    }

    @Test func leavingTheDeadZoneStepsOnceImmediately() {
        var stick = centred()
        #expect(stick.moveFinger(to: 215).steps == 1)
        // Further out on the same side is no new first step.
        #expect(stick.moveFinger(to: 230).steps == 0)
        #expect(stick.moveFinger(to: 200).stopped)
        #expect(stick.moveFinger(to: 185).steps == -1)
    }

    @Test func nudgeOutAndBackIsExactlyOneCharacter() {
        var stick = centred()
        var moved = stick.moveFinger(to: 214).steps
        for _ in 0..<6 { moved += stick.advance(by: 1.0 / 60) } // 0.1 s out
        _ = stick.moveFinger(to: 200)
        moved += stick.advance(by: 1)
        #expect(moved == 1)
    }

    @Test func pullingBackSlowsButNeverReverses() {
        var stick = centred()
        _ = stick.moveFinger(to: 390)
        var steps: [Int] = []
        for x in stride(from: CGFloat(390), through: 212, by: -6) {
            steps.append(stick.moveFinger(to: x).steps + stick.advance(by: 1.0 / 60))
        }
        #expect(steps.allSatisfy { $0 >= 0 }, "\(steps)")
    }

    @Test func speedRampsSlowNearAnchorFullAtEachEdge() {
        let stick = centred()
        let third = stick.speed(at: 210 + 190.0 / 3)
        #expect(third > 11 && third < 14, "a third of the reach: \(third)/s")
        #expect(stick.speed(at: 400) == stick.maxSpeed)
        #expect(stick.speed(at: 0) == stick.maxSpeed)
        #expect(stick.speed(at: 500) == stick.maxSpeed, "past the edge clamps")
        var previous: CGFloat = 0
        for x in stride(from: CGFloat(211), through: 400, by: 5) {
            #expect(stick.speed(at: x) >= previous)
            previous = stick.speed(at: x)
        }
    }

    @Test func eachSideRampsOverItsOwnReach() {
        // Anchor near the left: 80 pt to the left edge, 320 pt to the right.
        let stick = CursorJoystick(anchor: 80, width: 400)
        #expect(stick.speed(at: 0) == stick.maxSpeed)
        #expect(stick.speed(at: 400) == stick.maxSpeed)
        // Halfway along each side's ramp is the same speed.
        let leftHalf = stick.speed(at: 80 - 10 - 35)
        let rightHalf = stick.speed(at: 80 + 10 + 155)
        #expect(abs(leftHalf - rightHalf) < 0.001)
    }

    @Test func holdingAtTheEdgeRunsAtFullSpeed() {
        var stick = centred()
        let moved = hold(&stick, at: 400, for: 1)
        #expect(moved >= 80 && moved <= 81, "1 s at the edge: \(moved)")
        var left = centred()
        let back = hold(&left, at: 0, for: 1)
        #expect(back <= -80 && back >= -81)
    }

    @Test func anchorHardAgainstAnEdgeStillWorks() {
        var stick = CursorJoystick(anchor: 4, width: 400)
        #expect(stick.speed(at: 0) == 0, "inside the dead zone")
        #expect(stick.moveFinger(to: 30).steps == 1)
    }
}
