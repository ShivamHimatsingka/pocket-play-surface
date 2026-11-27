import XCTest
@testable import PocketSurface

final class NoteGateTests: XCTestCase {
    private final class Log {
        private let lock = NSLock()
        private var items: [(String, Int, UInt64)] = []
        func add(_ kind: String, _ note: Int) {
            lock.lock(); items.append((kind, note, DispatchTime.now().uptimeNanoseconds)); lock.unlock()
        }
        var all: [(String, Int, UInt64)] { lock.lock(); defer { lock.unlock() }; return items }
    }

    private func makeGate(_ log: Log, minLength: TimeInterval = 0.05) -> NoteGate {
        let g = NoteGate(sendOns: { notes, _ in notes.forEach { log.add("on", $0.note) } },
                         sendOffs: { notes in notes.forEach { log.add("off", $0.note) } })
        g.minLength = minLength
        return g
    }

    func testInstantTapStillSoundsForMinimumLength() {
        let log = Log(); let g = makeGate(log)
        g.on([(note: 60, channel: 0)], velocity: 90)
        g.off([(note: 60, channel: 0)])                       // lifted in the same instant
        XCTAssertEqual(log.all.map { $0.0 }, ["on"])           // Off is held back
        Thread.sleep(forTimeInterval: 0.2)
        let e = log.all
        XCTAssertEqual(e.map { $0.0 }, ["on", "off"])
        let length = Double(e[1].2 - e[0].2) / 1e9
        XCTAssertGreaterThanOrEqual(length, 0.045)             // ~50 ms, constant
        XCTAssertLessThan(length, 0.12)
    }

    func testLongNoteReleasesImmediately() {
        let log = Log(); let g = makeGate(log, minLength: 0.02)
        g.on([(note: 60, channel: 0)], velocity: 90)
        Thread.sleep(forTimeInterval: 0.06)
        g.off([(note: 60, channel: 0)])
        XCTAssertEqual(log.all.map { $0.0 }, ["on", "off"])
    }

    func testRetriggerCutsPendingOffAndIsNotCutLater() {
        let log = Log(); let g = makeGate(log)
        g.on([(note: 60, channel: 0)], velocity: 90)
        g.off([(note: 60, channel: 0)])                        // pending
        g.on([(note: 60, channel: 0)], velocity: 90)           // fast repeat of the same key
        XCTAssertEqual(log.all.map { $0.0 }, ["on", "off", "on"])
        Thread.sleep(forTimeInterval: 0.2)                     // the stale deferred Off must not fire
        XCTAssertEqual(log.all.map { $0.0 }, ["on", "off", "on"])
    }

    func testTwoFingersOnOneNoteReleaseOnlyWhenBothLift() {
        let log = Log(); let g = makeGate(log, minLength: 0)
        g.on([(note: 60, channel: 0)], velocity: 90)
        g.on([(note: 60, channel: 0)], velocity: 90)
        g.off([(note: 60, channel: 0)])
        XCTAssertEqual(log.all.filter { $0.0 == "off" }.count, 0)
        g.off([(note: 60, channel: 0)])
        XCTAssertEqual(log.all.filter { $0.0 == "off" }.count, 1)
    }
}

final class VelocityFloorTests: XCTestCase {
    func testFastLightTapIsNeverInaudible() {
        let v = VelocityMapper.velocity(mode: .contact, level: 40, relY: 0.5, pressure: 0, curve: .normal, floor: 28, range: 30)
        XCTAssertEqual(v, 28)                       // 40 - 30 = 10, lifted to the floor
        let hard = VelocityMapper.velocity(mode: .contact, level: 100, relY: 0.5, pressure: 1, curve: .normal, floor: 28, range: 30)
        XCTAssertEqual(hard, 127)                   // 130 clamps to the MIDI maximum
    }

    func testCalibratorLearnsRangeFromPlaying() {
        var c = TouchCalibrator()
        XCTAssertNil(c.range)
        for r in stride(from: 10.0, through: 30.0, by: 1.0) { c.record(r) }
        let range = try! XCTUnwrap(c.range)
        XCTAssertGreaterThan(range.hi, range.lo + 10)
        XCTAssertLessThan(range.lo, 14)
        XCTAssertGreaterThan(range.hi, 26)
    }
}
