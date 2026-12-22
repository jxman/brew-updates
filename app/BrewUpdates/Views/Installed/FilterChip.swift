import SwiftUI

/// One status filter: a capsule with a count, filled when selected.
struct FilterChip: View {
    let title: String
    let total: Int
    let isSelected: Bool
    let tint: Color
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 4) {
                Text(title)
                Text("\(total)").monospacedDigit().foregroundStyle(isSelected ? .primary : .secondary)
            }
            .font(.callout)
            .padding(.horizontal, 9)
            .padding(.vertical, 3)
            .background(isSelected ? tint.opacity(0.22) : Color.secondary.opacity(0.1), in: Capsule())
            // Highlight "Outdated" even when not selected, so updates stand out
            .foregroundStyle(total != 0 && tint == .orange ? tint : .primary)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}
