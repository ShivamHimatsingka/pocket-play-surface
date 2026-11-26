import Combine
import SwiftUI

/// All playing state: which fingers hold which notes, sustain, arpeggiator,
/// note repeat, MPE channel allocation, and velocity resolution.
final class SurfaceModel: ObservableObject {
    let engine = MIDIEngine()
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
    /// MIDI note → number of fingers on it (for highlighting).
    @Published private(set) var pressedNotes: [Int: Int] = [:]
    /// Chord pad index (row * 12 + col) currently held.
    @Published private(set) var pressedChordPads: Set<Int> = []

    struct Voice {
        var notes: [Int]
        var channels: [Int]
        var velocity: Int
        var anchorX: CGFloat
        var pad: Int?
        var repeats: Bool
    }

    private var voices: [Int: Voice] = [:]
    private var repeatTimers: [Int: Timer] = [:]
    private var arpTimer: Timer?
    private var arpStep = 0
    private var arpDirectionUp = true
    private var memberChannel = 0

    private struct Pending { var pressure: Double; var relY: Double; var start: (Int) -> Void }
    private var pending: [Int: Pending] = [:]

    private var baseChannel: Int { min(max(settings.channel, 1), 16) - 1 }

    init() {
        engineBag = engine.objectWillChange.sink { [weak self] _ in self?.objectWillChange.send() }
        if settings.polyPitch { engine.configureMPE(enabled: true) }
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

    // MARK: Velocity

    func pressure(of s: TouchSample) -> Double {
        if s.force > 0 { return Double(s.force) }
        let lo = settings.radiusMin
        let hi = max(settings.radiusMax, lo + 1)
        return min(max((Double(s.radius) - lo) / (hi - lo), 0), 1)
    }

    func velocity(relY: Double, pressure: Double?) -> Int {
        VelocityMapper.velocity(mode: settings.velocityMode, ceiling: settings.velocityCeiling,
                                relY: relY, pressure: pressure, curve: settings.curve)
    }

    /// Resolve a velocity for a new touch, then call `start`. In the size-aware
    /// modes the note is held back a few ms so the finger's contact patch can
    /// grow, which is what makes soft vs. hard taps distinguishable on glass.
    func begin(_ s: TouchSample, relY: Double, start: @escaping (Int) -> Void) {
        let mode = settings.velocityMode
        if mode == .fixed || mode == .position {
            start(velocity(relY: relY, pressure: nil))
            return
        }
        pending[s.id] = Pending(pressure: pressure(of: s), relY: relY, start: start)
        let delay = settings.contactDelayMs / 1000
        if delay <= 0 {
            fire(s.id)
        } else {
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in self?.fire(s.id) }
        }
    }

    func track(_ s: TouchSample) {
        guard var p = pending[s.id] else { return }
        p.pressure = max(p.pressure, pressure(of: s))
        pending[s.id] = p
    }

    private func fire(_ id: Int) {
        guard let p = pending.removeValue(forKey: id) else { return }
        p.start(velocity(relY: p.relY, pressure: p.pressure))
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

        for n in notes { pressedNotes[n, default: 0] += 1 }
        if let pad { pressedChordPads.insert(pad) }

        if settings.arpOn && !repeats {
            startArpIfNeeded()
        } else {
            sound(v)
            if repeats { startRepeat(id: id) }
        }
    }

    func release(id: Int) {
        guard let v = voices.removeValue(forKey: id) else { return }
        for n in v.notes {
            if let c = pressedNotes[n] { pressedNotes[n] = c > 1 ? c - 1 : nil }
        }
        if let pad = v.pad { pressedChordPads.remove(pad) }

        repeatTimers.removeValue(forKey: id)?.invalidate()
        if !(settings.arpOn && !v.repeats) {
            unsound(v)
        }
        if v.polyChannelsUsed(base: baseChannel) {
            for ch in v.channels { engine.pitchBend(8192, channel: ch) }
        }
        if settings.arpOn { stopArpIfIdle() }
    }

    private func sound(_ v: Voice) {
        for (n, ch) in zip(v.notes, v.channels) { engine.noteOn(n, velocity: v.velocity, channel: ch) }
    }

    private func unsound(_ v: Voice) {
        for (n, ch) in zip(v.notes, v.channels) { engine.noteOff(n, channel: ch) }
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

    func chordNotes(col: Int, row: Int) -> [Int] {
        switch row {
        case 0: return [84 + col]
        case 1: return Chords.notes(root: settings.chordRoot + col, quality: .minor, mods: mods)
        default: return Chords.notes(root: settings.chordRoot + col, quality: .major, mods: mods)
        }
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
        for t in repeatTimers.values { t.invalidate() }
        repeatTimers.removeAll()
        arpTimer?.invalidate(); arpTimer = nil
        voices.removeAll(); pending.removeAll()
        pressedNotes = [:]; pressedChordPads = []
        sustainDown = false; sustainLocked = false
        modValue = 0; pitchValue = 0.5
        engine.allNotesOff()
    }

    // MARK: Arpeggiator + note repeat

    private var stepInterval: TimeInterval {
        // division = notes per whole note (4/4): 16 → sixteenth notes.
        (60.0 / max(settings.bpm, 20)) * (4.0 / Double(max(settings.arpDivision, 1)))
    }

    private func startRepeat(id: Int) {
        let t = Timer(timeInterval: stepInterval, repeats: true) { [weak self] _ in
            guard let self, let v = self.voices[id] else { return }
            self.unsound(v)
            self.sound(v)
        }
        RunLoop.main.add(t, forMode: .common)
        repeatTimers[id] = t
    }

    private func startArpIfNeeded() {
        guard arpTimer == nil else { return }
        arpStep = 0
        arpDirectionUp = true
        arpTick()
        let t = Timer(timeInterval: stepInterval, repeats: true) { [weak self] _ in self?.arpTick() }
        RunLoop.main.add(t, forMode: .common)
        arpTimer = t
    }

    private func stopArpIfIdle() {
        if !voices.values.contains(where: { !$0.repeats }) {
            arpTimer?.invalidate()
            arpTimer = nil
        }
    }

    private func arpTick() {
        let held = voices.values.filter { !$0.repeats }
        guard !held.isEmpty else { return }
        let base = Array(Set(held.flatMap { $0.notes })).sorted()
        var seq: [Int] = []
        for oct in 0..<max(settings.arpOctaves, 1) { seq += base.map { $0 + 12 * oct } }
        seq = seq.filter { $0 <= 127 }
        guard !seq.isEmpty else { return }

        let note: Int
        switch settings.arpPattern {
        case .up:
            note = seq[arpStep % seq.count]; arpStep += 1
        case .down:
            note = seq[seq.count - 1 - (arpStep % seq.count)]; arpStep += 1
        case .upDown:
            if seq.count == 1 { note = seq[0] } else {
                note = seq[min(max(arpStep, 0), seq.count - 1)]
                if arpDirectionUp { arpStep += 1; if arpStep >= seq.count - 1 { arpDirectionUp = false } }
                else { arpStep -= 1; if arpStep <= 0 { arpDirectionUp = true } }
            }
        case .random:
            note = seq.randomElement() ?? seq[0]
        }
        let vel = held.first?.velocity ?? 90
        let ch = baseChannel
        engine.noteOn(note, velocity: vel, channel: ch)
        DispatchQueue.main.asyncAfter(deadline: .now() + stepInterval * 0.7) { [weak self] in
            self?.engine.noteOff(note, channel: ch)
        }
    }

    // MARK: Settings reactions

    private func settingsChanged(from old: Settings) {
        if old.polyPitch != settings.polyPitch {
            engine.configureMPE(enabled: settings.polyPitch)
        }
        if old.arpOn != settings.arpOn || old.mode != settings.mode {
            panicVoicesOnly()
        }
        if old.arpDivision != settings.arpDivision || old.bpm != settings.bpm, arpTimer != nil {
            arpTimer?.invalidate(); arpTimer = nil
            if voices.values.contains(where: { !$0.repeats }) { startArpIfNeeded() }
        }
    }

    /// Release everything that is sounding without touching UI controller state.
    private func panicVoicesOnly() {
        for id in Array(voices.keys) { release(id: id) }
        arpTimer?.invalidate(); arpTimer = nil
        engine.allNotesOff()
    }
}

private extension SurfaceModel.Voice {
    func polyChannelsUsed(base: Int) -> Bool { channels.contains { $0 != base } }
}
