import SwiftUI
import UIKit

struct WineWorldAtlas: View {
    let visited: Set<String>
    var focusedCountry: String?
    var isZoomed = false
    var markers: [WineMapMarker] = []
    var onSelect: ((String) -> Void)?
    var onSelectRegion: ((WineMapMarker) -> Void)?

    static let visitedFill = Color(.mapVisited)

    var body: some View {
        if let geography = WineWorldGeography.bundled {
            GeometryReader { proxy in
                let size = proxy.size
                if let projection = geography.projection(in: size, focusedCountry: focusedCountry, zoomedCountries: isZoomed ? visited : nil) {
                    ZStack {
                        Canvas { context, _ in
                            for country in geography.countries {
                                let outline = country.outline.applying(projection)
                                let isVisited = country.code.map(visited.contains) ?? false
                                let fill = isVisited ? Self.visitedFill : Brand.ivory.opacity(0.04)
                                context.fill(outline, with: .color(fill), style: FillStyle(eoFill: true))
                                context.stroke(outline, with: .color(Brand.ivory.opacity(0.65)), lineWidth: 0.65)
                            }
                        }
                        .contentShape(Rectangle())
                        .onTapGesture { point in
                            let nearest = markers.min {
                                distance(from: point, to: $0.point.applying(projection)) <
                                    distance(from: point, to: $1.point.applying(projection))
                            }
                            if let nearest, let onSelectRegion,
                               distance(from: point, to: nearest.point.applying(projection)) <= 12 {
                                onSelectRegion(nearest)
                            } else if let code = geography.visitedCountry(at: point, in: size, projection: projection,
                                                                          visited: visited) {
                                onSelect?(code)
                            }
                        }
                        .allowsHitTesting((onSelect != nil || onSelectRegion != nil) && !visited.isEmpty)
                        .accessibilityHidden(true)

                        if let onSelectRegion {
                            ForEach(markers) { marker in
                                let point = marker.point.applying(projection)
                                if CGRect(origin: .zero, size: size).insetBy(dx: 6, dy: 6).contains(point) {
                                    atlasMarker(marker, at: point, in: size) { onSelectRegion(marker) }
                                }
                            }
                        }
                    }
                }
            }
            .clipped()
            .background(Brand.burgundy)
        } else {
            Text("地図を表示できません")
                .font(.footnote)
                .foregroundStyle(Brand.mutedInk)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private func distance(from tap: CGPoint, to point: CGPoint) -> CGFloat {
        hypot(tap.x - point.x, tap.y - point.y)
    }

    private func atlasMarker(
        _ marker: WineMapMarker,
        at point: CGPoint,
        in size: CGSize,
        action: @escaping () -> Void
    ) -> some View {
        let halfWidth = min(79, size.width / 2)
        let label = CGPoint(
            x: min(max(point.x + 30, halfWidth), size.width - halfWidth),
            y: point.y > 66 ? point.y - 46 : point.y + 46
        )

        return ZStack(alignment: .topLeading) {
            Path { path in
                path.move(to: point)
                path.addLine(to: label)
            }
            .stroke(Brand.gold, lineWidth: 1)
            .allowsHitTesting(false)
            Circle()
                .fill(Brand.gold)
                .overlay { Circle().strokeBorder(Brand.ivory, lineWidth: 0.75) }
                .frame(width: 8, height: 8)
                .position(point)
                .allowsHitTesting(false)
            WineMapPin(name: marker.region.name, id: marker.id, action: action)
                .frame(maxWidth: halfWidth * 2)
                .position(label)
        }
    }
}

struct WineMapPin: View {
    let name: String
    let id: UUID
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(name)
                .font(.subheadline.weight(.semibold))
                .multilineTextAlignment(.center)
                .foregroundStyle(Brand.ivory)
                .padding(.horizontal, 12)
                .padding(.vertical, 5)
                .background(Brand.burgundy, in: .capsule)
                .overlay { Capsule().strokeBorder(Brand.gold.opacity(0.8)) }
                .frame(minWidth: 44, minHeight: 44)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
        .accessibilityIdentifier("map.marker.\(id.uuidString.lowercased())")
    }
}

struct WineMapMarker: Identifiable {
    let country: String
    let region: VisitedWineRegion
    let point: CGPoint

    var id: UUID { region.id }
}

enum WineMapLocations {
    static func principalMarkers(in countries: [VisitedWineCountry]) -> [WineMapMarker] {
        countries.flatMap { country in
            country.regions.compactMap { region in
                guard region.recordCount > 0, let point = point(country: country.code, slug: region.slug) else {
                    return nil
                }
                return WineMapMarker(country: country.code, region: region, point: point)
            }
        }
    }

    static func point(country: String, slug: String?) -> CGPoint? {
        switch (country, slug) {
        // Beaune sits within the Bourgogne wine district (BIVB Bourgogne Maps).
        case ("FR", "bourgogne"): CGPoint(x: 4.84, y: -47.02)
        // Napa is a reference point within the California wine district (TTB AVA Map Explorer).
        case ("US", "california"): CGPoint(x: -122.29, y: -38.30)
        default: nil
        }
    }
}

struct WineWorldGeography {
    // Natural Earth 1:110m Admin 0 country boundaries (v5.1.2, public domain).
    // https://github.com/nvkelso/natural-earth-vector/blob/v5.1.2/geojson/ne_110m_admin_0_countries.geojson
    // The asset retains ISO country codes and rings rounded to 0.001°, omitting Antarctica.
    @MainActor static let bundled: WineWorldGeography? = {
        guard let asset = NSDataAsset(name: "WorldCountries"),
              let records = try? JSONDecoder().decode([Country.Record].self, from: asset.data) else { return nil }
        let countries = records.compactMap(Country.init)
        guard !countries.isEmpty else { return nil }
        return WineWorldGeography(countries: countries)
    }()

    let countries: [Country]

    private static let worldBounds = CGRect(x: -180, y: -84, width: 360, height: 144)

    func projection(in size: CGSize, focusedCountry: String?, zoomedCountries: Set<String>? = nil) -> CGAffineTransform? {
        guard size.width > 0, size.height > 0 else { return nil }
        let bounds: CGRect
        if let focusedCountry, let mainland = countries.first(where: { $0.code == focusedCountry })?.mainland {
            let margin = max(mainland.width, mainland.height) * 0.12
            bounds = mainland.insetBy(dx: -margin, dy: -margin)
        } else if let zoomedCountries {
            bounds = zoomBounds(in: size, visited: zoomedCountries)
        } else {
            bounds = Self.worldBounds
        }
        let scale = min(size.width / bounds.width, size.height / bounds.height)
        return CGAffineTransform(a: scale, b: 0, c: 0, d: scale,
                                 tx: size.width / 2 - bounds.midX * scale,
                                 ty: size.height / 2 - bounds.midY * scale)
    }

    private func zoomBounds(in size: CGSize, visited: Set<String>) -> CGRect {
        let visitedBounds = countries.reduce(CGRect.null) { bounds, country in
            guard let code = country.code, visited.contains(code) else { return bounds }
            return bounds.union(country.mainland)
        }
        let worldScale = min(size.width / Self.worldBounds.width, size.height / Self.worldBounds.height)
        let zoomScale = worldScale * 2.35
        let margin = visitedBounds.isNull ? 0 : max(visitedBounds.width, visitedBounds.height) * 0.08
        let contentSize = visitedBounds.isNull ? CGSize.zero : visitedBounds.size
        let width = max(size.width / zoomScale, contentSize.width + margin * 2)
        let height = max(size.height / zoomScale, contentSize.height + margin * 2)
        let center = visitedBounds.isNull
            ? CGPoint(x: Self.worldBounds.midX, y: Self.worldBounds.midY)
            : CGPoint(x: visitedBounds.midX, y: visitedBounds.midY)
        return CGRect(x: center.x - width / 2, y: center.y - height / 2, width: width, height: height)
    }

    func visitedCountry(at point: CGPoint, in size: CGSize, focusedCountry: String?, visited: Set<String>) -> String? {
        guard let projection = projection(in: size, focusedCountry: focusedCountry) else { return nil }
        return visitedCountry(at: point, in: size, projection: projection, visited: visited)
    }

    func visitedCountry(at point: CGPoint, in size: CGSize, projection: CGAffineTransform, visited: Set<String>) -> String? {
        guard CGRect(origin: .zero, size: size).contains(point) else { return nil }
        let sourcePoint = point.applying(projection.inverted())
        return countries.reversed().first { $0.outline.contains(sourcePoint, eoFill: true) }
            .flatMap(\.code).flatMap { visited.contains($0) ? $0 : nil }
    }

    struct Country {
        let code: String?
        let outline: Path
        let mainland: CGRect

        struct Record: Decodable {
            let code: String?
            let polygons: [[[[Double]]]]
        }

        init?(_ source: Record) {
            var outline = Path()
            var largestArea: CGFloat = 0
            var mainland: CGRect = .zero
            for polygon in source.polygons {
                let rings = polygon.map { ring in
                    ring.compactMap { point -> CGPoint? in
                        guard point.count == 2 else { return nil }
                        return CGPoint(x: point[0], y: -point[1])
                    }
                }
                guard let outer = rings.first, outer.count >= 3 else { continue }

                var polygonOutline = Path()
                for ring in rings where ring.count >= 3 {
                    polygonOutline.addLines(ring)
                    polygonOutline.closeSubpath()
                }
                outline.addPath(polygonOutline)

                let area = abs(zip(outer, outer.dropFirst()).reduce(0) { sum, pair in
                    sum + pair.0.x * pair.1.y - pair.1.x * pair.0.y
                })
                if area > largestArea {
                    largestArea = area
                    mainland = polygonOutline.boundingRect
                }
            }
            guard largestArea > 0 else { return nil }
            self.code = source.code
            self.outline = outline
            self.mainland = mainland
        }
    }
}
