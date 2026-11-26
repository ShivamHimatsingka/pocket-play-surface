import SwiftUI

/// 3 × 12 chord pads: notes on top, minor chords, major chords.
struct ChordPadsView: View {
    @ObservedObject var model: SurfaceModel
    @ObservedObject private var held: PressState

    init(model: SurfaceModel) {
        self.model = model
        self.held = model.held
    }
    private let cols = SurfaceModel.chordColumns
    private let rows = 3

    var body: some View {
        GeometryReader { geo in
            let g = GridGeometry(cols: cols, rows: rows, size: geo.size)
            ZStack {
                Canvas { ctx, size in
                    let g = GridGeometry(cols: cols, rows: rows, size: size)
                    for row in 0..<rows {
                        for col in 0..<cols {
                            let rect = g.rect(col: col, row: row)
                            let down = held.chordPads.contains(row * cols + col)
                            let accidental = Music.isBlack(col)
                            ctx.fill(Path(roundedRect: rect, cornerRadius: 6),
                                     with: .color(down ? Theme.accent : (accidental ? Theme.padAccidental : Theme.pad)))
                            // Top row are power chords ("C5" = root + fifth), as in Logic.
                            let name = Music.pitchClassName(col) + (row == 0 ? "5" : (row == 1 ? "m" : ""))
                            ctx.draw(Text(name).font(.system(size: 12, weight: .medium))
                                .foregroundColor(down ? .white : Color(white: 0.4)),
                                     at: CGPoint(x: rect.midX, y: rect.midY))
                        }
                    }
                }
                TouchCapture(
                    onBegan: { s in
                        guard let c = g.cell(at: s.location) else { return }
                        trigger(s, cell: c)
                    },
                    onMoved: { s in
                        model.track(s)
                        guard model.settings.glide,
                              let c = g.cell(at: s.location), let v = model.voice(s.id),
                              v.pad != c.row * cols + c.col,
                              abs(s.location.x - v.anchorX) > g.cellWidth * 0.75 else { return }
                        model.press(id: s.id, notes: model.chordNotes(col: c.col, row: c.row),
                                    velocity: v.velocity, anchorX: s.location.x, pad: c.row * cols + c.col)
                    },
                    onEnded: { s in model.end(s.id) }
                )
            }
        }
    }

    private func trigger(_ s: TouchSample, cell c: (col: Int, row: Int, relY: Double)) {
        model.begin(s, relY: c.relY) { vel in
            model.press(id: s.id, notes: model.chordNotes(col: c.col, row: c.row),
                        velocity: vel, anchorX: s.location.x, pad: c.row * cols + c.col)
        }
    }
}

/// 4 × 4 drum pads (bottom-left = kick) with optional note repeat.
struct DrumPadsView: View {
    @ObservedObject var model: SurfaceModel
    @ObservedObject private var held: PressState

    init(model: SurfaceModel) {
        self.model = model
        self.held = model.held
    }

    private func index(col: Int, row: Int) -> Int { (3 - row) * 4 + col }

    var body: some View {
        GeometryReader { geo in
            let g = GridGeometry(cols: 4, rows: 4, size: geo.size)
            ZStack {
                Canvas { ctx, size in
                    let g = GridGeometry(cols: 4, rows: 4, size: size)
                    for row in 0..<4 {
                        for col in 0..<4 {
                            let i = index(col: col, row: row)
                            let note = SurfaceModel.drumNotes[i]
                            let rect = g.rect(col: col, row: row, gap: 6)
                            let down = held.notes[note] != nil
                            ctx.fill(Path(roundedRect: rect, cornerRadius: 10),
                                     with: .color(down ? Theme.accent : Theme.pad))
                            ctx.draw(Text(SurfaceModel.drumNames[i]).font(.system(size: 13, weight: .semibold))
                                .foregroundColor(down ? .white : Color(white: 0.35)),
                                     at: CGPoint(x: rect.midX, y: rect.midY - 6))
                            ctx.draw(Text(Music.label(note)).font(.system(size: 10))
                                .foregroundColor(down ? .white.opacity(0.8) : Color(white: 0.5)),
                                     at: CGPoint(x: rect.midX, y: rect.midY + 10))
                        }
                    }
                }
                TouchCapture(
                    onBegan: { s in
                        guard let c = g.cell(at: s.location) else { return }
                        let note = SurfaceModel.drumNotes[index(col: c.col, row: c.row)]
                        model.begin(s, relY: c.relY) { vel in
                            model.press(id: s.id, notes: [note], velocity: vel,
                                        repeats: model.settings.noteRepeat)
                        }
                    },
                    onMoved: { s in model.track(s) },
                    onEnded: { s in model.end(s.id) }
                )
            }
        }
    }
}
