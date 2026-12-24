//
//  MarkdownTableView.swift
//  AIGoodbye
//
//  A table in an answer. Small models answer every "compare these" with
//  one, and until 4.0 it was shown as its source: bars and dashes, each
//  row wrapped wherever the line ended.
//
//  A grid that scrolls sideways when it is wider than the chat, so a
//  column is never squeezed to a word a line. At the accessibility text
//  sizes a grid of any kind needs scrolling for every row: there each row
//  is a card of its own, the column's name above each value.
//

import SwiftUI

struct MarkdownTableView: View {
    let table: MarkdownText.Table
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    /// Tight at the accessibility text sizes and on a narrow screen with
    /// large text (`DS.Room`).
    @DSRoom private var room
    /// The widest a column gets before its text wraps: wide enough for a
    /// short sentence, narrow enough that two columns show on a phone.
    @ScaledMetric(relativeTo: .body) private var widestColumn: CGFloat = 220

    var body: some View {
        if room.isTight {
            stacked
        } else {
            grid
        }
    }

    // MARK: Grid

    private var grid: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            Grid(alignment: .leading, horizontalSpacing: 0, verticalSpacing: 0) {
                GridRow {
                    ForEach(Array(table.header.enumerated()), id: \.offset) { column, text in
                        cell(text, column: column, isHeader: true)
                            .gridColumnAlignment(alignment(of: column).horizontal)
                    }
                }
                ForEach(Array(table.rows.enumerated()), id: \.offset) { _, row in
                    hairline
                    GridRow {
                        ForEach(Array(row.enumerated()), id: \.offset) { column, text in
                            cell(text, column: column, isHeader: false)
                        }
                    }
                }
            }
            .background(DS.Palette.surface, in: DS.shape(DS.Radius.control))
            // VoiceOver reads a row at a time, each value with its
            // column's name: cell by cell, "4 euros" says nothing about
            // what costs 4 euros.
            .accessibilityRepresentation {
                VStack {
                    ForEach(Array(table.rows.enumerated()), id: \.offset) { _, row in
                        Text(verbatim: spoken(row))
                    }
                    if table.rows.isEmpty {
                        Text(verbatim: table.header.map(MarkdownCache.shared.plain).joined(separator: ", "))
                    }
                }
            }
        }
    }

    private var hairline: some View {
        Rectangle()
            .fill(DS.Palette.separator)
            .frame(height: 1)
            // The line is as wide as the columns make the grid; left to
            // itself it would ask for all the width there is.
            .gridCellUnsizedAxes(.horizontal)
    }

    private func cell(_ text: String, column: Int, isHeader: Bool) -> some View {
        Text(MarkdownCache.shared.attributed(for: text))
            .font(isHeader ? DS.TextRole.bodyStrong.font : DS.TextRole.body.font)
            .foregroundStyle(DS.Palette.textPrimary)
            .multilineTextAlignment(alignment(of: column).text)
            .textSelection(.enabled)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: widestColumn, alignment: Alignment(horizontal: alignment(of: column).horizontal, vertical: .center))
            .padding(.vertical, DS.Space.s)
            .padding(.horizontal, DS.Space.m)
    }

    // MARK: Stacked

    private var stacked: some View {
        VStack(alignment: .leading, spacing: DS.Space.s) {
            ForEach(Array(table.rows.enumerated()), id: \.offset) { _, row in
                VStack(alignment: .leading, spacing: DS.Space.s) {
                    ForEach(Array(row.enumerated()), id: \.offset) { column, text in
                        VStack(alignment: .leading, spacing: DS.Space.xxs) {
                            if column < table.header.count, !table.header[column].isEmpty {
                                Text(MarkdownCache.shared.attributed(for: table.header[column]))
                                    .dsText(.groupHeader)
                            }
                            Text(MarkdownCache.shared.attributed(for: text))
                                .dsText(.body)
                                .textSelection(.enabled)
                        }
                    }
                }
                .dsCard(padding: DS.Space.m)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(Text(verbatim: spoken(row)))
            }
            // A table of headings only (its rows are still being written).
            if table.rows.isEmpty {
                Text(verbatim: table.header.map(MarkdownCache.shared.plain).joined(separator: " · "))
                    .dsText(.bodyStrong)
                    .dsCard(padding: DS.Space.m)
            }
        }
    }

    // MARK: Helpers

    private func alignment(of column: Int) -> MarkdownText.Table.Alignment {
        column < table.alignments.count ? table.alignments[column] : .leading
    }

    /// "Plan: Basic, Price: 4 euros, Storage: 50 GB".
    private func spoken(_ row: [String]) -> String {
        row.enumerated().map { column, text in
            let value = MarkdownCache.shared.plain(text)
            let name = column < table.header.count ? MarkdownCache.shared.plain(table.header[column]) : ""
            return name.isEmpty ? value : name + ": " + value
        }
        .joined(separator: ", ")
    }
}

private extension MarkdownText.Table.Alignment {
    var horizontal: HorizontalAlignment {
        switch self {
        case .leading: return .leading
        case .center: return .center
        case .trailing: return .trailing
        }
    }

    var text: TextAlignment {
        switch self {
        case .leading: return .leading
        case .center: return .center
        case .trailing: return .trailing
        }
    }
}

#Preview {
    ScrollView {
        MarkdownTableView(table: MarkdownText.Table(
            header: ["Plan", "Price", "Storage"],
            alignments: [.leading, .trailing, .leading],
            rows: [["Basic", "4 euros", "50 GB"], ["Family", "10 euros", "2 TB, shared by up to six people"]]))
            .padding(DS.Space.l)
    }
}
