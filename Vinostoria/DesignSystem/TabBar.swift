import SwiftUI

struct TabBar: View {
    @Binding var selection: AppTab
    let onScan: () -> Void

    var body: some View {
        HStack(spacing: 0) {
            item(.home)
            item(.worldMap)
            scanButton
            item(.encyclopedia)
            item(.myPage)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 8)
        .frame(maxWidth: 365)
        .glassEffect(.regular.tint(Brand.burgundy.opacity(0.82)), in: .capsule)
    }

    private var scanButton: some View {
        Button(action: onScan) {
            Image(systemName: "viewfinder")
                .font(.system(size: 22, weight: .semibold))
                .foregroundStyle(Brand.burgundy)
                .frame(width: 48, height: 48)
                .background(Brand.gold, in: .circle)
                .contentShape(.circle)
        }
        .buttonStyle(.plain)
        .frame(maxWidth: .infinity)
        .accessibilityLabel("ボトルをスキャン")
        .accessibilityIdentifier("tab.scan")
    }

    private func item(_ tab: AppTab) -> some View {
        let isSelected = tab == selection

        return Button {
            selection = tab
        } label: {
            Image(systemName: tab.symbol)
                .font(.system(size: 21, weight: isSelected ? .semibold : .regular))
                .foregroundStyle(isSelected ? Brand.gold : Brand.ivory)
                .frame(minWidth: 44, minHeight: 44)
                .background {
                    if isSelected {
                        Capsule().fill(Brand.ivory.opacity(0.12))
                    }
                }
                .frame(maxWidth: .infinity, minHeight: 48)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(tab.title))
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .accessibilityIdentifier("tab.\(tab.rawValue)")
    }
}
