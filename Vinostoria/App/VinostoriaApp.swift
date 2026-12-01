import SwiftUI
#if DEBUG && targetEnvironment(simulator)
import UIKit
#endif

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
        let simulatesMember = environment["VINOSTORIA_MEMBER_UI_TEST"] == "1"
        if simulatesMember || environment["VINOSTORIA_GUEST_UI_TEST"] == "1" || CandidateScanUITestFixture.isEnabled {
            let owner = simulatesMember ? AuthOwner(id: UUID(), isAnonymous: false) : nil
            return AppServices(
                authentication: AuthenticationSession(backend: NavigationTestAuthenticationBackend(owner: owner)),
                identification: CandidateScanUITestFixture.isEnabled
                    ? CandidateScanUITestFixture.identification
                    : unavailableCatalog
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

#if DEBUG && targetEnvironment(simulator)
enum CandidateScanUITestFixture {
    static let isEnabled = ProcessInfo.processInfo.environment["VINOSTORIA_CANDIDATE_UI_TEST"] == "1"

    static let identification: WineIdentificationService = {
        let wines = [
            (name: "ブルゴーニュ クーヴァン・デ・ジャコバン ルージュ", vintage: 2021, cuveeID: UUID()),
            (name: "ブルゴーニュ ピノ・ノワール ラフォーレ", vintage: 2020, cuveeID: UUID())
        ]
        let candidates = wines.map { wine in
            WineCatalogMatch(
                id: UUID(),
                producer: "ルイ・ジャド",
                wineName: wine.name,
                vintage: wine.vintage,
                region: "ブルゴーニュ",
                isExact: false,
                cuveeID: wine.cuveeID
            )
        }
        return WineIdentificationService(
            recognize: { _ in WineLabelReading(lines: ["Louis Jadot", "2021"]) },
            lookup: { _ in candidates }
        )
    }()

    @MainActor
    static func photoData() -> Data {
        let size = CGSize(width: 180, height: 240)
        return UIGraphicsImageRenderer(size: size).jpegData(withCompressionQuality: 0.9) { context in
            UIColor(white: 0.94, alpha: 1).setFill()
            context.fill(CGRect(origin: .zero, size: size))
            ("Louis Jadot\n2021" as NSString).draw(
                at: CGPoint(x: 18, y: 92),
                withAttributes: [.font: UIFont.systemFont(ofSize: 24), .foregroundColor: UIColor.black]
            )
        }
    }
}
#endif
