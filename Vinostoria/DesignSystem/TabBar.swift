import SwiftUI

struct TabBar: View {
    @Binding var selection: AppTab
    let onScan: () -> Void

    @ScaledMetric(relativeTo: .caption2) private var itemHeight = 54.0

    var body: some View {
        HStack(spacing: 0) {
            item(.home)
            item(.worldMap)
            tabButton("スキャン", symbol: "viewfinder", goldIcon: true, identifier: "tab.scan", action: onScan)
            item(.encyclopedia)
            item(.myPage)
        }
        .padding(4)
        .frame(maxWidth: 365)
        .glassEffect(.regular.tint(Brand.burgundy.opacity(0.5)), in: .capsule)
        .dynamicTypeSize(...DynamicTypeSize.accessibility2)
        .accessibilityElement(children: .contain)
        .accessibilityAddTraits(.isTabBar)
    }

    private func item(_ tab: AppTab) -> some View {
        let isSelected = tab == selection
        return tabButton(
            tab.title,
            symbol: tab.symbol,
            goldIcon: isSelected,
            isSelected: isSelected,
            identifier: "tab.\(tab.rawValue)"
        ) {
            selection = tab
        }
    }

    private func tabButton(
        _ title: LocalizedStringKey,
        symbol: String,
        goldIcon: Bool,
        isSelected: Bool = false,
        identifier: String,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            VStack(spacing: 3) {
                Image(systemName: symbol)
                    .font(.system(size: 21, weight: .medium))
                    .foregroundStyle(goldIcon ? Brand.gold : Brand.ivory)
                    .accessibilityHidden(true)
                Text(title)
                    .font(.caption2.weight(.medium))
                    .lineLimit(1)
                    .minimumScaleFactor(0.60)
                    .foregroundStyle(Brand.ivory)
            }
            .padding(.horizontal, 2)
            .frame(minWidth: 44, maxWidth: .infinity, minHeight: max(44, itemHeight))
            .background(Brand.ivory.opacity(isSelected ? 0.15 : 0), in: .capsule)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(title))
        .accessibilityShowsLargeContentViewer { Label(title, systemImage: symbol) }
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .accessibilityIdentifier(identifier)
    }
}
