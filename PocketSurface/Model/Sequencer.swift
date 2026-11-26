import Foundation

/// Arpeggiator + note repeat on one steady clock.
///
/// Everything runs on a dedicated real-time queue with an absolute-time `DispatchSourceTimer`
/// (zero leeway), never on the UI thread, so UI work can't make notes land at random times.
/// Note-offs are scheduled on the same queue from the tick's own deadline.
final class Sequencer {
    struct Config: Equatable {
        var arpOn = false
        var pattern: ArpPattern = .up
        /// Steps per whole note: 8 = eighths, 16 = sixteenths, 32 = thirty-seconds.
        var division = 16
        var octaves = 1
        var bpm = 120.0
        /// Fraction of a step a note is held.
        var gate = 0.6

        var interval: TimeInterval { (60.0 / max(bpm, 20)) * (4.0 / Double(max(division, 1))) }
    }

    struct Repeater { var notes: [Int]; var channels: [Int]; var velocity: Int }

    private let engine: MIDIEngine
    private let queue = DispatchQueue(label: "pocketsurface.sequencer", qos: .userInteractive)

    // All of the following is touched only on `queue`.
    private var config = Config()
    private var held: [Int: [Int]] = [:]
    private var arpVelocity = 90
    private var arpChannel = 0
    private var repeaters: [Int: Repeater] = [:]
    private var timer: DispatchSourceTimer?
    private var step = 0
    private var tokenCounter = 0
    private var sounding: [Int: (token: Int, channel: Int)] = [:]

    init(engine: MIDIEngine) { self.engine = engine }

    // MARK: API (any thread)

    func configure(_ new: Config) {
        queue.async {
            let old = self.config
            self.config = new
            if !new.arpOn && old.arpOn { self.held.removeAll(); self.flush() }
            if new.interval != old.interval, self.timer != nil { self.startTimer(firstFireIn: new.interval) }
            self.stopTimerIfIdle()
        }
    }

    func setArp(id: Int, notes: [Int], velocity: Int, channel: Int) {
        queue.async {
            let idle = self.timer == nil
            self.held[id] = notes
            self.arpVelocity = velocity
            self.arpChannel = channel
            if idle {
                self.step = 0
                self.startTimer(firstFireIn: self.config.interval)
                self.tick()                       // first note is immediate, the rest keep a steady grid
            }
        }
    }

    func removeArp(id: Int) {
        queue.async {
            self.held.removeValue(forKey: id)
            if self.held.isEmpty { self.flush() }
            self.stopTimerIfIdle()
        }
    }

    func addRepeater(id: Int, notes: [Int], channels: [Int], velocity: Int) {
        queue.async {
            self.repeaters[id] = Repeater(notes: notes, channels: channels, velocity: velocity)
            if self.timer == nil { self.startTimer(firstFireIn: self.config.interval) }
        }
    }

    func removeRepeater(id: Int) {
        queue.async {
            self.repeaters.removeValue(forKey: id)
            self.stopTimerIfIdle()
        }
    }

    func stopAll() {
        queue.async {
            self.held.removeAll()
            self.repeaters.removeAll()
            self.flush()
            self.stopTimerIfIdle()
        }
    }

    // MARK: Clock

    private func startTimer(firstFireIn: TimeInterval) {
        timer?.cancel()
        let t = DispatchSource.makeTimerSource(queue: queue)
        t.schedule(deadline: .now() + firstFireIn, repeating: config.interval, leeway: .nanoseconds(0))
        t.setEventHandler { [weak self] in self?.tick() }
        t.resume()
        timer = t
    }

    private func stopTimerIfIdle() {
        guard held.isEmpty, repeaters.isEmpty else { return }
        timer?.cancel()
        timer = nil
    }

    private func tick() {
        if config.arpOn, !held.isEmpty { playArpStep() }
        for r in repeaters.values {
            for (n, c) in zip(r.notes, r.channels) { play(note: n, channel: c, velocity: r.velocity) }
        }
    }

    private func playArpStep() {
        var base = Array(Set(held.values.flatMap { $0 })).sorted()
        guard !base.isEmpty else { return }
        var seq: [Int] = []
        for oct in 0..<max(config.octaves, 1) { seq += base.map { $0 + 12 * oct } }
        seq = seq.filter { $0 <= 127 }
        base = []
        guard !seq.isEmpty else { return }
        let n = seq.count
        let index: Int
        switch config.pattern {
        case .up: index = step % n
        case .down: index = n - 1 - (step % n)
        case .upDown:
            if n == 1 { index = 0 } else {
                let cycle = 2 * n - 2
                let i = step % cycle
                index = i < n ? i : cycle - i
            }
        case .random: index = Int.random(in: 0..<n)
        }
        step += 1
        play(note: seq[index], channel: arpChannel, velocity: arpVelocity)
    }

    private func play(note: Int, channel: Int, velocity: Int) {
        if let prev = sounding[note] { engine.noteOff(note, channel: prev.channel) }   // clean retrigger
        tokenCounter += 1
        let token = tokenCounter
        sounding[note] = (token, channel)
        engine.noteOn(note, velocity: velocity, channel: channel)
        queue.asyncAfter(deadline: .now() + config.interval * config.gate) { [weak self] in
            guard let self, let s = self.sounding[note], s.token == token else { return }
            self.sounding[note] = nil
            self.engine.noteOff(note, channel: channel)
        }
    }

    private func flush() {
        for (note, s) in sounding { engine.noteOff(note, channel: s.channel) }
        sounding.removeAll()
    }
}
