import Foundation

/// The large data files — dictionary, context language model and the word
/// lists — ship ONCE, in the app bundle's `SharedData` folder. The keyboard
/// extension reads its containing app's copy (an extension may read the
/// bundle of the app it lives in), instead of carrying a second ~40 MB copy
/// of its own as SwiftPM resources did.
///
/// Package tests and tools on the Mac (swift test, swipe-bench) read the
/// same files from the package's source folder.
public enum SharedData {
    static let folder = "SharedData"

    /// URL of `name.ext`, or nil when no candidate location has it.
    public static func url(_ name: String, _ ext: String) -> URL? {
        let file = "\(name).\(ext)"
        return directories
            .map { $0.appendingPathComponent(file) }
            .first { FileManager.default.fileExists(atPath: $0.path) }
    }

    static let directories: [URL] = {
        let main = Bundle.main.bundleURL
        var directories = [main.appendingPathComponent(folder)]
        if main.pathExtension == "appex" {
            // …/MonKeyboard.app/PlugIns/MonKeyboardKeyboard.appex
            directories.append(
                main.deletingLastPathComponent().deletingLastPathComponent()
                    .appendingPathComponent(folder)
            )
        }
        // …/Packages/MonKeyboardKit/Sources/MonKeyboardKit/Storage/SharedData.swift
        directories.append(
            URL(fileURLWithPath: #filePath)
                .deletingLastPathComponent().deletingLastPathComponent()
                .deletingLastPathComponent().deletingLastPathComponent()
                .appendingPathComponent(folder)
        )
        return directories
    }()
}
