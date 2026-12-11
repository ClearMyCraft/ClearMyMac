import CoreLocation
import CoreWLAN
import Foundation
import Network

/// What the Network tile shows: the network's name and an on-demand speed test.
@MainActor
final class NetworkInfo: NSObject, ObservableObject {
    enum Kind { case wifi, wired, other, offline }

    enum SpeedTest: Equatable {
        case idle
        case running(elapsed: Double)
        /// Megabits per second and milliseconds.
        case done(down: Double, up: Double, ping: Double)
        case failed(String)
    }

    @Published private(set) var kind: Kind = .other
    @Published private(set) var ssid: String?
    @Published private(set) var locationStatus: CLAuthorizationStatus
    @Published private(set) var speedTest: SpeedTest = .idle

    /// macOS only reveals Wi-Fi names to apps allowed to use Location.
    var canAskForName: Bool { kind == .wifi && ssid == nil && locationStatus == .notDetermined }

    var title: String {
        if let ssid { return ssid }
        switch kind {
        case .wifi: return "Wi-Fi"
        case .wired: return "Ethernet"
        case .offline: return "Offline"
        case .other: return "Network"
        }
    }

    var icon: String {
        switch kind {
        case .wifi: return "wifi"
        case .wired: return "cable.connector.horizontal"
        case .offline: return "wifi.slash"
        case .other: return "network"
        }
    }

    private let location = CLLocationManager()
    private let pathMonitor = NWPathMonitor()
    private var started = false
    private var process: Process?
    private var ticker: Task<Void, Never>?

    override init() {
        locationStatus = location.authorizationStatus
        super.init()
        location.delegate = self
    }

    func start() {
        guard !started else { return }
        started = true
        if DemoMode.isEnabled {
            kind = .wifi
            ssid = "Studio Wi-Fi"
            speedTest = Self.demoSpeedTest
            return
        }
        pathMonitor.pathUpdateHandler = { [weak self] path in
            let kind: Kind
            if path.status != .satisfied { kind = .offline }
            else if path.usesInterfaceType(.wifi) { kind = .wifi }
            else if path.usesInterfaceType(.wiredEthernet) { kind = .wired }
            else { kind = .other }
            Task { @MainActor in
                self?.kind = kind
                self?.refreshName()
            }
        }
        pathMonitor.start(queue: DispatchQueue(label: "clearmymac.network-path"))
        refreshName()
    }

    func refreshName() {
        guard !DemoMode.isEnabled else { return }
        let name = kind == .wifi ? CWWiFiClient.shared().interface()?.ssid() : nil
        if ssid != name { ssid = name }
    }

    /// Shows the macOS Location prompt; only called when the user taps "Show name".
    func askForName() {
        guard !DemoMode.isEnabled else { return }
        location.requestWhenInUseAuthorization()
    }

    // MARK: Speed test

    /// Runs macOS's own `networkQuality` test (Apple's servers, ~12 s).
    func runSpeedTest() {
        if case .running = speedTest { return }
        if DemoMode.isEnabled {
            speedTest = Self.demoSpeedTest
            return
        }
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/networkQuality")
        process.arguments = ["-c", "-M", "12"]
        let output = Pipe()
        process.standardOutput = output
        process.standardError = Pipe()
        process.terminationHandler = { [weak self] finished in
            let data = output.fileHandleForReading.readDataToEndOfFile()
            let status = finished.terminationStatus
            let reason = finished.terminationReason
            Task { @MainActor in self?.finish(data: data, status: status, killed: reason == .uncaughtSignal) }
        }
        do {
            try process.run()
        } catch {
            speedTest = .failed("Speed test isn't available")
            return
        }
        self.process = process
        speedTest = .running(elapsed: 0)
        let startedAt = Date()
        ticker = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(250))
                guard let self, case .running = self.speedTest else { return }
                self.speedTest = .running(elapsed: Date().timeIntervalSince(startedAt))
            }
        }
        SoundFX.play(.launch)
    }

    private static let demoSpeedTest = SpeedTest.done(down: 412.6, up: 88.4, ping: 14)

    func stopSpeedTest() {
        process?.terminate()
    }

    func resetSpeedTest() {
        if case .running = speedTest { return }
        speedTest = .idle
    }

    private func finish(data: Data, status: Int32, killed: Bool) {
        ticker?.cancel()
        ticker = nil
        process = nil
        if killed || status == SIGTERM {
            speedTest = .idle
            return
        }
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let down = json["dl_throughput"] as? Double,
              let up = json["ul_throughput"] as? Double else {
            speedTest = .failed("Couldn't reach the test server")
            return
        }
        let ping = json["base_rtt"] as? Double ?? 0
        speedTest = .done(down: down / 1_000_000, up: up / 1_000_000, ping: ping)
        SoundFX.play(.success)
    }
}

extension NetworkInfo: CLLocationManagerDelegate {
    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        let status = manager.authorizationStatus
        Task { @MainActor in
            self.locationStatus = status
            self.refreshName()
        }
    }
}
