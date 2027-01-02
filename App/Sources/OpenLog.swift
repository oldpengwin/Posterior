#if DEBUG
import Foundation

/// DEBUG-only stage log for the post-open path. The screenshot workflow copies
/// this file out of the simulator container when a UI test fails, so a hang is
/// tied to the last stage rather than guessed at from the screen.
enum OpenLog {
    private static let lock = NSLock()
    private static let fileURL: URL? = {
        guard let base = FileManager.default.urls(
            for: .applicationSupportDirectory,
            in: .userDomainMask
        ).first else { return nil }
        return base
            .appendingPathComponent("Posterior", isDirectory: true)
            .appendingPathComponent("open.log")
    }()

    static func stage(_ name: String) {
        guard let fileURL else { return }
        lock.lock()
        defer { lock.unlock() }
        let manager = FileManager.default
        try? manager.createDirectory(
            at: fileURL.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        let line = Data("\(Date().timeIntervalSince1970) \(name)\n".utf8)
        if manager.fileExists(atPath: fileURL.path) {
            if let handle = try? FileHandle(forWritingTo: fileURL) {
                do {
                    try handle.seekToEnd()
                    try handle.write(contentsOf: line)
                    try handle.close()
                } catch {
                    try? handle.close()
                }
            }
        } else {
            try? line.write(to: fileURL, options: .atomic)
        }
    }
}
#endif
