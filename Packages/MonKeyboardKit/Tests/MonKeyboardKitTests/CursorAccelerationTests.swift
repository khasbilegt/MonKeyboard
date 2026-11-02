import CoreGraphics
import Testing
@testable import MonKeyboardKit

@Suite struct CursorAccelerationTests {
    /// Drag `distance` points at a steady `speed` in 120 Hz events.
    private func drag(_ distance: CGFloat, atSpeed speed: CGFloat) -> CGFloat {
        var acceleration = CursorAcceleration()
        let dt = 1.0 / 120
        let step = speed * CGFloat(dt)
        var chars: CGFloat = 0
        for _ in 0..<Int((distance / step).rounded()) {
            chars += acceleration.characters(forTravel: step, over: dt)
        }
        return chars
    }

    @Test func slowDragIsOneToOne() {
        // 90 pt slowly = 10 characters at 9 pt each, exactly as before.
        #expect(abs(drag(90, atSpeed: 100) - 10) < 0.01)
    }

    @Test func quickFlickTravelsFurther() {
        let slow = drag(90, atSpeed: 100)
        let fast = drag(90, atSpeed: 1500)
        #expect(fast > slow * 3, "fast \(fast) vs slow \(slow)")
        #expect(fast <= slow * CursorAcceleration().maxGain + 0.01)
    }

    @Test func gainRisesSmoothlyWithSpeed() {
        let a = CursorAcceleration()
        #expect(a.gain(atSpeed: 0) == 1)
        #expect(a.gain(atSpeed: a.slowSpeed) == 1)
        #expect(a.gain(atSpeed: a.fastSpeed) == a.maxGain)
        #expect(a.gain(atSpeed: 10_000) == a.maxGain)
        var previous: CGFloat = 1
        for speed in stride(from: CGFloat(0), through: 1500, by: 25) {
            let g = a.gain(atSpeed: speed)
            #expect(g >= previous)
            previous = g
        }
    }

    @Test func directionIsKept() {
        var a = CursorAcceleration()
        #expect(a.characters(forTravel: -9, over: 1) < 0)
    }

    @Test func oneJitteryEventDoesNotSpikeTheGain() {
        var a = CursorAcceleration()
        for _ in 0..<12 { _ = a.characters(forTravel: 1, over: 1.0 / 120) } // 120 pt/s
        _ = a.characters(forTravel: 12, over: 1.0 / 120) // a single 1440 pt/s blip
        #expect(a.gain(atSpeed: a.speed) < 2, "smoothed speed \(a.speed)")
    }
}
