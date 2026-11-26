import SwiftUI

/// Vertical slider strip (Velocity / Mod / Pitch).
struct StripView: View {
    let title: String
    let value: Double          // 0…1
    let readout: String?
    let accent: Color
    let springsBack: Bool
    var onChange: (Double) -> Void
    var onRelease: () -> Void = {}

    var body: some View {
        VStack(spacing: 3) {
            Text(title).font(.system(size: 10, weight: .semibold)).foregroundStyle(Theme.dimText)
            GeometryReader { geo in
                ZStack {
                    RoundedRectangle(cornerRadius: 6).fill(Theme.stripTrack)
                    Canvas { ctx, size in
                        let y = size.height * (1 - value)
                        let marker = CGRect(x: 4, y: y - 2, width: size.width - 8, height: 4)
                        ctx.fill(Path(roundedRect: marker, cornerRadius: 2), with: .color(accent))
                        if let readout {
                            ctx.draw(Text(readout).font(.system(size: 11, weight: .bold)).foregroundColor(Theme.text),
                                     at: CGPoint(x: size.width / 2, y: min(max(y + 12, 12), size.height - 10)))
                        }
                    }
                    TouchCapture(
                        onBegan: { update($0, height: geo.size.height) },
                        onMoved: { update($0, height: geo.size.height) },
                        onEnded: { _ in onRelease() }
                    )
                }
            }
        }
    }

    private func update(_ s: TouchSample, height: CGFloat) {
        guard height > 0 else { return }
        onChange(min(max(1 - Double(s.location.y / height), 0), 1))
    }
}

struct StripsColumn: View {
    @ObservedObject var model: SurfaceModel

    var body: some View {
        VStack(spacing: 4) {
            StripView(title: "Velocity",
                      value: Double(model.settings.velocityCeiling) / 127,
                      readout: "\(model.settings.velocityCeiling)",
                      accent: Theme.accent, springsBack: false) { v in
                model.settings.velocityCeiling = min(max(Int((v * 127).rounded()), 1), 127)
            }
            StripView(title: "Mod", value: model.modValue, readout: nil,
                      accent: .orange, springsBack: false) { model.setMod($0) }
            StripView(title: "Pitch", value: model.pitchValue, readout: nil,
                      accent: Theme.accent, springsBack: true,
                      onChange: { model.setPitch($0) },
                      onRelease: { model.setPitch(0.5) })
        }
    }
}
