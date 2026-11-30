import SwiftUI
import UIKit

struct WineWorldAtlas: View {
    let visited: Set<String>
    var focusedCountry: String?
    var onSelect: ((String) -> Void)?

    static let visitedFill = Color(.mapVisited)

    var body: some View {
        if let geography = WineWorldGeography.bundled {
            GeometryReader { proxy in
                Canvas { context, size in
                    guard let projection = geography.projection(in: size, focusedCountry: focusedCountry) else { return }
                    for country in geography.countries {
                        let outline = country.outline.applying(projection)
                        let isVisited = country.code.map(visited.contains) ?? false
                        context.fill(outline, with: .color(isVisited ? Self.visitedFill : Brand.rule),
                                     style: FillStyle(eoFill: true))
                        context.stroke(outline, with: .color(Brand.canvas), lineWidth: 0.65)
                    }
                    if let focusedCountry, let country = geography.countries.first(where: { $0.code == focusedCountry }) {
                        context.stroke(country.outline.applying(projection), with: .color(Brand.gold), lineWidth: 1.3)
                    }
                }
                .contentShape(Rectangle())
                .onTapGesture(coordinateSpace: .local) { point in
                    if let code = geography.visitedCountry(at: point, in: proxy.size,
                                                           focusedCountry: focusedCountry, visited: visited) {
                        onSelect?(code)
                    }
                }
                .allowsHitTesting(onSelect != nil && !visited.isEmpty)
                .accessibilityHidden(true)
            }
            .clipped()
        } else {
            Text("地図を表示できません")
                .font(.footnote)
                .foregroundStyle(Brand.mutedInk)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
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

    func projection(in size: CGSize, focusedCountry: String?) -> CGAffineTransform? {
        guard size.width > 0, size.height > 0 else { return nil }
        let bounds: CGRect
        if let focusedCountry, let mainland = countries.first(where: { $0.code == focusedCountry })?.mainland {
            let margin = max(mainland.width, mainland.height) * 0.12
            bounds = mainland.insetBy(dx: -margin, dy: -margin)
        } else {
            bounds = Self.worldBounds
        }
        let scale = min(size.width / bounds.width, size.height / bounds.height)
        return CGAffineTransform(a: scale, b: 0, c: 0, d: scale,
                                 tx: size.width / 2 - bounds.midX * scale,
                                 ty: size.height / 2 - bounds.midY * scale)
    }

    func visitedCountry(at point: CGPoint, in size: CGSize, focusedCountry: String?, visited: Set<String>) -> String? {
        guard CGRect(origin: .zero, size: size).contains(point),
              let projection = projection(in: size, focusedCountry: focusedCountry) else { return nil }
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
