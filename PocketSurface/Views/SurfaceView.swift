import SwiftUI

struct SurfaceView: View {
    @StateObject private var model = SurfaceModel()
    @State private var showSettings = false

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
        .sheet(isPresented: $showSettings) { SettingsSheet(model: model) }
        .preferredColorScheme(.dark)
    }
}
