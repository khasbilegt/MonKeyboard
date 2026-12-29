import UIKit
import XCTest

/// Regression: presses in the gaps between keys must always resolve to the
/// nearest key (cross-gap between н/г/х/р, row gaps, column gaps).
final class GapPressUITests: XCTestCase {

    @MainActor
    func testGapPressesRegister() throws {
        let app = XCUIApplication.monKeyboard()
        app.launch()
        app.openKeyboardLab()
        let output = app.staticTexts["labOutput"]
        XCTAssertTrue(output.waitForExistence(timeout: 10))

        let n = app.descendants(matching: .any).matching(NSPredicate(format: "label == 'н'")).firstMatch
        let g = app.descendants(matching: .any).matching(NSPredicate(format: "label == 'г'")).firstMatch
        let x = app.descendants(matching: .any).matching(NSPredicate(format: "label == 'х'")).firstMatch
        XCTAssertTrue(n.waitForExistence(timeout: 5))

        // Dead center of the cross-gap between н, г (row 1) and х, р (row 2).
        let crossX = (n.frame.maxX + g.frame.minX) / 2
        let crossY = (n.frame.maxY + x.frame.minY) / 2
        let window = app.windows.firstMatch
        func tapAt(_ px: CGFloat, _ py: CGFloat) {
            window.coordinate(withNormalizedOffset: .zero)
                .withOffset(CGVector(dx: px, dy: py))
                .tap()
        }

        // 1) cross-gap between four keys
        tapAt(crossX, crossY)
        // 2) horizontal gap between н and г
        tapAt(crossX, n.frame.midY)
        // 3) vertical gap between н and х
        tapAt(n.frame.midX, crossY)

        let typed = output.label.trimmingCharacters(in: .whitespaces)
        XCTAssertEqual(typed.count, 3, "gap presses lost: got '\(typed)'")
    }

    @MainActor
    func testSpaceBarEdgesTypeSpace() throws {
        let app = XCUIApplication.monKeyboard()
        app.launch()
        app.openKeyboardLab()
        let output = app.staticTexts["labOutput"]
        XCTAssertTrue(output.waitForExistence(timeout: 10))

        let space = app.descendants(matching: .any).matching(NSPredicate(format: "label == 'зай'")).firstMatch
        XCTAssertTrue(space.waitForExistence(timeout: 5))
        let window = app.windows.firstMatch

        // A letter first, then presses just inside both space-bar edges.
        app.descendants(matching: .any).matching(NSPredicate(format: "label == 'а'")).firstMatch.tap()
        for x in [space.frame.minX + 4, space.frame.maxX - 4] {
            window.coordinate(withNormalizedOffset: .zero)
                .withOffset(CGVector(dx: x, dy: space.frame.midY))
                .tap()
        }
        // Both edge presses registering as SPACE yields "А" + two spaces.
        // (Not a full stop: XCUITest's two taps are slower than the 0.25 s
        // double-tap window, and two slow spaces are two spaces.)
        XCTAssertEqual(output.label, "А  ", "space edges misrouted: '\(output.label)'")
        // And the letters layer must still be up (123 would mean layer switch).
        XCTAssertTrue(app.descendants(matching: .any)
            .matching(NSPredicate(format: "label == 'ө'")).firstMatch.exists,
            "left space edge switched layers")
    }

    // MARK: - TEMPORARY recording, to be removed before merging

    /// What the first test of a run measured of the system's US space bar,
    /// for the tests after it (they run in the order of their names): the
    /// keycap's top and bottom and the lowest tap that typed a space, in
    /// points from the top of the screen.
    @MainActor private static var systemSpaceBar: (top: CGFloat, bottom: CGFloat, reach: CGFloat)?
    /// Where the real extension's space bar was seen to end.
    @MainActor private static var extensionEdge: CGFloat?

    private static let words = ["би", "өнөөдөр", "гэртээ", "ном", "уншиж", "сууж", "байна"]
    /// Where the spaces of the sentence land, in points from the lower edge
    /// of the US space bar: five in its lowest third, one just under it.
    private static let offsets: [CGFloat] = [-9, -1, -5, 2, -3, -7]
    /// And not all in one place along the bar.
    private static let across: [CGFloat] = [-34, 22, -10, 40, 4, -24]

    private func now() -> Double { Date().timeIntervalSince1970 }

    /// One line of facts about a step, with the time it began and ended, and
    /// with `shot` a picture of the whole screen. Both stay in the result.
    @MainActor
    private func record(
        _ step: Int, since began: Double, _ note: String, into log: inout [String], shot: Bool = true
    ) {
        let ended = now()
        if shot {
            let picture = XCTAttachment(screenshot: XCUIScreen.main.screenshot(), quality: .original)
            picture.name = String(format: "rec-%02d", step)
            picture.lifetime = .keepAlways
            add(picture)
        }
        log.append(String(format: "%02d\t%.3f\t%.3f\t", step, began, ended) + note)
    }

    /// The log so far. Kept more than once in a test: the longest is the last.
    @MainActor
    private func keep(_ log: [String]) {
        let text = XCTAttachment(string: log.joined(separator: "\n"))
        text.name = "rec-log"
        text.lifetime = .keepAlways
        add(text)
    }

    /// The run of one colour up and down from a point of the screen as it is
    /// drawn now, in points: the top and bottom of the keycap the point is on.
    @MainActor
    private func drawnExtent(x: CGFloat, y: CGFloat, screenWidth: CGFloat) -> (top: CGFloat, bottom: CGFloat)? {
        guard let image = XCUIScreen.main.screenshot().image.cgImage, let data = image.dataProvider?.data,
              let bytes = CFDataGetBytePtr(data) else { return nil }
        let scale = CGFloat(image.width) / screenWidth
        let step = image.bitsPerPixel / 8, row = image.bytesPerRow
        let column = Int(x * scale), start = Int(y * scale)
        guard column >= 0, column < image.width, start >= 0, start < image.height else { return nil }
        func pixel(_ line: Int) -> [Int] { (0..<3).map { Int(bytes[line * row + column * step + $0]) } }
        let colour = pixel(start)
        func same(_ line: Int) -> Bool { zip(pixel(line), colour).allSatisfy { abs($0 - $1) <= 14 } }
        var top = start, bottom = start
        while top > 0, same(top - 1) { top -= 1 }
        while bottom < image.height - 1, same(bottom + 1) { bottom += 1 }
        return (CGFloat(top) / scale, CGFloat(bottom + 1) / scale)
    }

    /// The US space bar: as the first test of this run measured it, as the
    /// run was told (`TEST_RUNNER_US_BAR=top,bottom,reach`), or as it is on an
    /// iPhone 17 with iOS 26.5.
    @MainActor
    private func usSpaceBar(log: inout [String]) -> (top: CGFloat, bottom: CGFloat, reach: CGFloat) {
        if let measured = Self.systemSpaceBar {
            log.append("us\ttop=\(measured.top)\tbottom=\(measured.bottom)\treach=\(measured.reach)\tfrom=this run")
            return measured
        }
        let told = (ProcessInfo.processInfo.environment["US_BAR"] ?? "").split(separator: ",").compactMap { Double($0) }
        if told.count == 3 {
            log.append("us\ttop=\(told[0])\tbottom=\(told[1])\treach=\(told[2])\tfrom=US_BAR")
            return (CGFloat(told[0]), CGFloat(told[1]), CGFloat(told[2]))
        }
        log.append("us\ttop=753.0\tbottom=796.0\treach=812.0\tfrom=iOS 26.5")
        return (753, 796, 812)
    }

    // MARK: Settings

    @MainActor
    private func settingsRow(_ label: String, in settings: XCUIApplication) -> XCUIElement {
        settings.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH %@", label)).firstMatch
    }

    @MainActor
    private func tapSettingsRow(_ label: String, in settings: XCUIApplication, swipes limit: Int) -> Bool {
        let element = settingsRow(label, in: settings)
        var swipes = 0
        while !element.waitForExistence(timeout: swipes == 0 ? 5 : 1), swipes < limit {
            settings.swipeUp()
            swipes += 1
        }
        guard element.exists else { return false }
        element.tap()
        return true
    }

    /// Settings on its list of keyboards, from whichever page it opens on.
    @MainActor
    private func openKeyboardsList(notes: inout [String]) -> XCUIApplication? {
        let settings = XCUIApplication(bundleIdentifier: "com.apple.Preferences")
        settings.launch()
        Thread.sleep(forTimeInterval: 3)
        let steps = ["General", "Keyboard", "Keyboards,", "Add New Keyboard"]
        // Settings can come back on the page it was left on: go on from the deepest one showing.
        var from = 0
        for index in stride(from: steps.count - 1, through: 0, by: -1) where settingsRow(steps[index], in: settings).exists {
            from = index
            break
        }
        notes.append("settings\topens at \(steps[from])")
        for label in steps[from..<3] {
            let found = tapSettingsRow(label, in: settings, swipes: 6)
            notes.append("row\t\(label)\t\(found)")
            guard found else { return nil }
        }
        guard settingsRow("Add New Keyboard", in: settings).waitForExistence(timeout: 5) else {
            notes.append("row\tAdd New Keyboard\tfalse")
            return nil
        }
        return settings
    }

    /// Our keyboard as the only one, so that it is the one that comes up
    /// (docs/TESTING-THE-EXTENSION.md). What was done, for the log.
    @MainActor
    private func leaveOnlyOurKeyboard() -> [String] {
        var notes: [String] = []
        guard let settings = openKeyboardsList(notes: &notes) else { return notes }
        if settingsRow("MonKeyboard", in: settings).exists {
            notes.append("row\tMonKeyboard\talready there")
        } else {
            let added = tapSettingsRow("Add New Keyboard", in: settings, swipes: 6)
                && tapSettingsRow("MonKeyboard", in: settings, swipes: 10)
            notes.append("row\tMonKeyboard\tadded=\(added)")
            Thread.sleep(forTimeInterval: 2)
        }
        for _ in 0..<6 {
            let others = settings.cells.allElementsBoundByIndex.filter { cell in
                let label = cell.label.isEmpty ? cell.staticTexts.firstMatch.label : cell.label
                return !label.isEmpty && !label.contains("MonKeyboard") && !label.hasPrefix("Add New")
            }
            guard let cell = others.first else { break }
            let label = cell.label.isEmpty ? cell.staticTexts.firstMatch.label : cell.label
            cell.swipeLeft()
            let delete = settings.buttons["Delete"].firstMatch
            let deleted = delete.waitForExistence(timeout: 3)
            if deleted { delete.tap() }
            notes.append("delete\t\(label)\t\(deleted)")
            Thread.sleep(forTimeInterval: 1)
            if !deleted { break }
        }
        notes.append("keyboards\t" + settings.cells.allElementsBoundByIndex.map { cell in
            cell.label.isEmpty ? cell.staticTexts.firstMatch.label : cell.label
        }.joined(separator: " | "))
        return notes
    }

    // MARK: The system's keyboards

    /// The system keyboard that is up: where its keys are, where its space
    /// bar is drawn, then a ladder of taps from inside the bar to well under
    /// it, to see how far down a tap still types a space.
    @MainActor
    private func probeSystemKeyboard(
        _ name: String, in app: XCUIApplication, typingInto field: XCUIElement, notes: [String] = []
    ) throws {
        var log = ["system\tname=\(name)\tscreen=\(app.frame.width)x\(app.frame.height)"] + notes
        var keys: [(label: String, frame: CGRect)] = []
        func walk(_ node: any XCUIElementSnapshot) {
            let frame = node.frame
            if !node.label.isEmpty || node.elementType == .keyboard {
                log.append("node\t\(node.elementType.rawValue)\t\(node.label)\t"
                           + "\(frame.minX),\(frame.minY),\(frame.width),\(frame.height)")
            }
            if node.elementType == .key || node.elementType == .button, frame.width > 0 {
                keys.append((node.label, frame))
            }
            for child in node.children { walk(child) }
        }
        walk(try app.keyboards.firstMatch.snapshot())
        var step = 0
        record(step, since: now(), "start", into: &log)
        keep(log)
        // The space bar is the widest key of the lowest row; any key of the
        // top row types a letter.
        let tops = keys.map { $0.frame.minY }
        guard let lowest = tops.max(), let highest = tops.min(),
              let bar = keys.filter({ abs($0.frame.minY - lowest) < 1 })
                  .max(by: { $0.frame.width < $1.frame.width })?.frame,
              let letter = keys.first(where: { abs($0.frame.minY - highest) < 1 && $0.label.count == 1 })?.frame
        else {
            XCTFail("no keys on the system keyboard")
            return
        }
        log.append("bar\t\(bar.minX),\(bar.minY),\(bar.width),\(bar.height)")
        let cap = drawnExtent(x: bar.midX, y: bar.midY, screenWidth: app.frame.width)
        log.append("cap\t\(cap?.top ?? -1),\(cap?.bottom ?? -1)")
        let origin = app.coordinate(withNormalizedOffset: .zero)
        var reach = bar.minY
        for y in stride(from: bar.maxY - 30, through: bar.maxY + 30, by: 2) {
            origin.withOffset(CGVector(dx: letter.midX, dy: letter.midY)).tap()
            let before = field.value as? String ?? ""
            let began = now()
            origin.withOffset(CGVector(dx: bar.midX, dy: y)).tap()
            let after = field.value as? String ?? ""
            let typed = after.count > before.count && after.hasSuffix(" ")
            if typed { reach = max(reach, y) }
            step += 1
            record(step, since: began, "space\t\(bar.midX),\(y)\t\(typed ? "SPACE" : "nothing")\t\(after.suffix(12))",
                   into: &log, shot: step % 10 == 0)
        }
        log.append("usbar\t\(cap?.top ?? bar.minY + 1),\(cap?.bottom ?? bar.minY + 44),\(reach)")
        if name == "US" {
            Self.systemSpaceBar = (cap?.top ?? bar.minY + 1, cap?.bottom ?? bar.minY + 44, reach)
        }
        keep(log)
    }

    @MainActor
    func testRecord1SystemUS() throws {
        let app = XCUIApplication.monKeyboard()
        app.launch()
        let field = app.textFields.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 30))
        field.tap()
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 30))
        Thread.sleep(forTimeInterval: 2)
        try probeSystemKeyboard("US", in: app, typingInto: field)
    }

    /// The system's own Mongolian keyboard, added in Settings first.
    @MainActor
    func testRecord2SystemMongolian() throws {
        let app = XCUIApplication.monKeyboard()
        app.launch()
        app.terminate()
        var notes: [String] = []
        if let settings = openKeyboardsList(notes: &notes) {
            let added = tapSettingsRow("Add New Keyboard", in: settings, swipes: 6)
                && tapSettingsRow("Mongolian", in: settings, swipes: 40)
            notes.append("row\tMongolian\tadded=\(added)")
            Thread.sleep(forTimeInterval: 2)
        }
        record(90, since: now(), "settings", into: &notes)

        app.launch()
        let field = app.textFields.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 30))
        field.tap()
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 30))
        Thread.sleep(forTimeInterval: 2)
        let cyrillic = app.keyboards.keys.matching(NSPredicate(format: "label ==[c] %@", "ф")).firstMatch
        let globe = app.buttons["Next keyboard"]
        let origin = app.coordinate(withNormalizedOffset: .zero)
        var switches = 0
        while !cyrillic.exists, switches < 4 {
            if globe.exists {
                globe.tap()
            } else {
                // Where the dock's left button is on a phone without a home button.
                origin.withOffset(CGVector(dx: 42, dy: app.frame.height - 41)).tap()
            }
            switches += 1
            Thread.sleep(forTimeInterval: 1.5)
        }
        notes.append("switches\t\(switches)\tglobe=\(globe.exists)\tcyrillic=\(cyrillic.exists)")
        guard cyrillic.exists else {
            record(91, since: now(), "no Mongolian keyboard", into: &notes)
            keep(notes)
            XCTFail("the system's Mongolian keyboard did not come up")
            return
        }
        try probeSystemKeyboard("Mongolian", in: app, typingInto: field, notes: notes)
    }

    // MARK: Our keyboard, the real extension

    /// Where the Lab draws its keys, by their labels, and its keyboard's edge.
    /// The extension draws the same keyboard, moved to its own window.
    @MainActor
    private func labKeys(in app: XCUIApplication) throws -> (frames: [String: CGRect], edge: CGFloat) {
        app.openKeyboardLab()
        let space = app.descendants(matching: .any).matching(NSPredicate(format: "label == %@", "зай")).firstMatch
        XCTAssertTrue(space.waitForExistence(timeout: 30))
        var frames: [String: CGRect] = [:]
        func walk(_ node: any XCUIElementSnapshot) {
            if !node.label.isEmpty, node.label.count <= 5, node.frame.width > 0, frames[node.label] == nil {
                frames[node.label] = node.frame
            }
            for child in node.children { walk(child) }
        }
        walk(try app.snapshot())
        frames["зай"] = space.frame
        return (frames, space.frame.maxY)
    }

    /// The real extension up in the app's text field, as the only keyboard,
    /// and where its keys are: the Lab's, moved by `shift`.
    @MainActor
    private func raiseOurKeyboard(
        _ app: XCUIApplication, log: inout [String]
    ) throws -> (field: XCUIElement, keys: [String: CGRect], edge: CGFloat) {
        app.launch()
        let lab = try labKeys(in: app)
        app.terminate()
        log += leaveOnlyOurKeyboard()
        record(90, since: now(), "settings", into: &log)
        app.launch()
        let field = app.textFields.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 30))
        field.tap()
        Thread.sleep(forTimeInterval: 4)
        // On phones without a home button iOS ends a keyboard extension's
        // window 75 pt above the bottom of the screen.
        let assumed = app.frame.height - 75
        let shift = assumed - lab.edge
        var keys: [String: CGRect] = [:]
        for (label, frame) in lab.frames { keys[label] = frame.offsetBy(dx: 0, dy: shift) }
        var edge = assumed
        if let bar = keys["зай"], let cap = drawnExtent(x: bar.midX, y: bar.midY, screenWidth: app.frame.width) {
            log.append("cap\t\(cap.top),\(cap.bottom)")
            // The bar is drawn down to the window's edge.
            if abs(cap.bottom - assumed) < 12 {
                edge = cap.bottom
                Self.extensionEdge = edge
            }
        }
        log.insert("ours\tscreen=\(app.frame.width)x\(app.frame.height)\tedge=\(edge)\tassumed=\(assumed)\tlab=\(lab.edge)", at: 0)
        for label in ["ү", "й", "я", "м", "123", "зай", "буцах"] {
            guard let frame = keys[label] else { continue }
            log.append("key\t\(label)\t\(frame.minX),\(frame.minY),\(frame.width),\(frame.height)")
        }
        log.append("keyboards\t\(app.keyboards.count)\tkeys=\(app.keyboards.keys.count)")
        return (field, keys, edge)
    }

    /// Where the real extension takes a tap: a ladder down the middle of the
    /// space bar, from the row above it to well under the keyboard.
    @MainActor
    func testRecord3ExtensionWhere() throws {
        let app = XCUIApplication.monKeyboard()
        var log: [String] = []
        let ours = try raiseOurKeyboard(app, log: &log)
        _ = usSpaceBar(log: &log)
        var step = 0
        record(step, since: now(), "start", into: &log)
        keep(log)
        guard let bar = ours.keys["зай"], let letter = ours.keys["а"] else {
            XCTFail("the Lab's keys were not found")
            return
        }
        let origin = app.coordinate(withNormalizedOffset: .zero)
        let height = app.frame.height
        for y in stride(from: height - 136, through: height - 44, by: 2) {
            origin.withOffset(CGVector(dx: letter.midX, dy: letter.midY)).tap()
            let before = ours.field.value as? String ?? ""
            let began = now()
            origin.withOffset(CGVector(dx: bar.midX, dy: y)).tap()
            let after = ours.field.value as? String ?? ""
            var typed = "nothing"
            if after.count > before.count {
                let added = String(after.suffix(after.count - before.count))
                typed = added == " " ? "SPACE" : "typed:\(added)"
            } else if after != before {
                typed = "changed"
            }
            step += 1
            record(step, since: began, "space\t\(bar.midX),\(y)\t\(typed)\t\(after.suffix(12))",
                   into: &log, shot: step % 10 == 0)
        }
        keep(log)
    }

    /// The sentence on the real extension, each space tapped where the lower
    /// part of the US space bar is on the screen.
    @MainActor
    func testRecord4ExtensionSession() throws {
        let app = XCUIApplication.monKeyboard()
        var log: [String] = []
        let ours = try raiseOurKeyboard(app, log: &log)
        let us = usSpaceBar(log: &log)
        guard let bar = ours.keys["зай"] else {
            XCTFail("the Lab's keys were not found")
            return
        }
        var step = 0
        record(step, since: now(), "start", into: &log)
        let origin = app.coordinate(withNormalizedOffset: .zero)
        func text() -> String { ours.field.value as? String ?? "" }
        for (index, word) in Self.words.enumerated() {
            for letter in word {
                guard let at = ours.keys[String(letter)] else { continue }
                let began = now()
                origin.withOffset(CGVector(dx: at.midX, dy: at.midY)).tap()
                step += 1
                record(step, since: began, "key\t\(at.midX),\(at.midY)\t\(letter)\t\(text())", into: &log, shot: false)
            }
            guard index < Self.offsets.count else { break }
            let x = bar.midX + Self.across[index]
            let y = us.bottom + Self.offsets[index]
            let began = now()
            origin.withOffset(CGVector(dx: x, dy: y)).tap()
            step += 1
            record(step, since: began, "space\t\(x),\(y)\t\(Self.offsets[index])\t\(text())", into: &log)
            keep(log)
        }
        // An ordinary space, in the middle of the bar, ends the sentence.
        let began = now()
        origin.withOffset(CGVector(dx: bar.midX, dy: bar.midY)).tap()
        step += 1
        record(step, since: began, "space\t\(bar.midX),\(bar.midY)\tmiddle\t\(text())", into: &log)
        keep(log)
        XCTFail("On purpose: Xcode keeps its screen recording of a test that failed.")
    }

    /// The same sentence in the Lab, whose keyboard ends at its own edge:
    /// the taps are as far from that edge as they are from the extension's.
    @MainActor
    func testRecord5LabSession() throws {
        let app = XCUIApplication.monKeyboard()
        app.launch()
        let lab = try labKeys(in: app)
        let output = app.staticTexts["labOutput"]
        XCTAssertTrue(output.waitForExistence(timeout: 30))
        guard let bar = lab.frames["зай"] else {
            XCTFail("the Lab's keys were not found")
            return
        }
        let edge = lab.edge
        var log = ["ours\tscreen=\(app.frame.width)x\(app.frame.height)\tedge=\(edge)"]
        let us = usSpaceBar(log: &log)
        let real = Self.extensionEdge ?? app.frame.height - 75
        log.append("real\tedge=\(real)")
        for label in ["ү", "й", "я", "м", "123", "зай", "буцах"] {
            guard let frame = lab.frames[label] else { continue }
            log.append("key\t\(label)\t\(frame.minX),\(frame.minY),\(frame.width),\(frame.height)")
        }
        var step = 0
        record(step, since: now(), "start", into: &log)
        let origin = app.coordinate(withNormalizedOffset: .zero)
        for (index, word) in Self.words.enumerated() {
            for letter in word {
                guard let at = lab.frames[String(letter)] else { continue }
                let began = now()
                origin.withOffset(CGVector(dx: at.midX, dy: at.midY)).tap()
                step += 1
                record(step, since: began, "key\t\(at.midX),\(at.midY)\t\(letter)\t\(output.label)",
                       into: &log, shot: false)
            }
            guard index < Self.offsets.count else { break }
            let x = bar.midX + Self.across[index]
            let y = edge + (us.bottom + Self.offsets[index] - real)
            let began = now()
            origin.withOffset(CGVector(dx: x, dy: y)).tap()
            step += 1
            record(step, since: began, "space\t\(x),\(y)\t\(Self.offsets[index])\t\(output.label)", into: &log)
            keep(log)
        }
        let began = now()
        origin.withOffset(CGVector(dx: bar.midX, dy: bar.midY)).tap()
        step += 1
        record(step, since: began, "space\t\(bar.midX),\(bar.midY)\tmiddle\t\(output.label)", into: &log)
        keep(log)
        XCTFail("On purpose: Xcode keeps its screen recording of a test that failed.")
    }
}
