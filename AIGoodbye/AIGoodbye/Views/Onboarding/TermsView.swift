//
//  TermsView.swift
//  AIGoodbye
//
//  First-launch welcome and terms acceptance screen, driven by LegalText.
//
//  Short on purpose. Six full cards pushed the only button two screens
//  below the fold on an iPhone, so the first thing a new user did was
//  scroll through a wall of text looking for how to start. Then it was
//  five cards of small print with their first sentences. Now it is the
//  icon, the name, one line about what the app is, and three promises a
//  new user needs before agreeing: it runs here, it needs one download,
//  and its answers can be wrong. Everything else is one tap away in the
//  full text (the same About & Legal screen Settings shows).
//
//  One of the four places that carry the icon's neon (design audit, X-02):
//  the name is the wordmark.
//

import SwiftUI

struct TermsView: View {
    @Binding var hasAcceptedTerms: Bool
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    /// Tight at the accessibility text sizes and on a narrow screen with
    /// large text (`DS.Room`).
    @DSRoom private var room
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    @ScaledMetric(relativeTo: .largeTitle) private var scaledIconSize: CGFloat = 88

    /// The icon grows with the text, but only by half: at the largest
    /// sizes the room belongs to the words.
    private var iconSide: CGFloat {
        min(scaledIconSize, 132)
    }

    /// On a phone at ordinary text sizes the agreement stays put at the
    /// bottom (the line that says what agreeing means, and the button) and
    /// the page scrolls under it. Not at accessibility sizes: pinned, the
    /// line and the button were four lines and two lines and covered the
    /// lower half of the screen, leaving room for the icon, the name and
    /// two lines of text. And not where the window is wide (an iPad, a
    /// Mac): there the page is a short column in the middle of a large
    /// screen, and a button pinned to the bottom edge sat a hand's width
    /// away from what it agrees to. Nor on a phone held on its side, where
    /// the screen is too low to give a third of it away. In all three
    /// cases it is the last thing on the page instead.
    private var pinsAgreement: Bool {
        !room.isTight
            && horizontalSizeClass == .compact
            && verticalSizeClass != .compact
    }

    var body: some View {
        NavigationStack {
            GeometryReader { proxy in
                ScrollView {
                    VStack(spacing: DS.Space.xl) {
                        header
                        promises
                        readMore
                        if !pinsAgreement {
                            agreement
                        }
                    }
                    .dsScreenMargin()
                    .padding(.vertical, DS.Space.xl)
                    .dsReadableWidth()
                    // In the middle of a tall screen (an iPad, a large
                    // phone) rather than under its top edge with half the
                    // page empty below; from the top where it has to scroll.
                    .frame(minHeight: proxy.size.height)
                }
                .scrollBounceBehavior(.basedOnSize)
            }
            .background(DS.Palette.background)
            .safeAreaInset(edge: .bottom, spacing: 0) {
                if pinsAgreement {
                    agreement
                        .dsScreenMargin()
                        .padding(.top, DS.Space.m)
                        .padding(.bottom, DS.Space.s)
                        .dsReadableWidth()
                        // Opaque: the page's text scrolls under it and
                        // must not show through the line of small print.
                        .background(DS.Palette.background)
                }
            }
            // Only this first screen is bare; the pushed full text keeps its
            // bar and Back button.
            .toolbar(.hidden, for: .navigationBar)
        }
    }

    // MARK: - Header

    private var header: some View {
        VStack(spacing: DS.Space.m) {
            // The app's icon as an icon: rounded and lifted off the page.
            // The artwork is neon on black, and as a bare black square on
            // a white page it looked like a missing picture.
            Image("Logo")
                .resizable()
                .scaledToFit()
                .frame(width: iconSide, height: iconSide)
                .clipShape(DS.shape(iconSide * 0.25))
                .dsElevation(.raised)
                .accessibilityHidden(true)
                .padding(.bottom, DS.Space.xs)

            DSWordmark(.display)

            Text(LegalText.tagline)
                .dsText(.detail)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }

    // MARK: - Promises

    private var promises: some View {
        VStack(alignment: .leading, spacing: DS.Space.l) {
            ForEach(LegalText.promises.indices, id: \.self) { index in
                promiseRow(LegalText.promises[index])
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func promiseRow(_ promise: (title: String, body: String, icon: String)) -> some View {
        HStack(alignment: .top, spacing: DS.Space.m) {
            DSIconTile(promise.icon, size: DS.Size.featureTile)

            VStack(alignment: .leading, spacing: DS.Space.xxs) {
                Text(promise.title)
                    .dsText(.sectionTitle)
                    .fixedSize(horizontal: false, vertical: true)

                Text(promise.body)
                    .dsText(.detail)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .accessibilityElement(children: .combine)
    }

    // MARK: - Read more

    private var readMore: some View {
        NavigationLink {
            AboutView()
        } label: {
            HStack(spacing: DS.Space.xs) {
                Text("Read More")
                Image(systemName: "chevron.forward")
                    .font(.footnote.weight(DS.Symbol.accessory))
                    .accessibilityHidden(true)
            }
        }
        .buttonStyle(.dsQuiet)
        .accessibilityHint(Text("Opens the full text"))
    }

    // MARK: - Agreeing

    /// What agreeing means, directly above the button that does it, so
    /// the two are read together.
    private var agreement: some View {
        VStack(spacing: DS.Space.m) {
            Text("By continuing you agree to use AiGoodbye at your own discretion.")
                .dsText(.support)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)

            Button {
                hasAcceptedTerms = true
            } label: {
                Text("Agree and Continue")
            }
            .buttonStyle(.dsPrimary)
            .accessibilityLabel("Agree and Continue")
            .accessibilityHint("Accepts the terms and opens the app")
        }
    }
}

#Preview {
    TermsView(hasAcceptedTerms: .constant(false))
}
