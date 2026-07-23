import Foundation

/// Vowel-harmony suffix families mined from the corpus at dictionary-build
/// time (`harmony-families.txt`, one space-separated family per line:
/// "ийн ын", "тай той тэй"). A typed word ending in one family member whose
/// stem + sibling is a dictionary word almost certainly meant the sibling —
/// wrong-harmony suffixes are the most common Mongolian spelling error, and
/// their forms are excluded from the dictionary by the harmony shadow pass.
public enum HarmonyChains {

    /// chain → its harmony siblings (excluding itself).
    public static let bundled: [String: [String]] = {
        guard let url = Bundle.module.url(forResource: "harmony-families",
                                          withExtension: "txt"),
              let text = try? String(contentsOf: url, encoding: .utf8) else {
            return [:]
        }
        var map: [String: [String]] = [:]
        map.reserveCapacity(256)
        for line in text.split(separator: "\n") {
            let members = line.split(separator: " ").map(String.init)
            guard members.count > 1 else { continue }
            for member in members {
                map[member] = members.filter { $0 != member }
            }
        }
        return map
    }()

    /// Longest chain length present, bounding the suffix scan.
    public static let maxChainLength: Int =
        bundled.keys.map(\.count).max() ?? 0
}
