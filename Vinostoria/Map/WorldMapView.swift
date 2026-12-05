import SwiftUI

struct WorldMapView<Detail: View>: View {
    let readRevision: Int
    let resolveOwner: @Sendable () async throws -> AuthOwner?
    let progress: @Sendable (UUID) async throws -> [VisitedWineCountry]
    let records: @Sendable (UUID, VisitedWineRegion, Int) async throws -> [WineRecordDetail]
    let loadPhoto: @Sendable (String, UUID) async throws -> Data
    let loadCatalogPhoto: @Sendable (UUID, UUID) async throws -> Data
    @ViewBuilder let detail: (WineRecordDetail) -> Detail

    @State private var state: LoadState = .loading
    @State private var path: [Destination] = []
    @State private var retry = 0
    @State private var isZoomed = false

    private enum LoadState {
        case loading
        case failed
        case loaded(Snapshot)
    }

    private struct Snapshot {
        let revision: Int
        let ownerID: UUID?
        let countries: [VisitedWineCountry]
    }

    private struct ProgressRequest: Hashable {
        let revision: Int
        let retry: Int
    }

    private enum Destination: Hashable {
        case country(String)
        case region(String, UUID)
        case record(MapRecordDestination)
    }

    private var snapshot: Snapshot? {
        guard case .loaded(let snapshot) = state, snapshot.revision == readRevision else { return nil }
        return snapshot
    }

    var body: some View {
        NavigationStack(path: $path) {
            WineMapPage {
                VStack(alignment: .leading, spacing: 6) {
                    Text("ワイン世界地図")
                        .font(Brand.heading(.title))
                        .accessibilityAddTraits(.isHeader)
                        .accessibilityIdentifier("screen.worldMap")
                    Text("飲んだ産地が、色づいていく。")
                        .font(.subheadline)
                }
                .foregroundStyle(Brand.ivory)

                if let snapshot, !snapshot.countries.isEmpty {
                    let regionCount = snapshot.countries.reduce(0) { $0 + $1.regions.count }
                    Text("\(snapshot.countries.count)か国・\(regionCount)産地")
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(Brand.gold)
                }

                worldAtlas
                legend

                mapProgress
            }
            .toolbarVisibility(.hidden, for: .navigationBar)
            .navigationDestination(for: Destination.self, destination: destination)
        }
        .toolbarVisibility(.hidden, for: .tabBar)
        .task(id: ProgressRequest(revision: readRevision, retry: retry)) {
            await loadProgress()
        }
    }

    private var worldAtlas: some View {
        let countries = snapshot?.countries ?? []
        let markers = isZoomed ? WineMapLocations.principalMarkers(in: countries) : []
        return WineWorldAtlas(
            visited: Set(countries.map(\.code)),
            isZoomed: isZoomed,
            markers: markers,
            onSelect: { path.append(.country($0)) },
            onSelectRegion: { path.append(.region($0.country, $0.id)) }
        )
        .frame(height: 294)
        .overlay(alignment: .bottomTrailing) {
            Button {
                isZoomed.toggle()
            } label: {
                Label(isZoomed ? "全体へ" : "拡大", systemImage: isZoomed ? "minus" : "plus")
                    .font(.caption.weight(.semibold))
                    .padding(.horizontal, 10)
                    .frame(minWidth: 44, minHeight: 44)
                    .foregroundStyle(Brand.ivory)
                    .glassEffect(.regular.tint(Brand.burgundy), in: .capsule)
                    .contentShape(.capsule)
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("map.zoom")
            .padding(10)
        }
        .clipShape(.rect(cornerRadius: 16))
        .overlay {
            RoundedRectangle(cornerRadius: 16).strokeBorder(Brand.gold.opacity(0.32))
                .allowsHitTesting(false)
        }
    }

    private var legend: some View {
        HStack(spacing: 16) {
            Label {
                Text("記録あり")
            } icon: {
                Image(systemName: "circle.fill")
                    .foregroundStyle(WineWorldAtlas.visitedFill)
            }
            Label("未記録", systemImage: "circle")
        }
        .font(.caption)
        .foregroundStyle(Brand.ivory)
    }

    @ViewBuilder
    private var mapProgress: some View {
        if let snapshot {
            if snapshot.countries.isEmpty {
                Text("ワインを記録すると、産地が色づいていきます。")
                    .foregroundStyle(Brand.mutedInk)
                    .accessibilityIdentifier("map.empty")
            } else {
                Text("記録した国")
                    .font(Brand.heading(.title3))
                    .foregroundStyle(Brand.ivory)
                    .accessibilityAddTraits(.isHeader)

                ForEach(snapshot.countries) { country in
                    NavigationLink(value: Destination.country(country.code)) {
                        WineMapProgressRow(name: country.name, recordCount: country.recordCount, regionCount: country.regions.count)
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("map.country.\(country.code)")
                }
            }
        } else if case .failed = state {
            Text("地図を読み込めませんでした。")
                .foregroundStyle(Brand.mutedInk)
                .accessibilityIdentifier("map.error")
            Button("再試行") { retry += 1 }
                .buttonStyle(.glass)
                .accessibilityIdentifier("map.retry")
        } else {
            ProgressView("地図を読み込み中")
                .foregroundStyle(Brand.mutedInk)
        }
    }

    @ViewBuilder
    private func destination(_ destination: Destination) -> some View {
        if let snapshot, let ownerID = snapshot.ownerID {
            switch destination {
            case .country(let code):
                if let country = snapshot.countries.first(where: { $0.code == code }) {
                    countryPage(country)
                }
            case .region(let code, let regionID):
                if let country = snapshot.countries.first(where: { $0.code == code }),
                   let region = country.region(id: regionID) {
                    WineMapRegionPage(
                        ownerID: ownerID, region: region,
                        navigationTitle: region.name,
                        records: records, loadPhoto: loadPhoto, loadCatalogPhoto: loadCatalogPhoto
                    ) { record in
                        path.append(.record(MapRecordDestination(detail: record)))
                    } header: {
                        regionHeader(region, in: country)
                    }
                }
            case .record(let record):
                if record.detail.record.ownerID == ownerID {
                    detail(record.detail)
                }
            }
        }
    }

    private func countryPage(_ country: VisitedWineCountry) -> some View {
        let markers = WineMapLocations.principalMarkers(in: [country])
        return WineMapPage {
            Text("\(country.regions.count)産地・\(country.recordCount)本を記録")
                .font(.subheadline)
                .foregroundStyle(Brand.ivory)

            WineWorldAtlas(
                visited: [country.code],
                focusedCountry: country.code,
                markers: markers,
                onSelectRegion: { path.append(.region($0.country, $0.id)) }
            )
            .aspectRatio(1.65, contentMode: .fit)
            .clipShape(.rect(cornerRadius: 16))
            .overlay {
                RoundedRectangle(cornerRadius: 16)
                    .strokeBorder(Brand.ivory.opacity(0.35))
                    .allowsHitTesting(false)
            }

            Text("主要産地")
                .font(Brand.heading(.title3))
                .foregroundStyle(Brand.ivory)
                .accessibilityAddTraits(.isHeader)

            ForEach(country.regions) { region in
                VStack(alignment: .leading, spacing: 8) {
                    regionLink(region, countryCode: country.code)
                    regionLinks(country.children(of: region), countryCode: country.code)
                        .padding(.leading, 12)
                }
            }
        }
        .navigationTitle(country.name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbarVisibility(.visible, for: .navigationBar)
    }

    @ViewBuilder
    private func regionHeader(_ region: VisitedWineRegion, in country: VisitedWineCountry) -> some View {
        let children = country.children(of: region)
        VStack(alignment: .leading, spacing: 6) {
            Text(region.name)
                .font(Brand.heading(.title))
                .accessibilityAddTraits(.isHeader)
            if children.isEmpty {
                Text("\(region.recordCount)本を記録")
            } else {
                Text("下位産地\(children.count)か所・\(region.recordCount)本を記録")
            }
        }
        .foregroundStyle(Brand.ivory)

        if let geography = WineRegionGeography(country: country.code, slug: region.slug) {
            WineRegionMap(geography: geography, children: children) { child in
                path.append(.region(country.code, child.id))
            }
        }

        if !children.isEmpty {
            Text("記録のある下位産地")
                .font(Brand.heading(.title3))
                .foregroundStyle(Brand.ivory)
                .accessibilityAddTraits(.isHeader)
            VStack(spacing: 8) {
                regionLinks(children, countryCode: country.code)
            }
            .padding(.leading, 12)
        }

        Text("\(region.name)の記録")
            .font(Brand.heading(.title3))
            .foregroundStyle(Brand.ivory)
            .accessibilityAddTraits(.isHeader)
    }

    private func regionLinks(_ regions: [VisitedWineRegion], countryCode: String) -> some View {
        ForEach(regions) { region in
            regionLink(region, countryCode: countryCode)
        }
    }

    private func regionLink(_ region: VisitedWineRegion, countryCode: String) -> some View {
        NavigationLink(value: Destination.region(countryCode, region.id)) {
            WineMapProgressRow(name: region.name, recordCount: region.recordCount, showsIcon: false)
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("map.region.\(region.id.uuidString.lowercased())")
    }

    private func loadProgress() async {
        guard snapshot == nil else { return }
        path.removeAll()
        isZoomed = false
        state = .loading
        do {
            let owner = try await resolveOwner()
            try Task.checkCancellation()

            var countries: [VisitedWineCountry] = []
            if let owner {
                countries = try await progress(owner.id)
            }

            try Task.checkCancellation()
            state = .loaded(Snapshot(revision: readRevision, ownerID: owner?.id, countries: countries))
        } catch {
            guard !Task.isCancelled else { return }
            state = .failed
        }
    }
}

private struct MapRecordDestination: Hashable {
    let detail: WineRecordDetail

    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.detail.id == rhs.detail.id && lhs.detail.record.ownerID == rhs.detail.record.ownerID
    }

    func hash(into hasher: inout Hasher) {
        hasher.combine(detail.id)
        hasher.combine(detail.record.ownerID)
    }
}

private struct WineMapRegionPage<Header: View>: View {
    let ownerID: UUID
    let region: VisitedWineRegion
    let navigationTitle: String
    let records: @Sendable (UUID, VisitedWineRegion, Int) async throws -> [WineRecordDetail]
    let loadPhoto: @Sendable (String, UUID) async throws -> Data
    let loadCatalogPhoto: @Sendable (UUID, UUID) async throws -> Data
    let openRecord: (WineRecordDetail) -> Void
    @ViewBuilder let header: () -> Header

    @State private var items: [WineRecordDetail] = []
    @State private var state: PageState = .loading
    @State private var offset = 0
    @State private var pageRequest = 0

    private enum PageState {
        case loading
        case moreAvailable
        case failed
        case complete
    }

    var body: some View {
        WineMapPage {
            header()

            ForEach(items) { record in
                Button { openRecord(record) } label: {
                    SavedBottleRecordRow(record: record, loadPhoto: loadPhoto, loadCatalogPhoto: loadCatalogPhoto)
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("map.record.\(record.id.uuidString.lowercased())")
            }

            switch state {
            case .loading:
                ProgressView("記録を読み込み中")
                    .foregroundStyle(Brand.mutedInk)
            case .moreAvailable:
                Button("さらに表示", action: requestPage)
                    .buttonStyle(.glass)
                    .accessibilityIdentifier("map.moreRecords")
            case .failed:
                Text("記録を読み込めませんでした。")
                    .foregroundStyle(Brand.mutedInk)
                Button("再試行", action: requestPage)
                    .buttonStyle(.glass)
                    .accessibilityIdentifier("map.retryRecords")
            case .complete:
                if items.isEmpty {
                    Text("この産地の記録はまだありません。")
                        .foregroundStyle(Brand.mutedInk)
                        .accessibilityIdentifier("map.regionEmpty")
                }
            }
        }
        .navigationTitle(navigationTitle)
        .navigationBarTitleDisplayMode(.inline)
        .toolbarVisibility(.visible, for: .navigationBar)
        .task(id: pageRequest) {
            await loadPage()
        }
    }

    private func requestPage() {
        guard state == .moreAvailable || state == .failed else { return }
        state = .loading
        pageRequest += 1
    }

    private func loadPage() async {
        guard state == .loading else { return }
        do {
            let page = try await records(ownerID, region, offset)
            try Task.checkCancellation()
            let existingIDs = Set(items.map(\.id))
            items += page.filter {
                $0.record.ownerID == ownerID && !existingIDs.contains($0.id)
            }
            offset += page.count
            state = page.count < WineWorldMapClient.pageSize ? .complete : .moreAvailable
        } catch {
            guard !Task.isCancelled else { return }
            state = .failed
        }
    }
}

private struct WineMapPage<Content: View>: View {
    @ViewBuilder let content: () -> Content

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 16, content: content)
                .frame(maxWidth: 600, alignment: .leading)
                .padding(.horizontal, 20)
                .padding(.vertical, 16)
                .frame(maxWidth: .infinity)
        }
        .background(Brand.canvas, ignoresSafeAreaEdges: .all)
    }
}

private struct WineMapProgressRow: View {
    let name: String
    let recordCount: Int
    var regionCount: Int?
    var showsIcon = true

    var body: some View {
        HStack(spacing: 12) {
            if showsIcon {
                Circle()
                    .fill(WineWorldAtlas.visitedFill)
                    .frame(width: 8, height: 8)
                    .padding(6)
                    .background(WineWorldAtlas.visitedFill.opacity(0.2), in: .circle)
                    .accessibilityHidden(true)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(name)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Brand.primaryInk)
                Group {
                    if let regionCount {
                        Text("\(regionCount)産地・\(recordCount)本")
                    } else {
                        Text("\(recordCount)本")
                    }
                }
                .font(.caption)
                .foregroundStyle(Brand.mutedInk)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Image(systemName: "chevron.forward")
                .font(.caption.weight(.semibold))
                .foregroundStyle(Brand.mutedInk)
                .accessibilityHidden(true)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .frame(minHeight: 52)
        .paperCard()
        .accessibilityElement(children: .combine)
    }
}
