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
        .presentationDetents([.large])
    }

    // MARK: Connection

    private var connection: some View {
        Section("Connection") {
            Picker("Output", selection: $model.settings.transport) {
                ForEach(MIDITransport.selectable) { Text($0.title).tag($0) }
            }
            if model.settings.transport == .bridge {
                LabeledContent("Status", value: model.engine.bridgeStatus)
                Picker("Link", selection: $model.settings.bridgeLink) {
                    ForEach(BridgeLink.allCases) { Text($0.title).tag($0) }
                }
                Text("Install and open Pocket Bridge on your Mac (a menu-bar app). With the phone plugged in by cable it connects over USB automatically; otherwise over Wi-Fi. In Logic the MIDI input is “Pocket Surface”.")
                    .font(.footnote).foregroundStyle(.secondary)
            } else if model.settings.transport == .network {
                LabeledContent("Computers connected", value: "\(model.engine.peerCount)")
                Text("Mac: Audio MIDI Setup → MIDI Network Setup → select “\(model.engine.networkName.isEmpty ? "this iPhone" : model.engine.networkName)” → Connect. For steadier timing, set that peer's Latency to 40–60 ms.")
                    .font(.footnote).foregroundStyle(.secondary)
            } else if model.settings.transport == .bluetooth {
                LabeledContent("Bluetooth", value: model.engine.bluetoothStatus)
                Text("Mac: Audio MIDI Setup → Window → Show MIDI Studio → Bluetooth icon → click Connect next to “Pocket Surface”. Logic then sees it as a MIDI input. Use one output at a time.")
                    .font(.footnote).foregroundStyle(.secondary)
            } else {
                LabeledContent("USB source", value: model.engine.virtualSourceStatus == 0
                               ? "Ready" : "Unavailable (\(model.engine.virtualSourceStatus))")
                Text("Plug the iPhone into the Mac with a cable. Mac: Audio MIDI Setup → Window → Show Audio Devices → select the iPhone → Enable. “Pocket Surface” then appears as a MIDI input in Logic. Use either Wi-Fi or USB, not both, or notes double.")
                    .font(.footnote).foregroundStyle(.secondary)
            }
            Button(model.engine.timingTestRunning ? "Sending test…" : "Run timing test (6 s, silent)") {
                model.engine.runTimingTest()
            }
            .disabled(model.engine.timingTestRunning)
        }
    }

    // MARK: Velocity

    private var velocity: some View {
        Section("Velocity") {
            Picker("Mode", selection: $model.settings.velocityMode) {
                ForEach(VelocityMode.allCases) { Text($0.title).tag($0) }
            }
            Picker("Curve", selection: $model.settings.curve) {
                ForEach(VelocityCurve.allCases) { Text($0.rawValue.capitalized).tag($0) }
            }
            Stepper("Max velocity: \(model.settings.velocityCeiling)", value: $model.settings.velocityCeiling, in: 1...127)
            Stepper("Quietest velocity: \(model.settings.velocityFloor)", value: $model.settings.velocityFloor, in: 1...100)
            Toggle("Auto-calibrate touch size", isOn: $model.settings.autoCalibrate)
            VStack(alignment: .leading) {
                Text("Softest touch radius: \(Int(model.settings.radiusMin)) pt")
                Slider(value: $model.settings.radiusMin, in: 2...30, step: 1)
                Text("Hardest touch radius: \(Int(model.settings.radiusMax)) pt")
                Slider(value: $model.settings.radiusMax, in: 6...60, step: 1)
                Text("Size sampling window: \(Int(model.settings.contactDelayMs)) ms (adds a fixed delay)")
                Slider(value: $model.settings.contactDelayMs, in: 0...30, step: 1)
            }
            Text("Tap the pad below softly, then hard, and tune the two radii so soft taps read low and hard taps read high.")
                .font(.footnote).foregroundStyle(.secondary)
            ZStack {
                RoundedRectangle(cornerRadius: 10).fill(Theme.control)
                Text(testRadius == 0 ? "Tap here" : "radius \(String(format: "%.1f", testRadius)) pt → velocity \(testVelocity)")
                    .foregroundStyle(.white)
                TouchCapture(
                    onBegan: { testRadius = 0; measure($0) },
                    onMoved: { measure($0) }
                )
            }
            .frame(height: 56)
        }
    }

    private func measure(_ s: TouchSample) {
        testRadius = max(testRadius, s.radius)
        let sample = TouchSample(id: s.id, location: s.location, radius: testRadius, force: s.force)
        testVelocity = model.velocity(relY: 0.7, pressure: model.pressure(of: sample))
    }

    // MARK: Surface

    private var performance: some View {
        Section("Surface") {
            Stepper("Visible white keys: \(model.settings.whiteKeys)", value: $model.settings.whiteKeys, in: 7...21)
            Stepper("MIDI channel: \(model.settings.channel)", value: $model.settings.channel, in: 1...16)
            Stepper("Chord octave shift: \(model.settings.chordOctave)", value: $model.settings.chordOctave, in: -2...3)
            Toggle("Show chord pads", isOn: $model.settings.showChords)
            Stepper("Minimum note length: \(Int(model.settings.minNoteMs)) ms", value: $model.settings.minNoteMs, in: 0...120, step: 5)
            Toggle("Slide between keys", isOn: $model.settings.glide)
        }
    }

    private var arpeggiator: some View {
        Section("Arpeggiator & Note Repeat") {
            Toggle("Arpeggiator", isOn: $model.settings.arpOn)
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
