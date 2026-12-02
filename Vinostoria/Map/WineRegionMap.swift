import SwiftUI

enum WineRegionGeography {
    case burgundy
    case california

    init?(country: String, slug: String?) {
        switch (country, slug) {
        case ("FR", "bourgogne"): self = .burgundy
        case ("US", "california"): self = .california
        default: return nil
        }
    }

    var artwork: ImageResource {
        switch self {
        case .burgundy: .burgundyMap
        case .california: .californiaMap
        }
    }

    struct Marker: Identifiable {
        let region: VisitedWineRegion
        let point: CGPoint

        var id: UUID { region.id }
    }

    func markers(for subregions: [VisitedWineRegion]) -> [Marker] {
        subregions.compactMap { region in
            guard region.recordCount > 0, let point = point(for: region.slug) else { return nil }
            return Marker(region: region, point: point)
        }
    }

    // Burgundy is a schematic, north-up viewport (west 3.20°, east 5.55°,
    // south 45.85°, north 48.22°). Towns within the appellations are the reference
    // points: Chablis, Gevrey-Chambertin and Fuissé (https://bourgogne-maps.fr/).
    // California uses the existing Natural Earth state outline. The 345 × 224 SVG
    // places the western extent at x=64.4 (−124.372°) and the northern boundary
    // at y=30 (42.001°), with about 15 px/° east and 17.8 px/° south.
    // Reference points: Boonville (Anderson Valley) and Santa Ynez (Santa Barbara County).
    // https://www.ttb.gov/regulated-commodities/beverage-alcohol/wine/ava-map-explorer
    func point(for slug: String?) -> CGPoint? {
        switch (self, slug) {
        case (.burgundy, "chablis"): project(longitude: 3.799, latitude: 47.814)
        case (.burgundy, "gevrey-chambertin"): project(longitude: 4.970, latitude: 47.227)
        case (.burgundy, "pouilly-fuisse"): project(longitude: 4.742, latitude: 46.280)
        case (.california, "anderson-valley"): project(longitude: -123.367, latitude: 39.009)
        case (.california, "santa-barbara-county"): project(longitude: -120.080, latitude: 34.614)
        default: nil
        }
    }

    private func project(longitude: Double, latitude: Double) -> CGPoint {
        switch self {
        case .burgundy:
            CGPoint(x: (longitude - 3.20) / (5.55 - 3.20) * 345,
                    y: (48.22 - latitude) / (48.22 - 45.85) * 224)
        case .california:
            CGPoint(x: 64.4 + (longitude + 124.372) * 15,
                    y: 30 + (42.001 - latitude) * 17.8)
        }
    }
}

struct WineRegionMap: View {
    let geography: WineRegionGeography
    let children: [VisitedWineRegion]
    let open: (VisitedWineRegion) -> Void

    var body: some View {
        Image(geography.artwork)
            .resizable()
            .aspectRatio(345.0 / 224, contentMode: .fit)
            .accessibilityHidden(true)
            .overlay {
                GeometryReader { proxy in
                    let scale = CGAffineTransform(scaleX: proxy.size.width / 345, y: proxy.size.height / 224)
                    ForEach(geography.markers(for: children)) { marker in
                        let point = marker.point.applying(scale)
                        let labelWidth = min(168, proxy.size.width)
                        let labelCenterX = min(max(point.x, labelWidth / 2), proxy.size.width - labelWidth / 2)
                        let labelCenterY = point.y < 44 ? point.y + 24 : point.y - 24

                        Circle()
                            .fill(Brand.gold)
                            .frame(width: 8, height: 8)
                            .position(point)
                            .allowsHitTesting(false)
                            .accessibilityHidden(true)
                        WineMapPin(name: marker.region.name, id: marker.id, compact: true) {
                            open(marker.region)
                        }
                        .frame(width: labelWidth)
                        .position(x: labelCenterX, y: labelCenterY)
                    }
                }
            }
            .clipShape(.rect(cornerRadius: 16))
            .overlay {
                RoundedRectangle(cornerRadius: 16)
                    .strokeBorder(Brand.ivory.opacity(0.35))
                    .allowsHitTesting(false)
            }
    }
}
