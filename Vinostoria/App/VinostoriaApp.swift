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
    let loadStory: @Sendable (WineStoryLookup) async throws -> WineStoryEdition?
    let saveRecord: @Sendable (WineRecordRequest, RecordSaveAuthorization) async throws -> WineRecord

    static func configured() -> AppServices {
        let environment = ProcessInfo.processInfo.environment
        let unavailableCatalog = WineIdentificationService { _ in
            throw AuthenticationFailure.configurationUnavailable
        }
        #if DEBUG && targetEnvironment(simulator)
        let simulatesMember = environment["VINOSTORIA_MEMBER_UI_TEST"] == "1"
        if simulatesMember || environment["VINOSTORIA_GUEST_UI_TEST"] == "1" || CandidateScanUITestFixture.isEnabled {
            let isTestingRecords = CandidateScanUITestFixture.isEnabled && environment["VINOSTORIA_RECORD_UI_TEST"] == "1"
            let testStore = isTestingRecords ? CandidateRecordUITestStore() : nil
            let owner = testStore?.owner ?? (simulatesMember ? AuthOwner(id: UUID(), isAnonymous: false) : nil)
            return AppServices(
                authentication: AuthenticationSession(backend: NavigationTestAuthenticationBackend(owner: owner)),
                identification: CandidateScanUITestFixture.isEnabled
                    ? CandidateScanUITestFixture.identification
                    : unavailableCatalog,
                loadStory: CandidateScanUITestFixture.loadStory,
                saveRecord: { request, authorization in
                    guard let testStore else { throw AuthenticationFailure.configurationUnavailable }
                    return try await testStore.save(request, authorization: authorization)
                }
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
                identification: unavailableCatalog,
                loadStory: { _ in throw AuthenticationFailure.configurationUnavailable },
                saveRecord: { _, _ in throw AuthenticationFailure.configurationUnavailable }
            )
        }
        let backend = SupabaseAuthenticationBackend(configuration: configuration)
        let catalog = WineCatalogClient(configuration: configuration, authentication: backend)
        let writer = WineRecordWriter(configuration: configuration, authentication: backend)
        return AppServices(
            authentication: AuthenticationSession(backend: backend),
            identification: WineIdentificationService(lookup: catalog.lookup),
            loadStory: catalog.story,
            saveRecord: writer.save
        )
    }
}

#if DEBUG && targetEnvironment(simulator)
private actor CandidateRecordUITestStore {
    let owner = AuthOwner(id: UUID(), isAnonymous: false)
    private var failedRecords: Set<UUID> = []

    func save(_ request: WineRecordRequest, authorization: RecordSaveAuthorization) throws -> WineRecord {
        guard authorization.ownerID == owner.id,
              authorization.draft == request.photo.saveDraft,
              let record = WineRecord(request: request, ownerID: authorization.ownerID) else {
            throw AuthenticationFailure.saveFailed
        }
        if failedRecords.insert(record.id).inserted {
            throw AuthenticationFailure.serviceUnavailable
        }
        return record
    }
}

enum CandidateScanUITestFixture {
    static let isEnabled = ProcessInfo.processInfo.environment["VINOSTORIA_CANDIDATE_UI_TEST"] == "1"

    private static let cuveeID = UUID()

    static let identification: WineIdentificationService = {
        let wines = [
            (name: "ブルゴーニュ クーヴァン・デ・ジャコバン ルージュ", vintage: 2021, cuveeID: cuveeID),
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

    static func loadStory(_ lookup: WineStoryLookup) throws -> WineStoryEdition? {
        guard isEnabled, lookup.cuveeID == cuveeID else { return nil }
        let story = """
            {
                "id": "c2600000-0000-4000-8000-000000000007",
                "wine_story_cards": [
                    {
                        "theme": "grape", "body": "この赤ワインにはピノ・ノワールが使われています。",
                        "plain_wording": "ピノ・ノワールは、ぶどうの品種名です。",
                        "discovery_number": 1, "discovery_text": "赤ワインのぶどうはピノ・ノワール。",
                        "sources": {
                            "title": "ぶどうの資料", "publisher": "テスト用出典",
                            "url": "https://example.com/grape"
                        }
                    },
                    {
                        "theme": "land", "body": "コート・シャロネーズのワインを中心に合わせています。",
                        "plain_wording": "コート・シャロネーズはブルゴーニュの一部です。",
                        "discovery_number": 2, "discovery_text": "ブルゴーニュの一角から集まったワイン。",
                        "sources": {
                            "title": "土地の資料", "publisher": "テスト用出典",
                            "url": "https://example.com/land"
                        }
                    },
                    {
                        "theme": "maker", "body": "ルイ・ジャドは瓶に詰める前にワインを合わせます。",
                        "discovery_number": 3, "discovery_text": "いくつかのワインを合わせて仕上げる。",
                        "sources": {
                            "title": "造り手の資料", "publisher": "テスト用出典",
                            "url": "https://example.com/maker"
                        }
                    },
                    {
                        "theme": "glass", "body": "香りを確かめてから、一口目をゆっくり味わってみましょう。",
                        "tasting_focus": "最初の一口は、口に含んだときの軽さに注目。",
                        "sources": {
                            "title": "味わいの資料", "publisher": "テスト用出典",
                            "url": "https://example.com/glass"
                        }
                    }
                ]
            }
            """
        return try JSONDecoder().decode(WineStoryEdition.self, from: Data(story.utf8))
    }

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
