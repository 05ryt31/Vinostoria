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
        var parameters = ["p_cuvee_id": request.cuveeID]
        parameters["p_wine_id"] = request.wineID
        let editionID: UUID? = try await client.rpc("current_wine_story", params: parameters)
            .execute()
            .value
        guard await authentication.isCurrentOwner(request.ownerID) else { throw AuthenticationFailure.ownerChanged }
        try Task.checkCancellation()
        guard let editionID else { return nil }

        let editions: [WineStoryEdition] = try await client.from("wine_stories")
            .select(Self.storyFields)
            .eq("id", value: editionID)
            .execute()
            .value
        guard await authentication.isCurrentOwner(request.ownerID) else { throw AuthenticationFailure.ownerChanged }
        try Task.checkCancellation()
        return editions.first
    }
}
