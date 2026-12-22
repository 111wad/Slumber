import Foundation

/// A Homebrew cask, read from the public catalogue. Slumber downloads and installs the file itself, so Homebrew does
/// not need to be on the Mac, nothing gets upgraded behind the user's back and the custom install folder works.
nonisolated struct HomebrewCask: Sendable {
    let version: String
    let url: URL
    /// `nil` when the cask cannot publish one (the vendor replaces the file in place).
    let sha256: String?

    static func fetch(_ token: String) async -> HomebrewCask? {
        guard let api = URL(string: "https://formulae.brew.sh/api/cask/\(token).json"),
              let (data, _) = try? await URLSession.shared.data(from: api),
              let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let urlString = root["url"] as? String,
              let url = URL(string: urlString),
              url.scheme == "https",
              let rawVersion = root["version"] as? String else {
            return nil
        }
        let checksum = root["sha256"] as? String
        return HomebrewCask(
            version: rawVersion.split(separator: ",").first.map(String.init) ?? rawVersion,
            url: url,
            sha256: checksum == "no_check" ? nil : checksum
        )
    }
}

/// Unpacks and installs what was downloaded: `.zip`, `.tar.xz`, `.dmg` (with an app or an installer inside) and `.pkg`.
nonisolated enum PackageInstaller {
    enum Format {
        case zip, tarXZ, dmg, pkg
    }

    enum Payload {
        case app(URL)
        case installer(URL)
    }

    /// Reads the file itself, because download addresses do not always end in the right extension.
    static func format(of url: URL) -> Format? {
        if let handle = try? FileHandle(forReadingFrom: url) {
            defer { try? handle.close() }
            let head = (try? handle.read(upToCount: 4)) ?? Data()
            if head.starts(with: Data("PK".utf8)) { return .zip }
            if head == Data([0xFD, 0x37, 0x7A, 0x58]) { return .tarXZ }
            if head.starts(with: Data("xar!".utf8)) { return .pkg }
            // Disk images end with a 512-byte "koly" block.
            if let end = try? handle.seekToEnd(), end >= 512,
               (try? handle.seek(toOffset: end - 512)) != nil,
               (try? handle.read(upToCount: 4)) == Data("koly".utf8) {
                return .dmg
            }
        }
        return switch url.pathExtension.lowercased() {
        case "zip": .zip
        case "xz": .tarXZ
        case "dmg": .dmg
        case "pkg": .pkg
        default: nil
        }
    }

    static func unpack(_ archive: URL, in workDirectory: URL, preferredAppName: String) async throws -> Payload {
        switch format(of: archive) {
        case .pkg:
            return .installer(archive)

        case .zip, .tarXZ:
            let isZip = format(of: archive) == .zip
            let extracted = workDirectory.appendingPathComponent("extracted-\(UUID().uuidString)", isDirectory: true)
            try FileManager.default.createDirectory(at: extracted, withIntermediateDirectories: true)
            if isZip {
                try await run("/usr/bin/ditto", ["-xk", archive.path, extracted.path])
            } else {
                try await run("/usr/bin/tar", ["-xf", archive.path, "-C", extracted.path])
            }
            if let app = find("app", in: extracted, preferredName: preferredAppName) {
                return .app(app)
            }
            if let installer = find("pkg", in: extracted, preferredName: nil) {
                return .installer(installer)
            }
            // ARMSX2 publishes a .tar.xz inside a .zip.
            if isZip, let inner = find("xz", in: extracted, preferredName: nil) {
                return try await unpack(inner, in: workDirectory, preferredAppName: preferredAppName)
            }

        case .dmg:
            let mount = workDirectory.appendingPathComponent("mount", isDirectory: true)
            try FileManager.default.createDirectory(at: mount, withIntermediateDirectories: true)
            try await run("/usr/bin/hdiutil", ["attach", "-nobrowse", "-quiet", "-mountpoint", mount.path, archive.path])
            do {
                let payload = try await copyOut(of: mount, to: workDirectory, preferredAppName: preferredAppName)
                try? await run("/usr/bin/hdiutil", ["detach", "-quiet", mount.path])
                if let payload { return payload }
            } catch {
                try? await run("/usr/bin/hdiutil", ["detach", "-quiet", mount.path])
                throw error
            }

        case nil:
            throw error(tr("Unsupported package format.", "Formato de paquete no soportado."))
        }
        throw error(tr("No app or installer was found in the download.", "No se encontró ninguna app ni instalador en la descarga."))
    }

    private static func copyOut(of mount: URL, to workDirectory: URL, preferredAppName: String) async throws -> Payload? {
        if let app = find("app", in: mount, preferredName: preferredAppName) {
            let copy = workDirectory.appendingPathComponent(app.lastPathComponent)
            try await run("/usr/bin/ditto", [app.path, copy.path])
            return .app(copy)
        }
        if let installer = find("pkg", in: mount, preferredName: nil) {
            let copy = workDirectory.appendingPathComponent(installer.lastPathComponent)
            try await run("/usr/bin/ditto", [installer.path, copy.path])
            return .installer(copy)
        }
        return nil
    }

    /// Replaces an installed app without ever leaving the user with neither version: the new one is copied next to
    /// it first, and the old one comes back if the swap fails.
    /// `name`: some downloads carry the version in the app's own name ("PCSX2-v2.8.2.app").
    static func install(app source: URL, as name: String, into directory: URL) async throws -> URL {
        let files = FileManager.default
        let destination = directory.appendingPathComponent(name)
        let staging = directory.appendingPathComponent(".slumber-new-\(UUID().uuidString).app")
        let backup = directory.appendingPathComponent(".slumber-old-\(UUID().uuidString).app")
        defer { try? files.removeItem(at: staging) }

        try await run("/usr/bin/ditto", [source.path, staging.path])
        let replacing = files.fileExists(atPath: destination.path)
        if replacing {
            try files.moveItem(at: destination, to: backup)
        }
        do {
            try files.moveItem(at: staging, to: destination)
        } catch {
            if replacing {
                try? files.moveItem(at: backup, to: destination)
            }
            throw error
        }
        if replacing {
            try? files.removeItem(at: backup)
        }
        return destination
    }

    /// Hands a signed installer to macOS Installer, where the user follows the steps and types their password, and
    /// waits until it closes. Unsigned installers are rejected: they would run scripts as administrator.
    static func openInInstaller(_ package: URL) async throws {
        do {
            try await run("/usr/sbin/pkgutil", ["--check-signature", package.path])
        } catch {
            throw self.error(tr("The installer is not signed, so Slumber did not open it.", "El instalador no está firmado, así que Slumber no lo ha abierto."))
        }
        try await run("/usr/bin/open", ["-W", "-n", "-b", "com.apple.installer", package.path])
    }

    /// Looks up to three folders deep, without going inside apps and without following links (disk images link to /Applications).
    static func find(_ pathExtension: String, in directory: URL, preferredName: String?, maxDepth: Int = 3) -> URL? {
        guard let entries = try? FileManager.default.contentsOfDirectory(
            at: directory,
            includingPropertiesForKeys: [.isDirectoryKey, .isSymbolicLinkKey],
            options: [.skipsHiddenFiles]
        ) else {
            return nil
        }
        let real = entries.filter { (try? $0.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink) != true }
        if let preferredName,
           let exact = real.first(where: { $0.lastPathComponent.caseInsensitiveCompare(preferredName) == .orderedSame }) {
            return exact
        }
        if let match = real.first(where: { $0.pathExtension.lowercased() == pathExtension }) {
            return match
        }
        guard maxDepth > 0 else { return nil }
        for entry in real where entry.pathExtension.lowercased() != "app" {
            let isDirectory = (try? entry.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) ?? false
            if isDirectory, let nested = find(pathExtension, in: entry, preferredName: preferredName, maxDepth: maxDepth - 1) {
                return nested
            }
        }
        return nil
    }

    static func run(_ executable: String, _ arguments: [String]) async throws {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            let process = Process()
            process.executableURL = URL(fileURLWithPath: executable)
            process.arguments = arguments
            process.standardOutput = FileHandle.nullDevice
            process.terminationHandler = { finished in
                if finished.terminationStatus == 0 {
                    continuation.resume()
                } else {
                    continuation.resume(throwing: error(tr(
                        "Process \(executable) exited with code \(finished.terminationStatus).",
                        "El proceso \(executable) devolvió código \(finished.terminationStatus)."
                    )))
                }
            }
            do {
                try process.run()
            } catch {
                continuation.resume(throwing: error)
            }
        }
    }

    private static func error(_ message: String) -> NSError {
        NSError(domain: "SlumberPackages", code: 1, userInfo: [NSLocalizedDescriptionKey: message])
    }
}
