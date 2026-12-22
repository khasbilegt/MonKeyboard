import Foundation
import MonKeyboardKit

/// `swipe-bench merge <corpus-dir> <shared .zip or dir>...`
func runMerge(_ arguments: [String]) {
    guard arguments.count >= 2 else {
        print("usage: swipe-bench merge <corpus-dir> <shared .zip or dir>...")
        exit(2)
    }
    let store = SwipeRecordingStore(directory: URL(fileURLWithPath: arguments[0]))
    var failed = false
    for path in arguments.dropFirst() {
        do {
            let result = try withUnpacked(URL(fileURLWithPath: path)) { try store.merge(contentsOf: $0) }
            print("\(path): \(result.newSamples) new swipes, \(result.duplicateSamples) already here"
                + "   (files: \(result.newFiles) new, \(result.updatedFiles) updated)")
            if result.unreadableSamples > 0 {
                print("  \(result.unreadableSamples) unreadable lines left out (torn, or from a newer build)")
            }
            if !result.skipped.isEmpty { print("  not recordings, skipped: \(result.skipped.joined(separator: ", "))") }
        } catch {
            FileHandle.standardError.write("\(path): \(error.localizedDescription)\n".data(using: .utf8)!)
            failed = true
        }
    }
    if failed { exit(1) }
}

/// Hand `body` the folder holding the recordings: the path itself, or a zip's
/// contents unpacked into a fresh temporary folder.
private func withUnpacked<T>(_ url: URL, _ body: (URL) throws -> T) throws -> T {
    guard url.pathExtension.lowercased() == "zip" else { return try body(url) }
    #if os(macOS)
    let manager = FileManager.default
    let scratch = manager.temporaryDirectory.appendingPathComponent("swipe-merge-\(UUID().uuidString)")
    try manager.createDirectory(at: scratch, withIntermediateDirectories: true)
    defer { try? manager.removeItem(at: scratch) }
    let ditto = Process()
    ditto.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
    ditto.arguments = ["-x", "-k", url.path, scratch.path]
    try ditto.run()
    ditto.waitUntilExit()
    guard ditto.terminationStatus == 0 else { throw CocoaError(.fileReadCorruptFile) }
    let folder = scratch.appendingPathComponent(SwipeRecordingStore.bundleFolderName)
    return try body(manager.fileExists(atPath: folder.path) ? folder : scratch)
    #else
    throw CocoaError(.featureUnsupported)
    #endif
}
