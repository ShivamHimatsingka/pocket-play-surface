import CoreMIDI
import Foundation

/// Thin CoreMIDI wrapper. Sends MIDI 1.0 channel-voice messages two ways:
///  - to the Network MIDI (RTP-MIDI) session, which a Mac connects to via
///    Audio MIDI Setup → MIDI Network Setup (nothing to install on the Mac)
///  - to a local virtual source ("Pocket Surface"), handy for testing and
///    for other apps on the same device.
final class MIDIEngine: ObservableObject {
    @Published private(set) var peerCount = 0
    @Published private(set) var networkName = ""
    @Published var networkEnabled = true { didSet { applyNetwork() } }

    private var client = MIDIClientRef()
    private(set) var source = MIDIEndpointRef()
    var clientRef: MIDIClientRef { client }
    private var outPort = MIDIPortRef()
    private let scratchSize = 512
    private let scratch: UnsafeMutableRawPointer
    private var refreshTimer: Timer?

    init() {
        scratch = UnsafeMutableRawPointer.allocate(byteCount: scratchSize, alignment: 8)
        MIDIClientCreateWithBlock("Pocket Surface" as CFString, &client) { _ in }
        MIDISourceCreateWithProtocol(client, "Pocket Surface" as CFString, ._1_0, &source)
        MIDIOutputPortCreate(client, "Pocket Surface Out" as CFString, &outPort)
        applyNetwork()
        refreshTimer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in
            self?.refreshStatus()
        }
        refreshStatus()
    }

    deinit {
        refreshTimer?.invalidate()
        scratch.deallocate()
    }

    // MARK: Network session

    private func applyNetwork() {
        let session = MIDINetworkSession.default()
        session.isEnabled = networkEnabled
        session.connectionPolicy = .anyone
        refreshStatus()
    }

    func refreshStatus() {
        let session = MIDINetworkSession.default()
        peerCount = session.connections().count
        networkName = session.networkName
    }

    // MARK: Messages (channel is 0-based)

    func noteOn(_ note: Int, velocity: Int, channel: Int) {
        send(0x90 | UInt8(clamping: channel), UInt8(clamping: note), UInt8(clamping: max(1, velocity)))
    }

    func noteOff(_ note: Int, channel: Int) {
        send(0x80 | UInt8(clamping: channel), UInt8(clamping: note), 0)
    }

    func controlChange(_ cc: Int, value: Int, channel: Int) {
        send(0xB0 | UInt8(clamping: channel), UInt8(clamping: cc), UInt8(clamping: value))
    }

    /// `value` is 14-bit, 8192 = centre.
    func pitchBend(_ value: Int, channel: Int) {
        let v = min(max(value, 0), 16383)
        send(0xE0 | UInt8(clamping: channel), UInt8(v & 0x7F), UInt8((v >> 7) & 0x7F))
    }

    func allNotesOff() {
        for ch in 0..<16 {
            controlChange(64, value: 0, channel: ch)   // sustain off
            controlChange(123, value: 0, channel: ch)  // all notes off
            pitchBend(8192, channel: ch)
        }
    }

    /// MPE lower zone: master = ch 1, members = ch 2…16 with ±24 semitone bend range.
    func configureMPE(enabled: Bool) {
        func rpn(_ msb: Int, _ lsb: Int, _ data: Int, channel: Int) {
            controlChange(101, value: msb, channel: channel)
            controlChange(100, value: lsb, channel: channel)
            controlChange(6, value: data, channel: channel)
            controlChange(38, value: 0, channel: channel)
        }
        rpn(0, 6, enabled ? 15 : 0, channel: 0)           // MPE Configuration Message
        if enabled {
            for ch in 1...15 { rpn(0, 0, 24, channel: ch) } // pitch-bend range
        }
    }

    // MARK: Sending

    private func send(_ status: UInt8, _ d1: UInt8, _ d2: UInt8) {
        var word: UInt32 = (0x2 << 28) | (UInt32(status) << 16) | (UInt32(d1) << 8) | UInt32(d2)
        let list = scratch.assumingMemoryBound(to: MIDIEventList.self)
        let packet = MIDIEventListInit(list, ._1_0)
        _ = MIDIEventListAdd(list, scratchSize, packet, 0, 1, &word)
        // The virtual source can be unavailable (e.g. in the iOS Simulator); network still works.
        if source != 0 { MIDIReceivedEventList(source, list) }
        if networkEnabled {
            MIDISendEventList(outPort, MIDINetworkSession.default().destinationEndpoint(), list)
        }
    }
}
