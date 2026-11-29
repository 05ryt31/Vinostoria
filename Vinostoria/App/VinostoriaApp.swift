import SwiftUI

@main
struct VinostoriaApp: App {
    private let authentication = AuthenticationSession.configured()

    var body: some Scene {
        WindowGroup {
            AppShell(authentication: authentication)
        }
    }
}
