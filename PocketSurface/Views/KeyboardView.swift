import SwiftUI

struct KeyboardView: View {
    @ObservedObject var model: SurfaceModel
    @ObservedObject private var held: PressState

    init(model: SurfaceModel) {
        self.model = model
        self.held = model.held
    }

    var body: some View {
        GeometryReader { geo in
            let g = KeyboardGeometry(whites: model.visibleWhites, size: geo.size)
            ZStack {
                Canvas { ctx, size in
                    let g = KeyboardGeometry(whites: model.visibleWhites, size: size)
                    for (i, n) in g.whites.enumerated() {
                        let r = CGRect(x: CGFloat(i) * g.whiteWidth, y: 0, width: g.whiteWidth, height: size.height)
                            .insetBy(dx: 0.75, dy: 0)
                        let down = held.notes[n] != nil
                        ctx.fill(Path(roundedRect: r, cornerRadius: 4), with: .color(down ? Theme.accent : Theme.whiteKey))
                        if n % 12 == 0 {
                            ctx.draw(Text(Music.label(n)).font(.system(size: 10, weight: .semibold))
                                .foregroundColor(down ? .white : Color(white: 0.45)),
                                     at: CGPoint(x: r.midX, y: size.height - 12))
                        }
                    }
                    for b in g.blacks {
                        let down = held.notes[b.note] != nil
                        ctx.fill(Path(roundedRect: b.rect, cornerRadius: 3),
                                 with: .color(down ? Theme.accent : Theme.blackKey))
                    }
                }
                TouchCapture(
                    onBegan: { s in
                        guard let hit = g.hit(s.location) else { return }
                        model.begin(s, relY: hit.relY) { vel in
                            model.press(id: s.id, notes: [hit.note], velocity: vel, anchorX: s.location.x)
                        }
                    },
                    onMoved: { s in
                        model.track(s)
                        guard let hit = g.hit(s.location), let v = model.voice(s.id) else { return }
                        if model.settings.polyPitch {
                            let semitoneWidth = g.whiteWidth * 7 / 12
                            model.bend(id: s.id, semitones: Double((s.location.x - v.anchorX) / semitoneWidth))
                        } else if model.settings.glide, v.notes != [hit.note],
                                  abs(s.location.x - v.anchorX) > g.whiteWidth * 0.75 {
                            // Deliberate slide only: a tap that drifts a little must not retrigger.
                            model.press(id: s.id, notes: [hit.note], velocity: v.velocity, anchorX: s.location.x)
                        }
                    },
                    onEnded: { s in model.end(s.id) }
                )
            }
        }
    }
}
