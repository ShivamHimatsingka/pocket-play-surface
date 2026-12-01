import Combine
import SwiftUI

/// Which notes / chord pads are lit. Separate from `SurfaceModel` so a key press only redraws the
/// views that show it, not the whole screen.
final class PressState: ObservableObject {
    /// MIDI note → number of fingers on it.
    @Published var notes: [Int: Int] = [:]
    /// Chord pad index (row * 12 + col) currently held.
    @Published var chordPads: Set<Int> = []
}

/// Learns what a soft and a hard touch look like for this finger and device.
struct TouchCalibrator {
    private(set) var peaks: [Double] = []
    private let capacity = 48

    mutating func record(_ radius: Double) {
        peaks.append(radius)
        if peaks.count > capacity { peaks.removeFirst() }
    }

    /// 10th and 90th percentile of recent peak radii, once there is enough data to trust.
    var range: (lo: Double, hi: Double)? {
        guard peaks.count >= 12 else { return nil }
        let sorted = peaks.sorted()
        let lo = sorted[Int(Double(sorted.count - 1) * 0.1)]
        let hi = sorted[Int(Double(sorted.count - 1) * 0.9)]
        return hi - lo >= 2 ? (lo, hi) : nil
    }
}

/// All playing state: which fingers hold which notes, sustain, MPE channel allocation,
/// and velocity resolution. Timing-critical repeating (arp / note repeat) lives in `Sequencer`.
final class SurfaceModel: ObservableObject {
    let engine = MIDIEngine()
    let sequencer: Sequencer
    let gate: NoteGate
    let held = PressState()
    private var calibrator = TouchCalibrator()
    private var engineBag: AnyCancellable?

    @Published var settings = Settings.load() {
        didSet {
            guard settings != oldValue else { return }
            settings.save()
            settingsChanged(from: oldValue)
        }
    }

    @Published var mods = ChordModifiers()
    @Published var sustainDown = false
    @Published var sustainLocked = false
    @Published var modValue = 0.0
    @Published var pitchValue = 0.5
    var pressedNotes: [Int: Int] { held.notes }
    var pressedChordPads: Set<Int> { held.chordPads }

    struct Voice {
        var notes: [Int]
        var channels: [Int]
        var velocity: Int
        var anchorX: CGFloat
        var pad: Int?
        var repeats: Bool
    }

    private var voices: [Int: Voice] = [:]
    private var memberChannel = 0

    private struct Pending { var radius: Double; var force: Double; var relY: Double; var start: (Int) -> Void }
    private var pending: [Int: Pending] = [:]

    private var baseChannel: Int { min(max(settings.channel, 1), 16) - 1 }

    init() {
        sequencer = Sequencer(engine: engine)
        gate = NoteGate(engine: engine)
        gate.minLength = settings.minNoteMs / 1000
        engineBag = engine.objectWillChange.sink { [weak self] _ in self?.objectWillChange.send() }
        engine.bridgeLink = settings.bridgeLink
        engine.transport = settings.transport
        if settings.polyPitch { engine.configureMPE(enabled: true) }
        sequencer.configure(settings.sequencerConfig)

        // Developer switches: `-selftest` sends a known burst of fast notes and chords through the
        // same gate → engine → network path as real touches;
        let args = ProcessInfo.processInfo.arguments
        if args.contains("-demo") {
            // For README screenshots: hold a G chord pad and a few keys, send no MIDI.
            engine.silent = true
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self] in
                guard let self else { return }
                self.press(id: -1, notes: self.chordNotes(col: 7, row: 2), velocity: 90, pad: 2 * Self.chordColumns + 7)
                self.press(id: -2, notes: [60], velocity: 90)
                self.press(id: -3, notes: [64], velocity: 90)
                self.press(id: -4, notes: [67], velocity: 90)
            }
        }
        if args.contains("-usb") { engine.transport = .usb }      // in-memory overrides for testing
        if args.contains("-bt") { engine.transport = .bluetooth }
        if args.contains("-bridge") { engine.transport = .bridge }
        if args.contains("-selftest") {
            DispatchQueue.main.asyncAfter(deadline: .now() + (args.contains("-late") ? 40 : 3)) { [weak self] in self?.runSelfTest() }
        }
    }

    /// 100 fast single notes (60 ms apart, 30 ms long) then 50 four-note chords (80 ms apart).
    /// Expect 300 Note Ons and 300 Note Offs on the receiving end.
    func runSelfTest() {
        let q = DispatchQueue(label: "pocketsurface.selftest", qos: .userInteractive)
        var i = 0
        let t = DispatchSource.makeTimerSource(queue: q)
        t.schedule(deadline: .now(), repeating: 0.06, leeway: .nanoseconds(0))
        t.setEventHandler { [weak self] in
            guard let self else { t.cancel(); return }
            if i < 100 {
                let n = [(note: 40 + (i % 40), channel: 0)]
                self.gate.on(n, velocity: 80)
                q.asyncAfter(deadline: .now() + 0.03) { self.gate.off(n) }
            } else if i < 150, (i - 100) % 4 == 0 || true {
                let base = 48 + ((i - 100) % 12)
                let chord = [base, base + 4, base + 7, base + 11].map { (note: $0, channel: 0) }
                self.gate.on(chord, velocity: 80)
                q.asyncAfter(deadline: .now() + 0.03) { self.gate.off(chord) }
            } else {
                t.cancel()
            }
            i += 1
        }
        t.resume()
    }

    // MARK: Layout helpers

    var visibleWhites: [Int] {
        let all = Music.whiteKeys
        let count = min(max(settings.whiteKeys, 5), all.count)
        let start = min(max(settings.startWhiteIndex, 0), all.count - count)
        return Array(all[start..<(start + count)])
    }

    func scrollKeyboard(toCenterFraction f: Double) {
        let total = Music.whiteKeys.count
        let count = min(max(settings.whiteKeys, 5), total)
        let start = Int((f * Double(total)).rounded()) - count / 2
        settings.startWhiteIndex = min(max(start, 0), total - count)
    }

    /// Octave buttons: one octave = 7 white keys.
    func shiftKeyboard(octaves: Int) {
        let total = Music.whiteKeys.count
        let count = min(max(settings.whiteKeys, 5), total)
        settings.startWhiteIndex = min(max(settings.startWhiteIndex + 7 * octaves, 0), total - count)
    }

    // MARK: Velocity

    /// 0…1 for a contact radius, using what this finger has actually done once enough
    /// touches are learned (Auto-calibrate), otherwise the Soft/Hard radii from Settings.
    func normalizedRadius(_ radius: Double) -> Double {
        var lo = settings.radiusMin
        var hi = settings.radiusMax
        if settings.autoCalibrate, let r = calibrator.range { lo = r.lo; hi = r.hi }
        hi = max(hi, lo + 1)
        return min(max((radius - lo) / (hi - lo), 0), 1)
    }

    /// nil when the device reported neither force nor a finger size for this touch.
    func pressure(force: Double, radius: Double) -> Double? {
        if force > 0 { return force }
        return radius > 0 ? normalizedRadius(radius) : nil
    }

    func velocity(relY: Double, pressure: Double?) -> Int {
        VelocityMapper.velocity(mode: settings.velocityMode, level: settings.velocityCeiling,
                                relY: relY, pressure: pressure, curve: settings.curve,
                                floor: settings.velocityFloor, range: settings.dynamicRange)
    }

    /// Resolve a velocity for a new touch, then call `start`. In the size-aware
    /// modes the note is held back a few ms so the finger's contact patch can
    /// grow, which is what makes soft vs. hard taps distinguishable on glass.
    /// The hold-back is a fixed delay, so it shifts every note equally.
    func begin(_ s: TouchSample, relY: Double, start: @escaping (Int) -> Void) {
        let mode = settings.velocityMode
        if mode == .fixed || mode == .position {
            start(velocity(relY: relY, pressure: nil))
            return
        }
        pending[s.id] = Pending(radius: Double(s.radius), force: Double(s.force), relY: relY, start: start)
        let delay = settings.contactDelayMs / 1000
        if delay <= 0 {
            fire(s.id)
        } else {
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in self?.fire(s.id) }
        }
    }

    func track(_ s: TouchSample) {
        guard var p = pending[s.id] else { return }
        p.radius = max(p.radius, Double(s.radius))
        p.force = max(p.force, Double(s.force))
        pending[s.id] = p
    }

    private func fire(_ id: Int) {
        guard let p = pending.removeValue(forKey: id) else { return }
        if p.force == 0, p.radius > 0 { calibrator.record(p.radius) }
        p.start(velocity(relY: p.relY, pressure: pressure(force: p.force, radius: p.radius)))
    }

    /// Finger lifted.
    func end(_ id: Int) {
        fire(id)
        release(id: id)
    }

    // MARK: Voices

    func hasVoice(_ id: Int) -> Bool { voices[id] != nil }
    func voice(_ id: Int) -> Voice? { voices[id] }

    func press(id: Int, notes: [Int], velocity: Int, anchorX: CGFloat = 0, pad: Int? = nil, repeats: Bool = false) {
        if voices[id] != nil { release(id: id) }
        let poly = settings.polyPitch
        let channels = notes.map { _ in poly ? nextMemberChannel() : baseChannel }
        let v = Voice(notes: notes, channels: channels, velocity: velocity, anchorX: anchorX, pad: pad, repeats: repeats)
        voices[id] = v

        for n in notes { held.notes[n, default: 0] += 1 }
        if let pad { held.chordPads.insert(pad) }

        if settings.arpOn && !repeats {
            sequencer.setArp(id: id, notes: notes, velocity: velocity, channel: baseChannel)
        } else {
            sound(v)
            if repeats { sequencer.addRepeater(id: id, notes: notes, channels: channels, velocity: velocity) }
        }
    }

    func release(id: Int) {
        guard let v = voices.removeValue(forKey: id) else { return }
        for n in v.notes {
            if let c = held.notes[n] { held.notes[n] = c > 1 ? c - 1 : nil }
        }
        if let pad = v.pad { held.chordPads.remove(pad) }

        if v.repeats {
            sequencer.removeRepeater(id: id)
            unsound(v)
        } else if settings.arpOn {
            sequencer.removeArp(id: id)
        } else {
            unsound(v)
        }
        if v.channels.contains(where: { $0 != baseChannel }) {
            for ch in Set(v.channels) { engine.pitchBend(8192, channel: ch) }
        }
    }

    private func sound(_ v: Voice) {
        gate.on(Array(zip(v.notes, v.channels)).map { (note: $0, channel: $1) }, velocity: v.velocity)
    }

    private func unsound(_ v: Voice) {
        gate.off(Array(zip(v.notes, v.channels)).map { (note: $0, channel: $1) })
    }

    private func nextMemberChannel() -> Int {
        memberChannel = memberChannel % 15 + 1   // 1…15 (channels 2…16)
        return memberChannel
    }

    /// Poly Pitch: slide a finger sideways to bend only its own note.
    func bend(id: Int, semitones: Double) {
        guard settings.polyPitch, let v = voices[id] else { return }
        let s = min(max(semitones, -24), 24)
        let value = 8192 + Int((s / 24 * 8191).rounded())
        for ch in Set(v.channels) { engine.pitchBend(value, channel: ch) }
    }

    // MARK: Chord pads / drum pads

    static let chordColumns = 12

    /// Row 0 = power chords (C5 …), row 1 = minor, row 2 = major. Voiced like Logic's Play Surface.
    func chordNotes(col: Int, row: Int) -> [Int] {
        let notes: [Int]
        switch row {
        case 0: notes = Chords.power(root: col)
        case 1: notes = Chords.notes(root: col, quality: .minor, mods: mods)
        default: notes = Chords.notes(root: col, quality: .major, mods: mods)
        }
        let shift = settings.chordOctave * 12
        return notes.map { min(max($0 + shift, 0), 127) }
    }

    static let drumNames = ["Kick", "Rim", "Snare", "Clap", "Tom Lo", "HH Cl", "Tom Mid", "HH Op",
                            "Tom Hi", "HH Pdl", "Snare 2", "Crash", "Perc 1", "Perc 2", "Ride", "Perc 3"]
    static let drumNotes = [36, 37, 38, 39, 41, 42, 43, 46, 45, 44, 40, 49, 47, 48, 51, 50]

    // MARK: Controllers

    func setSustain(_ on: Bool) {
        sustainDown = on
        engine.controlChange(64, value: on ? 127 : 0, channel: baseChannel)
    }

    func setMod(_ v: Double) {
        modValue = v
        engine.controlChange(1, value: Int((v * 127).rounded()), channel: baseChannel)
    }

    func setPitch(_ v: Double) {
        pitchValue = v
        engine.pitchBend(Int((v * 16383).rounded()), channel: baseChannel)
    }

    func panic() {
        sequencer.stopAll()
        voices.removeAll(); pending.removeAll()
        held.notes = [:]; held.chordPads = []
        gate.reset()
        sustainDown = false; sustainLocked = false
        modValue = 0; pitchValue = 0.5
        engine.allNotesOff()
    }

    // MARK: Settings reactions

    private func settingsChanged(from old: Settings) {
        if old.minNoteMs != settings.minNoteMs { gate.minLength = settings.minNoteMs / 1000 }
        if old.transport != settings.transport {
            releaseAllVoices()
            engine.allNotesOff()
            engine.transport = settings.transport
        }
        if old.bridgeLink != settings.bridgeLink { engine.bridgeLink = settings.bridgeLink }
        if old.polyPitch != settings.polyPitch { engine.configureMPE(enabled: settings.polyPitch) }
        if old.arpOn != settings.arpOn || old.mode != settings.mode {
            releaseAllVoices()
            engine.allNotesOff()
        }
        if old.sequencerConfig != settings.sequencerConfig { sequencer.configure(settings.sequencerConfig) }
    }

    /// Release everything that is sounding without touching UI controller state.
    private func releaseAllVoices() {
        for id in Array(voices.keys) { release(id: id) }
        sequencer.stopAll()
        gate.reset()
    }
}
