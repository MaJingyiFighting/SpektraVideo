import SwiftUI

@main
struct SpektraVideoApp: App {
    init() {
        CrashDiagnosticsManager.shared.start()
    }

    var body: some Scene {
        WindowGroup {
            CameraMainView()
        }
    }
}
