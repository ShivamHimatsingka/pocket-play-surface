import XCTest
@testable import PocketSurface

final class MusicTests: XCTestCase {
    func testLabelsUseLogicOctaveNaming() {
        XCTAssertEqual(Music.label(60), "C3")
        XCTAssertEqual(Music.label(48), "C2")
        XCTAssertEqual(Music.label(61), "C♯3")
    }

    func testChords() {
        let none = ChordModifiers()
        XCTAssertEqual(Chords.notes(root: 60, quality: .major, mods: none), [60, 64, 67])
        XCTAssertEqual(Chords.notes(root: 60, quality: .minor, mods: none), [60, 63, 67])
        var m = ChordModifiers(); m.seven = true
        XCTAssertEqual(Chords.notes(root: 60, quality: .major, mods: m), [60, 64, 67, 70])
        m = ChordModifiers(); m.sus = true
        XCTAssertEqual(Chords.notes(root: 60, quality: .major, mods: m), [60, 65, 67])
        m = ChordModifiers(); m.dim = true
        XCTAssertEqual(Chords.notes(root: 60, quality: .major, mods: m), [60, 63, 66])
        m = ChordModifiers(); m.alt = true
        XCTAssertEqual(Chords.notes(root: 60, quality: .major, mods: m), [64, 67, 72])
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

    func testVelocityMapping() {
        XCTAssertEqual(VelocityMapper.velocity(mode: .fixed, ceiling: 90, relY: 0, pressure: nil, curve: .normal), 90)
        let soft = VelocityMapper.velocity(mode: .contact, ceiling: 127, relY: 0.5, pressure: 0.1, curve: .normal)
        let hard = VelocityMapper.velocity(mode: .contact, ceiling: 127, relY: 0.5, pressure: 0.95, curve: .normal)
        XCTAssertLessThan(soft, hard)
        XCTAssertLessThanOrEqual(hard, 127)
        XCTAssertGreaterThanOrEqual(soft, 1)
        let top = VelocityMapper.velocity(mode: .position, ceiling: 127, relY: 0, pressure: nil, curve: .normal)
        let bottom = VelocityMapper.velocity(mode: .position, ceiling: 127, relY: 1, pressure: nil, curve: .normal)
        XCTAssertLessThan(top, bottom)
    }
}
