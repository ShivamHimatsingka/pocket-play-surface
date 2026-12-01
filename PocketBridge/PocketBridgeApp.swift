import CoreMIDI
import Network
import ServiceManagement
import SwiftUI

/// Pocket Bridge: receives MIDI from the Pocket Surface iPhone app over TCP (USB link or Wi-Fi) and
/// exposes it to Logic Pro as a CoreMIDI virtual source named "Pocket Surface".
///
/// Wire format: a stream of frames, each `[n][n bytes]` where the n bytes are complete 3-byte
/// MIDI channel messages (status, data1, data2). TCP gives ordering and no loss; no-delay keeps
/// latency low; a USB cable gives a steady, sub-millisecond link.
final class Bridge: ObservableObject {
    static let serviceType = "_pocketsurface._tcp"

    @Published var status = "Starting…"
    @Published var clients = 0
    @Published var messages = 0

    private var client = MIDIClientRef()
    private var source = MIDIEndpointRef()
    private var listener: NWListener?
    private let queue = DispatchQueue(label: "pocketbridge", qos: .userInteractive)
    private let scratch = UnsafeMutableRawPointer.allocate(byteCount: 1024, alignment: 8)
    private var connections: [ObjectIdentifier: NWConnection] = [:]
    private var received = 0

    init() {
        MIDIClientCreate("Pocket Bridge" as CFString, nil, nil, &client)
        let s = MIDISourceCreateWithProtocol(client, "Pocket Surface" as CFString, ._1_0, &source)
        if s != noErr { NSLog("PocketBridge: MIDISourceCreate failed %d", s) }
        startListening()
    }

    private func startListening() {
        let tcp = NWProtocolTCP.Options()
        tcp.noDelay = true
        let params = NWParameters(tls: nil, tcp: tcp)
        params.includePeerToPeer = true
        do {
            let l = try NWListener(using: params)
            l.service = NWListener.Service(name: "Pocket Surface Bridge", type: Self.serviceType)
            l.stateUpdateHandler = { [weak self] state in
                DispatchQueue.main.async {
                    switch state {
                    case .ready: self?.status = "Ready. Waiting for the iPhone app"
                    case .failed(let e): self?.status = "Failed: \(e)"
                    default: break
                    }
                }
            }
            l.newConnectionHandler = { [weak self] c in self?.accept(c) }
            l.start(queue: queue)
            listener = l
        } catch {
            status = "Could not listen: \(error)"
        }
    }

    private func accept(_ c: NWConnection) {
        let id = ObjectIdentifier(c)
        connections[id] = c
        c.stateUpdateHandler = { [weak self] state in
            guard let self else { return }
            switch state {
            case .ready:
                DispatchQueue.main.async { self.clients = self.connections.count; self.status = "iPhone connected" }
            case .failed, .cancelled:
                self.connections[id] = nil
                DispatchQueue.main.async {
                    self.clients = self.connections.count
                    if self.connections.isEmpty { self.status = "Ready. Waiting for the iPhone app" }
                }
            default: break
            }
        }
        c.start(queue: queue)
        var buffer = Data()
        func receive() {
            c.receive(minimumIncompleteLength: 1, maximumLength: 4096) { [weak self] data, _, isComplete, error in
                guard let self else { return }
                if let data { buffer.append(data); self.drain(&buffer) }
                if isComplete || error != nil { c.cancel(); return }
                receive()
            }
        }
        receive()
    }

    /// Pull complete frames out of `buffer` and forward them as MIDI.
    private func drain(_ buffer: inout Data) {
        while let first = buffer.first {
            let n = Int(first)
            guard buffer.count >= 1 + n else { return }
            let body = buffer.subdata(in: (buffer.startIndex + 1)..<(buffer.startIndex + 1 + n))
            buffer.removeFirst(1 + n)
            forward(body)
        }
    }

    private func forward(_ bytes: Data) {
        var words: [UInt32] = []
        var i = bytes.startIndex
        while i + 2 < bytes.endIndex {
            let st = UInt32(bytes[i]), d1 = UInt32(bytes[i + 1] & 0x7F), d2 = UInt32(bytes[i + 2] & 0x7F)
            words.append((0x2 << 28) | (st << 16) | (d1 << 8) | d2)
            i += 3
        }
        guard !words.isEmpty else { return }
        let list = scratch.assumingMemoryBound(to: MIDIEventList.self)
        let packet = MIDIEventListInit(list, ._1_0)
        words.withUnsafeBufferPointer { buf in
            _ = MIDIEventListAdd(list, 1024, packet, 0, buf.count, buf.baseAddress!)
        }
        MIDIReceivedEventList(source, list)
        received += words.count
        if received % 25 == 0 { let n = received; DispatchQueue.main.async { self.messages = n } }
    }
}

@main
struct PocketBridgeApp: App {
    @StateObject private var bridge = Bridge()

    var body: some Scene {
        MenuBarExtra("Pocket Bridge", systemImage: "pianokeys") {
            Text(bridge.status)
            Text("Connected iPhones: \(bridge.clients)")
            Text("MIDI messages: \(bridge.messages)")
            Divider()
            Text("MIDI input in Logic: “Pocket Surface”")
            Toggle("Start at login", isOn: Binding(
                get: { SMAppService.mainApp.status == .enabled },
                set: { on in
                    do { if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() } }
                    catch { NSLog("PocketBridge: login item change failed: %@", "\(error)") }
                }))
            Button("Quit Pocket Bridge") { NSApplication.shared.terminate(nil) }
        }
    }
}
