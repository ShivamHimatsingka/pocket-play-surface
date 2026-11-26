import XCTest
@testable import PocketSurface

final class SurfaceModelTests: XCTestCase {
    private func makeModel() -> SurfaceModel {
        let m = SurfaceModel()
        m.settings = Settings()          // defaults, independent of saved prefs
        return m
    }

    func testTenFingersHoldTenNotes() {
        let m = makeModel()
        for i in 0..<10 { m.press(id: 100 + i, notes: [60 + i], velocity: 90) }
        XCTAssertEqual(m.pressedNotes.count, 10)
        for i in 0..<10 { m.release(id: 100 + i) }
        XCTAssertTrue(m.pressedNotes.isEmpty)
    }

    func testTwoFingersOnSameNoteNeedBothReleased() {
        let m = makeModel()
        m.press(id: 1, notes: [60], velocity: 90)
        m.press(id: 2, notes: [60], velocity: 90)
        m.release(id: 1)
        XCTAssertNotNil(m.pressedNotes[60])
        m.release(id: 2)
        XCTAssertNil(m.pressedNotes[60])
    }

    func testChordPadsHighlightAndRelease() {
        let m = makeModel()
        m.press(id: 5, notes: m.chordNotes(col: 0, row: 2), velocity: 100, pad: 24)
        XCTAssertEqual(m.pressedNotes.keys.sorted(), [48, 52, 55])
        XCTAssertTrue(m.pressedChordPads.contains(24))
        m.end(5)
        XCTAssertTrue(m.pressedNotes.isEmpty)
        XCTAssertTrue(m.pressedChordPads.isEmpty)
    }

    func testChordModifiersChangePads() {
        let m = makeModel()
        m.mods.seven = true
        XCTAssertEqual(m.chordNotes(col: 7, row: 2), [50, 54, 55, 59])   // Gmaj7, folded into C2 octave
        XCTAssertEqual(m.chordNotes(col: 0, row: 0), [48, 55])            // C5 power chord
    }

    func testPressingAgainOnSameTouchReplacesNote() {
        let m = makeModel()
        m.press(id: 1, notes: [60], velocity: 90)
        m.press(id: 1, notes: [62], velocity: 90)   // glissando
        XCTAssertEqual(m.pressedNotes.keys.sorted(), [62])
    }

    func testSizeAwareVelocityFiresAfterSamplingWindow() {
        let m = makeModel()
        m.settings.velocityMode = .contact
        m.settings.contactDelayMs = 10
        var got: Int?
        let soft = TouchSample(id: 9, location: .zero, radius: 6, force: 0)
        let firm = TouchSample(id: 9, location: .zero, radius: 20, force: 0)
        m.begin(soft, relY: 0.5) { got = $0 }
        XCTAssertNil(got)                      // held back for the window
        m.track(firm)                          // contact patch grows
        let exp = expectation(description: "fires")
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { exp.fulfill() }
        wait(for: [exp], timeout: 1)
        // Used the grown radius (→ ceiling of 100), not the soft first sample (→ ~1).
        XCTAssertEqual(got, m.settings.velocityCeiling)
    }

    func testTapShorterThanWindowStillSounds() {
        let m = makeModel()
        m.settings.velocityMode = .contact
        var got: Int?
        m.begin(TouchSample(id: 3, location: .zero, radius: 10, force: 0), relY: 0.5) { got = $0 }
        m.end(3)                               // lifted before the window elapsed
        XCTAssertNotNil(got)
    }
}
