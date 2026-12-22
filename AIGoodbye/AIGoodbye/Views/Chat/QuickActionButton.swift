//
//  QuickActionButton.swift
//  AIGoodbye
//
//  A row of the empty chat's quick actions. Moved out of
//  ChatView.swift unchanged.
//

import SwiftUI

// MARK: - Quick Action Button

struct QuickActionButton: View {
    let icon: String
    let title: String
    let subtitle: String
    let action: () -> Void

    /// Grows with the `.title2` icon: a fixed 40 pt column clipped the
    /// symbol at accessibility sizes.
    @ScaledMetric(relativeTo: .title2) private var iconWidth: CGFloat = 40

    var body: some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Image(systemName: icon)
                    .font(.title2)
                    .foregroundStyle(.blue)
                    .frame(width: iconWidth)
                    .accessibilityHidden(true)

                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(.primary)
                    Text(subtitle)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                Spacer()

                Image(systemName: "chevron.right")
                    .font(.caption)
                    .foregroundStyle(.tertiary)
                    .accessibilityHidden(true)
            }
            .padding()
            .background(Color(.systemGray6))
            .clipShape(RoundedRectangle(cornerRadius: 12))
        }
        .buttonStyle(.plain)
        .macHover(cornerRadius: 12)
    }
}
