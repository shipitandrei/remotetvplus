import SwiftUI

@main
struct SamsungRemoteApp: App {
    @StateObject private var remote = RemoteStore()
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            RemoteView(remote: remote)
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active, UserDefaults.standard.object(forKey: "reconnectOnReturn") as? Bool ?? true {
                remote.applicationDidBecomeActive()
            }
        }
    }
}
