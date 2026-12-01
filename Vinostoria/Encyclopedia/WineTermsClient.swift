import Foundation
import Supabase

struct WineTerm: Decodable, Identifiable, Sendable {
    let slug: String
    let term: String
    let definition: String

    var id: String { slug }
}

struct WineTermsClient: Sendable {
    private static let pageSize = 100
    private static let session: URLSession = {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.urlCache = nil
        configuration.timeoutIntervalForRequest = 12
        configuration.timeoutIntervalForResource = 30
        return URLSession(configuration: configuration)
    }()

    let configuration: SupabaseAuthConfiguration

    func load() async throws -> [WineTerm] {
        let key = configuration.publishableKey
        var headers = ["apikey": key]
        if !key.hasPrefix("sb_publishable_") {
            headers["Authorization"] = "Bearer \(key)"
        }
        let client = PostgrestClient(
            url: configuration.url.appendingPathComponent("rest/v1"),
            headers: headers,
            fetch: { try await Self.session.data(for: $0) },
            retryEnabled: false
        )
        var terms: [WineTerm] = []
        while true {
            try Task.checkCancellation()
            let page: [WineTerm] = try await client.from("wine_terms")
                .select("slug,term,definition")
                .order("term")
                .order("slug")
                .range(from: terms.count, to: terms.count + Self.pageSize - 1)
                .execute().value
            terms.append(contentsOf: page)
            if page.count < Self.pageSize { return terms }
        }
    }
}
