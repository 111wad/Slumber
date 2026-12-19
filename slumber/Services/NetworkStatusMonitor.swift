import CoreWLAN
import Foundation
import Network
import Observation
import SwiftUI

enum NetworkQualityTier: Equatable, Sendable {
    case good
    case moderate
    case poor
    case offline

    var color: Color {
        switch self {
        case .good: Color(hex: 0x4ADE80)     // Green (>= 35 actual Mb/s)
        case .moderate: Color(hex: 0xFB923C) // Orange (10–34 actual Mb/s)
        case .poor: Color(hex: 0xF87171)     // Red (< 10 actual Mb/s)
        case .offline: Color(hex: 0xEF4444)  // Red (offline)
        }
    }
}

enum NetworkConnectionKind: Equatable, Sendable {
    case ethernet
    case wifi
    case other
    case offline
}

/// Lightweight delegate that extracts the actual transfer time (`responseStartDate` → `responseEndDate`),
/// excluding DNS and TLS to measure real Mbps with only ~1.5 MB.
nonisolated private final class SpeedProbeMetricsDelegate: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
    private let lock = NSLock()
    private var transferDuration: TimeInterval?

    func urlSession(_ session: URLSession, task: URLSessionTask, didFinishCollecting metrics: URLSessionTaskMetrics) {
        if let tx = metrics.transactionMetrics.last,
           let start = tx.responseStartDate,
           let end = tx.responseEndDate {
            let dt = end.timeIntervalSince(start)
            if dt > 0.005 {
                lock.lock()
                transferDuration = dt
                lock.unlock()
            }
        }
    }

    var measuredTransferSeconds: TimeInterval? {
        lock.lock()
        defer { lock.unlock() }
        return transferDuration
    }
}

/// Lightweight network monitor for the Hub's top bar:
/// - Instantly detects Ethernet vs. Wi-Fi vs. no network (`NWPathMonitor`).
/// - Measures **actual download speed in Mb/s** by downloading a tiny ~1.5 MB probe
///   (~0.1 s on fiber) **only while Slumber is visible in the Hub**, every 90 s,
///   when the network changes, or when the icon is clicked — using **0% network and CPU**
///   while viewing Infuse, YouTube, Plex, or playing games.
@MainActor
@Observable
final class NetworkStatusMonitor {
    nonisolated private static let probeURL = URL(string: "https://speed.cloudflare.com/__down?bytes=1500000")!
    private static let probeIntervalSeconds: TimeInterval = 90

    var kind: NetworkConnectionKind = .offline
    var quality: NetworkQualityTier = .offline
    var isMeasuring: Bool = false
    private var displayedMbps: Int? = nil

    var speedLabel: String {
        guard kind != .offline else {
            return tr("Offline", "Sin red")
        }
        if let mbps = displayedMbps {
            return "\(mbps) Mb/s"
        }
        switch kind {
        case .ethernet:
            return isMeasuring ? tr("Wired…", "Cable…") : tr("Wired", "Cable")
        case .wifi:
            return isMeasuring ? tr("Testing…", "Midiendo…") : "Wi-Fi"
        case .other:
            return tr("Online", "Red")
        case .offline:
            return tr("Offline", "Sin red")
        }
    }

    /// Only triggers periodic measurements while the user is viewing the Hub in the foreground.
    var isHubVisibleAndActive: Bool = true {
        didSet {
            if isHubVisibleAndActive {
                startPeriodicLoop()
                scheduleProbeIfStale()
            } else {
                stopPeriodicLoop()
                activeProbeTask?.cancel()
                isMeasuring = false
            }
        }
    }

    var symbolName: String {
        switch kind {
        case .ethernet: "cable.connector"
        case .wifi: "wifi"
        case .other: "network"
        case .offline: "wifi.slash"
        }
    }

    @ObservationIgnored private let monitor = NWPathMonitor()
    @ObservationIgnored private let queue = DispatchQueue(label: "com.alvarowadpersonalteam.slumber.network", qos: .utility)
    @ObservationIgnored private var pollTask: Task<Void, Never>?
    @ObservationIgnored private var pollGeneration: UInt64 = 0
    @ObservationIgnored private var activeProbeTask: Task<Void, Never>?
    @ObservationIgnored private var latestIsSatisfied = false
    @ObservationIgnored private var latestIsEthernet = false
    @ObservationIgnored private var latestIsWiFi = false
    @ObservationIgnored private var lastMeasuredDate: Date?
    @ObservationIgnored private var lastMeasuredMbps: Double?

    init() {
        monitor.pathUpdateHandler = { [weak self] path in
            let satisfied = (path.status == .satisfied)
            let isEthernet = path.usesInterfaceType(.wiredEthernet)
            let isWiFi = path.usesInterfaceType(.wifi)
            Task { @MainActor [weak self] in
                guard let self else { return }
                let changed = (satisfied != self.latestIsSatisfied)
                    || (isEthernet != self.latestIsEthernet)
                    || (isWiFi != self.latestIsWiFi)
                self.latestIsSatisfied = satisfied
                self.latestIsEthernet = isEthernet
                self.latestIsWiFi = isWiFi
                self.updateConnectionKind()
                if changed {
                    self.lastMeasuredMbps = nil
                    self.lastMeasuredDate = nil
                    if satisfied && self.isHubVisibleAndActive {
                        self.runSpeedProbe(force: true)
                    }
                }
            }
        }
        monitor.start(queue: queue)
        startPeriodicLoop()
    }

    func refreshMetrics(forceSpeedTest: Bool = false) {
        updateConnectionKind()
        if forceSpeedTest {
            runSpeedProbe(force: true)
        } else {
            scheduleProbeIfStale()
        }
    }

    private func startPeriodicLoop() {
        guard pollTask == nil, isHubVisibleAndActive else { return }
        pollGeneration &+= 1
        let generation = pollGeneration
        pollTask = Task { @MainActor [weak self] in
            // Brief pause at startup to avoid competing with Slumber's initial load
            try? await Task.sleep(for: .milliseconds(1600))
            while !Task.isCancelled {
                guard let self,
                      self.pollGeneration == generation,
                      self.isHubVisibleAndActive else { break }
                self.scheduleProbeIfStale()
                try? await Task.sleep(for: .seconds(30))
            }
            guard let self, self.pollGeneration == generation else { return }
            self.pollTask = nil
        }
    }

    private func stopPeriodicLoop() {
        pollGeneration &+= 1
        pollTask?.cancel()
        pollTask = nil
    }

    private func scheduleProbeIfStale() {
        guard latestIsSatisfied, isHubVisibleAndActive else { return }
        if let last = lastMeasuredDate, Date().timeIntervalSince(last) < Self.probeIntervalSeconds {
            return
        }
        runSpeedProbe(force: false)
    }

    private func updateConnectionKind() {
        guard latestIsSatisfied else {
            kind = .offline
            quality = .offline
            displayedMbps = nil
            isMeasuring = false
            activeProbeTask?.cancel()
            return
        }

        if latestIsEthernet {
            kind = .ethernet
        } else if latestIsWiFi {
            kind = .wifi
        } else {
            kind = .other
        }

        if let mbps = lastMeasuredMbps {
            applyRealSpeed(mbps)
        } else {
            displayedMbps = nil
            if kind == .ethernet {
                quality = .good
            } else if kind == .wifi {
                let sample = Self.sampleWiFiFallback()
                if sample.rssi != 0 && sample.rssi < -75 {
                    quality = .poor
                } else if sample.rssi != 0 && sample.rssi < -64 {
                    quality = .moderate
                } else {
                    quality = .good
                }
            } else {
                quality = .good
            }
        }
    }

    private func runSpeedProbe(force: Bool) {
        guard latestIsSatisfied, isHubVisibleAndActive else { return }
        if !force, activeProbeTask != nil { return }
        guard activeProbeTask == nil else { return }

        isMeasuring = true

        activeProbeTask = Task { @MainActor [weak self] in
            let measured = await Self.measureDownloadMbps()

            guard let self else { return }
            self.isMeasuring = false
            self.activeProbeTask = nil

            guard !Task.isCancelled else {
                if self.isHubVisibleAndActive {
                    self.scheduleProbeIfStale()
                }
                return
            }
            guard self.isHubVisibleAndActive else { return }
            guard self.latestIsSatisfied else { return }
            if let measured {
                self.lastMeasuredMbps = measured
                self.lastMeasuredDate = Date()
                self.applyRealSpeed(measured)
            } else {
                // If the probe failed temporarily, retry on the next cycle without blocking
                self.lastMeasuredDate = Date().addingTimeInterval(-(Self.probeIntervalSeconds - 30))
                self.updateConnectionKind()
            }
        }
    }

    private func applyRealSpeed(_ mbps: Double) {
        let rounded = max(1, Int(mbps.rounded()))
        displayedMbps = rounded
        if mbps >= 35 {
            quality = .good
        } else if mbps >= 10 {
            quality = .moderate
        } else {
            quality = .poor
        }
    }

    nonisolated private static func measureDownloadMbps() async -> Double? {
        let config = URLSessionConfiguration.ephemeral
        config.requestCachePolicy = .reloadIgnoringLocalAndRemoteCacheData
        config.timeoutIntervalForRequest = 5.0
        config.timeoutIntervalForResource = 6.0
        config.waitsForConnectivity = false

        let delegate = SpeedProbeMetricsDelegate()
        let session = URLSession(configuration: config, delegate: delegate, delegateQueue: nil)
        defer { session.invalidateAndCancel() }

        var request = URLRequest(url: probeURL)
        request.cachePolicy = .reloadIgnoringLocalAndRemoteCacheData

        let wallStart = ContinuousClock.now
        do {
            let (data, response) = try await session.data(for: request)
            guard let http = response as? HTTPURLResponse,
                  (200...299).contains(http.statusCode),
                  data.count >= 65_536 else {
                return nil
            }
            let wallElapsed = wallStart.duration(to: .now)
            let wallSeconds = Double(wallElapsed.components.seconds) + Double(wallElapsed.components.attoseconds) / 1e18
            let transferSeconds = max(0.01, delegate.measuredTransferSeconds ?? wallSeconds)
            let megabits = (Double(data.count) * 8.0) / 1_000_000.0
            let mbps = megabits / transferSeconds
            return mbps.isFinite && mbps > 0 ? min(mbps, 10_000) : nil
        } catch {
            return nil
        }
    }

    private static func sampleWiFiFallback() -> (txRateMbps: Double, rssi: Int) {
        guard let iface = CWWiFiClient.shared().interface() else {
            return (0, 0)
        }
        return (iface.transmitRate(), iface.rssiValue())
    }

    deinit {
        monitor.cancel()
        pollTask?.cancel()
        activeProbeTask?.cancel()
    }
}
