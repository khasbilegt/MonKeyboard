import Foundation
import Testing
@testable import MonKeyboardKit

/// The licence texts the About screen opens. KenLM's are copies: they have to
/// say what its source says.
@Suite struct LicenceTests {
    private let kenlm = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        .appendingPathComponent("Sources/CKenLM")

    private func shipped(_ name: String) throws -> String {
        try String(contentsOf: #require(SharedData.url("Licences/" + name, "txt")), encoding: .utf8)
    }

    /// Words only: the copies have no comment marks, page breaks or trailing spaces.
    private func words(_ text: String) -> String {
        text.split { $0.isWhitespace }.filter { $0 != "//" }.joined(separator: " ")
    }

    @Test(arguments: ["LICENSE", "COPYING.LGPL-2.1", "util/double-conversion/LICENSE"])
    func kenlmsLicencesAreWhole(file: String) throws {
        let original = try String(contentsOf: kenlm.appendingPathComponent(file), encoding: .utf8)
        #expect(try words(shipped("kenlm")).contains(words(original)))
    }

    @Test(arguments: [
        ("util/string_piece.hh", "// Copyright 2008", "// Copied from"),
        ("util/integer_to_string.cc", "Copyright (C) 2014 Milo Yip", "Which is based on"),
    ])
    func noticesInsideKenlmsSourceAreWhole(file: String, from: String, to: String) throws {
        let source = try String(contentsOf: kenlm.appendingPathComponent(file), encoding: .utf8)
        let start = try #require(source.range(of: from)), end = try #require(source.range(of: to))
        #expect(try words(shipped("kenlm")).contains(words(String(source[start.lowerBound..<end.lowerBound]))))
    }

    @Test func unicodesLicenceShips() throws {
        #expect(try shipped("unicode").hasPrefix("UNICODE LICENSE V3"))
    }
}
