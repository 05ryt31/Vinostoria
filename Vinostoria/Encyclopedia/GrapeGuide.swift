import Supabase
import SwiftUI

struct GrapeGuideEntry: Identifiable, Sendable {
    let id: String
    let name: String
    let originalName: String
    let description: String

    static let catalog = [
        Self(
            id: "pinot-noir", name: "ピノ・ノワール", originalName: "Pinot Noir",
            description: "ブルゴーニュの赤ワインを代表するぶどうです。若いうちはラズベリーやサクランボを思わせる香りがあります。"
        ),
        Self(
            id: "chardonnay", name: "シャルドネ", originalName: "Chardonnay",
            description: "ブルゴーニュの白ワインを代表するぶどうです。育った土地や造り方によって、果物や花を思わせるさまざまな香りになります。"
        )
    ]

    static let source = URL(string: "https://www.bourgogne-wines.com/wine-and-terroir/our-grape-varietals-our-colors/pinot-noir-and-chardonnay-the-bourgogne-region-s-two-noble-grape-varietals%2C2475%2C9265.html")
}

struct GrapeDiscoveryClient: Sendable {
    private struct DiscoveryRow: Decodable {
        let grape: Grape

        struct Grape: Decodable {
            let slug: String
        }
    }

    let configuration: SupabaseAuthConfiguration
    let authentication: SupabaseAuthenticationBackend

    func load(ownerID: UUID) async throws -> Set<String> {
        let token = try await authentication.accessToken(for: ownerID)
        try Task.checkCancellation()
        let client = PostgrestClient(
            url: configuration.url.appendingPathComponent("rest/v1"),
            headers: ["apikey": configuration.publishableKey, "Authorization": "Bearer \(token)"],
            retryEnabled: false
        )
        let rows: [DiscoveryRow] = try await client.from("user_grape_discoveries")
            .select("grape:grape_varieties!inner(slug)")
            .eq("user_id", value: ownerID)
            .in("grape.slug", values: GrapeGuideEntry.catalog.map(\.id))
            .execute().value
        try Task.checkCancellation()
        guard await authentication.isCurrentOwner(ownerID) else { throw AuthenticationFailure.ownerChanged }
        try Task.checkCancellation()
        return Set(rows.map(\.grape.slug))
    }
}

struct GrapeGuide: View {
    private struct Request: Equatable {
        let revision: Int
        let attempt: Int
    }

    private enum LoadState {
        case loading
        case loaded(Set<String>)
        case failed
    }

    let readRevision: Int
    let resolveOwner: () async throws -> AuthOwner?
    let loadDiscoveries: @Sendable (UUID) async throws -> Set<String>

    @State private var attempt = 0
    @State private var loadedRequest: Request?
    @State private var state: LoadState = .loading

    private var request: Request { Request(revision: readRevision, attempt: attempt) }
    private var currentState: LoadState { loadedRequest == request ? state : .loading }

    var body: some View {
        List {
            Section {
                switch currentState {
                case .loading:
                    ProgressView("発見状況を読み込んでいます")
                case .failed:
                    Button("発見状況を再読み込み") { attempt += 1 }
                case .loaded(let discoveries):
                    Text("\(GrapeGuideEntry.catalog.count)品種のうち\(discoveries.count)品種を発見")
                        .accessibilityIdentifier("grapeGuide.progress")
                }
            }
            .listRowBackground(Brand.ivory)
            .environment(\.colorScheme, .light)

            Section {
                ForEach(GrapeGuideEntry.catalog) { entry in
                    NavigationLink {
                        detail(entry)
                    } label: {
                        HStack(alignment: .firstTextBaseline) {
                            Text(entry.name)
                                .font(.headline)
                            Spacer()
                            if let status = status(for: entry) {
                                Text(status)
                                    .font(.subheadline)
                                    .foregroundStyle(Brand.mutedInk)
                            }
                        }
                        .padding(.vertical, 5)
                    }
                    .accessibilityIdentifier("grapeGuide.\(entry.id)")
                }
            }
            .listRowBackground(Brand.ivory)
            .environment(\.colorScheme, .light)
        }
        .listStyle(.insetGrouped)
        .scrollContentBackground(.hidden)
        .background(Brand.canvas, ignoresSafeAreaEdges: .all)
        .foregroundStyle(Brand.primaryInk)
        .navigationTitle("ぶどう品種図鑑")
        .navigationBarTitleDisplayMode(.inline)
        .toolbarVisibility(.visible, for: .navigationBar)
        .task(id: request) { [request] in
            do {
                let owner = try await resolveOwner()
                let discoveries: Set<String>
                if let owner {
                    discoveries = try await loadDiscoveries(owner.id)
                } else {
                    discoveries = []
                }
                try Task.checkCancellation()
                state = .loaded(discoveries)
                loadedRequest = request
            } catch {
                guard !Task.isCancelled else { return }
                state = .failed
                loadedRequest = request
            }
        }
    }

    private func status(for entry: GrapeGuideEntry) -> String? {
        guard case .loaded(let discoveries) = currentState else { return nil }
        return discoveries.contains(entry.id) ? "発見済み" : "未発見"
    }

    private func detail(_ entry: GrapeGuideEntry) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                Text(entry.name)
                    .font(Brand.heading(.title))
                    .accessibilityAddTraits(.isHeader)
                Text(entry.originalName)
                    .foregroundStyle(Brand.mutedInk)
                if let status = status(for: entry) {
                    Text(status)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Brand.accentInk)
                }
                Text(entry.description)
                    .padding(.vertical, 8)
                if let source = GrapeGuideEntry.source {
                    Link("出典 ブルゴーニュワイン委員会", destination: source)
                        .font(.footnote)
                        .tint(Brand.accentInk)
                }
            }
            .padding(24)
            .frame(maxWidth: 520, alignment: .leading)
            .paperCard(cornerRadius: 16)
            .padding(24)
            .frame(maxWidth: .infinity)
        }
        .background(Brand.canvas, ignoresSafeAreaEdges: .all)
        .foregroundStyle(Brand.primaryInk)
        .navigationTitle(entry.name)
        .navigationBarTitleDisplayMode(.inline)
    }
}
