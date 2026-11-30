import Foundation
import Supabase

struct WineCatalogClient: Sendable {
    let configuration: SupabaseAuthConfiguration
    let authentication: SupabaseAuthenticationBackend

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
}
