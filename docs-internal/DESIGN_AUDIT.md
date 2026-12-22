# AiGoodbye 4.0 design audit

Branch `feat/design-system`, on top of `release/3.0` at `1ba516d`. Written for the four engineers who polish the app screen by screen in the next wave. Read `DESIGN_GUIDE.md` first for the rules and your work package; this document is the list of what to change and why.

## How this was done

- The app was built from `release/3.0` and photographed on the iPhone 17 simulator (iOS 27.0).
- **Light mode, complete:** about 120 pictures by a new UI test tour, `AIGoodbyeUITests/AIGoodbyeDesignTour.swift`: first run, empty states, chat, composer, side menu, projects, search, Settings and its screens, voice, translate, recorder, recordings, camera screens, model picker, phone landscape.
- **Dark mode, the largest Dynamic Type size (AX5), German:** fourteen screens each, by `docs-internal/tools/design-quickshots.sh`, which opens a screen by launch arguments and photographs it without a UI test: first run, setup, four chats, the empty chat, the side menu, the model picker, voice, a recording, translate, the recorder, Describe Surroundings. **Japanese:** four (first run, setup, two chats).
- **Not photographed in dark, AX5, German, Japanese or on the iPad:** everything that needs a tap to reach: Settings and its screens, search, a project, menus, composer states. The Mac was shared with five other builds while this was made, and under that load the UI test runner stalled and the Simulator stopped launching apps; the full tour ran once, in light, before that. The tour and the commands are ready (guide, section 7), and the first task of each package is to run its area in those looks. Items that rest on code instead of a picture say "from code".
- **iPad Pro 13-inch, portrait, light:** the same fourteen screens (`ipad-*.png`). iPad landscape and Split View widths were not photographed.
- Pictures are in `/tmp/aig/design/before/`, named `<run>-<area>-<nn>-<what>.png` (`light-chat-02-text-end.png`, `dark-menu-01.png`, `axxxl-models-01-picker.png`, `de-...`, `ja-...`). Re-run after your changes into `/tmp/aig/design/after/` and compare.
- What the Simulator cannot produce (an answer with a table, the component gallery, the converted reference screen with documents) is drawn by `AIGoodbyeTests/DesignSystemSnapshotTests.swift` into the same folder (`chat-markdown-table-light.png`, `ds-gallery-light.png`, `reference-library-light.png`).
- Every picture was looked at. Colours were measured (WCAG 2.1 relative luminance), not judged by eye; the measurements are repeated as tests in `DesignSystemContrastTests`.
- Never on screen in the Simulator, judged from code: the summary marker of a long chat (`SummaryMarker`), the storage-error banner, the app lock screen, a recording with audio (the player), Live Camera and Describe Surroundings with a camera, a picture answer (no vision model).

## How to read an item

`ID (severity)`, the picture, the file and view, the problem, then **Fix**. IDs are stable: `X` applies to every package, `A` chat, `B` side menu, projects, search, onboarding, `C` Settings, `D` voice, translate, recorder, camera, models. Severity:

- **Critical**: unreadable, unreachable or broken for some users (contrast under 3:1 for text, a control that cannot be found, raw markup on screen).
- **High**: seen in every session and makes the app look unfinished or harder to use.
- **Medium**: inconsistent or clumsy; noticed by a careful eye.
- **Low**: polish.

Tokens and components named in a fix (`DS.Palette.accent`, `DSBanner`, `.buttonStyle(.dsPrimary)`) are in `AIGoodbye/Views/Common/DesignSystem*.swift`.

---

## 1. The verdict in one page

The app works, is careful about accessibility in many small places (44 pt targets, VoiceOver labels, Dynamic Type in most rows) and has good words. What it lacks is a system. Each screen was built when its feature was, with whatever its author reached for, and the result is an app that looks assembled:

- **No identity.** The icon is neon "Ai goodbye" on black: violet, pink, blue. The interface is system blue with a grey bubble. The only brand moments are a blue-to-purple gradient on the word "AiGoodbye" in the side menu and on a gear. A screenshot of the chat could be any of fifty chat apps.
- **Three blues.** `Color.blue` (60 uses) for icons and fills, the `AccentColor` asset (periwinkle `#617AFC`) wherever SwiftUI tints by itself (prominent buttons, toggles' neighbours, links), and `Color.tintedBlue` for text on tints. All three are on the first-run screen at once.
- **Text too small and too pale.** 67 uses of `.caption` and 22 of `.caption2` for sentences people have to read; 165 uses of the system secondary colour, which is 3.4:1 on white; tinted buttons turn "secondary" text into a pale blue that measures under 2:1.
- **Every screen invents its components.** Five empty states, four ways to close a sheet, seven corner radii, thirty paddings, three composers, two "Start recording" buttons, four model lists, two styles of action row (accent in Projects, primary in Recordings).
- **The hierarchy is often upside down.** In onboarding the Done checkmark is the heaviest control and the Download button a pale tint. In Settings, Help is the second section and the model is a row without an icon. In the side menu the chats, which are the point of it, get a third of the height.
- **It fights the system in places.** iOS 26 and 27 draw bars and menus in Liquid Glass. Under those sits a flat composer on a `.bar` background with a divider, a hand-made "glass" Settings card, and a top bar through which a blue message bubble shows as a blurred slab.
- **Too many doors.** Models can be chosen in four places with four list designs. Feedback is in the side menu and in Settings. Deleting data is in Settings twice. Recordings, Search and New Project sit in one block of buttons with New Chat.

The fix is not a redesign. It is one accent taken from the icon, one type scale with a floor, one set of components, the system's own chrome where the system has one, and a regrouping of three lists (Settings, side menu, tools menu). The design system in `Views/Common/DesignSystem*.swift` is that set; `KnowledgeLibraryView` is converted as the example.

### The ten changes that most improve how the app feels

1. **One accent, from the icon.** Replace the three blues with `DS.Palette.accent` (the icon's violet, AA as text and under white text), and keep the neon gradient for four signature places: the wordmark, the hero of the empty chat, the voice ring, the first-run screen. (X-01, X-02, B-01, A-12, D-01)
2. **A floating glass composer.** One capsule of Liquid Glass with the field, the plus and Send inside, bottom-aligned, attachments as chips in it; no bar, no divider, no three blue discs. With it goes the blue slab under the top bar. (A-01 to A-06)
3. **Answers you can read.** No grey slab around the assistant's text, proper Markdown (tables, hanging indents, headings, quotes), timestamps only where they help. (A-07 to A-11)
4. **New Chat in the chat's toolbar.** The most frequent action is two taps away today. Model and persona move into the title menu, each showing its current value. (A-13, A-14)
5. **A side menu that is a list.** Search field and New Chat at the top, projects and date-grouped chats scrolling, one compact footer row for Recordings and Settings. Chats go from 35% of the height to 70%. (B-02 to B-07)
6. **Settings in five groups.** Eleven sections and four and a half screens become five groups on a screen and a half, every row with an icon tile, "Advanced" for creativity and context, one Models screen. (C-01 to C-08, D-20)
7. **One way to leave a sheet.** A close button for sheets that only show; Cancel and a confirm button for sheets that edit. Never a filled checkmark that means "close". (X-06)
8. **The primary action looks primary.** One filled button per screen; everything else secondary or quiet. Onboarding, consent, recorder and empty states all get it wrong in different ways today. (X-05, B-20, B-22, D-10)
9. **Voice mode as the brand moment.** The ring in the icon's neon, an idle state that says "tap to talk" (not a crossed-out microphone), one large control at the bottom. (D-01 to D-05)
10. **Nothing unreadable.** No sentence below footnote size, AA contrast for every text colour in both appearances, no accent-tinted captions, folder, warning and success colours that can be seen on white. (X-03, X-04, B-12, A-16)

---

## 2. Across the whole app (X)

Each of these is in every package. Apply it in your own files; the checklist in `DESIGN_GUIDE.md` repeats them.

**X-01 (High) · Three blues, none of them the app's.** `light-first-01-terms.png` (icon tiles in system blue, button in periwinkle, link in a third blue), `light-first-10-download-consent.png`, `light-empty-02-menu.png`. `Color.blue` and `.foregroundStyle(.blue)` are written out about 60 times across `Views/`; `Assets.xcassets/AccentColor` is `#617AFC`; `ReadableTint.swift` adds `tintedBlue`.
**Fix:** the integrator sets the root tint once (`.tint(DS.Palette.accent)` in `AIGoodbyeApp`, and the `AccentColor` asset to the same values: light `#5B43E6`, dark `#B8ACFF`). In your files replace every `.blue`, `Color.blue`, `Color.accentColor`, `Color.tintedBlue` by the token that says what it is for: `DS.Palette.accent` (text, symbols, selection), `DS.Palette.accentFill` with `DS.Palette.onFill` (solid backgrounds under white text), `DS.Palette.accentSoft` (tinted backgrounds). `Color.blue.opacity(0.1...0.3)` becomes `DS.Palette.accentSoft`. After your package no file of yours contains `.blue`. (The hue itself is the owner's call: the palette proposes the icon's violet. Should the owner keep blue, only the hex values of `accent`, `accentFill` and `accentSoft` in `DesignSystem+Palette.swift` change, to a blue that passes the same tests, for example light `#2452D6`, dark `#9DB8FF`; no screen changes.)

**X-02 (High) · The interface carries nothing of the icon.** All screens.
**Fix:** `DS.Palette.brandGradient` and `DSWordmark` in exactly these places, and nowhere else: the side menu's header (B-01), the hero symbol of the empty chat and of every `DSEmptyState` (already built in), the voice ring (D-01), the first-run header (B-19). Do not put the gradient on buttons, body text or icons in rows; a signature works because it is rare.

**X-03 (Critical) · Text colours that fail contrast.** Measured on white, in light mode: system secondary label 3.4:1 (165 uses, most of them on captions; on `systemGray6` it is 3.0:1); `.tertiary` used for message timestamps and chevrons, about 2.2:1; white on `Color.blue` 4.0:1 (the user's bubble, every send button); white on the periwinkle accent 3.7:1 (every prominent button: `light-first-01-terms.png`, `light-first-10-download-consent.png`); `.orange` warning symbols 2.2:1; `.green` 2.2:1; `.yellow` folder symbols 1.5:1 (`light-menu-01.png`); `.red` text 3.6:1. In dark mode: white on the accent's dark value (`#7A94FF`) 2.8:1 (`dark-first-01-terms.png`, visibly washed out), white on the dark system blue 3.7:1 (`dark-chat-01-text-top.png`). Inside a tinted `Button`, `.foregroundStyle(.secondary)` resolves to a pale tint: the chat snippets in a project (`light-project-02.png`) and "Not now" under a memory suggestion (`light-chat-11-memory-suggestion.png`) are under 2:1.
**Fix:** text that has to be read uses `DS.Palette.textPrimary` or `DS.Palette.textSecondary` (5.9:1 on white, checked on every surface in both appearances), set explicitly so a button's tint cannot repaint it. `.tertiary` and `DS.Palette.textPlaceholder` only for chevrons, placeholders and disabled controls. Status colours from the palette: `danger`, `warning`, `success`, `project`. The quickest way is `.dsText(.detail)` and friends, which set font and colour together.

**X-04 (High) · Sentences in caption type.** `light-settings-07-model-picker.png` (six lines of caption per model), `light-search-02-results.png` (the result's text in caption), `light-chat-11-memory-suggestion.png`, the download chip, footers. `.caption` is 12 pt and `.caption2` 11 pt at the default size.
**Fix:** the type roles in `DS.TextRole`. A sentence is never smaller than `.support` (footnote, 13 pt). `.meta` (caption) is for a timestamp, a count, a file size. `.badge` (caption 2) is for the text inside `DSBadge` and nothing else. Second lines of rows are `.detail` (subheadline). Replace every `.font(.caption)` on a sentence in your files; replace every `.font(.system(size:))` (17 places, none of which scales with Dynamic Type) by a text style or by `@ScaledMetric`.

**X-05 (High) · Buttons are improvised.** 40 uses of `.buttonStyle(.plain)` around hand-built backgrounds, three `.borderedProminent`, tinted rectangles with radii 10, 12 and 14, bare text links for "Not now". The most important button of a screen is often the palest: `light-first-05-setup-suggestion.png` (Download is a soft tint, the Done checkmark above it is solid), `light-recorder-01-ready.png` (Start recording is a soft tint here and solid in `light-empty-04-recordings.png`).
**Fix:** `.buttonStyle(.dsPrimary)` for the one main action of a screen, `.dsSecondary` beside it, `.dsDestructive` (solid) for the button that deletes and `.dsDestructive(solid: false)` for the one that leads to a confirmation, `.dsQuiet` for "Not now", `.dsIcon(...)` for round symbol buttons. `.compact` size inside rows and banners. Rows of a `Form` stay system rows.

**X-06 (High) · Four ways to close a sheet.** A filled accent checkmark at the trailing edge (Settings `light-settings-01.png`, Setup `light-first-03-setup.png`, model picker `light-settings-07-model-picker.png`); a plain checkmark at the leading edge (Search `light-search-01-start.png`, Recordings `light-recordings-01-list.png`, a project `light-project-02.png`); the word Done in a capsule (context meter `light-chat-07-context-meter.png`, memories used); an X at the leading edge (Move to Project `light-menu-04-move-to-project.png`, voice, translate, recorder). A checkmark says "confirm"; on Search and Recordings nothing is confirmed.
**Fix:** two patterns only. A sheet that shows or navigates (Settings, Search, Recordings, a project, the model picker, context meter, memories used, voice, translate, recorder): `.toolbar { DSCloseToolbarItem { dismiss() } }`, the system's close button at the leading edge, nothing at the trailing edge unless it is an action of the screen. A sheet that edits one thing (`TextEntrySheet`, persona editor, memory note editor, instructions, backup, add model): `DSCloseToolbarItem` to cancel and `DSConfirmToolbarItem("Save", isEnabled:)` to commit. Both items carry a symbol, so they survive the vertical bar of an iPhone Duo.

**X-07 (Medium) · Five empty states.** Search (`light-search-01-start.png`: symbol, bold title, title-3 message), Recordings (`light-empty-04-recordings.png`: grey symbol, headline, subheadline, red button), Memory (`light-empty-05-memory.png`: bold text in a card with example rows), Knowledge Library (`reference-library-before.png`: "No documents yet." alone in a section), projects and chats in the side menu (a paragraph, a line), Ask your recordings, Translate.
**Fix:** `DSEmptyState(systemImage:title:message:actionTitle:action:)` everywhere something is empty. Search's "no results" stays the system's `ContentUnavailableView.search`, which `DSEmptyState` matches in scale.

**X-08 (Medium) · Banners, chips and notices each have their own look.** Error banner (orange 12%, radius 12, `ChatView.errorBanner`), memory notice (blue 10%, radius 10), storage error (red 10%, radius 10), needs-setup chip (blue 10%, full width, square), download chip (systemGray6 bar), paused chip, "Waiting for Wi-Fi" lines, the small-model warning in the empty chat, `MemoryNoticeBar`.
**Fix:** `DSBanner(.info / .success / .warning / .error, ...)` for messages, `DSProgressRow` for a download, `DSLoadingRow` for a spinner with text, `DSChip` for a label. One radius, one padding, one dismiss button.

**X-09 (Medium) · Radii and spacing are free-hand.** Radii 8, 10, 12, 14, 16, 18, 20; paddings 2, 3, 4, 6, 8, 10, 12, 14, 16, 18, 20, 24, 28, 32, 40. Next to the system's form sections (26 pt corners on iOS 26) a 12 pt card looks like it comes from another app.
**Fix:** `DS.Radius` (8 small, 12 control, 20 card, 26 panel) through `DS.shape(_:)`, always continuous; `DS.Space` (2, 4, 8, 12, 16, 24, 32, 48). No literal number in `.padding`, `spacing:` or `cornerRadius:` in your files. Cards: `.dsCard()`.

**X-10 (Medium) · Animation ignores Reduce Motion in most places.** `accessibilityReduceMotion` is read in 6 files; there are 11 bare `withAnimation { }` calls, and the drawer's spring (`AppState.toggleSideMenu`, `MainView`) and the model picker's expand always animate.
**Fix:** `@Environment(\.dsAnimate) private var animate` and `animate(.standard) { ... }` instead of `withAnimation`; `.dsAnimation(.quick, value:)` instead of `.animation`; `DS.Transition.rise(reduceMotion:)` for things that slide in; `.dsRepeatingAnimation(value:)` for loops. Four curves: quick 0.15 s, standard 0.25 s, spatial (spring), ambient 0.6 s.

**X-11 (Medium) · Symbols: mixed weights, sizes and meanings.** Row icons are outline symbols in the accent at whatever width the glyph has (theatre masks next to a globe in `light-settings-01.png`); half the rows of Settings have none. `cpu` means "choose model", `gauge.with.needle` means "context", two arrows in a loop mean "keep listening", `mic.slash` means "tap to talk".
**Fix:** rows of Settings-like lists use `DSSettingsRow`, which puts the symbol on a 30 pt tinted tile so every row has the same leading edge. Weights from `DS.Symbol`. The four symbols above are replaced in A-13, A-15, D-04, D-02.

**X-12 (Medium) · Capitalisation and terms drift.** Title case and sentence case mix inside one list: "Manage Storage", "Knowledge Library", "Privacy Center", "Haptic Feedback", "New Chat in This Project", "Preview What the AI Reads" beside "Your data", "Answer sounds", "Listening sounds", "Speaking rate", "Context length", "iCloud sync", "Project memory". "Chat" and "conversation" name the same thing: New Chat, Recent Chats, Rename Chat, Clear Chat, but "Delete Conversation?", "Clear All Conversations", "Copy Conversation", "Start a Conversation", "Conversations menu". "Not now" and "Not Now" both exist.
**Fix:** English source strings: title case for screen titles, buttons, menu items and row titles; sentence case for descriptions, footers and messages. The thing is a "chat" everywhere; "conversation" stays only for Voice Conversation, which is one. Because the English text is the key of every translation, do not rename a string in code: list `"old" -> "new"` in `l10n-pending/<branch>.renames.json` and the merge step moves the translations. The full list is in section 8.

**X-13 (Low) · Readable width is set by hand.** `.frame(maxWidth: 600)`, `640`, `760`, each followed by `.frame(maxWidth: .infinity)`, in a dozen places.
**Fix:** `.dsReadableWidth()` (640) and `.dsReadableWidth(DS.Size.chatWidth)` (760).
---

## 3. Chat, composer and messages (package A)

Files: `Views/Chat/ChatView.swift`, `MessageBubble.swift`, `MarkdownText.swift`, `ChatMemoryViews.swift`, `QuickActionButton.swift`, `SelectableTextSheet.swift`, `ComposerAttachmentStrip.swift` (new on `feat/chat-ui`), `Views/Projects/ProjectChatChip.swift`.

### The composer

**A-01 (High) · The composer is a flat bar under glass bars.** `light-chat-01-text-top.png`, `light-first-09-chat-needs-setup.png`. `ChatView.inputArea`: a `Divider`, then a row on `.background(.bar)`, about 95 pt tall with the home indicator, with a blue `plus.circle.fill`, a grey capsule field and a blue `waveform.circle.fill`. The navigation bar above it is Liquid Glass (floating round buttons); the composer is the iOS 15 look.
**Fix:** one floating panel. `HStack(alignment: .bottom, spacing: DS.Space.s) { toolsMenu; TextField; trailingButton }` with `.padding(DS.Space.xs)`, then `.dsGlass(in: DS.shape(DS.Radius.panel))`, `.dsScreenMargin()`, `.padding(.bottom, DS.Space.s)`, `.dsReadableWidth(DS.Size.chatWidth)`. Attach it to the transcript with `.safeAreaBar(edge: .bottom)` (iOS 26; falls back to `.safeAreaInset(edge: .bottom)` if the scroll edge under it looks wrong) so messages scroll under the glass. Remove the `Divider` and `.background(.bar)`. The field loses its own grey capsule: the glass is the field. Buttons: tools `Image(systemName: "plus")` with `.buttonStyle(.dsIcon)`; Send `arrow.up` with `.dsIcon(.filled)`; Stop `stop.fill` with `.dsIcon(.danger)`; voice `waveform` with `.dsIcon(.soft)`. Keep every accessibility label, hint and keyboard shortcut that is there now.

**A-02 (Medium) · With several lines the buttons float in the middle.** `light-composer-03-long-text.png`: plus and Send are centred on a five-line field. Messages and every other composer keep them on the last line.
**Fix:** `HStack(alignment: .bottom)` as in A-01.

**A-03 (Medium) · A third blue disc with no words.** `light-composer-05-lookup-off.png`, `light-composer-06-lookup-on.png`. With the online lookup switched on in the Privacy Center, a globe sits between plus and the field; on, it is a filled blue disc. Nothing on screen says what it does or that it applies to the next message only.
**Fix:** move the switch into the tools menu as a `Toggle("Look Up Online", systemImage: "globe", isOn: $viewModel.lookUpNextMessage)` in its own section (see section 7). While it is on, show `DSChip("Look up online", systemImage: "globe", tint: .accent)` with a small dismiss inside the composer above the field, and change the placeholder to "Ask, and look it up online...". The composer row is then plus, field, one trailing button, always.

**A-04 (Medium) · A waiting attachment is a grey band with a blue-framed tile.** `light-composer-07-document.png`. `ChatView.attachmentPreview` and `documentPreview`: a `systemGray6` band across the screen, a 60 pt tile with a 2 pt blue stroke, two lines of text, a grey `xmark.circle.fill`. It covers the rows of the empty chat behind it.
**Fix:** attachments live inside the composer panel, above the field: a horizontal row of cards of `DS.Radius.control`, each a 44 pt thumbnail or `DSIconTile(documentSymbol(for:))`, the name in `.detail` on one line, and a `.dsIcon` remove button with its existing label. No stroke, no band. `feat/chat-ui` is adding several attachments per message (`ComposerAttachmentStrip.swift`); build this as that strip's look instead of a second one.

**A-05 (High) · A blue slab under the top bar.** `light-chat-02-text-end.png`, `dark-chat-02-text-end.png`, `light-composer-02-typed.png` to `-06`, every scrolled chat. The user's bubble, scrolled under the glass navigation bar, shows through as a bright blurred rectangle behind the title and the toolbar buttons. `.scrollEdgeEffectStyle(.hard, for: .top)` in `messagesScrollView` was added so that nothing readable sits under the title; on iOS 27 it dims but does not hide a saturated bubble, and at the largest text size the answer's words are still legible behind the title and the clock (`axxxl-chat-02-text-end.png`), which is the very thing it was added against. It is the most visible defect in the app.
**Fix:** keep the intent, change the means. First try `.toolbarBackgroundVisibility(.visible, for: .navigationBar)` with `.toolbarBackground(DS.Palette.background, for: .navigationBar)` on the chat and drop the hard edge style; if the bar then looks heavier than the system's, go back to the default soft edge and check the original complaint (text readable through the bar at large type on a small phone) with the AX5 run. Either way the result is judged on `light-chat-02-text-end.png` and `axxxl-chat-02-text-end.png`: no coloured shape behind the title. The same modifier is on `emptyStateView` (`light-empty-01-chat-2.png`, the hero glyph as a purple smudge behind the title).

**A-06 (Medium) · Five different status strips above the composer.** `light-first-09-chat-needs-setup.png` (pale blue bar, caption text), `light-chat-16-download-chip.png`, `light-chat-17-download-paused.png`. `ChatView.engineStatusChip`, `pausedDownloadChip`, the "Reading the text..." row, the Wi-Fi and stalled lines: each a full-width band in its own colour with caption text.
**Fix:** one slot directly above the composer panel, same margins and width as it, holding one of: `DSBanner(.info, message:, actionTitle: "Set Up", action:)` for needs-setup; `DSProgressRow(title:, detail:, progress:) { pause button with .dsIcon(.soft) }` inside `.dsCard()` for a download, with the Wi-Fi or stalled text as its `detail` in `DS.Palette.warning`; the same card with a Resume button when paused; `DSLoadingRow` in a card for preparing and for reading text. Keep `downloadAccessibilityLabel` and the `.updatesFrequently` trait.

### Messages

**A-07 (High) · The assistant's answer is a grey slab.** `light-chat-01-text-top.png`, `light-chat-03-document.png`. `MessageBubble`: `systemGray5`, radius 16, 60 pt kept free at the right. A long structured answer becomes a tall grey block with a narrow column; code and tables (A-08) need the width.
**Fix:** the assistant's text sits directly on the page at the transcript's full width (inside the 760 pt column), no background, no trailing spacer. The user's message keeps its bubble (A-11), which is then the only filled shape in the transcript and makes the turn structure obvious. `StreamingBubble` and `TypingIndicator` follow. Under the last answer a quiet action row replaces the hidden long-press as the only way to find them: Copy and Regenerate as `.dsIcon` buttons with labels, the "Used n memories" chip (A-20) at the leading edge. Long-press menu and VoiceOver actions stay.

**A-08 (Critical) · Tables are shown as raw markup.** `chat-markdown-table-light.png`. `MarkdownText` has no table block: `| Plan | Price |` and `|------|` are printed and wrapped mid-row. Small models answer comparison questions with tables constantly.
**Fix:** a `.table` block in `MarkdownCache`'s parser (header row, alignment row, body rows) drawn as a `Grid` inside a horizontal `ScrollView`: header cells `.bodyStrong`, cells `.body`, `DS.Space.s` vertical and `DS.Space.m` horizontal padding, a `DS.Palette.separator` hairline under the header and between rows, the whole on `DS.Palette.surface` with `DS.Radius.control`. Each cell is selectable text; VoiceOver reads a row as "Plan: Basic, Price: 4 euros, ...". At accessibility sizes switch to a stacked layout (one card per row, header as label).

**A-09 (High) · Lists, headings and quotes are barely typeset.** `light-chat-01-text-top.png`, `chat-markdown-table-light.png`, `light-recordings-02-detail.png`. A wrapped list item continues under its bullet (no hanging indent), numbered lists the same; a heading is body bold with no space above; a block quote shows a literal `>`.
**Fix:** in `MarkdownText`, render list items as rows (`HStack(alignment: .firstTextBaseline) { marker; text }`, marker column sized with `@ScaledMetric`), nested lists indented by `DS.Space.l`; headings `#`/`##` as `.sectionTitle` and `###` as `.bodyStrong` with `DS.Space.m` above; block quotes as text in `DS.Palette.textSecondary` with a 3 pt `DS.Palette.separator` bar at the leading edge; paragraph spacing `DS.Space.s`. Code blocks are good as they are: move their colours to `DS.Palette.surfaceInset` and their font to `DS.TextRole.code`.

**A-10 (Medium) · A timestamp under every message, in the faintest type.** `light-chat-01-text-top.png`: "2:35 AM" in `.caption2` and `.tertiary` (about 2:1) under each bubble, the same minute twice per exchange.
**Fix:** show the time once per group, as Messages does: a centred `.meta` line above the first message of a new day or after a gap of more than an hour. Per-message time moves into the long-press menu's header and stays in the VoiceOver label (`spokenLabel`).

**A-11 (Critical) · White on system blue.** `light-chat-01-text-top.png`. The user's bubble is `Color.blue` with white body text: 4.0:1.
**Fix:** `DS.Palette.bubbleUser` and `DS.Palette.onBubbleUser` (6.2:1 light, 5.0:1 dark), radius `DS.Radius.card`. Lines of code in a user message keep the monospaced font (`userAttributed`).

**A-12 (High) · The empty chat is a settings list under a stock glyph.** `light-empty-01-chat.png`, `light-empty-01-chat-2.png`, `light-landscape-02-empty-chat.png`. `ChatView.emptyStateView`: a 60 pt blue-to-purple bubble symbol with an eye badge, "Start a Conversation", a sentence, then seven full-width rows with chevrons (`QuickActionButton`). Four fit on an iPhone 17; in landscape none.
**Fix:** hero: `DSWordmark(.display)` or a 56 pt `sparkles` in `DS.Palette.brandGradient` (one of the four brand places, X-02), the title in `.title`, the sentence in `.detail`. Actions: a two-column `LazyVGrid` of compact cards (`DSIconTile(icon, size: DS.Size.featureTile)` above the title in `.bodyStrong`, subtitle dropped or one line of `.support`), `.dsCard()`, so six fit without scrolling on an iPhone 17 and three columns appear on an iPad; in a compact-height window the hero collapses to the title line. "Just Chat" goes (the composer is right there). Keep the small-model warning as `DSBanner(.info, ...)` under the grid.

### Toolbar and menus

**A-13 (High) · No New Chat button in the chat.** `light-chat-01-text-top.png`. `ChatView.toolbarContent`: the bar has the menu button, the title, a `cpu` symbol (Choose Model) and the overflow. Starting a new chat, the most frequent action in a chat app, means opening the drawer.
**Fix:** `ToolbarItem(placement: .primaryAction) { Button("New Chat", systemImage: "square.and.pencil") { appState.createNewConversation() } }` with high visibility priority, in place of the `cpu` button. Choose Model becomes the first item of the title menu and shows the current model as its subtitle (A-14); its keyboard shortcut moves to `keyboardShortcutButtons`. Command-N already exists as an app command.

**A-14 (Medium) · The title menu mixes levels.** `light-chat-05-title-menu.png`. `chatMenuItems`: Regenerate (an action on one message) is first; Context is jargon; three rows for export and copy; Clear Chat but no Delete, no Move to Project.
**Fix:** the order and grouping in section 7. In code: `Button { showingModelPicker = true } label: { Text("Model"); Text(model.name) }` (a second `Text` in a menu button is its subtitle), the same for Persona's submenu label, a `Menu("Share", systemImage: "square.and.arrow.up")` holding Copy, Markdown and PDF, "Move to Project..." reusing `MoveToFolderSheet`, and Delete Chat with the side menu's confirmation. Regenerate leaves the menu (it is on the last answer, A-07).

**A-15 (Medium) · The context meter speaks in tokens and can show a full bar for nothing.** `light-chat-07-context-meter.png`. With Apple Intelligence selected the sheet says "0 of 0 tokens used" over a full progress bar; the menu item is called "Context" with a gauge symbol.
**Fix:** rename the item and the sheet "Chat Length" (symbol `text.line.last.and.arrowtriangle.forward` or `chart.bar`); headline as a share, "About 40% of what this model can keep in mind" with the token figures in `.meta` under it; when `meter.available == 0` show `DSEmptyState`-style text "Apple Intelligence manages this itself" and no bar. `ProgressView(value:)` gets a guarded fraction. Close button per X-06.

**A-16 (Critical) · Memory suggestions are faint and push the answer away.** `light-chat-11-memory-suggestion.png`. `MemorySuggestionRow`: right-aligned caption text, "Save" in accent caption, "Not now" in a pale tint under 2:1; two suggestions put 140 pt of small print between a question and its answer.
**Fix:** one compact card under the user's message, aligned with it: `brain.head.profile` tile, "Remember this?" in `.support`, the fact in `.detail` with `DS.Palette.textPrimary`, and two buttons `.dsSecondary(.compact)` "Save" and `.dsQuiet` "Not Now". Several suggestions for one message share one card, each fact a line with its own Save. Appear with `DS.Transition.pop`.

**A-17 (Medium) · The file a question is about is a grey caption.** `light-chat-14-document-answer.png`, `light-chat-03-document.png`: an 11 pt symbol and the file name in `.caption` and secondary above the bubble.
**Fix:** an attachment card above the bubble, trailing-aligned: `DSIconTile(documentSymbol(for:))`, the name in `.detail` and primary colour, middle-truncated, on `DS.Palette.surface` with `DS.Radius.control`. An attached picture keeps its thumbnail with `DS.Radius.control` and no blue stroke.

**A-18 (Medium) · Three hand-made banners.** `ChatView.errorBanner` (orange), the memory notice (blue), the storage error (red): different radii, paddings and dismiss buttons.
**Fix:** `DSBanner(.error, message:, actionTitle: Text("Try Again"), action:, onDismiss:)`, `DSBanner(.success, message:, onDismiss:)`, `DSBanner(.error, message:)`. They go in the status slot of A-06. Dismiss with `animate(.standard)`.

**A-19 (Low) · The typing indicator is three grey dots in a grey pill.** `light-chat-08-streaming.png`. `TypingIndicator`.
**Fix:** without the bubble (A-07): three dots in `DS.Palette.brandGradient`, `.dsRepeatingAnimation`, captions in `.support`. With Reduce Motion the dots stand still and the caption "Thinking..." is shown at once.

**A-20 (Low) · "Used 2 memories" is caption 2.** `UsedMemoriesButton`.
**Fix:** `DSChip("Used 2 memories", systemImage: "brain.head.profile")` with `.dsTouchTarget()`, in the action row under the answer (A-07). Its sheet closes per X-06.

**A-21 (Low) · "Jump to latest" uses the old material.** `ChatView.messagesScrollView` overlay: `Capsule().fill(.ultraThinMaterial)`.
**Fix:** `.dsGlass(interactive: true)`, label in `.support` weight medium, placed above the composer panel.

**A-22 (Low) · The project chip is a third chip design.** `ProjectChatChip`: yellow folder (1.5:1 on white), `secondarySystemBackground` capsule.
**Fix:** `DSChip(title: Text(project.name), systemImage: "folder.fill", tint: .project)` plus the chevron, inside `.dsTouchTarget()`.

**A-23 (Low, from code) · The summary marker.** `SummaryMarker`: caption text between two hairlines.
**Fix:** `.meta` role, `DS.Palette.separator` for the lines; no other change.

**A-24 (Medium) · The tools menu.** `light-composer-04-tools-menu.png`. See section 7 for the grouping; in code, three `Section`s with titles, "Document" renamed "Choose File", Voice Conversation added, the lookup toggle from A-03.

### From the dark, largest-text, German and Japanese runs

**A-25 (High) · At the largest text size a message is two words wide.** `axxxl-chat-01-text-top.png`, `axxxl-chat-03-document.png`. `MessageBubble` keeps 60 pt free beside every bubble at every size; at AX5 the user's "Plan me a cozy Sunday morning" is six lines of one or two words.
**Fix:** when `dynamicTypeSize.isAccessibilitySize`, no gutter: bubbles take the full width, and the user's keeps its colour and trailing alignment so the turns stay apart. (After A-07 only the user's message has a bubble at all.)

**A-26 (High) · At the largest text size the bottom third of the chat is chrome.** `axxxl-chat-01-text-top.png`, `axxxl-empty-01-chat.png`. The setup chip is three lines of AX5 text; under it the plus and voice buttons have grown with the text and leave the field room for "Messa...".
**Fix:** the composer's buttons are `.dsIcon` (they stop growing at 46 pt); at accessibility sizes the field is on its own line above a row with the tools button at the leading and Send or voice at the trailing edge; the status slot's banner (A-06) is limited to two lines there, with its whole area as the button.

**A-27 (Medium) · In Dark Mode the status strips have no edge.** `dark-chat-01-text-top.png`: the setup chip is a navy band on black, as wide as the screen, that reads as part of the composer.
**Fix:** falls out of A-06 (`DSBanner` in a card with margins and the palette's dark tint); check it in `dark-chat-01-text-top.png` afterwards.

German (`de-chat-*.png`) and Japanese (`ja-chat-*.png`): the transcript itself holds. Long German titles truncate in the navigation bar as English ones do; that is the system's behaviour and fine.
---

## 4. Side menu, projects, search, onboarding and terms (package B)

Files: `Views/Menu/SideMenuView.swift`, `Views/Menu/ChatSearchView.swift`, `Views/Projects/*` (except `ProjectChatChip.swift`, which is A's, and `MemoryFactViews.swift`, which is C's), `Views/Onboarding/*`, `Views/Common/TextEntrySheet.swift`, `App/MainView.swift`, `App/AIGoodbyeApp.swift` (lock screen, root tint).

### Side menu

**B-01 (Medium) · The header is the only brand moment, and it is off-brand.** `light-menu-01.png`. `SideMenuView.header`: "AiGoodbye" in a blue-to-purple gradient (`.blue`, `.purple`), a tinted X.
**Fix:** `DSWordmark()` (the icon's three stops, rounded design). The close button becomes `Image(systemName: "xmark")` with `.buttonStyle(.dsIcon)` and its existing label; in the sidebar there is none, as now.

**B-02 (High) · The chats get a third of the menu.** `light-menu-01.png`, `light-landscape-03-menu.png`. Fixed at the top: wordmark, New Chat, New Project with Search, Recordings, a divider (about 43% of an iPhone 17). Fixed at the bottom: Send Feedback and the Settings card (18%). Between them three chat rows fit; in landscape none, only the words "Recent Chats".
**Fix:** the layout in section 7. Fixed at the top: wordmark row, a search field, New Chat. Everything else scrolls as one list: Projects, then chats by date. Fixed at the bottom: one row with Recordings and Settings. `scrollsAsOne` stays for accessibility sizes and short windows, where the top block scrolls too.

**B-03 (High) · The button block mixes what you do with where you go, in tinted text.** `light-empty-02-menu.png`. `SideMenuView.actionButtons`: New Chat (tinted), New Project, an icon-only Search square and Recordings (grey). The grey buttons' labels are drawn in the accent (the button's tint wins over `.foregroundStyle(.primary)`): periwinkle on `systemGray6`, about 3.3:1.
**Fix:** New Chat is the menu's one primary action: `.buttonStyle(.dsPrimary)` with `square.and.pencil`, full width. New Project leaves the block and becomes a plus button in the Projects header (B-06). Search becomes a field (B-04). Recordings moves to the footer (B-05).

**B-04 (Medium) · Search is a 44 pt square with a magnifying glass.** `light-menu-01.png`. Nobody finds a search they cannot read.
**Fix:** a field-shaped button under the wordmark: magnifying glass and "Search chats" in `DS.Palette.textSecondary` on `DS.Palette.surface`, `DS.Radius.control`, 44 pt tall, opening `ChatSearchView` as now (Command-F stays on it).

**B-05 (High) · The footer is two more visual languages.** `light-menu-01.png`. `feedbackButton` is a blue text row; `settingsButton` is a hand-made "glass" card: `ultraThinMaterial`, a white gradient stroke, a shadow and a gradient gear. It is the app imitating the system next to the real thing; in Dark Mode the white stroke turns it into an outlined button (`dark-menu-01.png`).
**Fix:** one footer row above the safe area, 56 pt, a hairline above: `Button` "Recordings" (symbol `waveform`, label, count as `DSBadge`) at the leading edge and `Button` "Settings" (`gearshape`, label) at the trailing edge, both `.buttonStyle(.dsRow)` with `.body` text in the primary colour. Send Feedback leaves the menu: it is in Settings (C-03) and is offered where things go wrong (an error banner's secondary action).

**B-06 (Medium) · Project rows speak a different language than chat rows.** `light-menu-01.png`. `FolderRow`: the name in accent text, a yellow folder (1.5:1 on white), a solid blue count pill, a tertiary chevron.
**Fix:** `DSSectionHeader("Projects") { plus button with .dsIcon, label "New Project" }`. Rows: `DSListRow(title: Text(folder.name), meta: Text("\(chatCount)")) { Image(systemName: "folder.fill").foregroundStyle(DS.Palette.project) }` in a button with `.dsRow`; drop target state uses `isSelected: true`. Empty: one line of `.support` text, "A project keeps chats together and gives the AI its own instructions, notes and files." More than five projects: show five and a "Show All" row.

**B-07 (Medium) · Chat rows are tall, headed twice, and include an empty chat.** `light-menu-01.png`, `light-menu-02-scrolled.png`. "Recent Chats" (caption) directly above "Today" (caption 2): two tiny headers for one list. Rows are 80 to 100 pt (two lines of title, two of preview). "New Chat / No messages" is listed as a chat.
**Fix:** drop "Recent Chats"; the date groups are the headers, as `DSSectionHeader`. `ChatRow` becomes `DSListRow(title:subtitle:meta:isSelected:)` with the title on one line and the preview on one line at default text sizes (two each at accessibility sizes), the folder glyph in `DS.Palette.project` as `leading` when the chat is in a project. Do not list a chat with no messages. The selected row uses the row's `isSelected` in drawer and sidebar alike.

**B-08 (Medium) · The drawer springs for everyone.** `AppState.toggleSideMenu`, `MainView` drag end: `.spring(response: 0.3)` regardless of Reduce Motion.
**Fix:** `DS.Motion.spatial.animation(reduceMotion:)`; `AppState` reads `UIAccessibility.isReduceMotionEnabled`, `MainView` the environment value. The dim stays.

**B-09 (Low) · Move to Project is a nearly empty sheet.** `light-menu-04-move-to-project.png`. `MoveToFolderSheet`: one grey row per project, an X.
**Fix:** rows as in B-06 with `DSSelectionMark(isOn: isCurrent)`; a first row "No Project" (replaces the separate "Remove from Project" command) and a last row "New Project..."; close button per X-06; detents `[.medium, .large]`.

**B-10 (Low) · Deleting says "conversation".** `light-menu-06-delete-alert.png`: "Delete Conversation?" where everything else says chat.
**Fix:** "Delete Chat?" / "This chat will be permanently deleted." (rename list, section 8). Same in `ProjectView`.

### Projects

**B-11 (Medium) · A project opens as a long form with a status list that looks like options.** `light-project-02.png` to `-3`. `ProjectView` + `ProjectView+Sections`: eight sections on three screens. The intro card lists "No instructions yet / No notes yet / No files yet" behind empty circles that read as radio buttons.
**Fix:** a header instead of the intro card: `DSIconTile("folder.fill", tint: .project, size: DS.Size.featureTile)`, the name in `.title`, and three `DSChip`s in a `DSFlow` that say what the project has ("Instructions", "3 notes", "2 files"; `.neutral` when empty, `.accent` when set), each scrolling to its section. Under it the primary action `Button("New Chat in This Project")` as `.dsPrimary`. Then sections in this order: Chats, Instructions, Notes, Files, Persona, and a last section with "Preview What the AI Reads".

**B-12 (Critical) · A project's chats are pale blue on white.** `light-project-02.png`. The chat rows are `Button`s with the default tint: titles in accent, snippet and time in a tint of it at caption size, under 2:1.
**Fix:** the same `DSListRow` as the side menu (B-07) inside `.buttonStyle(.dsRow)`: primary title, `.detail` snippet, `.meta` time.

**B-13 (Medium) · Every row is an accent link.** `light-project-02-2.png`: Add Instructions, Add File, Scan a Document, Preview What the AI Reads, Rename Project, all accent text with accent glyphs; nothing stands out because everything does.
**Fix:** rows that navigate or act use `DSSettingsRow(title, systemImage:, tint:)` with primary-colour titles (the tile carries the colour). Only the one primary button (B-11) is filled.

**B-14 (Low) · Rename and Delete sit at the bottom of the form.** `light-project-02-3.png`.
**Fix:** a toolbar menu (`ellipsis`) at the trailing edge with Rename and Delete Project; the confirmation dialog as now. The bottom section goes.

**B-15 (Low) · The prompt preview is footnote text in grey boxes.** `light-project-05-preview-2.png`. `ProjectPromptPreviewView`.
**Fix:** block headers `.groupHeader`; the prompt text `.code` on `DS.Palette.surfaceInset` with `DS.Radius.control`; the "Built for..." note `.support`.

**B-16 (Low) · `TextEntrySheet` and the instructions editor.** `light-project-01-new.png`, `light-project-07-instructions.png`. These already have the right pair (cancel and confirm).
**Fix:** switch both to `DSCloseToolbarItem` / `DSConfirmToolbarItem` so the look is the shared one; the character counter in `.meta`; example rows as `DSSettingsRow(..., systemImage: "plus")`.

### Search

**B-17 (High) · Search results are set in the smallest type.** `light-search-02-results.png`. `ChatSearchView`: each result a white card with the title in subheadline, the matching text in `.caption`, time and project in `.caption2`. The words the user searched for are not marked.
**Fix:** results as a plain list of `DSListRow(title:subtitle:meta:)`: title `.bodyStrong`, the passage in `.detail` with the match in `DS.Palette.textPrimary` semibold (an `AttributedString`), time in `.meta`, the project as `leading` folder glyph. Start state: `DSEmptyState(systemImage: "magnifyingglass", title: "Search your chats", message: "Find any message or chat. Nothing is sent anywhere.")`. No results: keep `ContentUnavailableView.search`.

**B-18 (Low) · Search closes with a checkmark.** `light-search-01-start.png`.
**Fix:** X-06 (`DSCloseToolbarItem`).

### First run

**B-19 (High) · The first screen is a logo in a black box and a wall of cards.** `light-first-01-terms.png`, `light-first-02-terms-end.png`. `TermsView`: the logo image is a black square with square corners on a white page; five cards of small print (two screens) stand between a new user and the app; the icon tiles are system blue, the button periwinkle, "Read more" a third blue. In Dark Mode (`dark-first-01-terms.png`) the logo sits on black as it was drawn to, which shows where this screen wants to go.
**Fix:** this is one of the four brand places. Header: the logo clipped to `DS.shape(22)` at 88 pt with `.dsElevation(.raised)` (or, better, on a full-bleed near-black header band with `DSWordmark(.display)` under it, which is the icon come to life), the tagline in `.detail`. Then three promises instead of five cards, each a row with `DSIconTile(..., size: DS.Size.featureTile)`, a `.sectionTitle` and one line of `.detail`: "Runs on this device", "Works offline after one download", "Answers can be wrong: check what matters". "Free to Use" and the Apple Intelligence card move behind "Read more" (`AboutView`). Bottom: the legal line in `.support`, then `Button("Agree and Continue")` as `.dsPrimary`.

**B-20 (Critical) · White on periwinkle.** `light-first-01-terms.png`, and every `.borderedProminent` button: 3.7:1.
**Fix:** `.buttonStyle(.dsPrimary)` (6.2:1). With the root tint from X-01 the remaining system-tinted controls pass too.

**B-21 (Medium) · Setup, step 1: a multiple choice drawn as radio buttons.** `light-first-03-setup.png`. `SetupView`: "Pick everything you plan to use" over six rows that each end in an empty circle; a lone sparkles glyph above a title that repeats the navigation title; a solid checkmark in the bar that closes without choosing; "Show my suggestion" looks enabled with nothing picked.
**Fix:** rows as cards with `DSIconTile` and `DSSelectionMark(isOn:, kind: .multiple)`, selected rows on `DS.Palette.accentSoft`; `DSSheetHeader(systemImage: "sparkles", title:, message:)` and no navigation title; `DSCloseToolbarItem` instead of the checkmark; "Show My Suggestion" as `.dsPrimary`, disabled until something is picked; "Not Now" as `.dsQuiet`.

**B-22 (High) · Setup, step 2: the download is the palest thing on the screen.** `light-first-05-setup-suggestion.png`. The one action the whole first run leads to, "Download Qwen3 Vision 2B · 1.8 GB", is a soft tint; good-at and not-for lines are captions with coloured glyphs; "Not now" is a bare link; "Change what I want to do" is a home-made back link under the card.
**Fix:** `DSSheetHeader`; the suggested model as one `ModelRow` (D-20) in `.dsCard(.accent)` with its good-at and not-for lines in `.detail`; `Button("Download ...")` as `.dsPrimary`; "Other Models for This Device" as `.dsSecondary`; "Not Now" as `.dsQuiet`. The two steps become a real `NavigationStack` push, so going back is the system's back button.

**B-23 (Medium) · Setup's model list is a third list design.** `light-first-07-setup-other-models.png`: radio circles at the leading edge here, at the trailing edge one step earlier.
**Fix:** `ModelRow` (D-20) with `DSSelectionMark(isOn:)` at the trailing edge.

**B-24 (Low, from code) · The lock screen.** `AIGoodbyeApp.LockScreen`: a 44 pt fixed-size blue lock, a `.borderedProminent` Unlock.
**Fix:** `DSEmptyState(systemImage: "lock.fill", title: "Your chats are locked", message: lock.lastError, actionTitle: "Unlock") { ... }` on `DS.Palette.background`.

### From the dark, largest-text, German, Japanese and iPad runs

**B-25 (High) · At the largest text size the agreement covers the first screen.** `axxxl-first-01-terms.png`. `TermsView` pins the legal line and the button with `.safeAreaInset(edge: .bottom)`; at AX5 they are four lines and two lines and take the lower half, leaving the logo, the name and two lines of the tagline above.
**Fix:** when `dynamicTypeSize.isAccessibilitySize`, the legal line and the button are the last things in the scrolling content; nothing is pinned. At other sizes only the button is pinned and the legal line scrolls with the content, directly above where the button sits.

**B-26 (Medium) · The app's name breaks into syllables.** `axxxl-menu-01.png`: the side menu's header reads "Ai- / Good- / bye" at AX5.
**Fix:** `DSWordmark` (B-01) is one line and shrinks to fit. Check `axxxl-menu-01.png` after.

**B-27 (Medium) · On an iPad the sidebar is the phone's drawer, parked.** `ipad-chat-01-text-top.png`, `ipad-empty-01-chat.png`. `MainView` + `SideMenuView(isSidebar: true)`: the same white column as the chat with a hairline between them, the same block of buttons, Send Feedback and the Settings card at the bottom. iPadOS 26 draws a sidebar as its own surface beside the content.
**Fix:** keep the custom container (the comment at the top of `MainView` explains why it is not a `NavigationSplitView`). In sidebar mode the list sits on `DS.Palette.backgroundGrouped` and the chat on `DS.Palette.background`, without the hairline; the chat pane's leading corners are rounded with `DS.Radius.panel` so it reads as the content card; the list is the layout of section 7 (search field, New Chat, projects, chats, one footer row). The first-run screen and Setup hold up on an iPad (`ipad-first-01-terms.png`, `ipad-first-03-setup.png`: a centred column, options in two columns). iPad landscape and Split View widths were not photographed: run `test08Landscape` on the iPad simulator before and after.
---

## 5. Settings and its screens (package C)

Files: `Views/Settings/*` (`SettingsView.swift`, `MemoryView.swift`, `PersonasView.swift`, `ModelsSettingsView.swift`, `AddCustomModelView.swift`, `PrivacyCenterView.swift`, `YourDataView.swift`; `KnowledgeLibraryView.swift` is done), `Views/Projects/MemoryFactViews.swift` (the rows and editor of a remembered fact, shown in Memory and in a project's notes: yours, package B uses them as they are), `Views/Common/FeedbackMail.swift`.

### The Settings list

**C-01 (High) · Eleven sections, four and a half screens, in no order a user would guess.** `light-settings-01.png` to `-04`. `SettingsView.body`: AI Model, Help, Personalization, Language, AI Behavior, Speech, Siri & Shortcuts, Feedback, Your data, Privacy, Data.
**Fix:** five groups, in the order of section 7: (no header) the model; Assistant (Personas, Memory, Knowledge Library); General (Language, Voice & Sound, Siri & Shortcuts); Privacy & Data (Privacy Center, Face ID lock, Your Data); About (Send Feedback, About & Legal, and inside About: Advanced). The list fits on a screen and a half. Sliders and their explanations move onto sub-screens.

**C-02 (Medium) · Half the rows have an icon, in three styles.** `light-settings-01.png`: outline glyphs in the accent at their natural widths (theatre masks wider than the globe), no icon on the model row, Manage Storage, the sliders, the sound toggles, About & Legal.
**Fix:** every row of the root list is a `DSSettingsRow(title, systemImage:, tint:, value:)`: Model `cpu` (accent), Personas `theatermasks` (accent), Memory `brain.head.profile` (accent), Knowledge Library `books.vertical` (accent), Language `globe` (neutral), Voice & Sound `speaker.wave.2` (neutral), Siri & Shortcuts `mic.circle` (neutral), Privacy Center `checkmark.shield` (success), Lock `lock` (success), Your Data `externaldrive` (success), Send Feedback `envelope` (neutral), About `info.circle` (neutral). Current values at the trailing edge through `value:` ("General Assistant", "3 remembered", "Automatic").

**C-03 (Medium) · "Help" is the second section.** `light-settings-01.png`: Send Feedback and a three-line footer sit between the model and everything else; the same command is in the side menu.
**Fix:** Send Feedback is the first row of About, with its footer cut to "Opens an email with your device and app version filled in. Your chats are never included." It leaves the side menu (B-05).

**C-04 (Medium) · A section called "Feedback" that is not feedback.** `light-settings-01-3.png`: Haptic Feedback and Answer sounds under "Feedback"; Listening sounds under Speech.
**Fix:** one sub-screen "Voice & Sound": Speaking Rate with Preview, then Listening Sounds, Answer Sounds, Haptics, each toggle with its one-line explanation in `.support` under the title (through `DSSettingsRow(detail:)`) instead of a shared footer.

**C-05 (Medium) · Model internals in the main list.** `light-settings-01-2.png`. `BehaviorSection`: "Creativity 0.7", "Context length 8K tokens", "Apple Intelligence always uses a 4K window".
**Fix:** a sub-screen "Advanced" under About: "Creativity" with "Precise" and "Creative" at the slider's ends (the number stays as the accessibility value and in `.meta`); "How Much the AI Re-reads" with "Less" and "More" at the ends and the token figure in `.meta`; the Apple Intelligence note as `DSBanner(.info, ...)`; Reset Settings at the bottom as a destructive row.

**C-06 (Medium) · Data is deleted in two places, under two names.** `light-settings-01-4.png`: a section "Your data" holding one row "Your data", and a last section "Data" with "Clear All Conversations" and "Reset Settings", while "Delete everything" is inside Your data.
**Fix:** the row "Your Data" in Privacy & Data, no section of its own. Inside it, under Storage: "Delete All Chats" (today's Clear All Conversations) and "Delete Everything", both destructive rows with their dialogs. The "Data" section goes; Reset Settings moves to Advanced (C-05).

**C-07 (Low) · Nine footers.** `light-settings-01.png` to `-04`: almost every section ends in two or three lines of grey small print.
**Fix:** on the root list keep one footer, under Privacy & Data ("Everything stays on this device unless you turn on iCloud sync."). Explanations live on the screen they explain.

**C-08 (Low) · Siri & Shortcuts is the loudest block.** `light-settings-01-3.png`: the system's tip and a black Shortcuts button in the middle of the list.
**Fix:** a row "Siri & Shortcuts" leading to a screen with `SiriTipView`, `ShortcutsLink` and two example phrases.

**C-09 (Low) · A link that leaves the app sits between toggles; About hides under Privacy.** `light-settings-01-4.png`: Privacy Policy (accent, opens Safari), About & Legal without icon.
**Fix:** Privacy Policy and Terms are inside About & Legal only (they already are). About is its own group at the bottom, with the version in the list's last footer.

### Sub-screens

**C-10 (Medium) · Personas describe themselves with their prompt.** `light-settings-12-personas-2.png`. `PersonasView`: under each name two truncated lines of the instructions ("Act as a careful writing editor. Improve clarity, flow and grammar while prese...") in caption, plus an info button.
**Fix:** built-in personas get a one-line description for people ("Improves your writing and keeps your meaning"), shown in `.detail`; custom ones show the first line of their instructions. The row is `DSSettingsRow` with the persona's symbol and `DSSelectionMark(isOn:)`; the info button goes, the row's swipe action or a long-press opens the editor. "Create Persona" is a `.dsSecondary` button under the list or a plus in the toolbar.

**C-11 (Medium) · The chosen icon is marked by colour alone.** `light-settings-14-persona-editor.png`. `PersonaEditor`: twelve grey tiles, the selected one pale blue.
**Fix:** tiles as `DSIconTile(symbol, tint: isSelected ? .accent : .neutral, size: DS.Size.featureTile)` with a 2 pt `DS.Palette.accent` ring and the `.isSelected` trait on the chosen one. Toolbar per X-06 (already the right pair).

**C-12 (Medium) · Memory: one section per fact, a search bar over nothing, a header called "Add".** `light-settings-15-memory.png`, `light-empty-05-memory.png`. `MemoryView`: each category is its own section with a single card; with no facts the bottom search field still floats over the list; "Add" is a section header.
**Fix:** the add field first, without a header, placeholder "Add something to remember..."; facts in one section per category only when a category has more than one fact, otherwise one list with the category as `DSChip` on the row; `.searchable` only when there are more than eight facts; empty: `DSEmptyState(systemImage: "brain.head.profile", title: "Nothing remembered yet", message:)` followed by the three examples as `DSSettingsRow(..., systemImage: "plus")`. The three switches at the top keep their order; their six-line footer becomes one line each as `detail:`. Forget Everything is a destructive row (C-19).

**C-13 (High) · Manage Storage does not show sizes and repeats the picker in another design.** `light-settings-08-storage.png`, `-2`, `-3`. `ModelsSettingsView`: every model with tagline, "Not downloaded", a verdict and a Download link, about 170 pt each, five screens; the size of a download, the one figure this screen is for, is missing.
**Fix:** this screen and the picker become one "Models" screen (D-20), built from `ModelRow`, which package D delivers in `Views/Common/ModelRow.swift`. Until it is on your branch, leave this file alone except for X-01 to X-04; then: sections "On This Device" (size at the trailing edge, swipe to delete), "Available", "Too Large for This Device" (collapsed), the totals and "Download over Wi-Fi only" at the top, "Add a Model from Hugging Face" as the last row.

**C-14 (Low) · Add a Model.** `light-settings-11-add-model.png` (when captured), `AddCustomModelView`.
**Fix:** `DSSheetHeader(systemImage: "shippingbox", title:, message:)`, the field, a `DSBanner(.warning, ...)` for "not tested by us", `.dsPrimary` "Check and Add". Toolbar per X-06.

**C-15 (Medium) · Your Data explains itself in walls of grey.** `light-settings-19-your-data.png`, `-2`. `YourDataView`: footers of five and six lines under Backup and iCloud sync, a second explanation inside the iCloud card, accent link rows for Back up now and Restore.
**Fix:** each section opens with one sentence in `.detail` inside the card and puts the rest behind a "How It Works" disclosure. Backup: "Back Up Now" as `.dsPrimary(.compact)` and "Restore" as `.dsSecondary(.compact)` side by side under "Last backup: Never". iCloud: when it cannot be turned on, `DSBanner(.warning, message: "This device is not signed in to iCloud.")` instead of a row of grey text. Storage rows as `DSSettingsRow(value:)` ("Chats", not "Conversations").

**C-16 (Medium) · Backup's main action is a list row; Cancel is a word.** `light-settings-21-backup.png`. `BackupSheet`, `RestoreSheet`: "Cancel" in a text capsule (a fifth way to leave, X-06), "Create backup" as a plain row with an icon.
**Fix:** `DSCloseToolbarItem`; `DSSheetHeader(systemImage: "lock.doc", title: "Back Up", message:)`; the two fields; the no-reset warning as `DSBanner(.warning, ...)`; `Button("Create Backup")` as `.dsPrimary` under the form, disabled until the passphrases match; progress as `DSLoadingRow`.

**C-17 (Medium) · The Privacy Center is five screens of equal weight.** `light-settings-23-privacy.png` to `-4`. `PrivacyCenterView`: a strong first card (keep it), then the lookup switch followed by five grey paragraphs laid out as rows, 25 requests in caption type, a four-step guide, nine "where your data goes" rows, permissions.
**Fix:** keep the hero card, as `.dsCard(.grouped)` with `DSIconTile("checkmark.shield.fill", tint: .success, size: DS.Size.featureTile)`. Under it four `DisclosureGroup`s, closed by default, each with a count or state at the trailing edge: "Network Requests (25)", "Online Lookup (Off)", "Where Your Data Goes", "Check It Yourself". Request rows: host in `.body`, purpose and size in `.detail`, time in `.meta`. The lookup's five paragraphs become one paragraph of `.detail` under the switch.

**C-18 (Medium) · About: links you cannot hit, paragraphs you will not read.** `light-settings-27-about.png` to `-3`. `AboutView`: no logo; cards with up to thirteen lines of grey text; the five links at the bottom are 30 pt rows of subheadline.
**Fix:** header: the logo clipped as in B-19 at 64 pt, `DSWordmark()`, the version in `.meta`. Each card keeps its title and first sentence; the rest behind "More". Links as a list of `DSSettingsRow`s (44 pt and more), external ones with `arrow.up.right` as the trailing symbol.

**C-19 (Medium) · Destructive rows are system red on white.** `light-settings-01-4.png`, `light-settings-15-memory-2.png`: 3.6:1.
**Fix:** `Button(role: .destructive) { ... } label: { DSSettingsRow(title, systemImage: "trash", tint: .danger) }`, as in `KnowledgeLibraryView`.

**C-20 (reference) · Knowledge Library.** `reference-library-before.png` against `reference-library-light.png`, `-dark.png`, `-axxxl.png`, `-ipad.png`, `reference-library-empty-light.png`. Converted in this wave as the example: `DSEmptyState` with the one action when empty; `DSSettingsRow` for the add row, the documents (in a `Toggle`) and the destructive row; `DSLoadingRow` while reading; `DSBanner(.info, ...)` when three documents are on and the other switches are disabled. No literal number, font or colour in the file.

### Not seen in dark, at the largest text size, in German or Japanese

Settings and its screens were photographed in light mode only (see "How this was done"): the short runs in other appearances reach only screens that open by launch argument, and Settings needs a tap. Before you start, run the tour for your area in those four looks and read the pictures against the checklist of the guide; that is your first task, and what you find there is yours to fix:

```
docs-internal/tools/design-tour.sh $SIM dark  --dark --only test06Settings
docs-internal/tools/design-tour.sh $SIM axxxl --size UICTContentSizeCategoryAccessibilityXXXL --only test06Settings
docs-internal/tools/design-tour.sh $SIM de --lang de --only test06Settings
docs-internal/tools/design-tour.sh $SIM ja --lang ja --only test06Settings
```

What can be said from the code and from the one screen that was converted:

**C-21 (High, from code) · Switch rows at the largest text size.** Every `Toggle` in Settings, Memory, Your Data and the Privacy Center keeps the switch beside its label. In the converted Knowledge Library that left a file name one syllable per line at AX5 (`reference-library-axxxl.png` shows it fixed).
**Fix:** `.toggleStyle(.dsAdaptive)` on every `Toggle` whose label is more than two words; at accessibility sizes the switch moves under the label.

**C-22 (Medium, from code) · Value rows at the largest text size.** Rows built as `HStack { Label; Spacer; Text(value) }` (`PersonalizationSection`, storage rows in `YourDataView`) squeeze title and value onto one line.
**Fix:** `DSSettingsRow(value:)`, which puts the value under the title at accessibility sizes.

**C-23 (Medium, from code) · Sliders with words at their ends.** `BehaviorSection` and `SpeechSection` set "4K", "32K", "Slower", "Faster" in `.caption2` beside the slider; at AX5 the words take the slider's width.
**Fix:** at accessibility sizes the two end labels go on a line under the slider (leading and trailing), in `.support`.
---

## 6. Voice, translate, recorder, camera and models (package D)

Files: `Views/Chat/VoiceModeView.swift`, `TranslateModeView.swift`, `LiveCameraView.swift`, `SceneDescriptionView.swift`, `PhotoCaptureView.swift`, `ModelSelectionView.swift`, `ModelDownloadConsentSheet.swift`, `Views/Recorder/*`, and a new `Views/Common/ModelRow.swift`.

### Voice conversation

**D-01 (High) · The one screen that should be the icon come to life is grey and green discs.** `light-voice-01-idle.png`, `light-voice-02-answer.png`. `VoiceModeView.statusIndicator`: two concentric flat circles in a system colour per state (`indicatorColor`: grey idle, blue listening, purple thinking, green speaking), on a pale blue gradient that no other screen has. In Dark Mode (`dark-voice-02-answer.png`) it is a dull green disc on near black.
**Fix:** this is a brand place (X-02). The ring: a circle stroked with `DS.Palette.brandGradient` (as an `AngularGradient` of the same three stops), 10 pt line, a soft glow of the same gradient behind it (`blur(radius: 24)`, 0.5 opacity), on `DS.Palette.background` (near black in Dark Mode, where it looks like the icon). States by motion and symbol, not by hue: idle still; listening the ring breathes with the input level; thinking it rotates slowly; speaking it pulses with the output. All through `.dsRepeatingAnimation`, so with Reduce Motion the ring is still and the state is the caption and the symbol. Remove the blue background gradient.

**D-02 (High) · Idle looks like "microphone off".** `light-voice-01-idle.png`: `mic.slash.fill` in grey. A first-time user reads it as "no permission".
**Fix:** `mic.fill` when idle, `waveform` while listening, `ellipsis` while thinking, `speaker.wave.2.fill` while speaking; `mic.slash.fill` only when the microphone really is unavailable, with a `DSBanner(.warning, ...)` that says why.

**D-03 (High) · "Tap to talk" twice, and the control is a text link.** `light-voice-01-idle.png`: the caption under the ring and a small accent link at the bottom say the same; "Stop" is the same kind of link. This screen is used at arm's length.
**Fix:** the ring is the talk button (it already is); the caption under it is the state in `.sectionTitle`. At the bottom one `.dsPrimary` button whose label follows the state ("Tap to Talk", "Send Now", "Stop") and, when hands-free is on, a `DSChip("Keeps listening", systemImage: "infinity", tint: .accent)` above it.

**D-04 (Medium) · An unlabeled loop symbol in the bar.** `light-voice-01-idle.png`, trailing toolbar item (keep listening).
**Fix:** a `Toggle` in the toolbar with the title "Keep Listening" and symbol `infinity` (the symbol Translate uses for hands-free), so the bar shows its on state; the explanation stays as its accessibility hint and as a line of `.support` under the bottom button the first time.

**D-05 (Medium) · A third way to show a conversation.** `light-voice-02-answer.png`: the question as right-aligned system-blue text, the answer as plain text.
**Fix:** the chat's own look after A-07 and A-11: the question in the user bubble, the answer as plain text in `.body`, both from the shared views; the transcript area takes the lower half and scrolls.

### Translate

**D-06 (Medium) · Three modes, two presentations.** `light-translate-01.png`. Translate is a sheet with grabber; voice and recorder are full-screen covers. On an iPad the sheet is a small card in the middle of a 13-inch screen (`ipad-translate-01.png`), for a tool two people look at together.
**Fix:** present Translate as a full-screen cover like the other two (the change is in `ChatView`, one line, package A applies it on D's request) and close with `DSCloseToolbarItem`. Language buttons: the name in `.sectionTitle` in the primary colour with a chevron, "You" and "Them" in `.meta` above them; swap as `.dsIcon(.soft)`.

**D-07 (Medium) · Three button styles in one cluster.** `light-translate-01.png`: a tinted "Hands-free conversation", two white cards with a microphone and a caption label.
**Fix:** the two language buttons are the main controls: two equal `.dsSecondary` buttons (microphone above the language name in `.bodyStrong`), the one that is listening filled as `.dsPrimary`. Hands-free becomes the same toolbar toggle as in voice (D-04), with the same symbol and name.

**D-08 (Low) · Its own empty state.** `light-translate-01.png`.
**Fix:** `DSEmptyState(systemImage: "character.bubble", title:, message:)`.

### Recorder and recordings

**D-09 (Low) · The timer is a fixed-size font.** `RecorderView` line 246: `.system(size: 46, weight: .light, design: .rounded)`; it does not scale.
**Fix:** `.largeTitle` with `.fontDesign(.rounded)`, `.monospacedDigit()`, capped with `.dynamicTypeSize(...DynamicTypeSize.accessibility2)` so it never pushes the controls off screen. The level meter's bars in `DS.Palette.recording` when live, `DS.Palette.separator` otherwise.

**D-10 (High) · "Start recording" has two looks, and neither is the primary one.** `light-recorder-01-ready.png` (soft red tint, dark red text), `light-empty-04-recordings.png` (solid red, white text, radius 14). While recording, Pause is a white card and "Stop and save" a blue tint (`light-recorder-02-recording.png`). In Dark Mode the tinted Start button is the dimmest thing on the screen (`dark-recorder-01-ready.png`).
**Fix:** Start Recording is `.dsDestructive` in both places (solid `DS.Palette.recording`, white, with the `record.circle` symbol): red here means "recording", which is the convention. While recording: "Stop and Save" as `.dsPrimary`, Pause as `.dsSecondary`, side by side, Stop wider.

**D-11 (Low) · "Keep the audio" hangs under the main button.** `light-recorder-01-ready.png`.
**Fix:** a row above the button in a `.dsCard()`: `Toggle` with title in `.body` and the explanation in `.support`.

**D-12 (Medium) · In Recordings the main action is a small glyph.** `light-recordings-01-list.png`: New Recording is a `mic.badge.plus` in the bar; "Ask your recordings" is above the recordings; Done is a checkmark.
**Fix:** order: the recordings first (rows as `DSListRow` with title, date and length in `.meta`), then a section with "Ask Your Recordings" and "Names and Words to Get Right" as `DSSettingsRow`, then Delete All as a destructive row. New Recording: a `.dsDestructive(size: .compact)` "Record" button pinned above the search field, or the toolbar's trailing item with a title, visibly a button. Empty: `DSEmptyState` with the Start Recording action. Close per X-06.

**D-13 (Medium) · A recording's summary lies on the bare page, above a list of six commands.** `light-recordings-02-detail.png`, `-2`. `RecordingDetailView`: the summary's Markdown directly on the grouped background; "Transcript" as an accent text row; then Rename, Add to Knowledge Library, Copy transcript, Copy summary, Export, Summarize again.
**Fix:** title in `.title`, date and length in `.meta`; a segmented `Picker` "Summary | Transcript" under it, the chosen text in a `.dsCard(.grouped)`; Markdown through the improved `MarkdownText` (A-09). Commands: a toolbar `Menu` (share symbol) with Copy Summary, Copy Transcript and the export formats; Rename in the toolbar's overflow; "Add to Knowledge Library" and "Summarize Again" stay as two `DSSettingsRow`s under the text.

**D-14 (Low) · Action rows are primary here and accent in Projects.** `light-recordings-02-detail-2.png` against `light-project-02-2.png`.
**Fix:** the rule of B-13: `DSSettingsRow`, primary title, tinted tile.

**D-15 (Medium) · "Ask your recordings" has a composer of its own.** `light-recordings-06-ask.png`. `RecordingsAskView`: a bordered rectangular field and a grey arrow.
**Fix:** the chat's composer panel (A-01) without the tools menu: glass panel, field, `.dsIcon(.filled)` Send. Ask package A for the panel as a small reusable view (`ComposerPanel`) or copy its ten lines. Empty state as `DSEmptyState`.

**D-16 (Low) · The word list changes its name on the way in.** `light-recordings-07-word-list.png`: the row says "Names and words to get right", the screen "Get These Right"; the footer is seven lines.
**Fix:** one name, "Names and Words"; footer cut to two sentences ("Names and unusual words are where transcription goes wrong most. What you add here is given to the recognizer before each recording and never leaves this device."); empty state `DSEmptyState`; the add field with a `.dsIcon(.filled)` plus.

### Camera screens

**D-17 (Low) · Two "no camera" states.** `light-camera-01-describe.png` (a sentence in a dark card), `light-camera-02-live.png` (a centred symbol and sentence).
**Fix:** both `DSEmptyState(systemImage: "video.slash", title:, message:, actionTitle: "Open Settings")` forced to the dark appearance these screens use.

**D-18 (Low, from code) · Describe Surroundings and Live Camera.** Large clear controls already. `SceneDescriptionView`, `LiveCameraView`: `.system(size:)` symbols, `ultraThinMaterial` panels, a third dark composer in Live Camera.
**Fix:** panels over the camera image use `.dsGlass(in:)`; "Describe Now" as `.dsPrimary`; the Live Camera field as the composer panel of A-01; text styles instead of fixed sizes.

### Models

**D-19 (High) · A model row is seven lines of small print and four kinds of mark.** `light-settings-07-model-picker.png`, `light-models-01-picker.png`. `ModelChoiceRow`: name; tagline (caption); "1.8 GB - 3 GB RAM while active" (caption 2); a verdict line (footnote); "About 51 tokens per second, first word after 5.7 s" (caption); a row of four unlabeled grey glyphs for abilities; "Not downloaded · Downloads on first use" with an orange glyph; a Download link. Selected: a blue checkmark at the left, a green tick and an info button at the right.
**Fix:** `ModelRow` (D-20) shows three things when collapsed: the name in `.bodyStrong` with `DSChip("Recommended", tint: .success)` when it is; one line of `.detail`, the verdict ("A good everyday helper. Can invent facts about people and places."); one line of `.meta`, "1.8 GB · sees pictures · 30+ languages" in words, not glyphs. Trailing: `DSSelectionMark(isOn:)` when installed, or a `.dsSecondary(.compact)` "Download" button when not. Tapping the row expands the rest (tagline, good at, not for, memory while active, measured speed as "Fast on this device" / "Slow on this device" with the figures in `.meta`); no separate info button.

**D-20 (High) · Four model lists.** The picker (`ModelSelectionView`), Manage Storage (`ModelsSettingsView`, `light-settings-08-storage.png`: a different row, without the size, on the screen about storage), Setup's suggestion and its "other models" (`SetupView`).
**Fix:** build `struct ModelRow: View` in `Views/Common/ModelRow.swift` first and tell packages B and C when it is on your branch; it takes plain values (name, verdict, facts line, state: selected / installed / downloading(progress) / notInstalled / tooLargeForDevice, isRecommended, and closures) so the three screens can use it without sharing a view model. The picker and Manage Storage become one screen, "Models": "On This Device" (installed, with size and swipe to delete, the chosen one marked), "Available" (fit this device), "Too Large for This Device" collapsed. The total space used and "Download over Wi-Fi only" sit at the top of it. See C-13.

**D-21 (Low) · "Recommended" is an outlined caption 2 capsule.** `light-first-05-setup-suggestion.png`.
**Fix:** `DSChip("Recommended", systemImage: "checkmark.seal", tint: .success)`.

**D-22 (Medium) · The download question is asked over whatever is behind it.** `light-first-10-download-consent.png`, `light-chat-15-picture-sent.png`. `ModelDownloadConsentSheet` at the medium detent is system glass: the composer's blue discs and, with a photo attached, the photo show through the text. Download is white on periwinkle; "Not Now" here, "Not now" in Setup.
**Fix:** `.presentationBackground(DS.Palette.backgroundGrouped)` for this sheet (it carries a decision and four lines to read); `DSSheetHeader(systemImage: "arrow.down.circle", title:, message:)`; the four facts as rows with `DSIconTile`; `Button("Download")` as `.dsPrimary`, "Not Now" as `.dsQuiet`.

**D-23 (Medium) · Download progress inside a row is a fourth progress design.** `ModelDownloadControl`.
**Fix:** `DSProgressRow` with a `.dsIcon(.soft)` pause button; the Wi-Fi and stalled notes as its detail in `DS.Palette.warning`.

### From the dark, largest-text, German and Japanese runs

**D-24 (Critical) · At the largest text size a model's name is broken into letters.** `axxxl-models-01-picker.png`. `ModelChoiceRow` keeps its checkmark column at the left and two marks at the right at every size; at AX5 the text column is about 120 pt wide, "Apple Intelligence" becomes "Apple / Intel- / ligenc / e", and the first card is mostly empty space above it.
**Fix:** `ModelRow` (D-20) stacks at accessibility sizes: name on its own full-width line, then the verdict, then the facts, then the selection mark or the Download button on a line of its own. No fixed-width columns.

**D-25 (Medium) · At the largest text size the recorder's controls cover its explanation.** `axxxl-recorder-01-ready.png`. The bottom panel (Start recording, Keep the audio and its two lines) takes the lower half; the text above ends under it, cut mid-line, and the timer does not scale at all (D-09).
**Fix:** the content above the controls is a `ScrollView` with the controls attached by `.safeAreaInset(edge: .bottom)`; at accessibility sizes "Keep the Audio" loses its explanation line there (it stays as the accessibility hint).

Voice and Translate hold up well at AX5 (`axxxl-voice-02-answer.png`, `axxxl-translate-01.png`): the ring shrinks, the transcript takes the room, the language names fit. Keep that behaviour when restyling (D-01, D-07).

**D-26 (Medium) · On an iPad, voice and the recorder run edge to edge.** `ipad-voice-02-answer.png`: the question sits at the far right edge and the answer is one line 1000 pt long under a ring at the top of an otherwise empty screen. `ipad-recorder-01-ready.png`: Start recording is a pale bar 1000 pt wide.
**Fix:** ring and transcript in one centred column with `.dsReadableWidth()`; on regular width the ring takes the upper third and grows to 240 pt. The recorder's controls and text get the same column. The model picker as a form sheet is fine on an iPad (`ipad-models-01-picker.png`).
---

## 7. Structure: where things should live

### Settings

Today (11 sections): AI Model · Help · Personalization · Language · AI Behavior · Speech · Siri & Shortcuts · Feedback · Your data · Privacy · Data.

Proposed (5 groups, 12 rows):

| Group | Rows | Goes to |
|---|---|---|
| (none) | **Model**: current model as value | Models screen: installed, available, storage, Wi-Fi-only switch, add a model (D-20, C-13) |
| Assistant | **Personas** (current) · **Memory** (count or Off) · **Knowledge Library** (count) | as today |
| General | **Language** (current) · **Voice & Sound** · **Siri & Shortcuts** | Voice & Sound: speaking rate with preview, listening sounds, answer sounds, haptics (C-04). Siri & Shortcuts: tip, Shortcuts link (C-08) |
| Privacy & Data | **Privacy Center** · **Lock with Face ID** (switch) · **Your Data** | Your Data: backup, restore, iCloud sync, storage, delete all chats, delete everything (C-06, C-15) |
| About | **Send Feedback** · **About AiGoodbye** | About: version, what the app promises, legal links, rate, and **Advanced** (creativity, context length, reset settings) (C-05, C-18) |

Why this order: it follows how often a thing is changed and how much it matters. The model decides everything else, so it is first and alone. Then what makes the assistant yours. Then how the app speaks and in which language. Then trust and safety of the data, together, because "where is my data" and "how do I delete it" are one question. Last, the things you look for once. What disappears from the top level: Help (one row, moved), Feedback (renamed and moved), AI Behavior (expert settings), Data (merged), the duplicate Privacy Policy link, nine footers.

### Side menu

Today, top to bottom: wordmark and close · New Chat · New Project + search icon · Recordings · Projects · Recent Chats (Today, Yesterday, ...) · Send Feedback · Settings card.

Proposed:

```
AiGoodbye                                   [x]     fixed
[ magnifier  Search chats                     ]     fixed, opens search
[        pencil  New Chat                     ]     fixed, the one primary button
----------------------------------------------      everything below scrolls
PROJECTS                                    [+]
  folder  Travel                             2
  folder  Work                               5
  Show All (when more than five)
TODAY
  Plan me a cozy Sunday morning           9:41
  What is the email address?              9:20
YESTERDAY
  ...
----------------------------------------------      fixed footer, one row
  waveform  Recordings  3            gear  Settings
```

Why: the menu's job is to get back to a chat, so the chats get the space (from about 35% of the height to about 70% on an iPhone 17). One primary action. Search is something people look for by reading, so it is a field with its name in it. New Project belongs to Projects. Recordings and Settings are places, not actions, so they sit apart from New Chat, and at the bottom where the thumb is. Send Feedback is not a daily destination: it lives in Settings and appears where something went wrong. In the sidebar (iPad, wide windows) the same list, without the close button.

### The composer's tools menu

Today (first item nearest the button): Photo Library · Take Photo · Document · Paste Image (when there is one) · Scan Document · Live Camera · Describe Surroundings | Translate · Record. Voice is the composer's trailing button and nowhere in the menu.

Proposed, three titled sections, nearest the button first:

| Section | Items |
|---|---|
| Attach | Photo Library · Take Photo · Choose File · Scan Document · Paste Image (when there is one) |
| For this message | Look Up Online (a toggle with a checkmark, only when the lookup is switched on in the Privacy Center) |
| Open | Voice Conversation · Translate · Record · Live Camera · Describe Surroundings |

Why: the menu mixes two kinds of thing, what to add to this message and which other mode of the app to open. Named sections say which is which. "Document" next to "Scan Document" reads as the same thing twice; "Choose File" says where it comes from. Voice is the app's best-known mode and should be findable by name, not only as an unlabeled waveform that disappears as soon as a letter is typed. The lookup is a property of the next message, so it sits with the things one does to a message and stops being a third round button.

### The chat's toolbar and title menu

Today: [menu] title / model · persona [cpu = Choose Model] [overflow: Regenerate · Persona > · Rename · Context | Export as Markdown · Export as PDF · Copy Conversation | Clear Chat].

Proposed toolbar: [menu] title / model · persona [New Chat] [overflow].

Proposed menu:

| Group | Items |
|---|---|
| How this chat answers | **Model** (current model as subtitle; opens the picker) · **Persona** (current as subtitle; submenu with checkmarks) |
| This chat | **Rename** · **Move to Project...** · **Share** (submenu: Copy as Text, Export as Markdown, Export as PDF) · **Chat Length** (the context meter) |
| Destructive | **Clear Chat** · **Delete Chat** |

Why: New Chat is the most frequent action in the app and deserves the bar. Model and persona are the two things that change every answer; with their current values as subtitles the menu doubles as a status display. Regenerate acts on one answer and lives on that answer. Three export rows fold into one Share. Delete was missing: a chat could be emptied from here but only deleted from the side menu.

---

## 8. Words

One style, applied to the English source (X-12). Because the English text is the key of the translations, changes are listed, not typed over: put them in `l10n-pending/<your-branch>.renames.json` as `{"old": "new"}`; the merge step renames the key and keeps the twelve translations, which do not change unless the meaning does.

- **Title case** for screen titles, buttons, menu items, row titles, section headers: "Your Data", "Answer Sounds", "Listening Sounds", "Speaking Rate", "iCloud Sync", "Back Up Now", "Restore from a Backup", "Delete Everything", "Not Now" (everywhere), "Ask Your Recordings", "Names and Words", "Start Recording", "Stop and Save", "Copy Transcript", "Copy Summary", "Summarize Again", "Project Memory", "Search Chats", "Hands-Free Conversation", "Keep Listening", "Keep the Audio", "Tap to Talk".
- **Sentence case** for descriptions, footers, placeholders, banners and alerts' messages.
- **Chat**, not conversation: "Delete Chat?", "This chat will be permanently deleted.", "Delete All Chats", "Copy as Text" (was Copy Conversation), "Start a Chat" (empty chat title; or drop the title for the wordmark, A-12), "Chats menu" (the menu button's VoiceOver label), "Your chats are locked". Voice Conversation keeps its name.
- **One name per thing**: "Models" (not "Manage Storage" and "Choose AI Model"); "Names and Words" (not "Get These Right" on the screen and "Names and words to get right" on the row); "Voice & Sound" (not "Speech" and "Feedback"); "Chat Length" (not "Context"); "Choose File" (not "Document").
- **No jargon on the surface**: tokens, context window, RAM, "4K", "8-bit" only on a model's expanded details and in Advanced. "1.8 GB · 3 GB RAM while active" becomes "1.8 GB download" with "Needs about 3 GB of memory while it runs" in the details.
- **Ellipsis**: the app writes three dots ("Message...", "Reading document..."). Keep it; do not mix in the single character.
- **Tone**: the app's voice is plain and first-hand ("Nothing is sent anywhere", "It can make those up"). Keep that. Cut second sentences that repeat the first, and every "Please".
---

## 9. Against the platform's current look

iOS 26 and 27 draw bars, menus, sheets and floating controls in Liquid Glass, round controls off into capsules and concentric corners, put search at the bottom, and expect content to run under the bars. Where the app goes with that it looks current for free; where it goes against it, it looks older than it is. What the pictures show:

| Where | What the app does | What the system does now | Item |
|---|---|---|---|
| Chat composer | A flat `.bar` background, a divider, three filled blue discs | Floating glass controls over content that scrolls under them | A-01 |
| Chat top edge | `.scrollEdgeEffectStyle(.hard)`; a coloured bubble shows through as a slab | A soft edge, or an opaque bar where content must not show | A-05 |
| Side menu footer | A hand-made "glass" card: `ultraThinMaterial`, white stroke, shadow, gradient gear | Real glass for floating controls; plain rows in lists | B-05 |
| Side menu as a whole | A custom drawer and sidebar (`MainView`), because the chat must keep its identity when an iPhone Duo folds | `NavigationSplitView` with a glass sidebar | Keep the custom container (the reason in `MainView` holds). Make it look like the system's: on regular width the list sits on `DS.Palette.backgroundGrouped` with the chat on `background`, no hairline, 26 pt leading corners on the chat pane. See B-27. |
| Closing a sheet | Checkmarks, a filled accent checkmark, "Done", "Cancel", X | A close button (`Button(role: .close)`) and a confirm button (`role: .confirm`) | X-06 |
| Buttons | Rounded rectangles of radius 10 to 14 with tinted fills | Capsules; one prominent button per context | X-05 |
| Chips over content | `Capsule().fill(.ultraThinMaterial)` ("Jump to latest", camera panels) | `glassEffect` | A-21, D-18 |
| Empty and "no results" | Five home-made layouts | `ContentUnavailableView` proportions | X-07 |
| Sheets with a decision | Glass at the medium detent with busy content behind the text | An opaque presentation background when the sheet is read, not glanced at | D-22 |
| Cards beside form sections | 10 to 16 pt corners next to the system's 26 pt sections | Concentric, large radii | X-09 |
| Toolbar items | Text-and-symbol buttons, overflow through `ToolbarOverflowMenu` on iOS 27 | The same | Already right; keep. The `cpu` symbol is the only weak point (A-13). |
| Search | `.searchable`, at the bottom on iOS 26 and later | The same | Already right. Hide it when there is nothing to search (C-12). |
| Menus | System `Menu` and `contextMenu` with symbols | The same | Already right; only regroup (section 7). |
| Tabs | None; one chat with a drawer | Tab bars for peer sections | Right for this app: there is one place, the chat, and modes that open over it. Do not add a tab bar. |
| Dynamic Type, VoiceOver | Careful and mostly complete (labels, combined elements, 44 pt targets in most places) | | Keep every one of them while restyling (guide, section 3). |

The short version for an engineer: do not draw what the system draws. Bars, menus, alerts, pickers, form rows and switches stay untouched; `DS` styles only what is the app's own (the composer, messages, cards, banners, buttons inside content, empty states).
---

## 10. Index of items

Every item, for ticking off. Severity as defined at the top.

| Package | Items | Critical | High | Medium | Low |
|---|---|---|---|---|---|
| Across the app (every package) | 13 | 1 | 5 | 6 | 1 |
| A · Chat, composer, messages | 27 | 3 | 8 | 11 | 5 |
| B · Side menu, projects, search, first run | 27 | 2 | 7 | 11 | 7 |
| C · Settings | 23 | 0 | 3 | 15 | 4 |
| D · Voice, translate, recorder, camera, models | 26 | 1 | 6 | 11 | 8 |

### Across the app (every package)

| ID | Severity | What |
|---|---|---|
| X-01 | High | Three blues, none of them the app's |
| X-02 | High | The interface carries nothing of the icon |
| X-03 | Critical | Text colours that fail contrast |
| X-04 | High | Sentences in caption type |
| X-05 | High | Buttons are improvised |
| X-06 | High | Four ways to close a sheet |
| X-07 | Medium | Five empty states |
| X-08 | Medium | Banners, chips and notices each have their own look |
| X-09 | Medium | Radii and spacing are free-hand |
| X-10 | Medium | Animation ignores Reduce Motion in most places |
| X-11 | Medium | Symbols: mixed weights, sizes and meanings |
| X-12 | Medium | Capitalisation and terms drift |
| X-13 | Low | Readable width is set by hand |

### A · Chat, composer, messages

| ID | Severity | What |
|---|---|---|
| A-01 | High | The composer is a flat bar under glass bars |
| A-02 | Medium | With several lines the buttons float in the middle |
| A-03 | Medium | A third blue disc with no words |
| A-04 | Medium | A waiting attachment is a grey band with a blue-framed tile |
| A-05 | High | A blue slab under the top bar |
| A-06 | Medium | Five different status strips above the composer |
| A-07 | High | The assistant's answer is a grey slab |
| A-08 | Critical | Tables are shown as raw markup |
| A-09 | High | Lists, headings and quotes are barely typeset |
| A-10 | Medium | A timestamp under every message, in the faintest type |
| A-11 | Critical | White on system blue |
| A-12 | High | The empty chat is a settings list under a stock glyph |
| A-13 | High | No New Chat button in the chat |
| A-14 | Medium | The title menu mixes levels |
| A-15 | Medium | The context meter speaks in tokens and can show a full bar for nothing |
| A-16 | Critical | Memory suggestions are faint and push the answer away |
| A-17 | Medium | The file a question is about is a grey caption |
| A-18 | Medium | Three hand-made banners |
| A-19 | Low | The typing indicator is three grey dots in a grey pill |
| A-20 | Low | "Used 2 memories" is caption 2 |
| A-21 | Low | "Jump to latest" uses the old material |
| A-22 | Low | The project chip is a third chip design |
| A-23 | Low | The summary marker |
| A-24 | Medium | The tools menu |
| A-25 | High | At the largest text size a message is two words wide |
| A-26 | High | At the largest text size the bottom third of the chat is chrome |
| A-27 | Medium | In Dark Mode the status strips have no edge |

### B · Side menu, projects, search, first run

| ID | Severity | What |
|---|---|---|
| B-01 | Medium | The header is the only brand moment, and it is off-brand |
| B-02 | High | The chats get a third of the menu |
| B-03 | High | The button block mixes what you do with where you go, in tinted text |
| B-04 | Medium | Search is a 44 pt square with a magnifying glass |
| B-05 | High | The footer is two more visual languages |
| B-06 | Medium | Project rows speak a different language than chat rows |
| B-07 | Medium | Chat rows are tall, headed twice, and include an empty chat |
| B-08 | Medium | The drawer springs for everyone |
| B-09 | Low | Move to Project is a nearly empty sheet |
| B-10 | Low | Deleting says "conversation" |
| B-11 | Medium | A project opens as a long form with a status list that looks like options |
| B-12 | Critical | A project's chats are pale blue on white |
| B-13 | Medium | Every row is an accent link |
| B-14 | Low | Rename and Delete sit at the bottom of the form |
| B-15 | Low | The prompt preview is footnote text in grey boxes |
| B-16 | Low | `TextEntrySheet` and the instructions editor |
| B-17 | High | Search results are set in the smallest type |
| B-18 | Low | Search closes with a checkmark |
| B-19 | High | The first screen is a logo in a black box and a wall of cards |
| B-20 | Critical | White on periwinkle |
| B-21 | Medium | Setup, step 1: a multiple choice drawn as radio buttons |
| B-22 | High | Setup, step 2: the download is the palest thing on the screen |
| B-23 | Medium | Setup's model list is a third list design |
| B-24 | Low | The lock screen |
| B-25 | High | At the largest text size the agreement covers the first screen |
| B-26 | Medium | The app's name breaks into syllables |
| B-27 | Medium | On an iPad the sidebar is the phone's drawer, parked |

### C · Settings

| ID | Severity | What |
|---|---|---|
| C-01 | High | Eleven sections, four and a half screens, in no order a user would guess |
| C-02 | Medium | Half the rows have an icon, in three styles |
| C-03 | Medium | "Help" is the second section |
| C-04 | Medium | A section called "Feedback" that is not feedback |
| C-05 | Medium | Model internals in the main list |
| C-06 | Medium | Data is deleted in two places, under two names |
| C-07 | Low | Nine footers |
| C-08 | Low | Siri & Shortcuts is the loudest block |
| C-09 | Low | A link that leaves the app sits between toggles; About hides under Privacy |
| C-10 | Medium | Personas describe themselves with their prompt |
| C-11 | Medium | The chosen icon is marked by colour alone |
| C-12 | Medium | Memory: one section per fact, a search bar over nothing, a header called "Add" |
| C-13 | High | Manage Storage does not show sizes and repeats the picker in another design |
| C-14 | Low | Add a Model |
| C-15 | Medium | Your Data explains itself in walls of grey |
| C-16 | Medium | Backup's main action is a list row; Cancel is a word |
| C-17 | Medium | The Privacy Center is five screens of equal weight |
| C-18 | Medium | About: links you cannot hit, paragraphs you will not read |
| C-19 | Medium | Destructive rows are system red on white |
| C-20 | reference | Knowledge Library |
| C-21 | High | Switch rows at the largest text size |
| C-22 | Medium | Value rows at the largest text size |
| C-23 | Medium | Sliders with words at their ends |

### D · Voice, translate, recorder, camera, models

| ID | Severity | What |
|---|---|---|
| D-01 | High | The one screen that should be the icon come to life is grey and green discs |
| D-02 | High | Idle looks like "microphone off" |
| D-03 | High | "Tap to talk" twice, and the control is a text link |
| D-04 | Medium | An unlabeled loop symbol in the bar |
| D-05 | Medium | A third way to show a conversation |
| D-06 | Medium | Three modes, two presentations |
| D-07 | Medium | Three button styles in one cluster |
| D-08 | Low | Its own empty state |
| D-09 | Low | The timer is a fixed-size font |
| D-10 | High | "Start recording" has two looks, and neither is the primary one |
| D-11 | Low | "Keep the audio" hangs under the main button |
| D-12 | Medium | In Recordings the main action is a small glyph |
| D-13 | Medium | A recording's summary lies on the bare page, above a list of six commands |
| D-14 | Low | Action rows are primary here and accent in Projects |
| D-15 | Medium | "Ask your recordings" has a composer of its own |
| D-16 | Low | The word list changes its name on the way in |
| D-17 | Low | Two "no camera" states |
| D-18 | Low | Describe Surroundings and Live Camera |
| D-19 | High | A model row is seven lines of small print and four kinds of mark |
| D-20 | High | Four model lists |
| D-21 | Low | "Recommended" is an outlined caption 2 capsule |
| D-22 | Medium | The download question is asked over whatever is behind it |
| D-23 | Medium | Download progress inside a row is a fourth progress design |
| D-24 | Critical | At the largest text size a model's name is broken into letters |
| D-25 | Medium | At the largest text size the recorder's controls cover its explanation |
| D-26 | Medium | On an iPad, voice and the recorder run edge to edge |
