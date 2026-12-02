import SwiftUI

enum Brand {
    static let burgundy = rgb(0x2E100B)
    static let ivory = rgb(0xF3EBD9)
    static let gold = rgb(0xC6A15B)
    static let achievementSurface = rgb(0x381A14)
    static let canvas = Color(.canvas)
    static let cardSurface = Color(.cardSurface)
    static let storySurface = Color(.storySurface)
    static let primaryInk = Color(.primaryInk)
    static let mutedInk = Color(.mutedInk)
    static let rule = Color(.rule)
    static let sliderTrack = Color(.sliderTrack)
    static let accentInk = Color(.accentInk)

    static func heading(_ style: Font.TextStyle) -> Font {
        let size: CGFloat
        switch style {
        case .largeTitle: size = 34
        case .title: size = 28
        case .title2: size = 22
        case .title3: size = 20
        case .headline, .body: size = 17
        case .callout: size = 16
        case .subheadline: size = 15
        case .footnote: size = 13
        case .caption: size = 12
        case .caption2: size = 11
        default: size = 17
        }
        return .custom("HiraMinProN-W6", size: size, relativeTo: style)
    }

    private static func rgb(_ value: UInt32) -> Color {
        Color(
            red: Double((value >> 16) & 0xFF) / 255,
            green: Double((value >> 8) & 0xFF) / 255,
            blue: Double(value & 0xFF) / 255
        )
    }
}

extension View {
    func paperCard(cornerRadius: CGFloat = 12) -> some View {
        foregroundStyle(Brand.primaryInk)
            .background(Brand.ivory, in: .rect(cornerRadius: cornerRadius))
            .environment(\.colorScheme, .light)
    }
}
