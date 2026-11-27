import CoreGraphics
import Foundation

enum Music {
    private static let names = ["C", "C♯", "D", "E♭", "E", "F", "F♯", "G", "A♭", "A", "B♭", "B"]

    static func isBlack(_ note: Int) -> Bool { [1, 3, 6, 8, 10].contains(((note % 12) + 12) % 12) }

    /// Logic naming: MIDI 60 = C3.
    static func label(_ note: Int) -> String {
        "\(names[((note % 12) + 12) % 12])\(note / 12 - 2)"
    }

    static func pitchClassName(_ note: Int) -> String { names[((note % 12) + 12) % 12] }

    /// White keys of an 88-key piano, A0 (21) … C8 (108).
    static let whiteKeys: [Int] = (21...108).filter { !isBlack($0) }

    static func whiteIndex(ofNote note: Int) -> Int {
        whiteKeys.firstIndex(where: { $0 >= note }) ?? 0
    }
}

struct ChordModifiers: Equatable {
    var seven = false
    var sus = false
    var dim = false
    var alt = false
}

enum ChordQuality { case major, minor }

/// Chord pads, voiced the way Logic Pro 13's Play Surface voices them (measured by
/// pressing its pads and reading which keys light up): every chord tone is folded
/// into the single octave starting at C2 (MIDI 48), so chords never jump register.
///  - Top row "C5, C♯5 …" are POWER CHORDS (root + fifth), not single notes.
///  - 7: major 7th on major pads, minor 7th on minor pads (dim → diminished 7th).
///  - Sus: sus2 on major pads, sus4 on minor pads.
///  - Dim: diminished triad.  Alt: augmented fifth.
enum Chords {
    /// C2: the bottom of the octave all pad chords are folded into.
    static let foldBase = 48

    /// `root` is a pitch class 0…11 (C = 0).
    static func power(root: Int) -> [Int] {
        fold(root: root, intervals: [0, 7])
    }

    static func notes(root: Int, quality: ChordQuality, mods: ChordModifiers) -> [Int] {
        var third = quality == .major ? 4 : 3
        var fifth = 7
        if mods.dim { third = 3; fifth = 6 }
        else if mods.alt { fifth = 8 }
        if mods.sus && !mods.dim { third = quality == .major ? 2 : 5 }
        var intervals = [0, third, fifth]
        if mods.seven {
            intervals.append(mods.dim ? 9 : (quality == .major && !mods.sus ? 11 : 10))
        }
        return fold(root: root, intervals: intervals)
    }

    private static func fold(root: Int, intervals: [Int]) -> [Int] {
        let pcs = intervals.map { (((root + $0) % 12) + 12) % 12 }
        return Array(Set(pcs)).map { foldBase + $0 }.sorted()
    }
}

// MARK: - Geometry

/// Piano layout over a slice of white keys; also does touch hit-testing.
struct KeyboardGeometry {
    let whites: [Int]
    let size: CGSize

    var whiteWidth: CGFloat { size.width / CGFloat(max(whites.count, 1)) }
    var blackWidth: CGFloat { whiteWidth * 0.62 }
    var blackHeight: CGFloat { size.height * 0.60 }

    var blacks: [(note: Int, rect: CGRect)] {
        var out: [(Int, CGRect)] = []
        for (i, w) in whites.enumerated() where i + 1 < whites.count {
            if whites[i + 1] == w + 2 {
                let cx = CGFloat(i + 1) * whiteWidth
                out.append((w + 1, CGRect(x: cx - blackWidth / 2, y: 0, width: blackWidth, height: blackHeight)))
            }
        }
        return out
    }

    /// `relY` is 0 at the top of the key, 1 at the bottom.
    func hit(_ p: CGPoint) -> (note: Int, relY: Double)? {
        guard !whites.isEmpty, size.width > 0, size.height > 0 else { return nil }
        let x = min(max(p.x, 0), size.width - 0.01)
        let y = min(max(p.y, 0), size.height)
        if y < blackHeight {
            for b in blacks where b.rect.contains(CGPoint(x: x, y: y)) {
                return (b.note, Double(y / blackHeight))
            }
        }
        let i = min(Int(x / whiteWidth), whites.count - 1)
        return (whites[i], Double(y / size.height))
    }
}

/// Uniform grid (chord pads, drum pads).
struct GridGeometry {
    let cols: Int
    let rows: Int
    let size: CGSize

    var cellWidth: CGFloat { size.width / CGFloat(cols) }
    var cellHeight: CGFloat { size.height / CGFloat(rows) }

    func cell(at p: CGPoint) -> (col: Int, row: Int, relY: Double)? {
        guard size.width > 0, size.height > 0 else { return nil }
        let x = min(max(p.x, 0), size.width - 0.01)
        let y = min(max(p.y, 0), size.height - 0.01)
        let col = Int(x / cellWidth), row = Int(y / cellHeight)
        let relY = Double((y - CGFloat(row) * cellHeight) / cellHeight)
        return (col, row, relY)
    }

    func rect(col: Int, row: Int, gap: CGFloat = 3) -> CGRect {
        CGRect(x: CGFloat(col) * cellWidth, y: CGFloat(row) * cellHeight, width: cellWidth, height: cellHeight)
            .insetBy(dx: gap / 2, dy: gap / 2)
    }
}

// MARK: - Velocity

enum VelocityMode: String, CaseIterable, Codable, Identifiable {
    case fixed, position, contact, hybrid
    var id: String { rawValue }
    var title: String {
        switch self {
        case .fixed: "Fixed"
        case .position: "Key position"
        case .contact: "Touch size"
        case .hybrid: "Position + size"
        }
    }
}

enum VelocityCurve: String, CaseIterable, Codable, Identifiable {
    case soft, normal, hard
    var id: String { rawValue }
    var gamma: Double {
        switch self {
        case .soft: 0.6
        case .normal: 1.0
        case .hard: 1.7
        }
    }
}

enum VelocityMapper {
    /// The Velocity strip is the **level**: the velocity of a medium touch. In the dynamic modes the
    /// touch moves the result up or down from that level by at most `range`, so the strip always matters.
    /// - Parameters:
    ///   - relY: 0 = top of the key/pad (soft), 1 = bottom (hard).
    ///   - pressure: 0…1 from touch force or finger size; `nil` when the device reported none
    ///     (position is used instead, never a silent default).
    ///   - floor: quietest velocity a dynamic mode returns.
    static func velocity(mode: VelocityMode, level: Int, relY: Double, pressure: Double?,
                         curve: VelocityCurve, floor: Int = 1, range: Int = 30) -> Int {
        let centre = min(max(level, 1), 127)
        let pos = min(max(0.1 + 0.9 * relY, 0), 1)
        let x: Double
        switch mode {
        case .fixed: return centre
        case .position: x = pos
        case .contact: x = pressure ?? pos
        case .hybrid: x = 0.5 * pos + 0.5 * (pressure ?? pos)
        }
        let d = (min(max(x, 0), 1) - 0.5) * 2                       // -1 (lightest) … +1 (hardest)
        let shaped = (d < 0 ? -1.0 : 1.0) * pow(abs(d), curve.gamma)
        let v = Double(centre) + shaped * Double(range)
        return min(max(Int(v.rounded()), max(floor, 1)), 127)
    }
}

enum Stats {
    static func median(_ values: [Double]) -> Double? {
        guard !values.isEmpty else { return nil }
        let s = values.sorted()
        let m = s.count / 2
        return s.count % 2 == 1 ? s[m] : (s[m - 1] + s[m]) / 2
    }
}
