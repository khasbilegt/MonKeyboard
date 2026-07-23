import Foundation

/// Canonical-case lexicon for abbreviations (УИХ, БОАЖЯ, ХХК …), built from
/// `abbreviations.txt` — one uppercase form per line, curated offline so
/// that real words whose spelling doubles as an acronym (уу, тус, аж) are
/// NOT included. Their lowercase forms are excluded from `main.dict`, so
/// typed lowercase input is unknown there and free to autocorrect to the
/// uppercase canonical form.
public enum Abbreviations {

    /// lowercase key → canonical uppercase form.
    public static let bundled: [String: String] = {
        guard let url = Bundle.module.url(forResource: "abbreviations",
                                          withExtension: "txt"),
              let text = try? String(contentsOf: url, encoding: .utf8) else {
            return [:]
        }
        var map: [String: String] = [:]
        map.reserveCapacity(600)
        for line in text.split(separator: "\n") {
            let canonical = line.trimmingCharacters(in: .whitespaces)
            guard !canonical.isEmpty else { continue }
            map[canonical.lowercased()] = canonical
        }
        return map
    }()
}
