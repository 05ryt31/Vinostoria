import SwiftUI

struct SliderRow: View {
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.layoutDirection) private var layoutDirection

    let title: LocalizedStringKey
    let lowerLabel: LocalizedStringKey
    let upperLabel: LocalizedStringKey
    @Binding var value: Double?

    private let thumbSize: CGFloat = 22

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text(title)
                    .font(.subheadline.weight(.medium))
                    .accessibilityHidden(true)
                Spacer(minLength: 12)
                if normalizedValue == nil {
                    Text("未設定")
                        .font(.caption)
                        .foregroundStyle(Brand.mutedInk)
                        .accessibilityHidden(true)
                } else {
                    Button {
                        value = nil
                    } label: {
                        Text("クリア")
                            .font(.subheadline.weight(.semibold))
                            .frame(minWidth: 44, minHeight: 44)
                            .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(Brand.accentInk)
                    .accessibilityLabel("\(Text(title))の入力をクリア")
                }
            }
            .frame(minHeight: 44)

            GeometryReader { geometry in
                track(width: geometry.size.width, height: geometry.size.height)
                    .contentShape(.rect)
                    .gesture(
                        SpatialTapGesture().onEnded { touch in
                            setValue(at: touch.location.x, width: geometry.size.width)
                        }
                    )
                    .simultaneousGesture(
                        DragGesture(minimumDistance: 8).onChanged { drag in
                            guard abs(drag.translation.width) > abs(drag.translation.height) else { return }
                            setValue(at: drag.location.x, width: geometry.size.width)
                        }
                    )
            }
            .frame(height: 44)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text(title))
            .accessibilityValue(accessibilityReading)
            .accessibilityHint("\(Text(lowerLabel))から\(Text(upperLabel))まで")
            .accessibilityAdjustableAction(adjustAccessibilityValue)
            .accessibilitySortPriority(1)

            HStack(alignment: .firstTextBaseline) {
                Text(lowerLabel)
                Spacer(minLength: 12)
                Text(upperLabel)
                    .multilineTextAlignment(.trailing)
            }
            .font(.caption)
            .foregroundStyle(Brand.mutedInk)
            .accessibilityHidden(true)
        }
        .foregroundStyle(Brand.primaryInk)
        .opacity(isEnabled ? 1 : 0.55)
        .accessibilityElement(children: .contain)
    }

    private var normalizedValue: Double? {
        guard let value, value.isFinite else { return nil }
        return min(1, max(0, value))
    }

    private var accessibilityReading: Text {
        guard let normalizedValue else { return Text("未設定") }
        return Self.reading(value: normalizedValue, lowerLabel: lowerLabel, upperLabel: upperLabel)
    }

    static func reading(value: Double, lowerLabel: LocalizedStringKey, upperLabel: LocalizedStringKey) -> Text {
        switch Int((value * 4).rounded()) {
        case 0: Text(lowerLabel)
        case 1: Text("\(Text(lowerLabel))寄り")
        case 3: Text("\(Text(upperLabel))寄り")
        case 4: Text(upperLabel)
        default: Text("中間")
        }
    }

    private var accessibilityStep: Int? {
        normalizedValue.map { Int(($0 * 4).rounded()) }
    }

    private func adjustAccessibilityValue(_ direction: AccessibilityAdjustmentDirection) {
        guard isEnabled else { return }
        let step = accessibilityStep ?? 2
        switch direction {
        case .increment:
            value = Double(min(4, step + 1)) / 4
        case .decrement:
            value = Double(max(0, step - 1)) / 4
        @unknown default:
            break
        }
    }

    private func track(width: CGFloat, height: CGFloat) -> some View {
        let centerY = height / 2
        let inset = min(thumbSize / 2, width / 2)
        let travel = width - 2 * inset
        let isRightToLeft = layoutDirection == .rightToLeft

        return ZStack {
            Capsule()
                .fill(Brand.sliderTrack)
                .frame(width: travel, height: 6)
                .position(x: width / 2, y: centerY)

            if let normalizedValue {
                let fill = travel * normalizedValue
                let startX = isRightToLeft ? width - inset : inset
                let direction: CGFloat = isRightToLeft ? -1 : 1

                Capsule()
                    .fill(Brand.gold)
                    .frame(width: fill, height: 6)
                    .position(x: startX + direction * fill / 2, y: centerY)
                Circle()
                    .fill(Brand.ivory)
                    .frame(width: thumbSize, height: thumbSize)
                    .overlay {
                        Circle().strokeBorder(Brand.sliderTrack)
                    }
                    .shadow(color: .black.opacity(0.25), radius: 3, y: 2)
                    .position(x: startX + direction * fill, y: centerY)
            }
        }
        .frame(width: width, height: height)
    }

    private func setValue(at location: CGFloat, width: CGFloat) {
        guard isEnabled, width > thumbSize else { return }
        let progress = (location - thumbSize / 2) / (width - thumbSize)
        let directedProgress = layoutDirection == .rightToLeft ? 1 - progress : progress
        value = min(1, max(0, directedProgress))
    }
}
