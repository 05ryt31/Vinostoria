import SwiftUI

@main
struct VinostoriaApp: App {
    private let services = AppServices.configured()

    var body: some Scene {
        WindowGroup {
            AppShell(services: services)
        }
    }
}

struct AppServices {
    let authentication: AuthenticationSession
    let identification: WineIdentificationService

    static func configured() -> AppServices {
        let environment = ProcessInfo.processInfo.environment
        let unavailableCatalog = WineIdentificationService { _ in
            throw AuthenticationFailure.configurationUnavailable
        }
        #if DEBUG && targetEnvironment(simulator)
        if environment["VINOSTORIA_GUEST_UI_TEST"] == "1" {
            return AppServices(
                authentication: AuthenticationSession(backend: NavigationTestAuthenticationBackend()),
                identification: unavailableCatalog
            )
        }
        #endif

        func setting(_ name: String) -> String {
            #if DEBUG && targetEnvironment(simulator)
            if let value = environment[name] { return value }
            #endif
            return Bundle.main.object(forInfoDictionaryKey: name) as? String ?? ""
        }

        guard let configuration = SupabaseAuthConfiguration(
            url: setting("VINOSTORIA_SUPABASE_URL"),
            publishableKey: setting("VINOSTORIA_SUPABASE_PUBLISHABLE_KEY")
        ) else {
            return AppServices(
                authentication: AuthenticationSession(backend: UnconfiguredAuthenticationBackend()),
                identification: unavailableCatalog
            )
        }
        let backend = SupabaseAuthenticationBackend(configuration: configuration)
        let catalog = WineCatalogClient(configuration: configuration, authentication: backend)
        return AppServices(
            authentication: AuthenticationSession(backend: backend),
            identification: WineIdentificationService(lookup: catalog.lookup)
        )
    }
}
