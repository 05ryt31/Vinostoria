import SwiftUI

struct HomeDashboard<Detail: View>: View {
    private struct Filter: Hashable {
        var search = ""
        var regionID: UUID?
        var grape: String?

        func query(after: WineCollectionPage.Cursor? = nil) -> WineCollectionQuery {
            WineCollectionQuery(search: search, regionID: regionID, grape: grape, after: after)
        }

        var isSearchTooLong: Bool {
            search.unicodeScalars.count > 160
        }

        var isActive: Bool {
            !search.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || regionID != nil || grape != nil
        }
    }

    private struct LoadKey: Hashable {
        let revision: Int
        let filter: Filter
        let attempt: Int
    }

    private struct Request: Equatable {
        let key: LoadKey
        let id = UUID()
    }

    private struct Destination: Hashable {
        let recordID: UUID
        let ownerID: UUID
        let opensStory: Bool
    }

    let readRevision: Int
    let resolveOwner: @Sendable () async throws -> AuthOwner?
    let loadRecords: @Sendable (UUID, WineCollectionQuery) async throws -> WineCollectionPage
    let loadFilters: @Sendable (UUID) async throws -> WineCollectionFilters
    let loadPhoto: @Sendable (String, UUID) async throws -> Data
    let loadCatalogPhoto: @Sendable (UUID, UUID) async throws -> Data
    let startScan: () -> Void
    let openMap: () -> Void
    @ViewBuilder let detail: (UUID, UUID, Bool) -> Detail

    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var filter = Filter()
    @State private var latest: WineRecordDetail?
    @State private var page = WineCollectionPage(records: [], next: nil)
    @State private var options = WineCollectionFilters(regions: [], grapes: [])
    @State private var loadedRevision: Int?
    @State private var loadedOwnerID: UUID?
    @State private var activeLoad: Request?
    @State private var destination: Destination?
    @State private var loadAttempt = 0
    @State private var loading = true
    @State private var loadingMore = false
    @State private var failed = false
    @State private var pageFailed = false

    private var loadKey: LoadKey {
        LoadKey(revision: readRevision, filter: filter, attempt: loadAttempt)
    }

    private var visibleLatest: WineRecordDetail? {
        loadedRevision == readRevision ? latest : nil
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 24) {
                    header
                    if let latest = visibleLatest {
                        latestRecord(latest)
                    }
                    scanButton
                    if let latest = visibleLatest {
                        shortcuts(latest)
                        collection
                    } else if failed, activeLoad?.key.revision == readRevision {
                        retryButton
                    } else if !loading, loadedRevision == readRevision {
                        Text("スキャンしたワインの記録がここに並びます。")
                            .foregroundStyle(Brand.mutedInk)
                    }
                }
                .frame(maxWidth: 520, alignment: .leading)
                .padding(.horizontal, 24)
                .padding(.vertical, 20)
                .frame(maxWidth: .infinity)
            }
            .scrollDismissesKeyboard(.interactively)
            .toolbarVisibility(.hidden, for: .navigationBar)
            .navigationDestination(item: $destination) { destination in
                detail(destination.recordID, destination.ownerID, destination.opensStory)
                    .toolbarVisibility(.visible, for: .navigationBar)
            }
            .refreshable { await load(loadKey, refresh: true) }
        }
        .foregroundStyle(Brand.primaryInk)
        .background(Brand.canvas, ignoresSafeAreaEdges: .all)
        .task(id: loadKey) { await load(loadKey) }
        .onChange(of: readRevision) { _, _ in destination = nil }
    }

    private var header: some View {
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 12))
            : AnyLayout(HStackLayout(alignment: .center, spacing: 16))
        return layout {
            VStack(alignment: .leading, spacing: 8) {
                Image(.wordmark)
                    .resizable()
                    .scaledToFit()
                    .frame(maxWidth: 200, alignment: .leading)
                    .accessibilityLabel("Vinostoria")

                Group {
                    if typeSize.isAccessibilitySize {
                        Text("その一杯にはまだ知らない物語がある。")
                    } else {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("その一杯には")
                            Text("まだ知らない物語がある。")
                        }
                    }
                }
                .font(.footnote)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityRepresentation {
                    Text("その一杯にはまだ知らない物語がある。")
                        .accessibilityIdentifier("screen.home")
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            Color.clear
                .aspectRatio(1.36, contentMode: .fit)
                .overlay {
                    GeometryReader { geometry in
                        Image(.storybook)
                            .resizable()
                            .scaledToFill()
                            .frame(width: geometry.size.width, height: geometry.size.height)
                    }
                }
                .clipShape(.rect(cornerRadius: 12))
                .frame(maxWidth: typeSize.isAccessibilitySize ? .infinity : 150)
                .accessibilityHidden(true)
        }
    }

    private func latestRecord(_ record: WineRecordDetail) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("最新の1本")
                .font(Brand.heading(.title3))
                .accessibilityAddTraits(.isHeader)
            SavedBottleRecordRow(record: record, loadPhoto: loadPhoto, loadCatalogPhoto: loadCatalogPhoto)
            if record.record.storyID != nil {
                Button("ストーリーを読み返す") { open(record, story: true) }
                    .buttonStyle(.glass)
                    .accessibilityIdentifier("home.latestStory")
            } else {
                Button("記録を見る") { open(record) }
                    .buttonStyle(.glass)
                    .accessibilityIdentifier("home.latestRecord")
            }
        }
    }

    private var scanButton: some View {
        Button(action: startScan) {
            Text("新しいワインをスキャン")
                .foregroundStyle(Brand.burgundy)
                .frame(maxWidth: .infinity, minHeight: 44)
        }
        .buttonStyle(.glassProminent)
        .tint(Brand.gold)
        .accessibilityIdentifier("home.scan")
    }

    private func shortcuts(_ record: WineRecordDetail) -> some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 12) {
                shortcut("最近の一杯", id: "home.recent") { open(record) }
                shortcut("広がるワインの世界", id: "home.map", action: openMap)
            }
            VStack(spacing: 12) {
                shortcut("最近の一杯", id: "home.recent") { open(record) }
                shortcut("広がるワインの世界", id: "home.map", action: openMap)
            }
        }
    }

    private func shortcut(_ title: LocalizedStringKey, id: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack {
                Text(title)
                    .font(.subheadline.weight(.semibold))
                Spacer(minLength: 4)
                Image(systemName: "chevron.right")
                    .font(.caption.weight(.semibold))
                    .accessibilityHidden(true)
            }
            .padding(12)
            .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
            .paperCard()
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(id)
    }

    private var collection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("コレクション")
                .font(Brand.heading(.title3))
                .accessibilityAddTraits(.isHeader)
            HStack(spacing: 10) {
                Image(systemName: "magnifyingglass")
                    .foregroundStyle(Brand.mutedInk)
                    .accessibilityHidden(true)
                TextField("自分の記録を検索", text: $filter.search)
                    .submitLabel(.search)
                    .accessibilityIdentifier("home.collectionSearch")
                if !filter.search.isEmpty {
                    Button {
                        filter.search = ""
                    } label: {
                        Image(systemName: "xmark")
                            .frame(width: 44, height: 44)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("検索をクリア")
                }
            }
            .padding(.horizontal, 12)
            .frame(minHeight: 44)
            .glassEffect(.regular, in: .rect(cornerRadius: 12))

            if !options.regions.isEmpty || !options.grapes.isEmpty {
                filters
            }

            if filter.isSearchTooLong {
                Text("検索語は160文字以内で入力してください。")
                    .font(.footnote)
                    .foregroundStyle(Brand.mutedInk)
            } else if loading {
                ProgressView("記録を読み込んでいます")
            } else if failed {
                retryButton
            } else if page.records.isEmpty {
                Text("条件に合う記録がありません。")
                    .foregroundStyle(Brand.mutedInk)
                    .accessibilityIdentifier("home.noResults")
            } else {
                ForEach(page.records) { record in
                    Button {
                        open(record)
                    } label: {
                        SavedBottleRecordRow(record: record, loadPhoto: loadPhoto, loadCatalogPhoto: loadCatalogPhoto)
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("home.record.\(record.id.uuidString.lowercased())")
                }
                if let cursor = page.next {
                    Button(pageFailed ? "もう一度読み込む" : "さらに表示") {
                        Task { await loadMore(after: cursor) }
                    }
                    .buttonStyle(.glass)
                    .disabled(loadingMore)
                }
            }
        }
    }

    private var filters: some View {
        ViewThatFits(in: .horizontal) {
            HStack { filterMenus }
            VStack(alignment: .leading) { filterMenus }
        }
    }

    @ViewBuilder
    private var filterMenus: some View {
        if !options.regions.isEmpty {
            Menu {
                Picker("産地", selection: $filter.regionID) {
                    Text("すべて").tag(UUID?.none)
                    ForEach(options.regions, id: \.id) { region in
                        Text(region.name).tag(Optional(region.id))
                    }
                }
            } label: {
                Text(options.regions.first { $0.id == filter.regionID }?.name ?? "産地")
            }
            .buttonStyle(.glass)
            .accessibilityIdentifier("home.regionFilter")
        }
        if !options.grapes.isEmpty {
            Menu {
                Picker("品種", selection: $filter.grape) {
                    Text("すべて").tag(String?.none)
                    ForEach(options.grapes, id: \.self) { grape in
                        Text(grape).tag(Optional(grape))
                    }
                }
            } label: {
                Text(filter.grape ?? "品種")
            }
            .buttonStyle(.glass)
            .accessibilityIdentifier("home.grapeFilter")
        }
    }

    private var retryButton: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("記録を読み込めませんでした。")
                .foregroundStyle(Brand.mutedInk)
            Button("もう一度読み込む") { loadAttempt += 1 }
                .buttonStyle(.glass)
        }
    }

    private func open(_ record: WineRecordDetail, story: Bool = false) {
        destination = Destination(recordID: record.id, ownerID: record.record.ownerID, opensStory: story)
    }

    private func load(_ key: LoadKey, refresh: Bool = false) async {
        let request = Request(key: key)
        activeLoad = request
        loading = true
        loadingMore = false
        failed = false
        pageFailed = false
        defer {
            if activeLoad == request, !Task.isCancelled { loading = false }
        }

        do {
            if loadedRevision != key.revision || refresh {
                latest = nil
                page = WineCollectionPage(records: [], next: nil)
                options = WineCollectionFilters(regions: [], grapes: [])
                let owner = try await resolveOwner()
                let ownerID = owner.flatMap { $0.isAnonymous ? nil : $0.id }
                try Task.checkCancellation()
                guard activeLoad == request else { return }

                if loadedOwnerID != ownerID {
                    loadedOwnerID = ownerID
                    loadedRevision = nil
                    if filter != Filter() {
                        filter = Filter()
                        return
                    }
                }
                guard let ownerID else {
                    loadedRevision = key.revision
                    return
                }

                async let availableFilters = loadFilters(ownerID)
                let recent = try await loadRecords(ownerID, .init())
                let filterOptions = try? await availableFilters
                let matches = key.filter.isActive && !key.filter.isSearchTooLong
                    ? try await loadRecords(ownerID, key.filter.query())
                    : recent
                try Task.checkCancellation()
                guard activeLoad == request else { return }
                latest = recent.records.first
                options = filterOptions ?? WineCollectionFilters(regions: [], grapes: [])
                page = matches
                loadedRevision = key.revision
                return
            }

            guard !key.filter.isSearchTooLong, let ownerID = latest?.record.ownerID else { return }
            try await Task.sleep(for: .milliseconds(220))
            let matches = try await loadRecords(ownerID, key.filter.query())
            try Task.checkCancellation()
            guard activeLoad == request else { return }
            page = matches
        } catch {
            if !Task.isCancelled, activeLoad == request { failed = true }
        }
    }

    private func loadMore(after cursor: WineCollectionPage.Cursor) async {
        guard let ownerID = latest?.record.ownerID, let activeLoad, !loading, !loadingMore else { return }
        loadingMore = true
        pageFailed = false
        do {
            let more = try await loadRecords(ownerID, activeLoad.key.filter.query(after: cursor))
            guard self.activeLoad == activeLoad else { return }
            page = WineCollectionPage(records: page.records + more.records, next: more.next)
        } catch {
            guard self.activeLoad == activeLoad else { return }
            pageFailed = true
        }
        loadingMore = false
    }
}
