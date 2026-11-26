import Foundation
import Network

/// Link preference for the Mac helper connection.
enum BridgeLink: String, Codable, CaseIterable, Identifiable {
    case auto, usb, wifi
    var id: String { rawValue }
    var title: String {
        switch self {
        case .auto: "Automatic"
        case .usb: "USB cable only"
        case .wifi: "Wi-Fi only"
        }
    }
}

/// Talks to the Pocket Bridge app on the Mac: finds it with Bonjour (works over a USB cable and over
/// Wi-Fi), keeps a TCP connection with Nagle disabled, and sends MIDI as `[n][n bytes]` frames.
final class BridgeClient {
    static let serviceType = "_pocketsurface._tcp"

    /// (status text, connected). Called on a background queue.
    var onChange: ((String, Bool) -> Void)?
    var link: BridgeLink = .auto { didSet { if link != oldValue { queue.async { self.restart() } } } }

    private let queue = DispatchQueue(label: "pocketsurface.bridge", qos: .userInteractive)
    private var browser: NWBrowser?
    private var connection: NWConnection?
    private var running = false
    private var endpoint: NWEndpoint?
    private var retry: DispatchWorkItem?

    func start() {
        queue.async {
            guard !self.running else { return }
            self.running = true
            self.restart()
        }
    }

    func stop() {
        queue.async {
            self.running = false
            self.teardown()
            self.onChange?("Off", false)
        }
    }

    /// Messages are complete 3-byte MIDI messages, concatenated.
    func send(bytes: [UInt8]) {
        queue.async {
            guard let c = self.connection, c.state == .ready, !bytes.isEmpty else { return }
            var offset = 0
            while offset < bytes.count {
                let chunk = Array(bytes[offset..<min(offset + 252, bytes.count)])   // 84 messages max, multiple of 3
                offset += chunk.count
                c.send(content: Data([UInt8(chunk.count)] + chunk), completion: .idempotent)
            }
        }
    }

    // MARK: Connection management (on `queue`)

    private func restart() {
        teardown()
        guard running else { return }
        onChange?("Looking for Pocket Bridge on your Mac…", false)
        let b = NWBrowser(for: .bonjour(type: Self.serviceType, domain: nil), using: .tcp)
        b.browseResultsChangedHandler = { [weak self] results, _ in
            guard let self, self.connection == nil else { return }
            NSLog("Bridge: browse results=%d", results.count)
            for r in results { NSLog("Bridge: result %@ interfaces=%@", String(describing: r.endpoint), r.interfaces.map { String(describing: $0.type) }.joined(separator: ",")) }
            if let best = self.pick(results) { self.connect(to: best.endpoint) }
        }
        b.stateUpdateHandler = { [weak self] state in
            NSLog("Bridge: browser state %@", String(describing: state))
            if case .failed = state { self?.scheduleRetry() }
        }
        b.start(queue: queue)
        browser = b
    }

    private func pick(_ results: Set<NWBrowser.Result>) -> NWBrowser.Result? {
        func matches(_ r: NWBrowser.Result) -> Bool {
            switch link {
            case .auto: return true
            case .usb: return r.interfaces.contains { $0.type == .wiredEthernet || $0.type == .other }
            case .wifi: return r.interfaces.contains { $0.type == .wifi }
            }
        }
        let candidates = results.filter(matches)
        // Prefer a wired (USB) path when there is one.
        return candidates.first { $0.interfaces.contains { $0.type == .wiredEthernet || $0.type == .other } } ?? candidates.first
    }

    private func connect(to endpoint: NWEndpoint) {
        let tcp = NWProtocolTCP.Options()
        tcp.noDelay = true
        tcp.connectionTimeout = 5
        let params = NWParameters(tls: nil, tcp: tcp)
        switch link {
        case .usb: params.prohibitedInterfaceTypes = [.wifi, .cellular]
        case .wifi: params.requiredInterfaceType = .wifi
        case .auto: params.prohibitedInterfaceTypes = [.cellular]
        }
        let c = NWConnection(to: endpoint, using: params)
        connection = c
        self.endpoint = endpoint
        c.stateUpdateHandler = { [weak self] state in
            guard let self, self.connection === c else { return }
            NSLog("Bridge: connection state %@", String(describing: state))
            switch state {
            case .ready:
                let kind = c.currentPath?.availableInterfaces.first.map { Self.describe($0.type) } ?? "network"
                self.onChange?("Connected to Pocket Bridge (\(kind))", true)
            case .failed, .cancelled:
                self.onChange?("Connection lost. Retrying…", false)
                self.connection = nil
                self.scheduleRetry()
            case .waiting:
                self.onChange?("Waiting for Pocket Bridge…", false)
            default: break
            }
        }
        c.start(queue: queue)
    }

    private static func describe(_ t: NWInterface.InterfaceType) -> String {
        switch t {
        case .wifi: "Wi-Fi"
        case .wiredEthernet, .other: "USB cable"
        default: "network"
        }
    }

    private func scheduleRetry() {
        retry?.cancel()
        let w = DispatchWorkItem { [weak self] in self?.restart() }
        retry = w
        queue.asyncAfter(deadline: .now() + 1, execute: w)
    }

    private func teardown() {
        retry?.cancel()
        browser?.cancel(); browser = nil
        connection?.cancel(); connection = nil
    }
}
