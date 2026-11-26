import SwiftUI

struct SettingsSheet: View {
    @ObservedObject var model: SurfaceModel
    @Environment(\.dismiss) private var dismiss
    @State private var testRadius: CGFloat = 0
    @State private var testVelocity = 0

    var body: some View {
        NavigationStack {
            Form {
                connection
                velocity
                performance
                arpeggiator
                Section {
                    Button("Panic: all notes off", role: .destructive) { model.panic() }
                }
            }
            .navigationTitle("Pocket Surface")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
    }

    private var connection: some View {
        Section("Connection") {
            Toggle("Network MIDI", isOn: Binding(
                get: { model.engine.networkEnabled },
                set: { model.engine.networkEnabled = $0 }))
            LabeledContent("Computers connected", value: "\(model.engine.peerCount)")
            Text("On your Mac: open Audio MIDI Setup → Window → Show MIDI Studio → MIDI Network Setup. Select “\(model.engine.networkName.isEmpty ? "this iPhone" : model.engine.networkName)” under Directory and click Connect. Logic Pro picks it up automatically. Both devices must be on the same Wi-Fi.")
                .font(.footnote).foregroundStyle(.secondary)
        }
    }

    private var velocity: some View {
        Section("Velocity") {
            Picker("Mode", selection: $model.settings.velocityMode) {
                ForEach(VelocityMode.allCases) { Text($0.title).tag($0) }
            }
            Picker("Curve", selection: $model.settings.curve) {
                ForEach(VelocityCurve.allCases) { Text($0.rawValue.capitalized).tag($0) }
            }
            Stepper("Max velocity: \(model.settings.velocityCeiling)", value: $model.settings.velocityCeiling, in: 1...127)
            VStack(alignment: .leading) {
                Text("Softest touch radius: \(Int(model.settings.radiusMin)) pt")
                Slider(value: $model.settings.radiusMin, in: 2...30, step: 1)
                Text("Hardest touch radius: \(Int(model.settings.radiusMax)) pt")
                Slider(value: $model.settings.radiusMax, in: 6...60, step: 1)
                Text("Size sampling window: \(Int(model.settings.contactDelayMs)) ms")
                Slider(value: $model.settings.contactDelayMs, in: 0...30, step: 1)
            }
            Text("Tap the pad below softly, then hard, and tune the two radii so soft taps read low and hard taps read high.")
                .font(.footnote).foregroundStyle(.secondary)
            ZStack {
                RoundedRectangle(cornerRadius: 10).fill(Theme.control)
                Text(testRadius == 0 ? "Tap here" : "radius \(String(format: "%.1f", testRadius)) pt → velocity \(testVelocity)")
                    .foregroundStyle(.white)
                TouchCapture(
                    onBegan: { measure($0) },
                    onMoved: { measure($0) }
                )
            }
            .frame(height: 70)
        }
    }

    private func measure(_ s: TouchSample) {
        testRadius = max(testRadius, s.radius)
        let sample = TouchSample(id: s.id, location: s.location, radius: testRadius, force: s.force)
        testVelocity = model.velocity(relY: 0.7, pressure: model.pressure(of: sample))
    }

    private var performance: some View {
        Section("Surface") {
            Stepper("Visible white keys: \(model.settings.whiteKeys)", value: $model.settings.whiteKeys, in: 7...21)
            Stepper("MIDI channel: \(model.settings.channel)", value: $model.settings.channel, in: 1...16)
            Stepper("Chord root: \(Music.label(model.settings.chordRoot))", value: $model.settings.chordRoot, in: 36...72, step: 12)
            Toggle("Show chord pads", isOn: $model.settings.showChords)
        }
    }

    private var arpeggiator: some View {
        Section("Arpeggiator & Note Repeat") {
            Picker("Pattern", selection: $model.settings.arpPattern) {
                ForEach(ArpPattern.allCases) { Text($0.title).tag($0) }
            }
            Picker("Rate", selection: $model.settings.arpDivision) {
                Text("1/8").tag(8); Text("1/16").tag(16); Text("1/32").tag(32)
            }
            Stepper("Octaves: \(model.settings.arpOctaves)", value: $model.settings.arpOctaves, in: 1...4)
            Stepper("Tempo: \(Int(model.settings.bpm)) BPM", value: $model.settings.bpm, in: 40...240, step: 1)
        }
    }
}
