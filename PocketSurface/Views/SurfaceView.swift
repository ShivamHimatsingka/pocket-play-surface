import SwiftUI

struct SurfaceView: View {
    @StateObject private var model = SurfaceModel()
    @State private var showSettings = false
    @State private var showHint = false

    var body: some View {
        VStack(spacing: 6) {
            TopBar(model: model, showSettings: $showSettings)
            HStack(spacing: 6) {
                StripsColumn(model: model)
                    .frame(width: 54)
                GeometryReader { geo in
                    VStack(spacing: 6) {
                        if model.settings.mode == .pads {
                            DrumPadsView(model: model)
                        } else {
                            if model.settings.showChords {
                                ChordPadsView(model: model)
                                    .frame(height: geo.size.height * 0.42)
                            }
                            KeyboardView(model: model)
                        }
                    }
                }
            }
        }
        .padding(.horizontal, 10)
        .padding(.top, 4)
        .padding(.bottom, 2)
        .background(Theme.background.ignoresSafeArea())
        .persistentSystemOverlays(.hidden)
        // Only the bottom edge (home indicator). Deferring left/right/top makes iOS swallow the
        // first tap on controls near the screen edge.
        .defersSystemGestures(on: .bottom)
        .statusBarHidden()
        .overlay(alignment: .bottom) {
            if showHint && !model.engine.isLinkUp { hint }
        }
        .task(id: model.engine.isLinkUp) {
            // Give the connection a few seconds before nagging.
            showHint = false
            guard !model.engine.isLinkUp else { return }
            try? await Task.sleep(nanoseconds: 4_000_000_000)
            showHint = true
        }
        .sheet(isPresented: $showSettings) { SettingsSheet(model: model) }
        .preferredColorScheme(.dark)
    }

    private var hint: some View {
        let text: String
        switch model.settings.transport {
        case .bridge: text = "Not connected: open Pocket Bridge on your Mac"
        case .network: text = "Not connected: connect in Audio MIDI Setup"
        default: text = "Not connected."
        }
        return Text(text)
            .font(.system(size: 12, weight: .semibold))
            .foregroundStyle(.white)
            .padding(.horizontal, 12).padding(.vertical, 6)
            .background(Color.red.opacity(0.75), in: Capsule())
            .padding(.bottom, 56)
            .allowsHitTesting(false)
            .transition(.opacity)
    }
}
