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

    // Representative points on the 345 × 224 design artwork.
    // Bourgogne Maps: https://bourgogne-maps.fr/
    // Anderson Valley and Santa Barbara County: https://www.ttb.gov/regulated-commodities/beverage-alcohol/wine/ava-map-explorer
    private func point(for slug: String?) -> CGPoint? {
        switch (self, slug) {
        case (.burgundy, "chablis"): CGPoint(x: 57, y: 36)
        case (.burgundy, "gevrey-chambertin"): CGPoint(x: 162, y: 99)
        case (.burgundy, "pouilly-fuisse"): CGPoint(x: 142, y: 180)
        case (.california, "anderson-valley"): CGPoint(x: 80, y: 80)
        case (.california, "santa-barbara-county"): CGPoint(x: 129, y: 160)
        default: nil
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
                        // The pin starts at the representative point. Its label extends to the right.
                        WineMapPin(name: marker.region.name, id: marker.id, drawsDot: true) {
                            open(marker.region)
                        }
                        .frame(maxWidth: proxy.size.width - point.x + 10, alignment: .leading)
                        .position(x: (point.x + proxy.size.width - 10) / 2, y: point.y)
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
