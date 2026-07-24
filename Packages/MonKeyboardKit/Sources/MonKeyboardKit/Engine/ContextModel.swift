import CKenLM
import Foundation

/// Context-ranking trigram (KenLM quantized trie, ~21 MB, memory-mapped
/// lazily — only queried pages become resident). Built by
/// `tools/build_lm.sh` from the same corpus and tokenizer rules as
/// `main.dict`; vocabulary is the top-300k dictionary words, everything
/// else trained as the literal token "OOV" (the shim maps unknown context
/// words to it).
///
/// Purpose: rank the visible correction/completion candidates by the
/// preceding words — NOT next-word prediction. `score` returns
/// log₁₀ P(word | context), or nil when the word is outside the model's
/// vocabulary, in which case the caller keeps its unigram ranking.
public final class ContextModel: @unchecked Sendable {

    private let handle: OpaquePointer

    public init?(url: URL) {
        guard let handle = mkb_lm_open(url.path) else { return nil }
        self.handle = handle
    }

    deinit {
        mkb_lm_free(handle)
    }

    public func score(word: String, context: [String]) -> Double? {
        var contextPointers: [UnsafePointer<CChar>?] = []
        contextPointers.reserveCapacity(context.count)
        // Keep the C strings alive for the call.
        let cStrings = context.map { strdup($0) }
        defer { cStrings.forEach { free($0) } }
        for cString in cStrings {
            contextPointers.append(UnsafePointer(cString))
        }
        let value = contextPointers.withUnsafeBufferPointer { buffer in
            mkb_lm_score(handle, buffer.baseAddress, Int32(context.count), word)
        }
        return value.isNaN ? nil : Double(value)
    }

    /// The bundled model, loaded once per process.
    public static let bundled: ContextModel? = {
        // .klm, not .lm — Xcode's build system treats .lm files as Lex
        // sources and tries to run the lexer on the binary.
        guard let url = Bundle.module.url(forResource: "context",
                                          withExtension: "klm") else { return nil }
        return ContextModel(url: url)
    }()
}
