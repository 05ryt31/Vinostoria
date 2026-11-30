import Foundation
import Supabase

struct WineCatalogClient: Sendable {
    let configuration: SupabaseAuthConfiguration
    let authentication: SupabaseAuthenticationBackend

    static let storyFields = """
        id,wine:wines(region:regions(country_code,name_ja)),wine_story_cards(
            theme,body,plain_wording,discovery_number,discovery_text,tasting_focus,
            sources(title,publisher,url)
        )
        """

    func lookup(_ request: WineLabelLookup) async throws -> [WineCatalogMatch] {
        try Task.checkCancellation()
        let token = try await authentication.accessToken(for: request.ownerID)
        try Task.checkCancellation()
        let functions = FunctionsClient(
            url: configuration.url.appendingPathComponent("functions/v1"),
            headers: ["apikey": configuration.publishableKey, "Authorization": "Bearer \(token)"]
        )
        let matches: [WineCatalogMatch] = try await functions.invoke(
            "identify-wine-label",
            options: .init(body: request, timeoutInterval: 12)
        )
        try Task.checkCancellation()
        guard await authentication.isCurrentOwner(request.ownerID) else { throw AuthenticationFailure.ownerChanged }
        return matches
    }

    func story(_ request: WineStoryLookup) async throws -> WineStoryEdition? {
        try Task.checkCancellation()
        let token = try await authentication.accessToken(for: request.ownerID)
        try Task.checkCancellation()
        let client = PostgrestClient(
            url: configuration.url.appendingPathComponent("rest/v1"),
            headers: ["apikey": configuration.publishableKey, "Authorization": "Bearer \(token)"],
            fetch: { request in
                var request = request
                request.timeoutInterval = 12
                return try await URLSession.shared.data(for: request)
            },
            retryEnabled: false
        )
        let query = client.from("wine_stories")
            .select(Self.storyFields)
            .eq("cuvee_id", value: request.cuveeID)
            .not("published_at", operator: .is, value: "null")
        let scopedQuery = if let wineID = request.wineID {
            query.or("wine_id.eq.\(wineID.uuidString),wine_id.is.null")
        } else {
            query.is("wine_id", value: nil)
        }
        let editions: [WineStoryEdition] = try await scopedQuery
            .order("wine_id", ascending: false)
            .order("published_at", ascending: false)
            .order("id")
            .limit(1)
            .execute()
            .value
        try Task.checkCancellation()
        guard await authentication.isCurrentOwner(request.ownerID) else { throw AuthenticationFailure.ownerChanged }
        return editions.first
    }
}
