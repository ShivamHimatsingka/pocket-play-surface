import Foundation

enum SurfaceMode: String, Codable { case keys, pads }

enum ArpPattern: String, CaseIterable, Codable, Identifiable {
    case up, down, upDown, random
    var id: String { rawValue }
    var title: String {
        switch self {
        case .up: "Up"
        case .down: "Down"
        case .upDown: "Up & Down"
        case .random: "Random"
        }
    }
}

struct Settings: Codable, Equatable {
    var velocityMode: VelocityMode = .hybrid
    var curve: VelocityCurve = .normal
    /// Velocity strip: the velocity of a medium touch (the fixed value in Fixed mode).
    var velocityCeiling = 90
    /// How far (±) finger size / key position can move velocity away from the strip's level.
    var dynamicRange = 30
    /// Contact radius (points) that maps to the softest / hardest touch.
    var radiusMin = 6.0
    var radiusMax = 20.0
    /// How long to watch a finger's contact grow before sending Note On.
    var contactDelayMs = 12.0
    /// Quietest velocity a dynamic mode will send, so a fast light tap is never inaudible.
    var velocityFloor = 28
    /// Learn what a soft and a hard touch look like from your own playing instead of the fixed radii.
    var autoCalibrate = false
    /// A note always sounds at least this long, even for the fastest tap.
    var minNoteMs = 40.0
    /// Let a finger slide from key to key. Off by default: a tap that drifts a little must not retrigger.
    var glide = false

    var transport: MIDITransport = .bridge
    var bridgeLink: BridgeLink = .auto

    var polyPitch = false
    var whiteKeys = 12
    var startWhiteIndex = Music.whiteIndex(ofNote: 48)
    var channel = 1
    /// Shifts all chord pads by whole octaves (Logic's default is 0).
    var chordOctave = 0
    var showChords = true
    var mode: SurfaceMode = .keys

    var arpOn = false
    var arpPattern: ArpPattern = .up
    var arpDivision = 16
    var arpOctaves = 1
    var bpm = 120.0
    var noteRepeat = false

    private static let key = "pocketsurface.settings.v5"

    static func load() -> Settings {
        guard let data = UserDefaults.standard.data(forKey: key),
              let s = try? JSONDecoder().decode(Settings.self, from: data) else { return Settings() }
        return s
    }

    func save() {
        if let data = try? JSONEncoder().encode(self) {
            UserDefaults.standard.set(data, forKey: Settings.key)
        }
    }

    var sequencerConfig: Sequencer.Config {
        Sequencer.Config(arpOn: arpOn, pattern: arpPattern, division: arpDivision, octaves: arpOctaves, bpm: bpm)
    }
}
