import SwiftUI

@main
struct ZitApp: App {
    @State private var sessionStore = SessionStore()

    var body: some Scene {
        WindowGroup {
            RootTabContainerView()
                .environment(sessionStore)
                .preferredColorScheme(.dark)
                .task {
                    await sessionStore.bootstrap()
                }
        }
    }
}
