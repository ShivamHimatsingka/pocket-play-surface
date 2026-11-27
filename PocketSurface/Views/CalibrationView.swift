import SwiftUI

/// Records the finger size of real taps. It lives in a full-screen cover, not inside the scrolling
/// settings list, because a scroll view delays and steals touches, which made the old test pad
/// miss taps.
final class CalibrationRecorder: ObservableObject {
    struct Tap: Identifiable {
        let id = UUID()
        let radius: Double?
        let velocity: Int
    }

    @Published var soft: [Double] = []
    @Published var hard: [Double] = []
    @Published var recent: [Tap] = []
    @Published var noSize = 0
    @Published var live = "Tap here"
    var recordingSoft = true
    weak var model: SurfaceModel?

    private var peaks: [Int: (radius: Double, force: Double)] = [:]

    func began(_ s: TouchSample) {
        peaks[s.id] = (Double(s.radius), Double(s.force))
        // Same idea as playing: watch the contact patch briefly, then take the largest reading.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.04) { [weak self] in self?.finish(s.id) }
    }

    func moved(_ s: TouchSample) {
        guard var p = peaks[s.id] else { return }
        p.radius = max(p.radius, Double(s.radius))
        p.force = max(p.force, Double(s.force))
        peaks[s.id] = p
    }

    func ended(_ s: TouchSample) { finish(s.id) }

    private func finish(_ id: Int) {
        guard let p = peaks.removeValue(forKey: id), let model else { return }
        let pressure = model.pressure(force: p.force, radius: p.radius)
        let velocity = model.velocity(relY: 0.7, pressure: pressure)
        if p.radius > 0 {
            if recordingSoft { soft = Array((soft + [p.radius]).suffix(40)) }
            else { hard = Array((hard + [p.radius]).suffix(40)) }
        } else {
            noSize += 1
        }
        recent = Array(([Tap(radius: p.radius > 0 ? p.radius : nil, velocity: velocity)] + recent).prefix(8))
        live = p.radius > 0 ? String(format: "%.1f pt  →  velocity %d", p.radius, velocity)
                            : "no size reported  →  velocity \(velocity)"
    }

    func clear() { soft = []; hard = []; recent = []; noSize = 0; live = "Tap here" }
}

struct CalibrationView: View {
    @ObservedObject var model: SurfaceModel
    @StateObject private var rec = CalibrationRecorder()
    @Environment(\.dismiss) private var dismiss
    @State private var phase = 0   // 0 = soft taps, 1 = hard taps
    @State private var message = ""

    var body: some View {
        HStack(spacing: 12) {
            ZStack {
                RoundedRectangle(cornerRadius: 14).fill(Theme.control)
                VStack(spacing: 6) {
                    Text(phase == 0 ? "Tap SOFTLY" : "Tap HARD")
                        .font(.system(size: 22, weight: .bold))
                    Text(rec.live).font(.system(size: 16, weight: .medium, design: .monospaced))
                }
                .foregroundStyle(.white)
                .allowsHitTesting(false)
                TouchCapture(onBegan: rec.began, onMoved: rec.moved, onEnded: rec.ended)
            }
            panel.frame(width: 250)
        }
        .padding(12)
        .background(Theme.background.ignoresSafeArea())
        .statusBarHidden()
        .preferredColorScheme(.dark)
        .onAppear { rec.model = model }
        .onChange(of: phase) { _, new in rec.recordingSoft = (new == 0) }
    }

    private var panel: some View {
        VStack(alignment: .leading, spacing: 8) {
            Picker("", selection: $phase) {
                Text("Soft (\(rec.soft.count))").tag(0)
                Text("Hard (\(rec.hard.count))").tag(1)
            }
            .pickerStyle(.segmented)

            Text("Tap the pad 8 or more times for each. Median soft: \(fmt(Stats.median(rec.soft)))  hard: \(fmt(Stats.median(rec.hard)))")
                .font(.caption).foregroundStyle(Theme.dimText)

            VStack(alignment: .leading, spacing: 2) {
                ForEach(rec.recent) { t in
                    Text(t.radius.map { String(format: "%5.1f pt → %3d", $0, t.velocity) } ?? "  no size → \(t.velocity)")
                        .font(.system(size: 11, design: .monospaced)).foregroundStyle(Theme.text)
                }
            }
            if rec.noSize > 0 {
                Text("\(rec.noSize) tap(s) reported no size; position is used for those.")
                    .font(.caption).foregroundStyle(.orange)
            }
            Spacer(minLength: 0)
            Text("In use: soft \(Int(model.settings.radiusMin)) pt, hard \(Int(model.settings.radiusMax)) pt")
                .font(.caption).foregroundStyle(Theme.dimText)
            if !message.isEmpty { Text(message).font(.caption).foregroundStyle(Theme.accent) }
            HStack {
                Button("Apply") { apply() }
                    .buttonStyle(.borderedProminent)
                    .disabled(rec.soft.count < 3 || rec.hard.count < 3)
                Button("Clear") { rec.clear(); message = "" }.buttonStyle(.bordered)
                Button("Done") { dismiss() }.buttonStyle(.bordered)
            }
        }
    }

    private func apply() {
        guard let s = Stats.median(rec.soft), let h = Stats.median(rec.hard) else { return }
        if h < s + 2 {
            message = "Soft and hard taps read about the same size. Try pressing the pad with more of your finger for hard taps."
            return
        }
        model.settings.radiusMin = s
        model.settings.radiusMax = h
        message = "Saved. Soft = \(fmt(s)) pt, hard = \(fmt(h)) pt."
    }

    private func fmt(_ v: Double?) -> String { v.map { String(format: "%.1f", $0) } ?? "–" }
}
