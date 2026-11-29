import SwiftUI

enum Brand {
    static let burgundy = rgb(0x2E100B)
    static let ivory = rgb(0xF3EBD9)
    static let gold = rgb(0xC6A15B)
    static let paper = rgb(0xFCF8EF)
    static let line = rgb(0xD8CDBE)
    static let muted = rgb(0x64564D)

    static func heading(_ style: Font.TextStyle) -> Font {
        let size: CGFloat
        switch style {
        case .title: size = 28
        case .title2: size = 22
        case .title3: size = 20
        case .headline: size = 17
        case .subheadline: size = 15
        default: return .system(style, design: .serif, weight: .semibold)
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
