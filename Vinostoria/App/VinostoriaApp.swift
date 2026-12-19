import SwiftUI
#if DEBUG
import UIKit
#endif

@main
struct VinostoriaApp: App {
    private let services = AppServices.configured()

    var body: some Scene {
        WindowGroup {
            AppShell(services: services)
            #if DEBUG
                .modifier(CatalogPreviewAccess())
            #endif
        }
        #if DEBUG && targetEnvironment(simulator)
        .defaultAppStorage(testDefaults)
        #endif
    }

    #if DEBUG && targetEnvironment(simulator)
    private var testDefaults: UserDefaults {
        guard let suite = ProcessInfo.processInfo.environment["VINOSTORIA_AGE_UI_TEST_SUITE"],
              let defaults = UserDefaults(suiteName: suite) else { return .standard }
        return defaults
    }
    #endif
}

struct AppServices {
    let authentication: AuthenticationSession
    let loadAccountProfile: @Sendable (AuthOwner) async throws -> AccountProfile
    let saveAccountDisplayName: @Sendable (AuthOwner, AccountDisplayName) async throws -> Void
    let deleteAccount: @Sendable (AuthOwner, AccountDeletionRequest) async throws -> AppleRevocationOutcome
    let identification: WineIdentificationService
    let loadStory: @Sendable (WineStoryLookup) async throws -> WineStoryEdition?
    let saveRecord: @Sendable (WineRecordRequest, RecordSaveAuthorization) async throws -> WineRecord
    let discover: @Sendable (WineRecord) async throws -> WineRecordDiscovery
    let loadBottlePhoto: @Sendable (String, UUID) async throws -> Data
    let loadCatalogPhoto: @Sendable (UUID, UUID) async throws -> Data
    let loadRecordDetail: @Sendable (UUID, UUID) async throws -> WineRecordDetail
    let loadSavedStory: @Sendable (WineRecord) async throws -> SavedWineStory?
    let loadMapProgress: @Sendable (UUID) async throws -> [VisitedWineCountry]
    let loadMapRecords: @Sendable (UUID, VisitedWineRegion, Int) async throws -> [WineRecordDetail]
    let loadCollection: @Sendable (UUID, WineCollectionQuery) async throws -> WineCollectionPage
    let loadCollectionFilters: @Sendable (UUID) async throws -> WineCollectionFilters
    let loadGrapeDiscoveries: @Sendable (UUID) async throws -> Set<String>
    let loadWineTerms: @Sendable () async throws -> [WineTerm]
    let loadAchievements: @Sendable (UUID?) async throws -> [AchievementBadge]
    let loadRecordAwards: @Sendable (WineRecord) async throws -> [AchievementBadge]
    let completeStory: @Sendable (StoryReadRequest) async throws -> [AchievementBadge]

    static func configured() -> AppServices {
        let environment = ProcessInfo.processInfo.environment
        let unavailableCatalog = WineIdentificationService { _ in
            throw AuthenticationFailure.configurationUnavailable
        }
        #if DEBUG && targetEnvironment(simulator)
        let simulatesMember = environment["VINOSTORIA_MEMBER_UI_TEST"] == "1"
        if simulatesMember || environment["VINOSTORIA_GUEST_UI_TEST"] == "1" || CandidateScanUITestFixture.isEnabled {
            let isTestingRecords = CandidateScanUITestFixture.isEnabled && environment["VINOSTORIA_RECORD_UI_TEST"] == "1"
            let testStore = isTestingRecords
                ? CandidateRecordUITestStore(hasPreviousRecord: environment["VINOSTORIA_DISCOVERY_UI_TEST"] == "returning")
                : nil
            let owner = testStore?.owner ?? (simulatesMember ? AuthOwner(id: UUID(), isAnonymous: false) : nil)
            let authenticationBackend = NavigationTestAuthenticationBackend(owner: owner)
            let authentication = AuthenticationSession(backend: authenticationBackend)
            return AppServices(
                authentication: authentication,
                loadAccountProfile: { owner in
                    let count = try await testStore?.profileRecordCount(ownerID: owner.id) ?? 0
                    return try await authenticationBackend.profile(owner, recordCount: count)
                },
                saveAccountDisplayName: { owner, name in
                    try await authentication.updateMemberProfile(for: owner) {
                        try await authenticationBackend.saveDisplayName(owner, name)
                    }
                },
                deleteAccount: { owner, _ in owner.isAnonymous ? .notLinked : .revoked },
                identification: CandidateScanUITestFixture.isEnabled
                    ? CandidateScanUITestFixture.identification
                    : unavailableCatalog,
                loadStory: CandidateScanUITestFixture.loadStory,
                saveRecord: { request, authorization in
                    guard let testStore else { throw AuthenticationFailure.configurationUnavailable }
                    return try await testStore.save(request, authorization: authorization)
                },
                discover: { record in
                    guard let testStore else { throw AuthenticationFailure.configurationUnavailable }
                    return try await testStore.discovery(for: record)
                },
                loadBottlePhoto: { path, ownerID in
                    guard let testStore else { throw AuthenticationFailure.configurationUnavailable }
                    return try await testStore.photo(path: path, ownerID: ownerID)
                },
                loadCatalogPhoto: { _, _ in throw AuthenticationFailure.configurationUnavailable },
                loadRecordDetail: { recordID, ownerID in
                    guard let testStore else { throw AuthenticationFailure.configurationUnavailable }
                    return try await testStore.detail(recordID: recordID, ownerID: ownerID)
                },
                loadSavedStory: { record in
                    guard let testStore else { throw AuthenticationFailure.configurationUnavailable }
                    return try await testStore.story(for: record)
                },
                loadMapProgress: { ownerID in
                    guard let testStore else { throw AuthenticationFailure.configurationUnavailable }
                    return try await testStore.mapProgress(ownerID: ownerID)
                },
                loadMapRecords: { ownerID, region, offset in
                    guard let testStore else { throw AuthenticationFailure.configurationUnavailable }
                    return try await testStore.mapRecords(ownerID: ownerID, region: region, offset: offset)
                },
                loadCollection: { ownerID, query in
                    guard let testStore else { throw AuthenticationFailure.configurationUnavailable }
                    return try await testStore.collection(ownerID: ownerID, query: query)
                },
                loadCollectionFilters: { ownerID in
                    guard let testStore else { throw AuthenticationFailure.configurationUnavailable }
                    return try await testStore.collectionFilters(ownerID: ownerID)
                },
                loadGrapeDiscoveries: { ownerID in
                    guard let testStore else { return [] }
                    return try await testStore.grapeDiscoveries(ownerID: ownerID)
                },
                loadWineTerms: {
                    [
                        WineTerm(
                            slug: "terroir",
                            term: "テロワール",
                            definition: "土地の気候や土、地形、ぶどうの育て方が合わさって、ワインにその土地らしさが生まれます。",
                            source: .init(
                                title: "Definition of vitivinicultural terroir",
                                publisher: "International Organisation of Vine and Wine",
                                url: "https://www.oiv.int/index.php/node/3362"
                            )
                        ),
                        WineTerm(
                            slug: "vintage",
                            term: "ヴィンテージ",
                            definition: "ワインに使ったぶどうを収穫した年のことです。"
                        )
                    ]
                },
                loadAchievements: { ownerID in
                    try await testStore?.achievements(ownerID: ownerID) ?? []
                },
                loadRecordAwards: { record in
                    try await testStore?.recordAwards(record) ?? []
                },
                completeStory: { request in
                    try await testStore?.completeStory(request) ?? []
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
                loadAccountProfile: { _ in throw AuthenticationFailure.configurationUnavailable },
                saveAccountDisplayName: { _, _ in throw AuthenticationFailure.configurationUnavailable },
                deleteAccount: { _, _ in throw AuthenticationFailure.configurationUnavailable },
                identification: unavailableCatalog,
                loadStory: { _ in throw AuthenticationFailure.configurationUnavailable },
                saveRecord: { _, _ in throw AuthenticationFailure.configurationUnavailable },
                discover: { _ in throw AuthenticationFailure.configurationUnavailable },
                loadBottlePhoto: { _, _ in throw AuthenticationFailure.configurationUnavailable },
                loadCatalogPhoto: { _, _ in throw AuthenticationFailure.configurationUnavailable },
                loadRecordDetail: { _, _ in throw AuthenticationFailure.configurationUnavailable },
                loadSavedStory: { _ in throw AuthenticationFailure.configurationUnavailable },
                loadMapProgress: { _ in throw AuthenticationFailure.configurationUnavailable },
                loadMapRecords: { _, _, _ in throw AuthenticationFailure.configurationUnavailable },
                loadCollection: { _, _ in throw AuthenticationFailure.configurationUnavailable },
                loadCollectionFilters: { _ in throw AuthenticationFailure.configurationUnavailable },
                loadGrapeDiscoveries: { _ in throw AuthenticationFailure.configurationUnavailable },
                loadWineTerms: { throw AuthenticationFailure.configurationUnavailable },
                loadAchievements: { _ in throw AuthenticationFailure.configurationUnavailable },
                loadRecordAwards: { _ in throw AuthenticationFailure.configurationUnavailable },
                completeStory: { _ in throw AuthenticationFailure.configurationUnavailable }
            )
        }
        let backend = SupabaseAuthenticationBackend(configuration: configuration)
        let authentication = AuthenticationSession(backend: backend)
        let profile = AccountProfileClient(configuration: configuration, authentication: backend)
        let accountDeletion = AccountDeletionClient(configuration: configuration, authentication: backend)
        let catalog = WineCatalogClient(configuration: configuration, authentication: backend)
        let writer = WineRecordWriter(configuration: configuration, authentication: backend)
        let discovery = WineRecordDiscoveryClient(configuration: configuration, authentication: backend)
        let records = WineRecordDetailClient(configuration: configuration, authentication: backend)
        let map = WineWorldMapClient(configuration: configuration, authentication: backend)
        let collection = WineCollectionClient(configuration: configuration, authentication: backend)
        let grapes = GrapeDiscoveryClient(configuration: configuration, authentication: backend)
        let terms = WineTermsClient(configuration: configuration)
        let achievements = AchievementClient(configuration: configuration, authentication: backend)
        return AppServices(
            authentication: authentication,
            loadAccountProfile: profile.load,
            saveAccountDisplayName: { owner, name in
                try await authentication.updateMemberProfile(for: owner) {
                    try await profile.saveDisplayName(owner, name)
                }
            },
            deleteAccount: accountDeletion.delete,
            identification: WineIdentificationService(
                visualDistances: WineCandidatePhotoComparison(loadPhoto: discovery.catalogPhoto).distances,
                lookup: catalog.lookup
            ),
            loadStory: catalog.story,
            saveRecord: writer.save,
            discover: discovery.discover,
            loadBottlePhoto: discovery.photo,
            loadCatalogPhoto: discovery.catalogPhoto,
            loadRecordDetail: records.detail,
            loadSavedStory: records.savedStory,
            loadMapProgress: map.progress,
            loadMapRecords: { ownerID, region, offset in
                try await map.records(in: region, ownerID: ownerID, offset: offset)
            },
            loadCollection: collection.records,
            loadCollectionFilters: collection.filters,
            loadGrapeDiscoveries: grapes.load,
            loadWineTerms: terms.load,
            loadAchievements: achievements.collection,
            loadRecordAwards: achievements.awards,
            completeStory: achievements.complete
        )
    }
}

#if DEBUG && targetEnvironment(simulator)
private actor CandidateRecordUITestStore {
    let owner = AuthOwner(id: UUID(), isAnonymous: false)
    private let hasPreviousRecord: Bool
    private let previousID = UUID()
    private var failedRecords: Set<UUID> = []
    private var savedDetails: [UUID: WineRecordDetail] = [:]
    private var completedStories: Set<UUID> = []

    init(hasPreviousRecord: Bool) {
        self.hasPreviousRecord = hasPreviousRecord
    }

    func save(_ request: WineRecordRequest, authorization: RecordSaveAuthorization) throws -> WineRecord {
        guard authorization.ownerID == owner.id,
              authorization.draft == request.photo.saveDraft,
              let record = WineRecord(request: request, ownerID: authorization.ownerID) else {
            throw AuthenticationFailure.saveFailed
        }
        if !hasPreviousRecord, failedRecords.insert(record.id).inserted {
            throw AuthenticationFailure.serviceUnavailable
        }
        let knownEdition = record.wineID != nil
        let principalRegionID = knownEdition ? Self.testRegionID : nil
        savedDetails[record.id] = WineRecordDetail(
            record: record,
            producer: record.manualProducerName ?? "ルイ・ジャド",
            wineName: record.manualWineName ?? "ブルゴーニュ クーヴァン・デ・ジャコバン ルージュ",
            regionID: knownEdition ? Self.testSubregionID : nil,
            regionName: knownEdition ? "シャブリ" : nil,
            principalRegionID: principalRegionID,
            principalRegionName: knownEdition ? "ブルゴーニュ" : nil,
            countryCode: knownEdition ? "FR" : nil,
            countryName: knownEdition ? "フランス" : nil,
            grapes: knownEdition ? ["ピノ・ノワール"] : [],
            style: knownEdition ? .red : nil
        )
        return record
    }

    func grapeDiscoveries(ownerID: UUID) throws -> Set<String> {
        guard ownerID == owner.id else { throw AuthenticationFailure.ownerChanged }
        let containsPinotNoir = hasPreviousRecord || savedDetails.values.contains { $0.grapes.contains("ピノ・ノワール") }
        return containsPinotNoir ? ["pinot-noir"] : []
    }

    func achievements(ownerID: UUID?) throws -> [AchievementBadge] {
        if let ownerID, ownerID != owner.id { throw AuthenticationFailure.ownerChanged }
        let savedRecord = ownerID == nil ? nil : savedDetails.values.first?.record
        let hasRecord = ownerID != nil && (hasPreviousRecord || savedRecord != nil)
        let hasStory = ownerID != nil && !completedStories.isEmpty
        return [firstRecordBadge(earned: hasRecord, recordID: savedRecord?.id), firstStoryBadge(earned: hasStory)]
    }

    func recordAwards(_ record: WineRecord) throws -> [AchievementBadge] {
        guard record.ownerID == owner.id else { throw AuthenticationFailure.ownerChanged }
        return savedDetails[record.id] == nil || hasPreviousRecord ? [] : [firstRecordBadge(earned: true, recordID: record.id)]
    }

    func completeStory(_ request: StoryReadRequest) throws -> [AchievementBadge] {
        guard request.ownerID == owner.id else { throw AuthenticationFailure.ownerChanged }
        let firstStory = completedStories.isEmpty
        completedStories.insert(request.storyID)
        return firstStory ? [firstStoryBadge(earned: true)] : []
    }

    private func firstRecordBadge(earned: Bool, recordID: UUID?) -> AchievementBadge {
        AchievementBadge(
            number: 1, name: "最初の一本", requirement: "初めてワインを1本記録する",
            tier: .standard, earned: earned, recordID: recordID
        )
    }

    private func firstStoryBadge(earned: Bool) -> AchievementBadge {
        AchievementBadge(number: 2, name: "物語のはじまり", requirement: "初めて4枚のストーリーを読み終える", tier: .standard, earned: earned)
    }

    func discovery(for record: WineRecord) throws -> WineRecordDiscovery {
        guard record.ownerID == owner.id, savedDetails[record.id] != nil else {
            throw WineRecordDiscoveryClient.Failure.recordUnavailable
        }
        let connection = hasPreviousRecord
            ? WineRecordDiscovery.Connection(
                recordID: previousID,
                cuveeID: record.cuveeID,
                photoPath: BottlePhotoStorage.path(ownerID: owner.id, recordID: previousID),
                tastedOn: "2026-11-27",
                producer: "ルイ・ジャド",
                wineName: "ブルゴーニュ クーヴァン・デ・ジャコバン ルージュ",
                harvestYear: 2020,
                kind: .sameCuvee,
                commonName: nil,
                difference: .init(kind: .vintage, previous: "2020", current: "2021")
            )
            : nil
        let newCountry = record.cuveeID != nil && !hasPreviousRecord
        return WineRecordDiscovery(
            isFirstRecord: !hasPreviousRecord,
            connection: connection,
            newCountry: newCountry ? .init(code: "FR", name: "フランス") : nil,
            newRegion: newCountry ? .init(id: Self.testRegionID, countryCode: "FR", name: "ブルゴーニュ") : nil
        )
    }

    private static let testRegionID = UUID()
    private static let testSubregionID = UUID()

    func detail(recordID: UUID, ownerID: UUID) throws -> WineRecordDetail {
        guard ownerID == owner.id, let detail = savedDetails[recordID] else {
            throw WineRecordDetailClient.Failure.recordUnavailable
        }
        return detail
    }

    func story(for record: WineRecord) throws -> SavedWineStory? {
        let detail = try detail(recordID: record.id, ownerID: record.ownerID)
        guard let storyID = detail.record.storyID, let cuveeID = detail.record.cuveeID else { return nil }
        let story = try CandidateScanUITestFixture.loadStory(
            WineStoryLookup(cuveeID: cuveeID, wineID: detail.record.wineID, ownerID: record.ownerID)
        )
        guard let story, story.id == storyID else { throw WineRecordDetailClient.Failure.storyUnavailable }
        return .original(story)
    }

    func profileRecordCount(ownerID: UUID) throws -> Int {
        guard ownerID == owner.id else { throw AuthenticationFailure.ownerChanged }
        return savedDetails.count + (hasPreviousRecord ? 1 : 0)
    }

    func mapProgress(ownerID: UUID) throws -> [VisitedWineCountry] {
        guard ownerID == owner.id else { throw AuthenticationFailure.ownerChanged }
        let count = savedDetails.values.filter { $0.principalRegionID == Self.testRegionID }.count
        guard count > 0 else { return [] }
        let region = VisitedWineRegion(
            id: Self.testRegionID, name: "ブルゴーニュ", recordCount: count, slug: "bourgogne",
            mapLocation: .init(latitude: 47.02, longitude: 4.84, sourceURL: "https://bourgogne-maps.fr/")
        )
        let subregion = VisitedWineRegion(
            id: Self.testSubregionID, name: "シャブリ", recordCount: count, parentRegionID: region.id, slug: "chablis"
        )
        return [VisitedWineCountry(
            code: "FR", name: "フランス", recordCount: count, regions: [region], subregions: [subregion]
        )]
    }

    func mapRecords(ownerID: UUID, region: VisitedWineRegion, offset: Int) throws -> [WineRecordDetail] {
        guard ownerID == owner.id else { throw AuthenticationFailure.ownerChanged }
        return Array(savedDetails.values
            .filter { $0.principalRegionID == region.id || $0.regionID == region.id }
            .sorted { ($0.record.tastedOn, $0.id.uuidString) > ($1.record.tastedOn, $1.id.uuidString) }
            .dropFirst(offset)
            .prefix(WineWorldMapClient.pageSize))
    }

    func collection(ownerID: UUID, query: WineCollectionQuery) throws -> WineCollectionPage {
        guard ownerID == owner.id else { throw AuthenticationFailure.ownerChanged }
        let search = query.search.trimmingCharacters(in: .whitespacesAndNewlines)
        let records = savedDetails.values
            .filter { detail in
                let names = [detail.producer, detail.wineName, detail.regionName, detail.record.harvestYear.map(String.init)]
                let matchesSearch = search.isEmpty || names.compactMap { $0 }.contains { $0.localizedCaseInsensitiveContains(search) }
                return matchesSearch
                    && (query.regionID == nil || query.regionID == detail.principalRegionID)
                    && (query.grape == nil || detail.grapes.contains(query.grape ?? ""))
            }
            .sorted { ($0.record.tastedOn, $0.id.uuidString) > ($1.record.tastedOn, $1.id.uuidString) }
        return WineCollectionPage(records: records, next: nil)
    }

    func collectionFilters(ownerID: UUID) throws -> WineCollectionFilters {
        guard ownerID == owner.id else { throw AuthenticationFailure.ownerChanged }
        let hasRegion = savedDetails.values.contains { $0.principalRegionID == Self.testRegionID }
        let regions = hasRegion ? [WineCollectionFilters.Region(id: Self.testRegionID, name: "ブルゴーニュ")] : []
        let grapes = Set(savedDetails.values.flatMap(\.grapes)).sorted()
        return WineCollectionFilters(regions: regions, grapes: grapes)
    }

    func photo(path: String, ownerID: UUID) async throws -> Data {
        let isPreviousPhoto = path == BottlePhotoStorage.path(ownerID: owner.id, recordID: previousID)
        let isSavedPhoto = savedDetails.values.contains { $0.record.photoPath == path }
        guard ownerID == owner.id, isPreviousPhoto || isSavedPhoto else {
            throw BottlePhotoStorage.AccessError.ownerMismatch
        }
        return await CandidateScanUITestFixture.photoData()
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
        let landWine = lookup.wineID == nil
            ? "null"
            : #"{"region":{"country_code":"FR","name_ja":"ブルゴーニュ"}}"#
        let story = """
            {
                "id": "c2600000-0000-4000-8000-000000000007",
                "wine": \(landWine),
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

#if DEBUG
struct CatalogPreviewSeed {
    struct Entry: Decodable, Identifiable {
        let id: UUID
        let name: String
        let nameOriginal: String
        let producer: String
        let producerOriginal: String
        let country: String
        let region: String?
        let grapes: [String]
        let style: String
        let vintages: [String]
        let hasImage: Bool
    }

    let entries: [Entry]

    init(data: Data) throws {
        let entries = try JSONDecoder().decode([Entry].self, from: data)
        guard !entries.isEmpty, Set(entries.map(\.id)).count == entries.count else {
            throw CocoaError(.fileReadCorruptFile)
        }
        self.entries = entries
    }

    var imageCount: Int { entries.count(where: \.hasImage) }

    func entries(matching text: String) -> [Entry] {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return entries }
        return entries.filter { entry in
            ([entry.name, entry.nameOriginal, entry.producer, entry.producerOriginal, entry.country, entry.region ?? ""]
                + entry.grapes).contains { $0.localizedStandardContains(text) }
        }
    }
}

private struct CatalogPreviewAccess: ViewModifier {
    private let directory = URL.documentsDirectory.appending(path: "VinostoriaCatalogPreview", directoryHint: .isDirectory)
    @State private var seed: CatalogPreviewSeed?
    @State private var isPresented = false

    func body(content: Content) -> some View {
        content
            .overlay(alignment: .topTrailing) {
                if seed != nil {
                    Button("テスト用コレクション") { isPresented = true }
                        .accessibilityIdentifier("catalog-preview.open")
                        .font(.caption)
                        .buttonStyle(.glass)
                        .padding(.trailing, 12)
                }
            }
            .task {
                if seed == nil,
                   let data = try? Data(contentsOf: directory.appending(path: "catalog.json")),
                   let loaded = try? CatalogPreviewSeed(data: data) {
                    seed = loaded
                }
            }
            .sheet(isPresented: $isPresented) {
                if let seed {
                    CatalogPreviewCollection(seed: seed, directory: directory)
                }
            }
    }
}

private struct CatalogPreviewCollection: View {
    let seed: CatalogPreviewSeed
    let directory: URL
    @Environment(\.dismiss) private var dismiss
    @State private var search = ""

    var body: some View {
        NavigationStack {
            List {
                Section {
                    ForEach(seed.entries(matching: search)) { wine in
                        NavigationLink {
                            detail(wine)
                        } label: {
                            HStack(spacing: 12) {
                                CatalogPreviewPhoto(wine: wine, directory: directory, width: 40)
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(wine.producer).font(.caption).foregroundStyle(Brand.mutedInk)
                                    Text(wine.name).font(Brand.heading(.headline)).foregroundStyle(Brand.primaryInk)
                                    Text([wine.country, wine.region].compactMap { $0 }.joined(separator: " ・ "))
                                        .font(.caption).foregroundStyle(Brand.mutedInk)
                                }
                            }
                        }
                    }
                } header: {
                    Text("全\(seed.entries.count)銘柄 ・ ボトル画像\(seed.imageCount)枚")
                        .accessibilityIdentifier("catalog-preview.summary")
                }
            }
            .navigationTitle("テスト用コレクション")
            .searchable(text: $search, prompt: "銘柄・生産者・産地・品種")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("通常画面へ") { dismiss() }
                }
            }
        }
    }

    private func detail(_ wine: CatalogPreviewSeed.Entry) -> some View {
        List {
            Section {
                CatalogPreviewPhoto(wine: wine, directory: directory, width: 104)
                    .frame(maxWidth: .infinity)
                if !wine.hasImage {
                    Text("ボトル画像は準備中").foregroundStyle(Brand.mutedInk)
                }
            }
            LabeledContent("生産者", value: wine.producer)
            LabeledContent("銘柄", value: wine.nameOriginal)
            LabeledContent("国", value: wine.country)
            if let region = wine.region { LabeledContent("産地", value: region) }
            if !wine.grapes.isEmpty { LabeledContent("品種", value: wine.grapes.joined(separator: "／")) }
            LabeledContent("スタイル", value: wine.style)
            if !wine.vintages.isEmpty {
                LabeledContent("登録年", value: wine.vintages.joined(separator: "／"))
            }
        }
        .navigationTitle(wine.name)
        .navigationBarTitleDisplayMode(.inline)
    }
}

private struct CatalogPreviewPhoto: View {
    let wine: CatalogPreviewSeed.Entry
    let directory: URL
    let width: CGFloat
    @State private var photo: Image?

    var body: some View {
        BottleThumbnail(photo: photo, width: width, isCatalog: photo != nil)
            .task(id: wine.id) {
                guard wine.hasImage else { return }
                let url = directory.appending(path: "images", directoryHint: .isDirectory)
                    .appending(path: "\(wine.id.uuidString.lowercased()).png")
                let image = await Task.detached(priority: .utility) { UIImage(contentsOfFile: url.path) }.value
                if let image, !Task.isCancelled { photo = Image(uiImage: image) }
            }
    }
}
#endif
