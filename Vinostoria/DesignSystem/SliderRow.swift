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
            HStack(alignment: .firstTextBaseline) {
                Text(title)
                    .font(.subheadline.weight(.medium))
                Spacer(minLength: 12)
                Text(normalizedValue == nil ? "未設定" : "入力済み")
                    .font(.caption)
            }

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

            HStack(alignment: .firstTextBaseline) {
                Text(lowerLabel)
                Spacer(minLength: 12)
                Text(upperLabel)
                    .multilineTextAlignment(.trailing)
            }
            .font(.caption)
        }
        .foregroundStyle(Brand.ivory)
        .opacity(isEnabled ? 1 : 0.55)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(title))
        .accessibilityValue(accessibilityReading)
        .accessibilityHint("\(Text(lowerLabel))から\(Text(upperLabel))まで")
        .accessibilityAdjustableAction { direction in
            guard isEnabled else { return }
            let startingValue = normalizedValue ?? 0.5
            switch direction {
            case .increment:
                value = min(1, startingValue + 0.1)
            case .decrement:
                value = max(0, startingValue - 0.1)
            @unknown default:
                break
            }
        }
    }

    private var normalizedValue: Double? {
        guard let value, value.isFinite else { return nil }
        return min(1, max(0, value))
    }

    private var accessibilityReading: Text {
        if let normalizedValue {
            Text(normalizedValue, format: .percent.precision(.fractionLength(0)))
        } else {
            Text("未設定")
        }
    }

    private func track(width: CGFloat, height: CGFloat) -> some View {
        let centerY = height / 2
        let inset = min(thumbSize / 2, width / 2)
        let travel = width - 2 * inset
        let isRightToLeft = layoutDirection == .rightToLeft

        return ZStack {
            Capsule()
                .fill(Brand.ivory.opacity(0.42))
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
