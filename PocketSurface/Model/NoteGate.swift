import Foundation

/// Sits between the touch handlers and MIDI for directly played notes. It guarantees:
///  - **Minimum note length.** A very fast tap (or a main-thread hiccup that delivers touch-down and
///    touch-up in the same instant) would otherwise send Note On and Note Off back to back, which
///    instruments render as a click or nothing. The Note Off is held back until the note has sounded
///    for `minLength`, on a real-time queue, so the delay is constant.
///  - **Clean retriggers.** Pressing a note again while its Note Off is pending sends the Off first.
///  - **Reference counting.** Two fingers on the same note only release it when both lift.
final class NoteGate {
    struct Event: Equatable { let note: Int; let channel: Int }

    private struct Key: Hashable { let note: Int; let channel: Int }
    private struct State { var since: UInt64; var token: Int; var holds: Int; var offPending: Bool }

    typealias NoteList = [(note: Int, channel: Int)]
    private let sendOns: (NoteList, Int) -> Void
    private let sendOffs: (NoteList) -> Void
    private let queue = DispatchQueue(label: "pocketsurface.notegate", qos: .userInteractive)
    private let lock = NSLock()
    private var states: [Key: State] = [:]
    private var counter = 0

    /// Seconds. 0 disables the hold-back.
    var minLength: TimeInterval {
        get { lock.lock(); defer { lock.unlock() }; return _minLength }
        set { lock.lock(); _minLength = max(0, newValue); lock.unlock() }
    }
    private var _minLength: TimeInterval = 0.04

    init(sendOns: @escaping (NoteList, Int) -> Void, sendOffs: @escaping (NoteList) -> Void) {
        self.sendOns = sendOns
        self.sendOffs = sendOffs
    }

    convenience init(engine: MIDIEngine) {
        self.init(sendOns: { engine.noteOns($0, velocity: $1) }, sendOffs: { engine.noteOffs($0) })
    }

    func on(_ notes: [(note: Int, channel: Int)], velocity: Int) {
        var cutFirst: [(note: Int, channel: Int)] = []
        lock.lock()
        for n in notes {
            let k = Key(note: n.note, channel: n.channel)
            counter += 1
            if var s = states[k] {
                if s.offPending { cutFirst.append(n); s.holds = 0 }
                s.holds += 1
                s.since = DispatchTime.now().uptimeNanoseconds
                s.token = counter
                s.offPending = false
                states[k] = s
            } else {
                states[k] = State(since: DispatchTime.now().uptimeNanoseconds, token: counter, holds: 1, offPending: false)
            }
        }
        lock.unlock()
        if !cutFirst.isEmpty { sendOffs(cutFirst) }
        sendOns(notes, velocity)
    }

    func off(_ notes: [(note: Int, channel: Int)]) {
        var now: [(note: Int, channel: Int)] = []
        lock.lock()
        let t = DispatchTime.now().uptimeNanoseconds
        for n in notes {
            let k = Key(note: n.note, channel: n.channel)
            guard var s = states[k] else { now.append(n); continue }
            s.holds -= 1
            if s.holds > 0 { states[k] = s; continue }          // another finger still holds it
            let elapsed = Double(t &- s.since) / 1_000_000_000
            if elapsed >= _minLength {
                states[k] = nil
                now.append(n)
            } else {
                s.offPending = true
                states[k] = s
                let token = s.token
                queue.asyncAfter(deadline: .now() + (_minLength - elapsed)) { [weak self] in
                    self?.finishDeferredOff(k, token: token)
                }
            }
        }
        lock.unlock()
        if !now.isEmpty { sendOffs(now) }
    }

    private func finishDeferredOff(_ k: Key, token: Int) {
        lock.lock()
        guard let s = states[k], s.token == token, s.offPending else { lock.unlock(); return }
        states[k] = nil
        lock.unlock()
        sendOffs([(note: k.note, channel: k.channel)])
    }

    func reset() {
        lock.lock(); states.removeAll(); lock.unlock()
    }
}
