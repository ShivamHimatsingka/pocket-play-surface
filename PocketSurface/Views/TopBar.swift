import SwiftUI

struct TopBar: View {
    @ObservedObject var model: SurfaceModel
    @Binding var showSettings: Bool

    var body: some View {
        // Wide phones get the mini keyboard; on small screens it drops out and the
        // octave buttons keep the keyboard navigable.
        ViewThatFits(in: .horizontal) {
            bar(showOverview: true)
            bar(showOverview: false)
        }
        .frame(height: 30)
    }

    private func bar(showOverview: Bool) -> some View {
        HStack(spacing: 6) {
            sustain
            if model.settings.mode == .keys { chordMods }
            if showOverview {
                MiniKeyboard(model: model)
                    .frame(minWidth: 90, maxWidth: .infinity)
                    .frame(height: 26)
            } else {
                Spacer(minLength: 0)
            }
            if model.settings.mode == .keys { octaveButtons }
            arp
            if model.settings.mode == .keys {
                PillToggle(title: "Poly Pitch", isOn: $model.settings.polyPitch)
            } else {
                PillToggle(title: "Repeat", isOn: $model.settings.noteRepeat)
            }
            PillToggle(title: model.settings.mode == .keys ? "Pads" : "Keys",
                       isOn: Binding(get: { false }, set: { _ in
                           model.settings.mode = model.settings.mode == .keys ? .pads : .keys
                       }))
            Circle()
                .fill(model.engine.isLinkUp ? Color.green : Color.red.opacity(0.85))
                .frame(width: 8, height: 8)
                .accessibilityLabel(model.engine.isLinkUp ? "Connected" : "Not connected")
            Button { showSettings = true } label: {
                Image(systemName: "ellipsis")
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(Theme.text)
                    .frame(width: 30, height: 26)
                    .background(Theme.control, in: RoundedRectangle(cornerRadius: 6))
            }
            .buttonStyle(.plain)
        }
    }

    private var octaveButtons: some View {
        HStack(spacing: 1) {
            octaveButton("chevron.left", by: -1)
            octaveButton("chevron.right", by: 1)
        }
    }

    private func octaveButton(_ symbol: String, by octaves: Int) -> some View {
        Button { model.shiftKeyboard(octaves: octaves) } label: {
            Image(systemName: symbol)
                .font(.system(size: 11, weight: .bold))
                .foregroundStyle(Theme.text)
                .frame(width: 26, height: 26)
                .background(Theme.control, in: RoundedRectangle(cornerRadius: 6))
        }
        .buttonStyle(.plain)
    }

    /// Momentary sustain pedal (hold the button), with a lock to latch it.
    private var sustain: some View {
        HStack(spacing: 2) {
            ZStack {
                RoundedRectangle(cornerRadius: 6)
                    .fill(model.sustainDown ? Theme.controlOn : Theme.control)
                Text("Sustain").font(.system(size: 12, weight: .semibold)).foregroundStyle(Theme.text)
                TouchCapture(
                    onBegan: { _ in model.setSustain(true) },
                    onEnded: { _ in if !model.sustainLocked { model.setSustain(false) } }
                )
            }
            .frame(width: 66, height: 26)
            Button {
                model.sustainLocked.toggle()
                model.setSustain(model.sustainLocked)
            } label: {
                Image(systemName: model.sustainLocked ? "lock.fill" : "lock.open")
                    .font(.system(size: 11))
                    .foregroundStyle(model.sustainLocked ? Theme.accent : Theme.dimText)
                    .frame(width: 22, height: 26)
            }
            .buttonStyle(.plain)
        }
    }

    private var chordMods: some View {
        HStack(spacing: 1) {
            PillToggle(title: "7", isOn: $model.mods.seven)
            PillToggle(title: "Sus", isOn: $model.mods.sus)
            PillToggle(title: "Dim", isOn: $model.mods.dim)
            PillToggle(title: "Alt", isOn: $model.mods.alt)
        }
    }

    private var arp: some View {
        HStack(spacing: 1) {
            PillToggle(title: "Arp", isOn: $model.settings.arpOn)
            Menu {
                Picker("Pattern", selection: $model.settings.arpPattern) {
                    ForEach(ArpPattern.allCases) { Text($0.title).tag($0) }
                }
                Picker("Rate", selection: $model.settings.arpDivision) {
                    Text("1/8").tag(8); Text("1/16").tag(16); Text("1/32").tag(32)
                }
                Picker("Octaves", selection: $model.settings.arpOctaves) {
                    ForEach(1...4, id: \.self) { Text("\($0)").tag($0) }
                }
            } label: {
                Image(systemName: "chevron.down")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(Theme.text)
                    .frame(width: 22, height: 26)
                    .background(Theme.control, in: RoundedRectangle(cornerRadius: 6))
            }
        }
    }
}

/// 88-key overview; drag to move the visible window.
struct MiniKeyboard: View {
    @ObservedObject var model: SurfaceModel
    @ObservedObject private var held: PressState

    init(model: SurfaceModel) {
        self.model = model
        self.held = model.held
    }

    var body: some View {
        GeometryReader { geo in
            ZStack {
                Canvas { ctx, size in
                    let whites = Music.whiteKeys
                    let w = size.width / CGFloat(whites.count)
                    for (i, n) in whites.enumerated() {
                        let r = CGRect(x: CGFloat(i) * w, y: 0, width: w, height: size.height).insetBy(dx: 0.2, dy: 0)
                        let down = held.notes[n] != nil
                        ctx.fill(Path(r), with: .color(down ? Theme.accent : Color(white: 0.82)))
                    }
                    for (i, n) in whites.enumerated() where i + 1 < whites.count && whites[i + 1] == n + 2 {
                        let r = CGRect(x: CGFloat(i + 1) * w - w * 0.3, y: 0, width: w * 0.6, height: size.height * 0.6)
                        let down = held.notes[n + 1] != nil
                        ctx.fill(Path(r), with: .color(down ? Theme.accent : Theme.blackKey))
                    }
                    let vis = model.visibleWhites
                    if let first = vis.first, let idx = whites.firstIndex(of: first) {
                        let win = CGRect(x: CGFloat(idx) * w, y: 0, width: CGFloat(vis.count) * w, height: size.height)
                        ctx.stroke(Path(roundedRect: win, cornerRadius: 2), with: .color(Theme.accent), lineWidth: 2)
                        ctx.fill(Path(CGRect(x: win.minX, y: 0, width: win.width, height: 3)), with: .color(Theme.accent))
                    }
                }
                .clipShape(RoundedRectangle(cornerRadius: 3))
                TouchCapture(
                    onBegan: { move($0, width: geo.size.width) },
                    onMoved: { move($0, width: geo.size.width) }
                )
            }
        }
    }

    private func move(_ s: TouchSample, width: CGFloat) {
        guard width > 0 else { return }
        model.scrollKeyboard(toCenterFraction: Double(s.location.x / width))
    }
}
