import CryptoKit
import Foundation

/// Downloads a file to disk, used by the Package Manager and by `SlumberUpdateService`.
///
/// Large files are fetched in several parts at once, each on its own connection, when the server accepts byte ranges.
/// A part that fails is retried from where it stopped. The finished file is checked against the expected size and,
/// when one is known, its SHA-256. Cancelling the surrounding task stops every connection and deletes the partial file.
nonisolated final class NativeFileDownloader: Sendable {
    typealias Progress = @Sendable (_ fraction: Double, _ written: Int64, _ expected: Int64, _ bytesPerSecond: Double) -> Void

    private static let partCount = 4
    private static let minimumSizeForParts: Int64 = 16 * 1_048_576
    private static let attemptsPerPart = 4

    private let destinationURL: URL
    private let expectedSHA256: String?
    private let onProgress: Progress

    init(destinationURL: URL, expectedSHA256: String? = nil, onProgress: @escaping Progress) {
        self.destinationURL = destinationURL
        self.expectedSHA256 = expectedSHA256
        self.onProgress = onProgress
    }

    @discardableResult
    func start(from url: URL) async throws -> URL {
        let server = await Self.probe(url)
        if server.size > 0 {
            try Self.checkFreeSpace(for: server.size, at: destinationURL.deletingLastPathComponent())
        }

        let partialURL = destinationURL.appendingPathExtension("partial")
        try? FileManager.default.removeItem(at: partialURL)
        guard FileManager.default.createFile(atPath: partialURL.path, contents: nil) else {
            throw Self.error(tr("Could not create the download file.", "No se pudo crear el archivo de descarga."))
        }
        defer { try? FileManager.default.removeItem(at: partialURL) }

        let file = try FileHandle(forWritingTo: partialURL)
        defer { try? file.close() }

        let meter = DownloadMeter(expected: server.size, onProgress: onProgress)
        if server.acceptsRanges && server.size >= Self.minimumSizeForParts {
            let partSize = server.size / Int64(Self.partCount)
            try await withThrowingTaskGroup(of: Void.self) { group in
                for index in 0..<Self.partCount {
                    let first = Int64(index) * partSize
                    let last = index == Self.partCount - 1 ? server.size - 1 : first + partSize - 1
                    let part = DownloadPart(url: server.url, range: first...last, descriptor: file.fileDescriptor, meter: meter)
                    group.addTask { try await part.run(attempts: Self.attemptsPerPart) }
                }
                try await group.waitForAll()
            }
        } else {
            let whole = DownloadPart(url: server.url, range: nil, descriptor: file.fileDescriptor, meter: meter)
            try await whole.run(attempts: Self.attemptsPerPart)
        }
        meter.finish()

        let size = (try FileManager.default.attributesOfItem(atPath: partialURL.path)[.size] as? Int64) ?? 0
        guard size > 0, server.size <= 0 || size == server.size else {
            throw Self.error(tr("The download is incomplete.", "La descarga está incompleta."))
        }
        if let expectedSHA256 {
            let actual = try Self.sha256(of: partialURL)
            guard actual.caseInsensitiveCompare(expectedSHA256) == .orderedSame else {
                throw Self.error(tr(
                    "The downloaded file does not match its checksum, so it was discarded.",
                    "El archivo descargado no coincide con su suma de verificación y se ha descartado."
                ))
            }
        }

        try? FileManager.default.removeItem(at: destinationURL)
        try FileManager.default.moveItem(at: partialURL, to: destinationURL)
        return destinationURL
    }

    /// Asks for the first byte only: tells the final address after redirects (so every part uses the same mirror),
    /// the full size and whether ranges work.
    private static func probe(_ url: URL) async -> (url: URL, size: Int64, acceptsRanges: Bool) {
        var request = URLRequest(url: url)
        request.timeoutInterval = 30
        request.setValue("bytes=0-0", forHTTPHeaderField: "Range")
        request.setValue("identity", forHTTPHeaderField: "Accept-Encoding")

        guard let (bytes, response) = try? await URLSession.shared.bytes(for: request),
              let http = response as? HTTPURLResponse else {
            return (url, 0, false)
        }
        bytes.task.cancel()
        let finalURL = http.url ?? url
        if http.statusCode == 206,
           let total = http.value(forHTTPHeaderField: "Content-Range")?.split(separator: "/").last,
           let size = Int64(total) {
            return (finalURL, size, true)
        }
        return (finalURL, max(0, http.expectedContentLength), false)
    }

    /// Room for the download, the unpacked copy and the installed app.
    private static func checkFreeSpace(for size: Int64, at directory: URL) throws {
        let values = try? directory.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey])
        guard let free = values?.volumeAvailableCapacityForImportantUsage, free > 0, free < size * 3 else { return }
        let needed = ByteCountFormatter.string(fromByteCount: size * 3, countStyle: .file)
        throw error(tr("Not enough disk space: about \(needed) are needed.", "No hay espacio suficiente: hacen falta unos \(needed)."))
    }

    private static func sha256(of url: URL) throws -> String {
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        var hasher = SHA256()
        while let chunk = try handle.read(upToCount: 1_048_576), !chunk.isEmpty {
            hasher.update(data: chunk)
        }
        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
    }

    fileprivate static func error(_ message: String, code: Int = 1) -> NSError {
        NSError(domain: "SlumberDownloader", code: code, userInfo: [NSLocalizedDescriptionKey: message])
    }
}

/// Adds up the bytes of every part and reports progress a few times per second.
nonisolated private final class DownloadMeter: @unchecked Sendable {
    private let lock = NSLock()
    private let expected: Int64
    private let onProgress: NativeFileDownloader.Progress
    private var written: Int64 = 0
    private var sampleBytes: Int64 = 0
    private var sampleTime = CFAbsoluteTimeGetCurrent()

    init(expected: Int64, onProgress: @escaping NativeFileDownloader.Progress) {
        self.expected = expected
        self.onProgress = onProgress
    }

    func add(_ count: Int64) {
        report(adding: count, force: false)
    }

    func finish() {
        report(adding: 0, force: true)
    }

    private func report(adding count: Int64, force: Bool) {
        lock.lock()
        written += count
        let now = CFAbsoluteTimeGetCurrent()
        let elapsed = now - sampleTime
        guard force || elapsed >= 0.25 else {
            lock.unlock()
            return
        }
        let speed = elapsed > 0 ? Double(max(0, written - sampleBytes)) / elapsed : 0
        let total = written
        sampleTime = now
        sampleBytes = written
        lock.unlock()
        onProgress(expected > 0 ? min(1, Double(total) / Double(expected)) : 0, total, expected, speed)
    }
}

/// One connection: a byte range of the file (or all of it), written in place with `pwrite`.
/// The delegate runs on the session's serial queue, which is the only place that changes `received`.
nonisolated private final class DownloadPart: NSObject, URLSessionDataDelegate, @unchecked Sendable {
    private let url: URL
    private let range: ClosedRange<Int64>?
    private let descriptor: Int32
    private let meter: DownloadMeter
    private var received: Int64 = 0
    private var failure: Error?
    private var continuation: CheckedContinuation<Void, Error>?

    init(url: URL, range: ClosedRange<Int64>?, descriptor: Int32, meter: DownloadMeter) {
        self.url = url
        self.range = range
        self.descriptor = descriptor
        self.meter = meter
    }

    func run(attempts: Int) async throws {
        var attempt = 1
        while true {
            do {
                return try await fetch()
            } catch {
                try Task.checkCancellation()
                guard attempt < attempts else { throw error }
                attempt += 1
                // Without ranges the server can only start over.
                if range == nil {
                    meter.add(-received)
                    received = 0
                    ftruncate(descriptor, 0)
                }
                try await Task.sleep(for: .seconds(attempt))
            }
        }
    }

    private func fetch() async throws {
        var request = URLRequest(url: url)
        request.setValue("identity", forHTTPHeaderField: "Accept-Encoding")
        if let range {
            let next = range.lowerBound + received
            guard next <= range.upperBound else { return }
            request.setValue("bytes=\(next)-\(range.upperBound)", forHTTPHeaderField: "Range")
        }

        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 60
        configuration.timeoutIntervalForResource = 3600
        // A session per part gives each one its own connection; a shared one would multiplex them over a single one.
        let session = URLSession(configuration: configuration, delegate: self, delegateQueue: nil)
        defer { session.finishTasksAndInvalidate() }
        let task = session.dataTask(with: request)
        failure = nil

        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
                self.continuation = continuation
                task.resume()
            }
        } onCancel: {
            task.cancel()
        }
    }

    func urlSession(
        _ session: URLSession,
        dataTask: URLSessionDataTask,
        didReceive response: URLResponse,
        completionHandler: @escaping @Sendable (URLSession.ResponseDisposition) -> Void
    ) {
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        let isExpected = range == nil ? (200...299).contains(status) : status == 206
        if isExpected {
            completionHandler(.allow)
        } else {
            failure = NativeFileDownloader.error(
                tr("Server responded with HTTP error \(status).", "El servidor respondió con error HTTP \(status)."),
                code: status
            )
            completionHandler(.cancel)
        }
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
        let offset = (range?.lowerBound ?? 0) + received
        let wrote = data.withUnsafeBytes { pwrite(descriptor, $0.baseAddress, $0.count, off_t(offset)) }
        guard wrote == data.count else {
            failure = NativeFileDownloader.error(tr("Could not write to disk.", "No se pudo escribir en el disco."))
            dataTask.cancel()
            return
        }
        received += Int64(wrote)
        meter.add(Int64(wrote))
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        let pending = continuation
        continuation = nil
        if let problem = failure ?? error {
            pending?.resume(throwing: problem)
        } else if let range, range.lowerBound + received <= range.upperBound {
            pending?.resume(throwing: NativeFileDownloader.error(tr("The connection closed early.", "La conexión se cerró antes de tiempo.")))
        } else {
            pending?.resume()
        }
    }
}
