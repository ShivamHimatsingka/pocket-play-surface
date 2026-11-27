import XCTest
@testable import PocketSurface

final class MusicTests: XCTestCase {
    func testLabelsUseLogicOctaveNaming() {
        XCTAssertEqual(Music.label(60), "C3")
        XCTAssertEqual(Music.label(48), "C2")
        XCTAssertEqual(Music.label(61), "C♯3")
    }

    /// Voicings measured from Logic Pro 13's Play Surface: tones fold into the octave starting at C2 (48).
    func testChordsMatchLogicVoicings() {
        let none = ChordModifiers()
        XCTAssertEqual(Chords.power(root: 0), [48, 55])                                   // C5 = C2 + G2
        XCTAssertEqual(Chords.power(root: 7), [50, 55])                                   // G5 = D2 + G2
        XCTAssertEqual(Chords.power(root: 11), [54, 59])                                  // B5 = F#2 + B2
        XCTAssertEqual(Chords.notes(root: 0, quality: .major, mods: none), [48, 52, 55])  // C
        XCTAssertEqual(Chords.notes(root: 7, quality: .major, mods: none), [50, 55, 59])  // G = D2 G2 B2
        XCTAssertEqual(Chords.notes(root: 4, quality: .minor, mods: none), [52, 55, 59])  // Em
        var m = ChordModifiers(); m.seven = true
        XCTAssertEqual(Chords.notes(root: 7, quality: .major, mods: m), [50, 54, 55, 59]) // Gmaj7
        XCTAssertEqual(Chords.notes(root: 4, quality: .minor, mods: m), [50, 52, 55, 59]) // Em7
        m = ChordModifiers(); m.sus = true
        XCTAssertEqual(Chords.notes(root: 7, quality: .major, mods: m), [50, 55, 57])     // Gsus2
        XCTAssertEqual(Chords.notes(root: 4, quality: .minor, mods: m), [52, 57, 59])     // Esus4
        m = ChordModifiers(); m.dim = true
        XCTAssertEqual(Chords.notes(root: 7, quality: .major, mods: m), [49, 55, 58])     // Gdim
        m = ChordModifiers(); m.alt = true
        XCTAssertEqual(Chords.notes(root: 7, quality: .major, mods: m), [51, 55, 59])     // Gaug
    }

    func testKeyboardHitTestingFindsBlackKeysFirst() {
        let whites = Array(Music.whiteKeys[Music.whiteIndex(ofNote: 60)..<(Music.whiteIndex(ofNote: 60) + 7)])
        let g = KeyboardGeometry(whites: whites, size: CGSize(width: 700, height: 200))
        XCTAssertEqual(g.whites.first, 60)
        // Boundary between C and D at x=100, near the top → C♯.
        XCTAssertEqual(g.hit(CGPoint(x: 100, y: 20))?.note, 61)
        // Same x, near the bottom → white key D.
        XCTAssertEqual(g.hit(CGPoint(x: 105, y: 190))?.note, 62)
        XCTAssertEqual(g.hit(CGPoint(x: 10, y: 190))?.note, 60)
        // No black key between E and F.
        XCTAssertEqual(g.hit(CGPoint(x: 295, y: 20))?.note, 64)
        XCTAssertEqual(g.hit(CGPoint(x: 305, y: 20))?.note, 65)
    }

    func testGridHit() {
        let g = GridGeometry(cols: 12, rows: 3, size: CGSize(width: 1200, height: 300))
        let c = g.cell(at: CGPoint(x: 1199, y: 299))
        XCTAssertEqual(c?.col, 11)
        XCTAssertEqual(c?.row, 2)
    }

    func testVelocityStripIsTheLevelAndTouchMovesAroundIt() {
        func v(_ mode: VelocityMode, level: Int, pressure: Double?, relY: Double = 0.5, range: Int = 30) -> Int {
            VelocityMapper.velocity(mode: mode, level: level, relY: relY, pressure: pressure, curve: .normal, range: range)
        }
        XCTAssertEqual(v(.fixed, level: 90, pressure: 1), 90)
        // A medium touch gives exactly the strip's level.
        XCTAssertEqual(v(.contact, level: 80, pressure: 0.5), 80)
        // Soft and hard move it down and up by the range.
        XCTAssertEqual(v(.contact, level: 80, pressure: 0), 50)
        XCTAssertEqual(v(.contact, level: 80, pressure: 1), 110)
        // Raising the strip raises every touch (the strip always matters).
        XCTAssertGreaterThan(v(.contact, level: 100, pressure: 0.2), v(.contact, level: 70, pressure: 0.2))
        // Range 0 = fixed velocity.
        XCTAssertEqual(v(.contact, level: 70, pressure: 0.9, range: 0), 70)
        // Position mode: top of the key is softer than the bottom.
        XCTAssertLessThan(v(.position, level: 90, pressure: nil, relY: 0), v(.position, level: 90, pressure: nil, relY: 1))
    }

    func testMissingFingerSizeFallsBackToPositionNotAFixedGuess() {
        let none = VelocityMapper.velocity(mode: .contact, level: 90, relY: 1, pressure: nil, curve: .normal)
        let top = VelocityMapper.velocity(mode: .contact, level: 90, relY: 0, pressure: nil, curve: .normal)
        XCTAssertGreaterThan(none, top)
    }

    func testRepeatedIdenticalTouchesGiveIdenticalVelocity() {
        let all = (0..<20).map { _ in
            VelocityMapper.velocity(mode: .hybrid, level: 90, relY: 0.7, pressure: 0.6, curve: .normal)
        }
        XCTAssertEqual(Set(all).count, 1)
    }

    func testMedian() {
        XCTAssertNil(Stats.median([]))
        XCTAssertEqual(Stats.median([3, 1, 2]), 2)
        XCTAssertEqual(Stats.median([1, 2, 3, 10]), 2.5)
    }
}
