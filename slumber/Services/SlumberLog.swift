import Foundation

/// Small append-only log at `~/Library/Logs/Slumber/slumber.log` for behaviour that can only be checked on a real
/// setup (windows placed on the TV, Steam Big Picture). Starts over once it passes 512 KB.
nonisolated enum SlumberLog {
    static let fileURL = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent("Library/Logs/Slumber/slumber.log")

    private static let queue = DispatchQueue(label: "slumber.log", qos: .utility)

    static func write(_ message: String) {
        let line = "\(Date().formatted(.iso8601)) \(message)\n"
        queue.async {
            let fileManager = FileManager.default
            try? fileManager.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            if let size = (try? fileManager.attributesOfItem(atPath: fileURL.path))?[.size] as? NSNumber,
               size.intValue > 512_000 {
                try? fileManager.removeItem(at: fileURL)
            }
            let data = Data(line.utf8)
            if let handle = try? FileHandle(forWritingTo: fileURL) {
                handle.seekToEndOfFile()
                handle.write(data)
                try? handle.close()
            } else {
                try? data.write(to: fileURL)
            }
        }
    }
}
