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
        case .good: Color(hex: 0x4ADE80)     // Verde (>= 35 Mb/s reales)
        case .moderate: Color(hex: 0xFB923C) // Naranja (10–34 Mb/s reales)
        case .poor: Color(hex: 0xF87171)     // Rojo (< 10 Mb/s reales)
        case .offline: Color(hex: 0xEF4444)  // Rojo (sin conexión)
        }
    }
}

enum NetworkConnectionKind: Equatable, Sendable {
    case ethernet
    case wifi
    case other
    case offline
}

/// Delegado ligero que extrae el tiempo puro de transferencia (`responseStartDate` → `responseEndDate`)
/// excluyendo DNS y TLS para medir Mbps reales con solo ~1,5 MB.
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

/// Monitor ligero de red para la barra superior del Hub:
/// - Detecta al instante Cable Ethernet vs Wi-Fi vs Sin red (`NWPathMonitor`).
/// - Mide **velocidad real de bajada en Mb/s** descargando una sonda mínima de ~1,5 MB
///   (dura ~0,1 s en fibra) **solo cuando Slumber está visible en el Hub**, cada 90 s,
///   al cambiar de red o al hacer clic en el icono — consumiendo **0 % de red y CPU**
///   mientras ves Infuse, YouTube, Plex o juegas.
@MainActor
@Observable
final class NetworkStatusMonitor {
    nonisolated private static let probeURL = URL(string: "https://speed.cloudflare.com/__down?bytes=1500000")!
    private static let probeIntervalSeconds: TimeInterval = 90

    var kind: NetworkConnectionKind = .offline
    var quality: NetworkQualityTier = .offline
    var speedLabel: String = "Sin red"
    var isMeasuring: Bool = false

    /// Solo dispara mediciones periódicas mientras el usuario está viendo el Hub en primer plano.
    var isHubVisibleAndActive: Bool = true {
        didSet {
            if isHubVisibleAndActive && !oldValue {
                scheduleProbeIfStale()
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
                    if satisfied {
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
        pollTask?.cancel()
        pollTask = Task { @MainActor [weak self] in
            // Pequeña pausa al arrancar para no competir con la carga inicial de Slumber
            try? await Task.sleep(for: .milliseconds(1600))
            while !Task.isCancelled {
                self?.scheduleProbeIfStale()
                try? await Task.sleep(for: .seconds(30))
            }
        }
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
            speedLabel = "Sin red"
            isMeasuring = false
            activeProbeTask?.cancel()
            activeProbeTask = nil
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
            // Estado provisional inmediato antes de terminar la primera sonda real
            if kind == .ethernet {
                speedLabel = isMeasuring ? "Cable…" : "Cable"
                quality = .good
            } else if kind == .wifi {
                let sample = Self.sampleWiFiFallback()
                speedLabel = isMeasuring ? "Midiendo…" : "Wi-Fi"
                if sample.rssi != 0 && sample.rssi < -75 {
                    quality = .poor
                } else if sample.rssi != 0 && sample.rssi < -64 {
                    quality = .moderate
                } else {
                    quality = .good
                }
            } else {
                speedLabel = "Red"
                quality = .good
            }
        }
    }

    private func runSpeedProbe(force: Bool) {
        guard latestIsSatisfied else { return }
        if !force, activeProbeTask != nil { return }

        activeProbeTask?.cancel()
        isMeasuring = true
        if lastMeasuredMbps == nil {
            speedLabel = kind == .ethernet ? "Cable…" : "Midiendo…"
        }

        activeProbeTask = Task { @MainActor [weak self] in
            let measured = await Task.detached(priority: .utility) {
                await Self.measureDownloadMbps()
            }.value

            guard let self, !Task.isCancelled else { return }
            self.isMeasuring = false
            self.activeProbeTask = nil

            guard self.latestIsSatisfied else { return }
            if let measured {
                self.lastMeasuredMbps = measured
                self.lastMeasuredDate = Date()
                self.applyRealSpeed(measured)
            } else {
                // Si la sonda falló temporalmente, reintentar en el siguiente ciclo sin bloquear
                self.lastMeasuredDate = Date().addingTimeInterval(-(Self.probeIntervalSeconds - 30))
                self.updateConnectionKind()
            }
        }
    }

    private func applyRealSpeed(_ mbps: Double) {
        let rounded = max(1, Int(mbps.rounded()))
        speedLabel = "\(rounded) Mb/s"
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
