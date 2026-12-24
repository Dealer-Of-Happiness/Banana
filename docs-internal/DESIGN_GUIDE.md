# AiGoodbye 4.0 design guide

For the four engineers of the polish wave. `DESIGN_AUDIT.md` says what is wrong on each screen and what to do about it; this says how: the design system, the rules, the checklist every screen has to pass, and which screens are yours.

Read in this order: sections 1 to 4 here (ten minutes), your package in section 6, then your items in the audit. Open `Views/Settings/KnowledgeLibraryView.swift` beside it: that screen is already converted and is the pattern for the rest.

## 1. Before the four start (integrator, one commit)

1. Merge `feat/design-system` into `release/3.0`. It adds files and changes one screen (`KnowledgeLibraryView.swift`); nothing else looks different yet.
2. Set the app's tint, so that everything SwiftUI tints by itself (navigation links, pickers, text buttons, the cursor) is the app's colour from the first day and the four do not each do it: in `App/AIGoodbyeApp.swift` add `.tint(DS.Palette.accent)` to the root view inside `LanguageAwareRoot`, and set `Assets.xcassets/AccentColor.colorset` to light `#5B43E6`, dark `#B8ACFF` (the widgets and the share extension read the asset, not the modifier).
   The accent is the icon's violet. That is a change of the app's colour and the owner should see it once on a device before the four build on it (`ds-gallery-light.png`, `ds-gallery-dark.png`, `reference-library-light.png` show it). If the answer is "stay blue", change the hex values of `accent`, `accentFill` and `accentSoft` in `DesignSystem+Palette.swift` to a blue that keeps `DesignSystemContrastTests` green; nothing else depends on the hue.
3. Merge `l10n-pending/*.json` (this branch adds `feat-design-system.json`) into the string catalog. Until that is done the screens of the last two waves are half English in every language (`de-first-03-setup.png`, `ja-first-01-terms.png`: German and Japanese titles over English text), and nobody can judge a localized layout.
4. Run `docs-internal/tools/design-tour.sh <simulator> light --fresh --out /tmp/aig/design/base` once, so the four have a "before" that already has the tint.

## 2. The design system in one page

Everything is in `AIGoodbye/Views/Common/`:

| File | What is in it |
|---|---|
| `DesignSystem.swift` | `DS.Space`, `DS.Radius`, `DS.shape(_:)`, `DS.Size`, `DS.TextRole`, `DS.Symbol`, `DS.Elevation`, `DS.Motion`, `DS.Transition` |
| `DesignSystem+Palette.swift` | `DS.Palette`: every colour, light, dark and Increase Contrast |
| `DesignSystem+Modifiers.swift` | `.dsText`, `.dsCard`, `.dsGlass`, `.dsElevation`, `.dsTouchTarget`, `.dsReadableWidth`, `.dsScreenMargin`, `.dsAnimation`, `.dsRepeatingAnimation`, `@Environment(\.dsAnimate)` |
| `DesignSystem+Buttons.swift` | `.dsPrimary`, `.dsSecondary`, `.dsDestructive`, `.dsQuiet`, `.dsIcon`, `.dsRow` |
| `DesignSystem+Components.swift` | `DSIconTile`, `DSSectionHeader`, `DSSettingsRow`, `.toggleStyle(.dsAdaptive)`, `DSListRow`, `DSChip`, `DSBadge`, `DSFlow`, `DSSelectionMark`, `DSEmptyState`, `DSBanner`, `DSSheetHeader`, `DSLoadingRow`, `DSProgressRow`, `DSWordmark`, `DSCloseToolbarItem`, `DSConfirmToolbarItem` |
| `DesignSystem+Gallery.swift` | `DSGallery`: all of it on one page, with previews |

Open the previews of `DesignSystem+Gallery.swift` in Xcode to see everything, or look at `/tmp/aig/design/before/ds-gallery-light.png` and `-dark.png`.

### Tokens

| You need | Use | Values |
|---|---|---|
| A gap or padding | `DS.Space.xxs / xs / s / m / l / xl / xxl / xxxl` | 2, 4, 8, 12, 16, 24, 32, 48 |
| Corners | `DS.shape(DS.Radius.small / control / card / panel)`; buttons and chips are capsules | 8, 12, 20, 26, continuous |
| Text | `.dsText(.display / .title / .sectionTitle / .body / .bodyStrong / .detail / .support / .groupHeader / .meta / .badge / .code)` | Dynamic Type styles; sets the colour too |
| A colour | `DS.Palette.accent`, `.accentFill` + `.onFill`, `.accentSoft`, `.textPrimary`, `.textSecondary`, `.background`, `.backgroundGrouped`, `.surface`, `.surfaceGrouped`, `.surfaceInset`, `.separator`, `.danger`, `.dangerFill`, `.dangerSoft`, `.warning`, `.warningSoft`, `.success`, `.successSoft`, `.project`, `.bubbleUser`, `.onBubbleUser`, `.bubbleAssistant`, `.recording`, `.brandGradient` | all pass AA where they are meant to be used; `DesignSystemContrastTests` checks |
| A size | `DS.Size.touchTarget` 44, `.rowIcon` 24, `.iconTile` 30, `.featureTile` 44, `.hero` 56, `.readableWidth` 640, `.chatWidth` 760 | scale icon sizes with `@ScaledMetric`, the components already do |
| An animation | `animate(.quick / .standard / .spatial) { }`, `.dsAnimation(_, value:)`, `.dsRepeatingAnimation(value:)`, `DS.Transition.rise / pop(reduceMotion:)` | 0.15 s, 0.25 s, spring 0.35 s, 0.6 s loop; all follow Reduce Motion |

### Which surface, which text

| The screen is | Its background | A card on it | Something inside the card |
|---|---|---|---|
| plain (chat, side menu, voice) | `DS.Palette.background` | `.dsCard()` = `surface` | `.dsCard(.inset)` |
| grouped (`Form`, `List`, a screen made of cards) | `DS.Palette.backgroundGrouped` (the system does it for `Form`) | `.dsCard(.grouped)` = `surfaceGrouped` | `.dsCard(.inset)` |

On any of these: `textPrimary` for what is read, `textSecondary` for what supports it, `accent` for what can be tapped. On a tinted background (`accentSoft`, `dangerSoft`, ...): `textPrimary` or the tint's own colour, never `textSecondary` for a sentence. On `accentFill` and `dangerFill`: `onFill` only.

### Components, with the one line you need

```swift
// The one main action of a screen, and its companions
Button("Download") { ... }.buttonStyle(.dsPrimary)
Button("Other Models") { ... }.buttonStyle(.dsSecondary)
Button("Not Now") { ... }.buttonStyle(.dsQuiet)
Button("Delete Everything") { ... }.buttonStyle(.dsDestructive)            // does it
Button("Delete All Recordings") { ... }.buttonStyle(.dsDestructive(solid: false)) // asks first
Button { send() } label: { Image(systemName: "arrow.up") }
    .buttonStyle(.dsIcon(.filled)).accessibilityLabel(Text("Send message"))
// .compact for buttons inside rows and banners: .buttonStyle(.dsPrimary(.compact))

// A row of Settings or of any list of destinations and switches
NavigationLink { MemoryView() } label: {
    DSSettingsRow("Memory", systemImage: "brain.head.profile", value: Text("3 remembered"))
}
Toggle(isOn: $on) { DSSettingsRow("Answer Sounds", systemImage: "speaker.wave.2", tint: .neutral,
                                  detail: Text("A short tone when the AI starts and finishes.")) }
    .toggleStyle(.dsAdaptive)   // at the largest text sizes the switch moves under the label
Button(role: .destructive) { ask() } label: {
    DSSettingsRow("Remove All Documents", systemImage: "trash", tint: .danger)
}

// A row of a custom list (side menu, search results), in a button
Button { open(chat) } label: {
    DSListRow(title: Text(chat.displayTitle), subtitle: Text(chat.previewText),
              meta: Text(chat.updatedAt.aigRelative()), isSelected: isCurrent)
}.buttonStyle(.dsRow)

// A header above a group in a custom list
DSSectionHeader("Projects") { Button { add() } label: { Image(systemName: "plus") }
    .buttonStyle(.dsIcon).accessibilityLabel(Text("New Project")) }

// Nothing here yet
DSEmptyState(systemImage: "waveform", title: "No recordings yet",
             message: "Record a meeting, lecture or appointment.",
             actionTitle: "Start Recording") { start() }

// A message in the page
DSBanner(.error, message: Text(error.message), actionTitle: Text("Try Again"),
         action: { retry() }, onDismiss: { animate { banner = nil } })
DSBanner(.info, message: Text("Small models often get facts wrong."))

// Work in progress
DSLoadingRow("Reading document...")
DSProgressRow(title: Text("Downloading \(name)"), detail: Text(figures), progress: fraction) {
    Button { pause() } label: { Image(systemName: "pause.fill") }
        .buttonStyle(.dsIcon(.soft)).accessibilityLabel(Text("Pause"))
}

// Small labels
DSChip("Recommended", systemImage: "checkmark.seal", tint: .success)
DSBadge(Text("\(count)"))
DSFlow { DSChip("Instructions"); DSChip("3 notes"); DSChip("2 files") }  // wraps, never squeezes
DSSelectionMark(isOn: isChosen)                    // one of many: a checkmark
DSSelectionMark(isOn: picked, kind: .multiple)     // any of many: a filled circle

// The top of a sheet that asks something
DSSheetHeader(systemImage: "arrow.down.circle", title: Text("Download \(model.name)?"),
              message: Text(reason))

// A sheet's bar
.toolbar { DSCloseToolbarItem { dismiss() } }                                  // only shows
.toolbar { DSCloseToolbarItem { dismiss() }
           DSConfirmToolbarItem("Save", isEnabled: canSave) { save() } }       // edits

// A floating control over content (composer, "Jump to latest")
HStack { ... }.dsGlass(in: DS.shape(DS.Radius.panel))

// Animation that respects Reduce Motion
@Environment(\.dsAnimate) private var animate
animate(.standard) { viewModel.errorBanner = nil }
```

### If something is missing

If a screen needs a token or component that is not there, do not write a local one. Add it to the design system in a small separate commit on your branch (`DesignSystem+Components.swift` is append-only for you: add, do not change what exists), with a usage comment, a preview in the gallery, and, for a colour, a line in `DesignSystemContrastTests`. Say so in your final report so the four additions can be reconciled.

## 3. Do and do not

**Do**

- Pick every number from `DS.Space` and `DS.Radius`, every colour from `DS.Palette`, every font through `DS.TextRole`.
- Give a screen exactly one `.dsPrimary` button, or none.
- Use the system's own pieces where it has one: `Form` and `List` for settings-like screens, `Menu`, `confirmationDialog`, `ContentUnavailableView.search` for "no results", the navigation bar and its buttons as they come (they are Liquid Glass; do not restyle them), `.searchable`.
- Use `.dsGlass` only for controls that float over scrolling content.
- Set text colour explicitly inside buttons (`.dsText(...)` does), because a button's tint repaints `.secondary` into a pale accent.
- Keep every accessibility label, hint, value, trait, identifier and keyboard shortcut that exists. They were hard won (see the comments). When you replace a view by a component, carry them over.
- Keep the comments that explain why something is the way it is; when your change makes one untrue, rewrite it.
- Keep toolbar items as `Button("Title", systemImage:)`: on an iPhone Duo held closed only items with a symbol appear in the bar.
- Photograph before and after (section 7) and look at both.

**Do not**

- No `.blue`, `.red`, `.green`, `.orange`, `.yellow`, `.purple`, `Color.accentColor`, `Color(.systemGray...)`, `Color.tintedBlue`, `Color.tintedRed`, `Color.solidRed` in your files when you are done. (`ReadableTint.swift` is deleted by the integrator once nobody uses it.)
- No `.font(.caption)` or `.caption2` on a sentence. No `.font(.system(size:))` with a literal size; a symbol that has to be a particular size takes it from `@ScaledMetric`, as `DSIconTile` and `DSEmptyState` do.
- No `.foregroundStyle(.secondary)` or `.tertiary` on text that has to be read: `DS.Palette.textSecondary`.
- No `RoundedRectangle(cornerRadius: 12)`: `DS.shape(DS.Radius.control)`.
- No `.ultraThinMaterial`, `.regularMaterial` or `.bar` as a background you add yourself: either a palette surface or `.dsGlass`.
- No gradient outside the four brand places (wordmark, empty-chat hero and empty states, voice ring, first run).
- No bare `withAnimation { }` and no `.animation(...)` without the Reduce Motion check: use the `ds` versions.
- No checkmark as a close button. No "Done" text button. See X-06.
- No new colour, size or font literal "just here".
- Do not change what a screen does. This wave changes how screens look and where things are found. A fix that needs new behaviour (a new sheet, a moved command) is fine when the audit asks for it; anything else goes in your report as a suggestion.
- Do not edit `Localizable.xcstrings`, `project.pbxproj`, files of another package, or the design system's existing declarations.

## 4. The checklist every screen has to pass

Tick these for each screen you touch, in this order. The tour makes most of them a matter of looking at a picture.

1. **Tokens only.** `grep -nE "\.(blue|red|green|orange|yellow|purple)\b|systemGray|cornerRadius: [0-9]|\.padding\([^)]*[0-9]|\.font\(\.(caption|system)|foregroundStyle\(\.(secondary|tertiary)\)|withAnimation ?\{|ultraThinMaterial" <your file>` prints nothing you cannot justify in one sentence.
2. **Contrast.** Every text colour is a palette text colour on a palette surface it is allowed on (the table in section 2). If you put text on something else (a photo, the camera), measure it: 4.5:1 for text, 3:1 for symbols.
3. **Light and dark.** Look at the screen in `light-...` and `dark-...`. Nothing disappears, no surface is the same colour as the one under it, no shadow is the only thing separating two surfaces.
4. **The largest text size.** Run the tour with `--size UICTContentSizeCategoryAccessibilityXXXL` and look: no text is cut with "...", clipped by a fixed height, or overlapped; rows grow; side-by-side things stack (`ViewThatFits`, or `dynamicTypeSize.isAccessibilitySize`); a row of chips or compact buttons is a `DSFlow`, not an `HStack`; a switch with a long label uses `.toggleStyle(.dsAdaptive)`; nothing that matters needs horizontal scrolling. Fixed frames around text are a bug: use `minHeight`.
5. **Long languages.** Look at the `de-...` pictures (and `ja-...` for line breaking): buttons do not truncate ("Unterhaltung löschen" has to fit), two buttons side by side stack when they do not fit, titles may wrap to two lines, nothing is sized for the English word.
6. **Touch targets.** Everything that can be tapped is at least 44 by 44 pt: `.dsTouchTarget()` on small glyphs, `DSSettingsRow` and the button styles already are. Two targets are never closer than 8 pt.
7. **VoiceOver.** Turn it on in the Simulator (or use the Accessibility Inspector) and swipe through the screen once: the order is the reading order; every control says what it does (a symbol-only button has a label); decorative images are hidden; a row is one element unless it has more than one control; headers have the header trait; selected things say "selected"; a value that changes says its value. Run `AIGoodbyeUITests/AIGoodbyeAccessibilityAudit` for your screens.
8. **Reduce Motion.** With it on (Simulator: Settings, Accessibility, Motion), nothing slides, springs or loops; things fade or appear. Search your files for `repeatForever` and `.spring(`.
9. **iPad and landscape.** Look at `ipad-...` and `light-landscape-...`: content is a column (`.dsReadableWidth()`), not a line 1000 pt long; nothing important is below the fold of a landscape phone; sheets that are small cards on an iPad still show their content.
10. **Identity and hierarchy.** One primary action; the first thing the eye lands on is the most important thing; the screen looks like the reference screen's sibling.
11. **Build and tests.** Zero warnings in project code; the unit tests green (apart from the three known `ProjectScreenLogicTests`); the UI tests that passed on `release/3.0` on your simulator still pass. Labels the UI tests look for are listed by `grep -rhoE '(buttons|staticTexts|navigationBars|switches)\["[^"]+"\]' AIGoodbyeUITests | sort -u`: when you rename one of them (X-12), update the test in the same commit.

### 4a. The narrow screen with large text (added in 4.0.1)

Point 4 of the checklist looked at the accessibility sizes, and every layout asked `dynamicTypeSize.isAccessibilitySize` before it put two things side by side. That left out the people the question was for: an iPhone SE with Settings, Display & Brightness, Display Zoom set to Larger Text is 320 points wide, and with the largest ordinary text size (not an "accessibility" one) every side-by-side layout stayed as it was. A tester's first pictures of 4.0: cards two to a row with "Umge-bung beschrei-ben", a title bar reading "Neuer C...", a button "Diesen Chat be...", a row title "Netzwerkanfr...".

Ask how much room there is, not which size the text is:

```swift
@DSRoom private var room              // the window's width and the text size (DesignSystem+Room.swift)
if room.isTight { under } else { beside }   // tight: under 300 pt of default-size text, and every accessibility size
```

`DSSettingsRow`, `.toggleStyle(.dsAdaptive)`, `DSListRow`, `DSChip`, `DSSlider` and the Settings rows already do. With it come:

| You need | Use |
|---|---|
| A title whose words are never broken to fill a line | `DSWords(title).dsText(.bodyStrong)` |
| A tile beside words that may run to many lines | `DSTileBeside(firstLineMiddle:) { tile; words }` (in `DSSettingsRow` already) |
| A half-height sheet | `.dsHalfSheet()` in place of `.presentationDetents([.medium, .large])` |
| A screen that scrolls under its bar | `.dsSolidBar()` (grouped) or `.dsSolidBar(DS.Palette.background)` after `.navigationTitle` |
| A screen's name between two bar buttons | `.dsFittedBarTitle("Name")` beside `.navigationTitle("Name")` |

A button's label is never cut: the capsule styles give it the lines it needs. Do not put `.lineLimit(1)` on a button's label or a row's title.

To look: the Simulator has no Display Zoom and no 320 point device, so launch with `AIG_TEST_WIDTH=320` in the environment (debug builds; `Views/Common/TestScreenSize.swift`) and `-UIPreferredContentSizeCategoryName UICTContentSizeCategoryXXXL -AppleLanguages "(de)"`. To keep it fixed: `AIGoodbyeUITests/AIGoodbyeNarrowLargeTextTests` walks every screen that way, reads each picture back and fails on a line that ends in an ellipsis the app's own text does not have. Add a stop for every new screen.

## 5. Strings

- New text: `Text("English text")` or `L10n.text("English text")` as the code around it does, and the twelve translations in `l10n-pending/<your-branch>.json`, shaped `{"English text": {"de": "...", "fr": "...", ...}}`, informal "du" in German.
- Renamed text (capitalisation, "chat" for "conversation", section 8 of the audit): keep using the new English text in code and list the change in `l10n-pending/<your-branch>.renames.json` as `{"Old text": "New text"}`. The translations move with the key; add an entry to the first file only when the meaning changed.
- Components take `Text` or `LocalizedStringKey`. A file name, a model name or anything else that is data goes in as `Text(verbatim:)`.
- Previews and the gallery use `Text(verbatim:)` so sample text never reaches the string catalog.
- No em dash or en dash in any string or comment.

## 6. The four work packages

No file is in two packages. If your item needs a line changed in a file that is not yours, the owner makes the change; ask in the hand-over notes, it is one line each time and they are listed below. Each package also applies X-01 to X-13 in its own files.

### A · Chat, composer and messages

**Files:** `Views/Chat/ChatView.swift`, `MessageBubble.swift`, `MarkdownText.swift`, `ChatMemoryViews.swift`, `QuickActionButton.swift`, `SelectableTextSheet.swift`, `DocumentPickerView.swift`, `DocumentScannerView.swift`, `ReviewPrompter.swift`, the composer and message files `feat/chat-ui` adds (`ComposerAttachmentStrip.swift` and whatever else it brings into `Views/Chat/`), `Views/Projects/ProjectChatChip.swift`. `ChatViewModel*.swift` only where a view change needs it.

**Items:** A-01 to A-24, A-25 to A-27 (found in the dark, largest-text, German, Japanese and iPad runs, or in code).

**Order:** A-05 and A-11 first (one hour, and every picture of the chat improves); then the composer A-01 to A-04 and A-06 as one piece of work; then messages A-07 to A-10, A-16, A-17; then toolbar and menus A-13 to A-15, A-24; then A-12; the rest.

**You give others:** the composer panel as a small view (`ComposerPanel`: glass, field, trailing button) for D-15 and D-18; the one-line change that presents Translate as a full-screen cover (D-06). **You need from others:** nothing.

**Biggest risk:** `ChatView.messagesScrollView` has a history (read its comments): scroll-to-bottom must not be animated, the transcript has one scroll target. Change how messages look, not how the list scrolls. Run `AIGoodbyeEndToEndTests` and `AIGoodbyeUITests` before and after.

### B · Side menu, projects, search, onboarding and terms

**Files:** `Views/Menu/SideMenuView.swift`, `ChatSearchView.swift`, `Views/Projects/*` except `ProjectChatChip.swift` (A) and `MemoryFactViews.swift` (C), `Views/Onboarding/SetupView.swift`, `TermsView.swift`, `LegalText.swift`, `Views/Common/TextEntrySheet.swift`, `App/MainView.swift`, and in `App/AIGoodbyeApp.swift` the lock screen only.

**Items:** B-01 to B-24, B-25 to B-27 (found in the dark, largest-text, German, Japanese and iPad runs, or in code).

**Order:** the side menu B-01 to B-08 as one piece (it is the layout of section 7 of the audit); then B-12 and B-11, B-13, B-14; then search B-17; then first run B-19 to B-23; the rest.

**You need from others:** `ModelRow` from D (D-20) for B-22 and B-23; until it is there, do everything else in Setup and leave the model list. **You give others:** nothing.

**Biggest risk:** the side menu's two layouts (`standardLayout`, `accessibilitySizeLayout`, `scrollsAsOne`) exist because of real reports from an iPhone SE with large text. Check the AX5 pictures on the smallest simulator you have (`AIGoodbyeSmallDeviceTests`, `AIGoodbyeLargeTextLayoutTests`). `AIGoodbyeProjectsTests` look for many labels in the project screen: rename with care (guide, section 4, point 11).

### C · Settings and its screens

**Files:** `Views/Settings/SettingsView.swift`, `MemoryView.swift`, `PersonasView.swift`, `ModelsSettingsView.swift`, `AddCustomModelView.swift`, `PrivacyCenterView.swift`, `YourDataView.swift`, `KnowledgeLibraryView.swift` (already converted; yours to maintain), `Views/Projects/MemoryFactViews.swift`, `Views/Common/FeedbackMail.swift`. New files for the new sub-screens (`VoiceAndSoundView.swift`, `AdvancedSettingsView.swift`, `SiriShortcutsView.swift`) go in `Views/Settings/`.

**Items:** C-01 to C-19, C-21 to C-23 (found in the dark, largest-text, German, Japanese and iPad runs, or in code). C-20 is the finished reference.

**Order:** C-01 with C-02 to C-09 as one piece (the regrouping, section 7 of the audit); then C-12, C-10, C-11; then C-15, C-16; then C-17, C-18; C-13 when `ModelRow` has arrived; the rest.

**You need from others:** `ModelRow` from D for C-13. **You give others:** nothing.

**Biggest risk:** Settings is presented from `SideMenuView` and its presentation flag lives in `AppState` so that changing the language does not close it; `PrivacySection`'s lock toggle authenticates before switching off; `YourDataView` runs backups and restores. Move rows, do not rewrite what they do. `AIGoodbyeYourDataTests` and `AIGoodbyeReliabilityScreens` walk these screens by label.

### D · Voice, translate, recorder, camera and models

**Files:** `Views/Chat/VoiceModeView.swift`, `TranslateModeView.swift`, `LiveCameraView.swift`, `SceneDescriptionView.swift`, `PhotoCaptureView.swift`, `ModelSelectionView.swift`, `ModelDownloadConsentSheet.swift`, `Views/Recorder/RecorderView.swift`, `RecordingsView.swift`, `RecordingsAskView.swift`, `VocabularyView.swift`, and the new `Views/Common/ModelRow.swift`.

**Items:** D-01 to D-23, D-24 to D-26 (found in the dark, largest-text, German, Japanese and iPad runs, or in code).

**Order:** D-20's `ModelRow` first, in its own commit, and tell B and C; then models D-19, D-21 to D-23; then voice D-01 to D-05; then recorder and recordings D-09 to D-16; then translate D-06 to D-08; camera D-17, D-18.

**You need from others:** `ComposerPanel` from A for D-15 and D-18 (or copy it), and A's one-line change for D-06. **You give others:** `ModelRow`.

**Biggest risk:** these screens hold a microphone or a camera. The recorder is crash-safe by construction (see its comments) and voice mode's states were tuned over many reports: change what is drawn for a state, never when a state changes. `feat/mac-app` edits `LiveCameraView.swift`; rebase before you start it. `RecorderTourUITests` and the voice tests in `AIGoodbyeEndToEndTests` are your safety net.

### Done means

For every screen you touched: the checklist of section 4 ticked; "after" pictures in `/tmp/aig/design/after/` for light, dark, AX5 and German, looked at next to the "before"; unit tests green; your final report lists each audit ID as done, changed (and how) or not done (and why), the strings you added or renamed, anything you added to the design system, and every line you needed in another package's file.

## 7. Tools

```
# build once
xcodebuild build-for-testing -project AIGoodbye.xcodeproj -scheme AIGoodbye \
  -destination "id=$SIM" -derivedDataPath $DD -skipMacroValidation -skipPackagePluginValidation

# all screens, light, from a fresh install (first run and empty states need it)
docs-internal/tools/design-tour.sh $SIM light --fresh --dd $DD --out /tmp/aig/design/after

# one area in dark, the largest text, German
docs-internal/tools/design-tour.sh $SIM dark  --dark --only test06Settings --dd $DD --out /tmp/aig/design/after
docs-internal/tools/design-tour.sh $SIM axxxl --size UICTContentSizeCategoryAccessibilityXXXL --only test06Settings --dd $DD --out /tmp/aig/design/after
docs-internal/tools/design-tour.sh $SIM de    --lang de --only test06Settings --dd $DD --out /tmp/aig/design/after

# the component gallery, the reference screen and the Markdown sample
TEST_RUNNER_AIG_DESIGN_SNAPSHOTS=1 TEST_RUNNER_AIG_TOUR_DIR=/tmp/aig/design/after \
  xcodebuild test-without-building ... -only-testing:AIGoodbyeTests/DesignSystemSnapshotTests

# fourteen main screens without the UI test runner (launch arguments and `simctl io`),
# three minutes per look; for a quick check, and for when the Mac is too busy for XCUITest
docs-internal/tools/design-quickshots.sh $SIM dark --dark --out /tmp/aig/design/after
docs-internal/tools/design-quickshots.sh $SIM axxxl --size UICTContentSizeCategoryAccessibilityXXXL --out /tmp/aig/design/after
docs-internal/tools/design-quickshots.sh $IPAD ipad --app $DD/Build/Products/Debug-iphonesimulator/AIGoodbye.app

# side by side, four to a sheet, for looking at many pictures quickly
python3 docs-internal/tools/montage.py /tmp/sheet.jpg 400 /tmp/aig/design/before/light-chat-0*.png
# landscape captures come out portrait-shaped; turn them
python3 docs-internal/tools/rotate.py '/tmp/aig/design/after/*-landscape-*.png'
```

The tour's tests are one per area (`test01FirstRun`, `test02EmptyStates`, `test03Chat`, `test04Composer`, `test05MenuAndProjects`, `test06Settings`, `test07Features`, `test08Landscape`), plus `test09Essentials`, about thirty main screens in one test for a run in another look. When you move or rename something the tour taps (the list is at the top of each test), update the tour in the same commit: it is how the next person checks your work. Add a stop for every new screen you create.

Two things learned while making the "before" set, so you do not learn them again. On a Mac that is busy with other builds the UI test runner waits a minute for the app to become idle at every step and then stalls; run the tour when the machine is quiet, one simulator at a time. And a Simulator that has been interrupted in the middle of a test can stop launching apps while still saying "Booted": `xcrun simctl shutdown`, `boot`, `bootstatus -b`, wait half a minute, then go on.

What the tour cannot show, check by hand on a device before you report done: Liquid Glass over real content while scrolling, the camera screens, haptics, a real model's streaming speed, VoiceOver.
