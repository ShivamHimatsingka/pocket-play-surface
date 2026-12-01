import CoreMIDI
import Foundation

/// Where MIDI goes. Only one is active at a time so Logic never receives every note twice.
enum MIDITransport: String, Codable, CaseIterable, Identifiable {
    /// Wi-Fi (or Ethernet-over-USB) via Apple's Network MIDI session.
    case network
    /// Pocket Bridge, a small Mac app: steady timing over a USB cable (or Wi-Fi), no Apple RTP driver.
    case bridge
    /// Bluetooth LE MIDI (experimental, does not connect reliably yet).
    case bluetooth
    /// Experimental: a CoreMIDI virtual source macOS may expose for a connected iPhone.
    case usb

    var id: String { rawValue }
    /// Options shown in Settings. USB MIDI and Bluetooth are experimental and not offered.
    static let selectable: [MIDITransport] = [.bridge, .network]
    var title: String {
        switch self {
        case .network: "Wi-Fi (Network MIDI)"
        case .bridge: "Mac helper (USB or Wi-Fi)"
        case .bluetooth: "Bluetooth MIDI (experimental)"
        case .usb: "USB MIDI (experimental)"
        }
    }
}

/// Thin CoreMIDI wrapper. Safe to call from any thread.
final class MIDIEngine: ObservableObject {
    @Published private(set) var peerCount = 0
    @Published private(set) var networkName = ""
    /// 0 = the virtual source exists (USB mode can work). Anything else is the OSStatus error.
    @Published private(set) var virtualSourceStatus: OSStatus = 0
    @Published var networkEnabled = true { didSet { applyNetwork() } }
    @Published var transport: MIDITransport = .network { didSet { updateRouting() } }
    @Published private(set) var timingTestRunning = false
    @Published private(set) var bridgeStatus = "Off"
    @Published private(set) var bridgeConnected = false
    @Published var bridgeLink: BridgeLink = .auto { didSet { bridge.link = bridgeLink } }
    /// True when notes have somewhere to go: a connected Mac helper / Network MIDI peer.
    /// Screenshot/demo mode (`-demo`): nothing is sent and the link reads as up.
    var silent = false

    var isLinkUp: Bool {
        if silent { return true }
        switch transport {
        case .bridge: return bridgeConnected
        case .network: return peerCount > 0
        case .bluetooth: return bluetoothCentrals > 0
        case .usb: return virtualSourceStatus == 0
        }
    }
    @Published private(set) var bluetoothStatus = "Off"
    @Published private(set) var bluetoothCentrals = 0

    private var client = MIDIClientRef()
    private(set) var source = MIDIEndpointRef()
    private var outPort = MIDIPortRef()
    private var networkDestination = MIDIEndpointRef()
    var clientRef: MIDIClientRef { client }

    private let scratchSize = 512
    private let scratch: UnsafeMutableRawPointer
    private let lock = NSLock()
    private var routeNetwork = true
    private var routeVirtual = false
    private var routeBluetooth = false
    private var routeBridge = false
    private let bridge = BridgeClient()
    private let ble = BLEMIDIPeripheral()
    private var refreshTimer: Timer?
    private let realtimeQueue = DispatchQueue(label: "pocketsurface.midi.realtime", qos: .userInteractive)

    init() {
        scratch = UnsafeMutableRawPointer.allocate(byteCount: scratchSize, alignment: 8)
        bridge.onChange = { [weak self] text, connected in
            DispatchQueue.main.async { self?.bridgeStatus = text; self?.bridgeConnected = connected }
        }
        ble.onChange = { [weak self] text, count in
            DispatchQueue.main.async { self?.bluetoothStatus = text; self?.bluetoothCentrals = count }
        }
        MIDIClientCreateWithBlock("Pocket Surface" as CFString, &client) { _ in }
        virtualSourceStatus = MIDISourceCreateWithProtocol(client, "Pocket Surface" as CFString, ._1_0, &source)
        MIDIOutputPortCreate(client, "Pocket Surface Out" as CFString, &outPort)
        applyNetwork()
        updateRouting()
        refreshTimer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in
            self?.refreshStatus()
        }
        refreshStatus()
    }

    deinit {
        refreshTimer?.invalidate()
        scratch.deallocate()
    }

    // MARK: Routing

    private func updateRouting() {
        lock.lock()
        routeNetwork = (transport == .network) && networkEnabled
        routeVirtual = (transport == .usb)
        routeBluetooth = (transport == .bluetooth)
        routeBridge = (transport == .bridge)
        lock.unlock()
        if transport == .bluetooth { ble.start() } else { ble.stop() }
        if transport == .bridge { bridge.start() } else { bridge.stop() }
    }

    private func applyNetwork() {
        let session = MIDINetworkSession.default()
        session.isEnabled = networkEnabled
        session.connectionPolicy = .anyone
        lock.lock()
        networkDestination = session.destinationEndpoint()   // cached, not looked up per message
        lock.unlock()
        updateRouting()
        refreshStatus()
    }

    func refreshStatus() {
        let session = MIDINetworkSession.default()
        peerCount = session.connections().count
        networkName = session.networkName
    }

    // MARK: Messages (channel is 0-based)

    func noteOn(_ note: Int, velocity: Int, channel: Int) {
        send(Self.word(0x90 | UInt8(clamping: channel), UInt8(clamping: note), UInt8(clamping: max(1, velocity))))
    }

    func noteOff(_ note: Int, channel: Int) {
        send(Self.word(0x80 | UInt8(clamping: channel), UInt8(clamping: note), 0))
    }

    /// Several notes in one packet, so a chord is a single datagram.
    func noteOns(_ notes: [(note: Int, channel: Int)], velocity: Int) {
        send(words: notes.map { n in
            Self.word(0x90 | UInt8(clamping: n.channel), UInt8(clamping: n.note), UInt8(clamping: max(1, velocity)))
        })
    }

    func noteOffs(_ notes: [(note: Int, channel: Int)]) {
        send(words: notes.map { n in Self.word(0x80 | UInt8(clamping: n.channel), UInt8(clamping: n.note), 0) })
    }

    func controlChange(_ cc: Int, value: Int, channel: Int) {
        send(Self.word(0xB0 | UInt8(clamping: channel), UInt8(clamping: cc), UInt8(clamping: value)))
    }

    /// `value` is 14-bit, 8192 = centre.
    func pitchBend(_ value: Int, channel: Int) {
        let v = min(max(value, 0), 16383)
        send(Self.word(0xE0 | UInt8(clamping: channel), UInt8(v & 0x7F), UInt8((v >> 7) & 0x7F)))
    }

    func allNotesOff() {
        var words: [UInt32] = []
        for ch in 0..<16 {
            words.append(Self.word(0xB0 | UInt8(ch), 64, 0))    // sustain off
            words.append(Self.word(0xB0 | UInt8(ch), 123, 0))   // all notes off
            words.append(Self.word(0xE0 | UInt8(ch), 0, 64))    // pitch bend centre
        }
        send(words: words)
    }

    /// MPE lower zone: master = ch 1, members = ch 2…16 with ±24 semitone bend range.
    func configureMPE(enabled: Bool) {
        func rpn(_ msb: Int, _ lsb: Int, _ data: Int, channel: Int) {
            controlChange(101, value: msb, channel: channel)
            controlChange(100, value: lsb, channel: channel)
            controlChange(6, value: data, channel: channel)
            controlChange(38, value: 0, channel: channel)
        }
        rpn(0, 6, enabled ? 15 : 0, channel: 0)
        if enabled { for ch in 1...15 { rpn(0, 0, 24, channel: ch) } }
    }

    // MARK: Timing test

    /// Sends 60 silent messages (CC 119 on channel 16) exactly 100 ms apart from a real-time
    /// queue. Measure inter-arrival jitter on the Mac to compare Wi-Fi with USB.
    func runTimingTest() {
        guard !timingTestRunning else { return }
        timingTestRunning = true
        var count = 0
        let t = DispatchSource.makeTimerSource(queue: realtimeQueue)
        t.schedule(deadline: .now() + 0.2, repeating: 0.1, leeway: .nanoseconds(0))
        t.setEventHandler { [weak self] in
            guard let self else { return }
            self.send(Self.word(0xBF, 119, UInt8(count % 128)))
            count += 1
            if count >= 60 {
                t.cancel()
                DispatchQueue.main.async { self.timingTestRunning = false }
            }
        }
        t.resume()
    }

    // MARK: Sending

    private static func word(_ status: UInt8, _ d1: UInt8, _ d2: UInt8) -> UInt32 {
        (0x2 << 28) | (UInt32(status) << 16) | (UInt32(d1) << 8) | UInt32(d2)
    }

    private func send(_ word: UInt32) { send(words: [word]) }

    private func send(words: [UInt32]) {
        guard !words.isEmpty, !silent else { return }
        lock.lock()
        defer { lock.unlock() }
        let list = scratch.assumingMemoryBound(to: MIDIEventList.self)
        let packet = MIDIEventListInit(list, ._1_0)
        words.withUnsafeBufferPointer { buf in
            _ = MIDIEventListAdd(list, scratchSize, packet, 0, buf.count, buf.baseAddress!)
        }
        if routeVirtual, source != 0 { MIDIReceivedEventList(source, list) }
        if routeBridge {
            var bytes: [UInt8] = []
            for w in words where (w >> 28) == 0x2 {
                bytes += [UInt8((w >> 16) & 0xFF), UInt8((w >> 8) & 0x7F), UInt8(w & 0x7F)]
            }
            bridge.send(bytes: bytes)
        }
        if routeBluetooth {
            ble.send(messages: words.compactMap { w -> [UInt8]? in
                guard (w >> 28) == 0x2 else { return nil }
                return [UInt8((w >> 16) & 0xFF), UInt8((w >> 8) & 0x7F), UInt8(w & 0x7F)]
            })
        }
        if routeNetwork, networkDestination != 0 { MIDISendEventList(outPort, networkDestination, list) }
    }
}
