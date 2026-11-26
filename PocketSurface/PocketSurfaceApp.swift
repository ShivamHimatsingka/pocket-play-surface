import SwiftUI

@main
struct PocketSurfaceApp: App {
    init() {
        UIApplication.shared.isIdleTimerDisabled = true
    }

    var body: some Scene {
        WindowGroup {
            SurfaceView()
        }
    }
}
