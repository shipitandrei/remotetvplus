import SwiftUI

@main
struct SamsungRemoteApp: App {
    @StateObject private var remote = RemoteStore()

    var body: some Scene {
        WindowGroup {
            RemoteView(remote: remote)
        }
    }
}
