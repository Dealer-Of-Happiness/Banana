//
//  ComposerPanel.swift
//  AIGoodbye
//
//  The panel a message is written in: one piece of Liquid Glass with the
//  text field between a leading control and a trailing one, and room
//  above the field for what the message carries (attachments, a chip).
//
//  Until 4.0 the chat's composer was a row on a `.bar` background under a
//  divider, with a grey capsule for the field and three filled discs: the
//  look of iOS 15 under the glass bars of iOS 26. The camera screens and
//  "Ask your recordings" each had a composer of their own. This is the
//  one panel for all of them; it only lays out, the controls are the
//  caller's.
//
//      ComposerPanel {
//          TextField("Message...", text: $text, axis: .vertical)
//      } trailing: {
//          Button { send() } label: { Image(systemName: "arrow.up") }
//              .buttonStyle(.dsIcon(.filled))
//              .accessibilityLabel(Text("Send message"))
//      }
//
//  Put it at the bottom of the screen with `.safeAreaBar(edge: .bottom)`,
//  inside `.dsScreenMargin()` and `.dsReadableWidth(DS.Size.chatWidth)`,
//  so the content scrolls under the glass.
//

import SwiftUI

struct ComposerPanel<Accessory: View, Leading: View, Field: View, Trailing: View>: View {
    @ViewBuilder var accessory: () -> Accessory
    @ViewBuilder var leading: () -> Leading
    @ViewBuilder var field: () -> Field
    @ViewBuilder var trailing: () -> Trailing
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    /// - Parameters:
    ///   - accessory: above the field, inside the glass: attachments, a
    ///     chip that says what Send will do.
    ///   - leading: the control before the field (the chat's tools menu).
    ///   - field: the text field. The panel is its background; give it
    ///     none of its own.
    ///   - trailing: the one control after the field: Send, Stop, voice.
    init(
        @ViewBuilder accessory: @escaping () -> Accessory,
        @ViewBuilder leading: @escaping () -> Leading,
        @ViewBuilder field: @escaping () -> Field,
        @ViewBuilder trailing: @escaping () -> Trailing
    ) {
        self.accessory = accessory
        self.leading = leading
        self.field = field
        self.trailing = trailing
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            accessory()
            if dynamicTypeSize.isAccessibilitySize {
                // At the largest text sizes the field has a line to
                // itself: beside two buttons it had room for "Messa...".
                VStack(alignment: .leading, spacing: 0) {
                    paddedField
                    HStack(spacing: DS.Space.s) {
                        leading()
                        Spacer(minLength: 0)
                        trailing()
                    }
                }
            } else {
                // Bottom-aligned: with several lines of text the buttons
                // stay on the last line, as in Messages.
                HStack(alignment: .bottom, spacing: 0) {
                    leading()
                    paddedField
                    trailing()
                }
            }
        }
        .padding(DS.Space.xs)
        .dsGlass(in: DS.shape(DS.Radius.panel))
    }

    /// The field at the height of the buttons beside it, so that one
    /// line of text sits on their centre line.
    private var paddedField: some View {
        field()
            .padding(.horizontal, DS.Space.s)
            .padding(.vertical, DS.Space.s)
            .frame(maxWidth: .infinity, minHeight: DS.Size.touchTarget, alignment: .leading)
    }
}

extension ComposerPanel where Accessory == EmptyView {
    init(
        @ViewBuilder leading: @escaping () -> Leading,
        @ViewBuilder field: @escaping () -> Field,
        @ViewBuilder trailing: @escaping () -> Trailing
    ) {
        self.init(accessory: { EmptyView() }, leading: leading, field: field, trailing: trailing)
    }
}

extension ComposerPanel where Accessory == EmptyView, Leading == EmptyView {
    init(
        @ViewBuilder field: @escaping () -> Field,
        @ViewBuilder trailing: @escaping () -> Trailing
    ) {
        self.init(accessory: { EmptyView() }, leading: { EmptyView() }, field: field, trailing: trailing)
    }
}

#Preview("Composer panel") {
    VStack(spacing: DS.Space.l) {
        ComposerPanel {
            DSIconGlyph("plus")
        } field: {
            TextField(text: .constant(""), axis: .vertical) { Text(verbatim: "Message...") }
        } trailing: {
            Button { } label: { Image(systemName: "waveform") }
                .buttonStyle(.dsIcon(.soft))
        }
        ComposerPanel {
            TextField(
                text: .constant("A longer message that runs over two lines, to see where the button sits."),
                axis: .vertical
            ) { Text(verbatim: "Ask about a recording...") }
        } trailing: {
            Button { } label: { Image(systemName: "arrow.up") }
                .buttonStyle(.dsIcon(.filled))
        }
    }
    .dsScreenMargin()
    .frame(maxHeight: .infinity)
    .background(DS.Palette.background)
}
