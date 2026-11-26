import XCTest
@testable import PocketSurface

final class SequencerTests: XCTestCase {
    func testIntervalFromTempoAndDivision() {
        var c = Sequencer.Config()
        c.bpm = 120; c.division = 16
        XCTAssertEqual(c.interval, 0.125, accuracy: 1e-9)   // 16th at 120 BPM
        c.division = 8
        XCTAssertEqual(c.interval, 0.25, accuracy: 1e-9)
    }

    func testChordNoteOnsAreOnePacket() {
        // Smoke test: batching many notes must not crash or overflow the packet buffer.
        let e = MIDIEngine()
        e.noteOns((0..<16).map { (note: 40 + $0, channel: 0) }, velocity: 90)
        e.noteOffs((0..<16).map { (note: 40 + $0, channel: 0) })
        e.allNotesOff()
    }
}
