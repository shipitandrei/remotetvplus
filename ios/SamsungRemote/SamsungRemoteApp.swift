import SwiftUI

@main
struct SamsungRemoteApp: App {
    @StateObject private var remote = RemoteStore()
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            RemoteView(remote: remote)
                // RemoteTV+ intentionally follows the Apple TV Remote's
                // always-dark appearance, independent of the system setting.
                .preferredColorScheme(.dark)
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active, UserDefaults.standard.object(forKey: "reconnectOnReturn") as? Bool ?? true {
                remote.applicationDidBecomeActive()
            }
        }
    }
}
