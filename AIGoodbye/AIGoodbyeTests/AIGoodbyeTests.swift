//
//  AIGoodbyeTests.swift
//  AIGoodbyeTests
//
//  Unit tests for the v3.0 engine logic.
//

import Testing
import Foundation
import UIKit
import SwiftUI
import Speech
import MLXLMCommon
import Hub
@testable import AIGoodbye

struct HistoryTrimmingTests {

    @Test func keepsRecentMessagesWithinBudget() {
        let history: [(role: String, content: String)] = (0..<40).map {
            (role: $0 % 2 == 0 ? "user" : "assistant", content: "Message \($0) " + String(repeating: "x", count: 500))
        }
        let trimmed = MLXService.trimHistory(history, tokenBudget: 4096)

        #expect(!trimmed.isEmpty)
        #expect(trimmed.count < history.count)
        // Most recent message must survive.
        #expect(trimmed.last?.content.hasPrefix("Message 39") == true)
        // Order preserved.
        let indices = trimmed.compactMap { entry in
            Int(entry.content.split(separator: " ")[1])
        }
        #expect(indices == indices.sorted())
    }

    @Test func capsOversizedSingleMessages() {
        let huge = String(repeating: "a", count: 20_000)
        // Half of an 8K window, as `startSession` passes it.
        let trimmed = MLXService.trimHistory([("user", huge)], tokenBudget: 4096)
        #expect(trimmed.count == 1)
        #expect(trimmed[0].content.count < 7_500)
        #expect(trimmed[0].content.contains("[Truncated]"))
        // A web page of 5,000 characters, as the smallest model writes
        // them, stays whole: cut at 4,000, the model said its text "ends
        // abruptly".
        let page = String(repeating: "b", count: 5_000)
        let kept = MLXService.trimHistory([("assistant", page)], tokenBudget: 4096)
        #expect(kept.first?.content == page)
    }

    @Test func emptyHistoryStaysEmpty() {
        let trimmed = MLXService.trimHistory([], tokenBudget: 8192)
        #expect(trimmed.isEmpty)
    }
}

struct ModelCatalogTests {

    @Test func modelIdsAreUnique() {
        let ids = AIModel.allModels.map(\.id) + [AIModel.appleIntelligence.id]
        #expect(Set(ids).count == ids.count)
    }

    @Test func lookupFindsEveryModel() {
        for model in AIModel.allModels {
            #expect(AIModel.model(withId: model.id)?.id == model.id)
        }
        #expect(AIModel.model(withId: AIModel.appleIntelligence.id)?.backend == .appleIntelligence)
        #expect(AIModel.model(withId: "does-not-exist") == nil)
    }

    @Test func downloadableModelsHaveHuggingFaceIds() {
        for model in AIModel.allModels {
            #expect(model.backend == .mlx)
            #expect(model.huggingFaceId?.isEmpty == false)
            #expect(model.sizeBytes > 0)
        }
    }

    @Test @MainActor func recommendedModelMatchesDeviceTier() {
        let recommended = AIModel.recommendedDownloadModel
        if DeviceCapability.physicalMemoryGB >= 6 {
            #expect(recommended.id == AIModel.qwen3VL2B.id)
        } else {
            // Not Smol Vision any more: it couldn't do "3 apples, give one
            // away, buy four" at any setting. The 8-bit 0.8B where it fits,
            // the 4-bit Lite where only that does.
            #expect([AIModel.qwen35_08B8.id, AIModel.qwen35_08B.id].contains(recommended.id))
            if AIModel.qwen35_08B8.fitsThisDevice() { #expect(recommended.id == AIModel.qwen35_08B8.id) }
        }
        #expect(!recommended.isLegacy)
    }

    /// Every model must be offered where it fits and nowhere else. Budgets
    /// are what a model may use (`modelMemoryBudgetGB`): a 4 GB iPhone with
    /// about 2.5 GB for the whole app; a 6 GB iPhone with about 4.2 GB; an
    /// 8 or 12 GB iPhone with about 6.3 GB, as an iPhone 18 Pro Max
    /// reported; a 16 GB iPad or Mac with far more.
    @Test @MainActor func modelsLandOnTheirDeviceTier() {
        let phone4GB = 2.5 - 0.3, phone6GB = 4.2 - 0.3, phone12GB = 6.3 - 0.3, big = 10.0

        for model in [AIModel.qwen35_08B8, .qwen35_08B, .smolVLM2] {
            #expect(model.fitsThisDevice(budgetGB: phone4GB), "\(model.name) is for 4 GB iPhones")
        }
        // A 4 GB iPhone that gives the app less (about 2 GB, as some
        // reported) still gets the Lite version.
        #expect(!AIModel.qwen35_08B8.fitsThisDevice(budgetGB: 2.0 - 0.3))
        #expect(AIModel.qwen35_08B.fitsThisDevice(budgetGB: 2.0 - 0.3))
        for model in [AIModel.qwen35_2B, .qwen3VL2B] {
            #expect(model.fitsThisDevice(budgetGB: phone6GB), "\(model.name) is for 6 GB iPhones")
            #expect(!model.fitsThisDevice(budgetGB: phone4GB), "\(model.name) is too big for 4 GB iPhones")
        }
        for model in [AIModel.qwen35_4B, .gemma4E2B] {
            #expect(model.fitsThisDevice(budgetGB: phone12GB), "\(model.name) is for 8 and 12 GB iPhones")
            #expect(!model.fitsThisDevice(budgetGB: phone6GB), "\(model.name) is too big for 6 GB iPhones")
        }
        // The reason for this test: these were offered to 12 GB iPhones,
        // which give one app only about 6.3 GB, and could never load there.
        for model in [AIModel.qwen35_9BPro, .gemma4E4B, .qwen3VL8BPro] {
            #expect(model.fitsThisDevice(budgetGB: big), "\(model.name) is for 16 GB iPads and Macs")
            #expect(!model.fitsThisDevice(budgetGB: phone12GB), "\(model.name) can't load on a 12 GB iPhone")
        }
    }

    /// Every model we ship has a measured memory figure, not a guess from
    /// its file size, and the figures order the way the models do.
    @Test func everyBuiltInModelHasAMeasuredMemoryFigure() {
        for model in AIModel.builtInModels {
            #expect(AIModel.measuredMemoryGB[model.id] != nil, "\(model.name) has no measured memory figure")
        }
        #expect(AIModel.qwen35_08B.memoryNeededGB < AIModel.smolVLM2.memoryNeededGB,
                "The 0.8B model peaks lower than Smol Vision despite the newer architecture")
        #expect(AIModel.qwen35_9BPro.memoryNeededGB > AIModel.qwen35_4B.memoryNeededGB)
    }

    /// The smallest models answer simple questions reliably only with little
    /// randomness; the larger ones keep the Creativity setting as it is.
    @Test func smallModelsGetLessRandomness() {
        #expect(AIModel.qwen35_08B.temperatureScale < 0.5)
        #expect(AIModel.qwen35_08B8.temperatureScale < 0.5)
        #expect(AIModel.smolVLM2.temperatureScale < 0.5)
        // The 2B models: 0.43, which is 0.3 at the default setting
        // (evals/RESULTS.md). Larger ones keep the setting.
        for model in [AIModel.qwen3VL2B, .qwen35_2B] {
            #expect(model.temperatureScale == 0.43, "\(model.name)")
        }
        for model in [AIModel.qwen35_4B, .qwen35_9BPro, .gemma4E2B, .gemma4_12B] {
            #expect(model.temperatureScale == 1.0, "\(model.name)")
        }
    }

    /// Thinking models must not show their reasoning: every Qwen3.5 repo's
    /// chat template closes an empty think block unless asked to think,
    /// and the app never asks. Guard the ids so a typo can't point at a
    /// thinking-by-default repo.
    @Test func newGenerationModelsPointAtTheTestedRepos() {
        #expect(AIModel.qwen35_08B.huggingFaceId == "mlx-community/Qwen3.5-0.8B-4bit")
        #expect(AIModel.qwen35_08B8.huggingFaceId == "mlx-community/Qwen3.5-0.8B-8bit")
        #expect(AIModel.qwen35_2B.huggingFaceId == "mlx-community/Qwen3.5-2B-4bit")
        #expect(AIModel.qwen35_4B.huggingFaceId == "mlx-community/Qwen3.5-4B-4bit")
        #expect(AIModel.qwen35_9BPro.huggingFaceId == "mlx-community/Qwen3.5-9B-4bit")
        #expect(AIModel.gemma4E2B.huggingFaceId == "mlx-community/gemma-4-e2b-it-4bit")
        #expect(AIModel.gemma4E4B.huggingFaceId == "mlx-community/gemma-4-e4b-it-4bit")
        for model in AIModel.builtInModels {
            #expect(model.supportsVision, "\(model.name): every built-in model sees images")
        }
    }
}

struct ThinkingTests {

    /// Every template is told not to think; Qwen3.5 4B and 9B do by default.
    @Test func templatesAreToldNotToThink() {
        #expect(ChatTemplateOptions.context["enable_thinking"] as? Bool == false)
    }

    @Test func reasoningIsNeverShown() {
        // Still thinking: nothing to show yet.
        #expect(ChatTemplateOptions.visibleAnswer("<think>\nLet me work this out") == "")
        #expect(ChatTemplateOptions.visibleAnswer("  <think>") == "")
        // Done thinking: only the answer.
        #expect(ChatTemplateOptions.visibleAnswer("<think>\nhmm\n</think>\n\nParis.") == "Paris.")
        // The template opened the block, so only the close tag arrives.
        #expect(ChatTemplateOptions.visibleAnswer("Thinking Process: ...\n</think>\n\nParis.") == "Paris.")
        // An empty block, as Qwen3.5 writes when thinking is off.
        #expect(ChatTemplateOptions.visibleAnswer("<think>\n\n</think>\n\nHello") == "Hello")
        // Ordinary answers pass through untouched.
        #expect(ChatTemplateOptions.visibleAnswer("Paris is on the Seine.") == "Paris is on the Seine.")
        #expect(ChatTemplateOptions.visibleAnswer("") == "")
    }
}

struct LegalTextTests {

    @Test func legalCopyIsCompleteAndOffline() {
        // Eleven since 4.0: the optional online lookup, iCloud sync, the
        // link to the user's own devices, backups and system search each
        // have a section of their own, as in the privacy policy.
        #expect(LegalText.sections.count == 11)
        let allText = LegalText.sections.map { $0.title + " " + $0.body }.joined(separator: " ")
        // The one source of truth must reflect the offline reality.
        #expect(!allText.lowercased().contains("api key"))
        #expect(allText.contains("aigoodbye.ai"))
        #expect(allText.contains("marketing@dealerofhappiness.com"))
    }
}

struct LocalizationTests {

    /// Every non-automatic app language must ship a resource bundle;
    /// without one, L10n silently falls back to English.
    @Test func everyLanguageHasABundle() {
        for language in AppLanguage.allCases where language != .automatic && language != .english {
            let path = Bundle.main.path(forResource: language.rawValue, ofType: "lproj")
            #expect(path != nil, "Missing lproj for \(language.rawValue)")
        }
    }

    /// Guard against the 3.0.0 bug class: hand-written positional catalog
    /// keys (%1$@) that String(localized:) never generates at runtime,
    /// leaving translations dead. If this multi-argument key resolves to
    /// Russian, the runtime and catalog key formats agree.
    @Test @MainActor func multiArgumentKeysResolveInOtherLanguages() {
        L10n.apply(.russian)
        defer { L10n.apply(.automatic) }
        let text = L10n.text("Couldn't read \("f"): \("e")")
        #expect(text != "Couldn't read f: e", "Multi-arg key fell back to English — key format mismatch")
    }

    /// A translated language must actually resolve differently from English
    /// through the instant-switch bundle routing.
    @Test @MainActor func bundleRoutingResolvesTranslations() {
        L10n.apply(.russian)
        defer { L10n.apply(.automatic) }
        let russian = L10n.text("Settings")
        #expect(russian != "Settings", "Russian bundle should override English")
    }
}

struct DocumentIndexTests {

    @Test func chunkingCoversWholeDocumentWithOverlap() {
        let sentence = "The quick brown fox jumps over the lazy dog. "
        let text = String(repeating: sentence, count: 200) // ~9,000 chars
        let chunks = DocumentIndex.chunk(text, documentName: "test.txt")

        #expect(chunks.count > 5)
        // Every chunk is reasonably sized.
        for chunk in chunks {
            #expect(chunk.text.count <= 1000)
            #expect(!chunk.text.isEmpty)
        }
        // Positions are sequential.
        #expect(chunks.map(\.position) == Array(0..<chunks.count))
    }

    @Test func shortDocumentIsOneChunk() {
        let chunks = DocumentIndex.chunk("Hello world.", documentName: "hi.txt")
        #expect(chunks.count == 1)
        #expect(chunks[0].text == "Hello world.")
    }

    private func makeChunk(_ text: String, _ position: Int) -> DocumentChunk {
        DocumentChunk(documentName: "doc", text: text, position: position,
                      tokens: DocumentIndex.tokens(of: text))
    }

    @Test func rankingFindsTheRelevantChunk() async {
        var chunks: [DocumentChunk] = (0..<20).map {
            makeChunk("Filler paragraph about weather, sports and cooking recipes number \($0).", $0)
        }
        chunks.append(makeChunk(
            "The warranty period for the espresso machine is 24 months from purchase.", 20
        ))

        let ranked = await DocumentIndex.shared.rank(
            chunks: chunks, question: "How long is the espresso machine warranty?"
        )
        #expect(ranked.first?.position == 20, "The warranty chunk should rank first")
    }

    /// The whole document must be searchable, not just the opening: a fact
    /// buried at the very end has to come back for a targeted question.
    @Test func retrievesFactFromTheEndOfALongDocument() async throws {
        let filler = String(repeating: "This paragraph discusses general background information. ", count: 400)
        let text = filler + "\n\nThe activation code for the roof module is QX-4417.\n"
        let id = try await DocumentIndex.shared.store(name: "manual.txt", fullText: text)
        defer { Task { await DocumentIndex.shared.removeDocument(id) } }

        let context = await DocumentIndex.shared.context(
            for: "What is the activation code for the roof module?", documentIds: [id]
        )
        #expect(context?.contains("QX-4417") == true, "Retrieval must find facts anywhere in the document")
    }

    /// A document that fits goes to the model whole and in order; a long
    /// one as excerpts in document order, never with "part" numbers (which
    /// the smallest model reported as page numbers).
    @Test func aShortDocumentGoesWholeAndALongOneAsOrderedExcerpts() async throws {
        let short = "[Page 1]\nJonas von Halden\nÜber mich: [Beruf]\n\n[Page 2]\nKontakt: Name, E-Mail"
        let shortId = try await DocumentIndex.shared.store(name: "seite.pdf", fullText: short)
        defer { Task { await DocumentIndex.shared.removeDocument(shortId) } }
        let whole = try #require(await DocumentIndex.shared.context(for: "Fasse das zusammen", documentIds: [shortId]))
        #expect(whole.hasPrefix("The user's document \"seite.pdf\", complete:"))
        #expect(whole.contains(short))
        #expect(await DocumentIndex.shared.fullText(for: shortId) == short)

        let filler = String(repeating: "This paragraph discusses general background information. ", count: 400)
        let long = "The roof module manual begins here.\n\n" + filler + "\n\nThe activation code for the roof module is QX-4417.\n"
        let longId = try await DocumentIndex.shared.store(name: "manual.txt", fullText: long)
        defer { Task { await DocumentIndex.shared.removeDocument(longId) } }
        let excerpts = try #require(await DocumentIndex.shared.context(
            for: "What is the activation code for the roof module?", documentIds: [longId], budget: 3000))
        #expect(excerpts.hasPrefix("Excerpts from the user's document \"manual.txt\""))
        #expect(excerpts.contains("QX-4417"))
        #expect(!excerpts.contains("part "))
    }

    @Test func chunkCarriesPrecomputedTokens() {
        let chunks = DocumentIndex.chunk("Espresso machine warranty details.", documentName: "d.txt")
        #expect(chunks.first?.tokens.contains("warranty") == true)
    }

    @Test func cjkTokensWork() {
        let tokens = DocumentIndex.tokens(of: "咖啡机的保修期是24个月")
        #expect(!tokens.isEmpty)
    }
}

struct SpeechChunkerTests {

    @Test func detectsCompleteSentences() {
        let text = "First sentence is here. Second one is still stre"
        let slice = SpeechChunker.speakableSlice(of: text, from: text.startIndex)
        #expect(slice != nil)
        #expect(String(text[slice!]) == "First sentence is here.")
    }

    @Test func waitsWhenNoBoundary() {
        let text = "no boundary yet"
        #expect(SpeechChunker.speakableSlice(of: text, from: text.startIndex) == nil)
    }
}

struct SpeechCleanupTests {

    /// The model is told to use Markdown, so the synthesizer must not read
    /// "pound pound", "asterisk", or entire code blocks aloud.
    @Test func stripsMarkdownBeforeSpeaking() {
        let markdown = """
        ## Heading here

        Some **bold** and `inline code` text.

        - First item
        - Second item

        ```swift
        let secret = 42
        print(secret)
        ```
        """
        let spoken = VoiceService.plainSpeech(from: markdown)
        #expect(!spoken.contains("#"))
        #expect(!spoken.contains("**"))
        #expect(!spoken.contains("`"))
        #expect(!spoken.contains("let secret"), "Code block contents must not be read aloud")
        #expect(spoken.contains("Heading here"))
        #expect(spoken.contains("First item"))
    }

    @Test func emptyAndPlainTextSurvive() {
        #expect(VoiceService.plainSpeech(from: "").isEmpty)
        #expect(VoiceService.plainSpeech(from: "Hello there.").contains("Hello there"))
    }
}

struct HandsFreeTranslationTests {

    /// Hands-free alternates turns, but must recover when someone speaks out
    /// of order - the words decide, not the schedule.
    @Test @MainActor func detectsWhichSideIsSpeaking() {
        let mine = AppLanguage.english
        let theirs = AppLanguage.spanish

        #expect(TranslateModeView.detectedSide(
            of: "Could you tell me where the train station is, please?",
            mine: mine, theirs: theirs) == true)

        #expect(TranslateModeView.detectedSide(
            of: "Buenos días, ¿dónde está la estación de tren por favor?",
            mine: mine, theirs: theirs) == false)
    }

    @Test @MainActor func staysUndecidedOnShortOrForeignInput() {
        // Too short to judge: keep the scheduled turn.
        #expect(TranslateModeView.detectedSide(of: "Ok", mine: .english, theirs: .spanish) == nil)
        // Neither configured language: don't guess.
        #expect(TranslateModeView.detectedSide(
            of: "これは日本語の文章です。駅はどこですか。",
            mine: .english, theirs: .spanish) == nil)
    }

    @Test @MainActor func cleanTranslationKeepsTimesAndRatios() {
        #expect(TranslateModeView.cleanTranslation("Il est 10:30 du matin") == "Il est 10:30 du matin")
        #expect(TranslateModeView.cleanTranslation("Translation: Hola amigo") == "Hola amigo")
        #expect(TranslateModeView.cleanTranslation("\"Hola amigo\"") == "Hola amigo")
    }
}

struct RecordingSummarizerTests {

    /// A meeting transcript is far longer than any small model's context, so
    /// it is sliced - and not one word may be lost on the way.
    @Test func slicesCoverTheWholeTranscript() {
        let sentences = (0..<200).map { "This is sentence number \($0) of the meeting." }
        let transcript = sentences.joined(separator: " ")
        let slices = RecordingSummarizer.slices(of: transcript, maxCharacters: 500)

        #expect(slices.count > 1)
        for slice in slices {
            #expect(slice.count <= 500)
            #expect(!slice.isEmpty)
        }
        let rejoined = slices.joined(separator: " ")
        for sentence in [sentences[0], sentences[97], sentences[199]] {
            #expect(rejoined.contains(sentence), "Lost: \(sentence)")
        }
    }

    @Test func shortTranscriptIsOneSlice() {
        let slices = RecordingSummarizer.slices(of: "We agreed to ship on Friday.")
        #expect(slices == ["We agreed to ship on Friday."])
        #expect(RecordingSummarizer.slices(of: "   ").isEmpty)
    }

    /// Some recognizers return a wall of words with no punctuation at all;
    /// that must still be sliced rather than sent whole or dropped.
    @Test func splitsUnpunctuatedSpeech() {
        let wall = String(repeating: "word ", count: 500)   // 2,500 chars, no periods
        let slices = RecordingSummarizer.slices(of: wall, maxCharacters: 400)
        #expect(slices.count >= 6)
        for slice in slices { #expect(slice.count <= 400) }
    }

    @Test func cleanTitleStripsLabelsQuotesAndExtraLines() {
        #expect(RecordingSummarizer.cleanTitle("\"Budget review meeting\"") == "Budget review meeting")
        #expect(RecordingSummarizer.cleanTitle("Title: Budget review") == "Budget review")
        #expect(RecordingSummarizer.cleanTitle("## Budget review\n\nHere is why...") == "Budget review")
    }

    @Test @MainActor func fallbackTitleUsesTheOpeningWords() {
        let title = RecordingSummarizer.fallbackTitle(
            from: "Okay so today we are reviewing the quarterly budget and the hiring plan."
        )
        #expect(title.hasPrefix("Okay so today"))
        #expect(title.count <= 60)
        #expect(!RecordingSummarizer.fallbackTitle(from: "").isEmpty)
    }
}

struct RecordingExportTests {

    @Test @MainActor func durationIsReadable() {
        #expect(ConversationExporter.durationText(0) == "0:00")
        #expect(ConversationExporter.durationText(65) == "1:05")
        #expect(ConversationExporter.durationText(3725) == "1:02:05")
    }

    @Test @MainActor func markdownKeepsSummaryAndTranscript() {
        let recording = Recording(
            title: "Budget review",
            duration: 125,
            transcript: "We agreed to ship on Friday.",
            summary: "## Summary\nA budget review.",
            audioFileName: nil,
            languageCode: "en-US"
        )
        let markdown = ConversationExporter.markdown(for: recording)
        #expect(markdown.contains("# Budget review"))
        #expect(markdown.contains("A budget review."))
        #expect(markdown.contains("We agreed to ship on Friday."))
        #expect(markdown.contains("2:05"))
    }
}

struct ContextWindowTests {

    /// The context slider promises a bound on memory. Without a cap the
    /// key-value cache grows for the whole conversation and the app is
    /// killed mid-answer, so a big model must get a smaller window than the
    /// user asked for.
    /// A fixed budget, so the result doesn't depend on whatever machine the
    /// test happens to run on.
    private let budgetGB = 6

    @Test @MainActor func bigModelsGetASmallerWindowThanRequested() {
        let bigWindow = MLXService.effectiveContextWindow(
            for: .qwen3VL8BPro, requested: 32_768, usableMemoryGB: budgetGB
        )
        let smallWindow = MLXService.effectiveContextWindow(
            for: .smolVLM2, requested: 32_768, usableMemoryGB: budgetGB
        )

        #expect(bigWindow < 32_768, "A 5.8 GB model must not get the full 32K window")
        #expect(bigWindow < smallWindow, "A 5.8 GB model must not get the same window as a 500 MB one")
        // Never so small that a conversation is impossible.
        #expect(bigWindow >= 2048)
    }

    @Test @MainActor func aModestRequestIsHonoured() {
        let window = MLXService.effectiveContextWindow(
            for: .smolVLM2, requested: 4096, usableMemoryGB: budgetGB
        )
        #expect(window == 4096)
    }
}

struct SceneDescriptionRepetitionTests {

    /// Continuous mode must not say the same thing every two seconds while
    /// the user stands still - that is the fastest way to get switched off.
    @Test @MainActor func nearIdenticalDescriptionsAreSuppressed() {
        let first = "A kitchen counter with a white mug and a kettle."
        let reworded = "A white mug and a kettle sitting on a kitchen counter."
        #expect(SceneDescriptionView.isSubstantiallySame(reworded, as: first))
    }

    @Test @MainActor func genuinelyNewScenesAreSpoken() {
        let first = "A kitchen counter with a white mug and a kettle."
        let different = "A busy pavement with cars passing and a bicycle leaning on a railing."
        #expect(!SceneDescriptionView.isSubstantiallySame(different, as: first))
        // Nothing said yet is never a repeat.
        #expect(!SceneDescriptionView.isSubstantiallySame(first, as: ""))
    }

    /// The fast first impression is a subset of the fuller description that
    /// follows it. Suppressing the fuller one would silence the answer the
    /// user was actually waiting for.
    @Test @MainActor func aFullerDescriptionIsNotTreatedAsARepeat() {
        let impression = "A kitchen counter."
        let fuller = "A kitchen counter with a white mug, a kettle, a wooden bowl of fruit and a window behind."
        #expect(!SceneDescriptionView.isSubstantiallySame(fuller, as: impression))
    }

    /// Chinese and Japanese have no spaces, so word-splitting on whitespace
    /// makes a whole description one token and suppression never fires.
    @Test @MainActor func chineseRepetitionIsAlsoSuppressed() {
        let first = "厨房台面上有一个白色杯子和一个水壶。"
        let reworded = "台面上有一个水壶和一个白色杯子。"
        let different = "繁忙的人行道上有汽车经过和一辆自行车。"
        #expect(SceneDescriptionView.isSubstantiallySame(reworded, as: first))
        #expect(!SceneDescriptionView.isSubstantiallySame(different, as: first))
    }
}

struct ImageOrientationTests {

    /// A portrait photo carries `.right`; handing its raw `cgImage` to a
    /// vision model feeds the model a picture rotated 90 degrees while the
    /// user sees it upright on screen.
    @Test @MainActor func rotatedImagesAreMadeUpright() {
        let format = UIGraphicsImageRendererFormat.default()
        format.scale = 1
        let size = CGSize(width: 40, height: 20)
        let base = UIGraphicsImageRenderer(size: size, format: format).image { context in
            UIColor.red.setFill()
            context.fill(CGRect(origin: .zero, size: size))
        }
        guard let cgImage = base.cgImage else { return }
        let rotated = UIImage(cgImage: cgImage, scale: 1, orientation: .right)

        // A portrait capture reports swapped dimensions but keeps the raw
        // landscape bitmap - which is exactly what used to reach the model.
        #expect(rotated.imageOrientation == .right)
        #expect(rotated.size.width < rotated.size.height)
        #expect(cgImage.width > cgImage.height)

        let upright = ImageNormalizer.upright(rotated)
        #expect(upright.imageOrientation == .up)
        #expect(upright.size == rotated.size)
        // The pixels themselves are now portrait, so `cgImage` is safe to use.
        #expect(upright.cgImage.map { $0.width < $0.height } == true)
    }

    @Test @MainActor func alreadyUprightImagesAreUntouched() {
        let image = UIGraphicsImageRenderer(size: CGSize(width: 10, height: 10)).image { _ in }
        #expect(ImageNormalizer.upright(image) === image)
        #expect(ImageNormalizer.cgOrientation(.right) == .right)
    }
}

struct CustomModelTests {

    @Test func normalizesEveryWayPeopleWriteAModelAddress() {
        let expected = "mlx-community/Qwen3-VL-2B-Instruct-4bit"
        for input in [
            "mlx-community/Qwen3-VL-2B-Instruct-4bit",
            "  mlx-community/Qwen3-VL-2B-Instruct-4bit  ",
            "https://huggingface.co/mlx-community/Qwen3-VL-2B-Instruct-4bit",
            "huggingface.co/mlx-community/Qwen3-VL-2B-Instruct-4bit/tree/main",
            "https://huggingface.co/mlx-community/Qwen3-VL-2B-Instruct-4bit?library=mlx"
        ] {
            #expect(HuggingFaceValidator.normalize(input) == expected, "Failed on \(input)")
        }
    }

    /// The repo id becomes a directory name, so a path-traversal component
    /// must never survive normalisation.
    @Test func rejectsMalformedAndTraversingAddresses() {
        for input in ["", "justaname", "owner/", "/name", "owner/..", "../owner/name",
                      "https://evil.com/owner/name", "owner/na me"] {
            #expect(HuggingFaceValidator.normalize(input) == nil, "Should reject \(input)")
        }
    }

    @Test func detectsVisionModelsFromConfigOrName() {
        #expect(HuggingFaceValidator.looksLikeVisionModel(
            config: ["vision_config": ["depth": 32]], repoId: "someone/mystery-model"))
        #expect(HuggingFaceValidator.looksLikeVisionModel(
            config: ["architectures": ["Idefics3ForConditionalGeneration"]], repoId: "a/b"))
        #expect(HuggingFaceValidator.looksLikeVisionModel(
            config: [:], repoId: "mlx-community/Qwen3-VL-2B-Instruct-4bit"))
        #expect(!HuggingFaceValidator.looksLikeVisionModel(
            config: ["model_type": "llama"], repoId: "mlx-community/Llama-3.2-3B-Instruct-4bit"))
    }

    /// A text model sent to the vision factory can only fail to load - and
    /// the failed load also evicts whatever model was working.
    @Test func doesNotMistakeTextModelsForVisionModels() {
        // Gemma 3 ships both; the text-only members say so in `model_type`.
        #expect(!HuggingFaceValidator.looksLikeVisionModel(
            config: ["model_type": "gemma3_text",
                     "architectures": ["Gemma3ForCausalLM"]],
            repoId: "mlx-community/gemma-3-1b-it-4bit"))
        // "vl" must be a whole word, not two letters inside an owner's name.
        #expect(!HuggingFaceValidator.looksLikeVisionModel(
            config: ["model_type": "llama"], repoId: "vlad/Llama-3.2-3B-4bit"))
        // ...but a real one is still recognized from the repo id alone.
        #expect(HuggingFaceValidator.looksLikeVisionModel(
            config: [:], repoId: "mlx-community/gemma-3-4b-it-vl-4bit"))
    }

    /// The working set is what has to fit in memory; the tier is what the
    /// UI shows. Conflating them is how an app gets killed mid-answer.
    @Test func memoryEstimatesAreConservativeAndOrdered() {
        let twoB: Int64 = 1_780_000_000
        let eightB: Int64 = 5_760_000_000
        #expect(AIModel.workingSetGB(forModelBytes: twoB) < AIModel.workingSetGB(forModelBytes: eightB))
        #expect(AIModel.workingSetGB(forModelBytes: eightB) >= 7)
        #expect(AIModel.recommendedRAMGB(forModelBytes: eightB) >= 12)
        // Never below the model's own size.
        #expect(AIModel.workingSetGB(forModelBytes: eightB) >= 6)
    }

    @Test func customModelIdsCannotCollideWithBuiltIns() {
        let spec = CustomModelSpec(repoId: "mlx-community/Anything-4bit",
                                   displayName: "Anything", sizeBytes: 1_000_000_000,
                                   supportsVision: false)
        let model = AIModel(custom: spec)
        #expect(model.isCustom)
        #expect(!AIModel.builtInModels.contains { $0.id == model.id })
        #expect(model.huggingFaceId == spec.repoId)
        #expect(!model.supportsVision)
    }
}

struct TextRecognizerTests {

    /// More languages make Vision slower and less accurate, and English is
    /// always worth having as a fallback for Latin script.
    @Test @MainActor func recognitionLanguagesAreCappedAndIncludeEnglish() {
        for language in [AppLanguage.russian, .japanese, .mandarin, .cantonese, .greek] {
            let codes = TextRecognizer.languages(for: language).map(\.minimalIdentifier)
            #expect(codes.count <= 3)
            #expect(!codes.isEmpty)
            #expect(codes.contains { $0.hasPrefix("en") })
            #expect(Set(codes).count == codes.count, "Duplicates in \(codes)")
        }
    }
}

struct SpeechVoiceSelectionTests {

    /// Voice codes must be BCP-47 and map to codes iOS actually ships
    /// (zh-Hans has no voice; zh-CN does), otherwise answers are read by an
    /// English voice in every language.
    @Test @MainActor func mapsAppLanguagesToRealVoiceCodes() {
        #expect(!VoiceService.speechCode(for: .mandarin).contains("Hans"))
        for language in [AppLanguage.russian, .japanese, .korean, .french, .german, .mandarin] {
            let code = VoiceService.speechCode(for: language)
            #expect(!code.contains("_"), "\(code) must be BCP-47")
            #expect(!code.isEmpty)
        }
    }
}

struct WeightedLengthTests {

    @Test func cjkTextCostsMoreThanLatin() {
        let latin = String(repeating: "a", count: 100)
        let cjk = String(repeating: "中", count: 100)
        #expect(MLXService.weightedLength(of: latin) == 100)
        #expect(MLXService.weightedLength(of: cjk) > 200)
    }

    @Test func cjkHistoryTrimsTighterThanLatin() {
        let latinHistory: [(role: String, content: String)] = (0..<40).map {
            ($0 % 2 == 0 ? "user" : "assistant", String(repeating: "hello ", count: 100))
        }
        let cjkHistory: [(role: String, content: String)] = (0..<40).map {
            ($0 % 2 == 0 ? "user" : "assistant", String(repeating: "你好啊那么", count: 120))
        }
        let latinTrimmed = MLXService.trimHistory(latinHistory, tokenBudget: 4096)
        let cjkTrimmed = MLXService.trimHistory(cjkHistory, tokenBudget: 4096)
        // Same visual length, but CJK carries more tokens per character, so
        // fewer messages must fit.
        #expect(cjkTrimmed.count < latinTrimmed.count)
    }
}

struct ConversationListLayoutTests {
    /// The sidebar needs regular width AND room for a usable chat beside it.
    @Test func sidebarNeedsRegularWidthAndRoom() {
        // iPad landscape, iPhone Duo open like a book.
        #expect(MainView.usesSidebar(sizeClass: .regular, width: 1024))
        #expect(MainView.usesSidebar(sizeClass: .regular, width: 951))
        // iPad mini held upright: just wide enough.
        #expect(MainView.usesSidebar(sizeClass: .regular, width: 744))
        // iPhone Duo inner display held upright: regular, but too narrow.
        #expect(!MainView.usesSidebar(sizeClass: .regular, width: 669))
        // Half of a 13-inch iPad in landscape.
        #expect(!MainView.usesSidebar(sizeClass: .regular, width: 678))
        // Any compact window, however wide (iPhone landscape).
        #expect(!MainView.usesSidebar(sizeClass: .compact, width: 852))
        #expect(!MainView.usesSidebar(sizeClass: nil, width: 1024))
    }

    @Test func sidebarWidthStaysWithinReason() {
        #expect(MainView.sidebarWidth(for: 744) == 280)
        #expect(MainView.sidebarWidth(for: 1024) == 1024 * 0.34)
        #expect(MainView.sidebarWidth(for: 1366) == 360)
    }

    @Test func hiddenListClearsTheLeadingInset() {
        // Parked fully off-screen, including the inset beside the Dynamic Island.
        #expect(MainView.listOffset(reveal: 0, listWidth: 300, leadingInset: 59) == -359)
        // Fully revealed: flush with the window's leading edge.
        #expect(MainView.listOffset(reveal: 300, listWidth: 300, leadingInset: 59) == 0)
        // Half way through a drag.
        #expect(MainView.listOffset(reveal: 150, listWidth: 300, leadingInset: 0) == -150)
    }
}

struct MemoryCaptureTests {
    /// The Memory screen's tip is translated into every language, so the
    /// phrase it tells people to type must work in every language.
    @Test func recognizesTheRememberPhraseInEveryLanguage() {
        let samples: [(String, String)] = [
            ("Remember that I like tea", "I like tea"),
            ("Note that I like tea", "I like tea"),
            ("Merk dir, dass ich Vegetarier bin", "ich Vegetarier bin"),
            ("Recuerda que vivo en Madrid", "vivo en Madrid"),
            ("Retiens que je suis allergique aux noix", "je suis allergique aux noix"),
            ("Ricorda che lavoro di notte", "lavoro di notte"),
            ("Lembre-se de que moro em Lisboa", "moro em Lisboa"),
            ("Запомни, что я не ем мясо", "я не ем мясо"),
            ("Запам'ятай, що я з Києва", "я з Києва"),
            ("Θυμήσου ότι μένω στην Αθήνα", "μένω στην Αθήνα"),
            ("기억해 줘: 나는 커피를 안 마셔", "나는 커피를 안 마셔"),
            ("记住：我对花生过敏", "我对花生过敏"),
            ("私は猫を飼っているを覚えておいて", "私は猫を飼っている"),
            ("나는 채식주의자를 기억해 줘", "나는 채식주의자")
        ]
        for (input, expected) in samples {
            #expect(MemoryStore.requestedFact(in: input) == expected, "\(input)")
        }
        #expect(MemoryStore.requestedFact(in: "What is the weather like?") == nil)
        #expect(MemoryStore.requestedFact(in: "Remember that ") == nil)
    }
}

struct ConversationTitleTests {
    @Test func titleIsShortInLanguagesWithoutSpaces() {
        let long = String(repeating: "今天天气很好我们去公园散步吧", count: 20)
        let title = Conversation.title(from: long)
        #expect(title.count <= 44)
        #expect(title.hasSuffix("..."))
    }

    @Test func titleKeepsAboutSixWordsAndOneLine() {
        let title = Conversation.title(from: "Hi\nCan you help me plan a trip to Portugal next spring")
        #expect(!title.contains("\n"))
        #expect(title.hasSuffix("..."))
        #expect(title.split(separator: " ").count <= 7)
    }

    @Test func shortMessageIsItsOwnTitle() {
        #expect(Conversation.title(from: "Hello there") == "Hello there")
    }

    @Test func previewDropsMarkdownMarkers() {
        let markdown = "## Summary\n\n**Key terms**\n- 12-month lease from **November 1**\n1. First `step`\n> quoted *word*"
        let preview = Conversation.plainPreview(markdown)
        #expect(preview == "Summary Key terms 12-month lease from November 1 First step quoted word")
        #expect(Conversation.plainPreview("a 2*3 product_name x_y").contains("2*3"))
        #expect(Conversation.plainPreview(String(repeating: "word ", count: 50)).count <= 100)
    }
}

struct DocumentTextTests {
    @Test func readsLegacyWindowsEncodings() throws {
        let dir = FileManager.default.temporaryDirectory
        let cyrillic = dir.appendingPathComponent("cp1251.txt")
        let text = "Привет, мир"
        try text.data(using: .windowsCP1251)!.write(to: cyrillic)
        #expect(try DocumentText.read(cyrillic) == text)

        let utf16 = dir.appendingPathComponent("utf16.txt")
        try text.data(using: .utf16)!.write(to: utf16)
        #expect(try DocumentText.read(utf16) == text)
    }
}

// MARK: - Round 2 (product audit) regressions

struct SpokenTextTests {
    /// A streamed "costs 3." must not be spoken before "5 dollars" arrives.
    @Test func decimalsAreNotSentenceEnds() {
        let text = "It costs 3.5 dollars at the market"
        #expect(SpeechChunker.speakableSlice(of: text, from: text.startIndex) == nil)
        let streamed = "It costs 3."
        #expect(SpeechChunker.speakableSlice(of: streamed, from: streamed.startIndex) == nil)
    }

    @Test func linksAreSpokenAsTheirLabel() {
        let spoken = VoiceService.plainSpeech(from: "See [the guide](https://example.com/a) or https://example.com/b now.")
        #expect(spoken.contains("the guide"))
        #expect(!spoken.contains("https"))
        #expect(!spoken.contains("example.com"))
    }
}

struct TranslationCleanupTests {
    @Test func stripsOnlyKnownLabels() {
        #expect(TranslateModeView.cleanTranslation("Translation: Where is the station?") == "Where is the station?")
        #expect(TranslateModeView.cleanTranslation("Перевод: Где вокзал?") == "Где вокзал?")
        // A real leading clause is part of the sentence, not a label.
        #expect(TranslateModeView.cleanTranslation("Warning: wet floor") == "Warning: wet floor")
        #expect(TranslateModeView.cleanTranslation("Note: bring ID") == "Note: bring ID")
    }
}

struct RichDocumentTextTests {
    @Test func readsRTFAsPlainText() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("sample-\(UUID().uuidString).rtf")
        let rtf = #"{\rtf1\ansi\deff0 {\fonttbl {\f0 Helvetica;}}\f0\fs24 Hello \b world\b0 .}"#
        try rtf.data(using: .utf8)!.write(to: url)
        let text = try DocumentText.read(url)
        #expect(text.contains("Hello"))
        #expect(text.contains("world"))
        #expect(!text.contains("rtf1"))
    }

    @Test func readsHTMLAsPlainText() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("sample-\(UUID().uuidString).html")
        let html = "<html><head><style>p { color: red }</style><script>var x = 1;</script></head><body><h1>Title</h1><p>Hello &amp; welcome</p></body></html>"
        try html.data(using: .utf8)!.write(to: url)
        let text = try DocumentText.read(url)
        #expect(text.contains("Title"))
        #expect(text.contains("Hello & welcome"))
        #expect(!text.contains("<p>"))
        #expect(!text.contains("color: red"))
        #expect(!text.contains("var x"))
    }
}

struct MemoryCaptureBareFormsTests {
    /// Chinese and Korean users rarely type punctuation after "remember".
    @Test func bareChineseAndKoreanFormsWork() {
        #expect(MemoryStore.requestedFact(in: "记住我对花生过敏") == "我对花生过敏")
        #expect(MemoryStore.requestedFact(in: "請記住我住在台北") == "我住在台北")
        #expect(MemoryStore.requestedFact(in: "나는 채식주의자라는 걸 기억해 줘") != nil)
    }
}

struct AppLanguageDateTests {
    @Test func relativeDatesShowTimeTodayAndWeekdayThisWeek() {
        let now = Date()
        let today = now.addingTimeInterval(-60)
        let todayText = today.aigRelative(now: now)
        #expect(!todayText.isEmpty)
        #expect(todayText == today.aigFormatted(date: .omitted, time: .shortened))
        let longAgo = Calendar.current.date(byAdding: .year, value: -2, to: now)!
        #expect(longAgo.aigRelative(now: now) != todayText)
    }
}

/// Where Hugging Face is blocked (mainland China), built-in models come from
/// ModelScope instead, checked file by file against pinned SHA-256s.
struct DownloadSourceTests {

    @Test func everyBuiltInModelIsPinnedFileForFile() throws {
        for model in AIModel.builtInModels {
            let hfId = try #require(model.huggingFaceId)
            let pinned = try #require(BuiltInModelManifests.manifest(for: hfId), "\(model.name) has no pinned manifest")
            // The pinned files are the model's advertised size (the older
            // catalog entries give it rounded).
            let drift = abs(Double(pinned.totalBytes - model.sizeBytes)) / Double(model.sizeBytes)
            #expect(drift < 0.02, "\(model.name): pinned \(pinned.totalBytes) vs \(model.sizeBytes)")
            #expect(pinned.files.contains { $0.path == "config.json" })
            #expect(pinned.files.contains { $0.path.hasSuffix(".safetensors") })
            #expect(pinned.commit.count == 40)
            for file in pinned.files {
                #expect(file.sha256.count == 64 && file.sha256 == file.sha256.lowercased())
                #expect(file.size > 0)
                #expect(file.path.hasSuffix(".safetensors") || file.path.hasSuffix(".json") || file.path.hasSuffix(".jinja"))
            }
        }
    }

    @Test func onlyPinnedModelsEverUseModelScope() {
        #expect(ModelPrefetcher.sourceOrder(hasPinnedManifest: false, preferred: .modelScope) == [.huggingFace])
        #expect(ModelPrefetcher.sourceOrder(hasPinnedManifest: false, preferred: .huggingFace) == [.huggingFace])
        #expect(ModelPrefetcher.sourceOrder(hasPinnedManifest: true, preferred: .huggingFace) == [.huggingFace, .modelScope])
        #expect(ModelPrefetcher.sourceOrder(hasPinnedManifest: true, preferred: .modelScope) == [.modelScope, .huggingFace])
        // A model the user added has no pin.
        #expect(BuiltInModelManifests.manifest(for: "someone/their-model-4bit") == nil)
        // In mainland China ModelScope comes first, whatever worked before;
        // a user-added model still only has Hugging Face.
        #expect(ModelPrefetcher.sourceOrder(hasPinnedManifest: true, preferred: .huggingFace, inMainlandChina: true) == [.modelScope, .huggingFace])
        #expect(ModelPrefetcher.sourceOrder(hasPinnedManifest: false, preferred: .huggingFace, inMainlandChina: true) == [.huggingFace])
    }

    @Test func modelScopeHasASecondAddressForEveryFile() throws {
        let repo = "mlx-community/Qwen3.5-0.8B-4bit"
        let url = try #require(ModelPrefetcher.Source.modelScope.alternateFileURL(repo: repo, path: "config.json"))
        #expect(url.absoluteString == "https://www.modelscope.cn/api/v1/models/mlx-community/Qwen3.5-0.8B-4bit/repo?Revision=master&FilePath=config.json")
        #expect(ModelPrefetcher.Source.huggingFace.alternateFileURL(repo: repo, path: "config.json") == nil)
    }

    @Test func failuresAreSummarizedInCodes() {
        #expect(DownloadDiagnostics.shortReason(URLError(.timedOut)) == "network -1001")
        let atHost = URLError(.cannotConnectToHost, userInfo: [NSURLErrorFailingURLErrorKey: URL(string: "https://huggingface.co/api/models/x")!])
        #expect(DownloadDiagnostics.shortReason(atHost) == "network -1004 at huggingface.co")
        #expect(DownloadDiagnostics.shortReason(PrefetchError.downloadFailed(status: 403)) == "HTTP 403")
        #expect(DownloadDiagnostics.shortReason(PrefetchError.checksumMismatch) == "checksum mismatch")
        // A failure of every source is final: nothing left to fall back to.
        #expect(!ModelPrefetcher.isUnreachable(PrefetchError.allSourcesFailed(summary: "x")))
        let message = ModelPrefetcher.friendlyMessage(for: PrefetchError.allSourcesFailed(summary: "Hugging Face: network -1001; ModelScope: HTTP 403"))
        #expect(message?.contains("(Hugging Face: network -1001; ModelScope: HTTP 403)") == true)
    }

    @Test func fileURLsPointAtEachSource() {
        let repo = "mlx-community/Qwen3.5-0.8B-4bit"
        #expect(ModelPrefetcher.Source.huggingFace.fileURL(repo: repo, encodedPath: "config.json")?.absoluteString
                == "https://huggingface.co/mlx-community/Qwen3.5-0.8B-4bit/resolve/main/config.json")
        #expect(ModelPrefetcher.Source.modelScope.fileURL(repo: repo, encodedPath: "config.json")?.absoluteString
                == "https://modelscope.cn/models/mlx-community/Qwen3.5-0.8B-4bit/resolve/master/config.json")
    }

    /// A built-in model comes from the commit it was tested with, never from
    /// whatever `main` holds that day.
    @Test func builtInModelsComeFromTheirPinnedCommit() throws {
        let repo = "mlx-community/Qwen3.5-0.8B-8bit"
        let pinned = try #require(BuiltInModelManifests.manifest(for: repo))
        #expect(ModelPrefetcher.Source.huggingFace.fileURL(repo: repo, encodedPath: "model.safetensors", revision: pinned.commit)?.absoluteString
                == "https://huggingface.co/mlx-community/Qwen3.5-0.8B-8bit/resolve/\(pinned.commit)/model.safetensors")
        // ModelScope has its own commit ids; its files are held to the same hashes.
        #expect(ModelPrefetcher.Source.modelScope.fileURL(repo: repo, encodedPath: "config.json", revision: pinned.commit)?.absoluteString
                == "https://modelscope.cn/models/mlx-community/Qwen3.5-0.8B-8bit/resolve/master/config.json")
        #expect(ModelManager.verifiedKey(hfId: repo, commit: pinned.commit) == "pinnedFilesVerified.\(repo)@\(pinned.commit)")
    }

    /// A file on disk that is not the pinned one is found, deleted, and the
    /// check fails; a pinned file that is not there yet is not an error.
    @Test func filesThatDifferFromThePinAreDeleted() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("aig-pin-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let abc = "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad"
        try Data("abc".utf8).write(to: dir.appendingPathComponent("config.json"))
        try Data("abd".utf8).write(to: dir.appendingPathComponent("model.safetensors"))
        let pinned = PinnedModelManifest(commit: String(repeating: "a", count: 40), files: [
            PinnedModelFile(path: "config.json", size: 3, sha256: abc, etag: "c"),
            PinnedModelFile(path: "model.safetensors", size: 3, sha256: abc, etag: abc),
            PinnedModelFile(path: "tokenizer.json", size: 3, sha256: abc, etag: "t"),
        ])
        #expect(ModelPrefetcher.mismatchedPinnedFiles(pinned, in: dir) == ["model.safetensors"])
        await #expect(throws: PrefetchError.self) {
            try await ModelPrefetcher.verifyPinnedFiles(pinned, in: dir)
        }
        #expect(!FileManager.default.fileExists(atPath: dir.appendingPathComponent("model.safetensors").path))
        #expect(FileManager.default.fileExists(atPath: dir.appendingPathComponent("config.json").path))
        // What is left is exactly the pinned bytes.
        try await ModelPrefetcher.verifyPinnedFiles(pinned, in: dir)
        #expect(ModelPrefetcher.mismatchedPinnedFiles(pinned, in: dir).isEmpty)
        // With a pinned file gone the model is not complete, so its next
        // download fetches what is missing.
        #expect(ModelManager.isMissingPinnedFiles(pinned, in: dir))
        for name in ["model.safetensors", "tokenizer.json"] {
            try Data("abc".utf8).write(to: dir.appendingPathComponent(name))
        }
        #expect(!ModelManager.isMissingPinnedFiles(pinned, in: dir))
    }

    @Test func onlyAnUnreachableSourceTriesTheOther() {
        // A blocked or failing server: try the other source.
        #expect(ModelPrefetcher.isUnreachable(URLError(.cannotFindHost)))
        #expect(ModelPrefetcher.isUnreachable(URLError(.cannotConnectToHost)))
        #expect(ModelPrefetcher.isUnreachable(URLError(.timedOut)))
        #expect(ModelPrefetcher.isUnreachable(URLError(.secureConnectionFailed)))
        #expect(ModelPrefetcher.isUnreachable(URLError(.networkConnectionLost)))
        #expect(ModelPrefetcher.isUnreachable(PrefetchError.listingFailed(status: 503)))
        #expect(ModelPrefetcher.isUnreachable(PrefetchError.downloadFailed(status: 403)))
        #expect(ModelPrefetcher.isUnreachable(PrefetchError.sizeMismatch))
        // Nothing a second source can fix.
        #expect(!ModelPrefetcher.isUnreachable(URLError(.notConnectedToInternet)))
        #expect(!ModelPrefetcher.isUnreachable(URLError(.cancelled)))
        #expect(!ModelPrefetcher.isUnreachable(CancellationError()))
        #expect(!ModelPrefetcher.isUnreachable(PrefetchError.noFiles))
        #expect(!ModelPrefetcher.isUnreachable(CocoaError(.fileWriteOutOfSpace)))
    }

    @Test func modelScopeDownloadsAreLabelledInThePrivacyCenter() {
        let repo = "mlx-community/Qwen3.5-0.8B-4bit"
        #expect(NetworkEvent.purpose(host: "modelscope.cn", path: "/models/\(repo)/resolve/master/model.safetensors", downloadingRepo: repo) == L10n.text("Downloading AI model files"))
        #expect(NetworkEvent.purpose(host: "cdn-lfs-cn-1.modelscope.cn", path: "/prod/lfs-objects/f5/a0/abc", downloadingRepo: repo) == L10n.text("Downloading AI model files"))
        #expect(NetworkEvent.purpose(host: "modelscope.cn.example.com", path: "/x", downloadingRepo: repo) == L10n.text("Other"))
    }

    @Test func sha256MatchesAKnownValue() async throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("aig-sha-\(UUID().uuidString)")
        try Data("abc".utf8).write(to: url)
        defer { try? FileManager.default.removeItem(at: url) }
        let known = "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad"
        #expect(try ModelPrefetcher.sha256(of: url) == known)
        #expect(await ModelPrefetcher.matches(url, sha256: known))
        #expect(await ModelPrefetcher.matches(url, sha256: known.uppercased()))
        #expect(!(await ModelPrefetcher.matches(url, sha256: String(repeating: "0", count: 64))))
        #expect(await ModelPrefetcher.matches(url, sha256: nil))
    }

    @Test @MainActor func feedbackSaysWhereDownloadsComeFrom() {
        DownloadDiagnostics.record("mlx-community/Qwen3-VL-2B-Instruct-4bit - ModelScope: HTTP 403; Hugging Face: network -1001")
        let details = FeedbackMail.details(modelName: "Qwen3 Vision 2B", languageName: "English")
        #expect(details.contains("Downloads try first: "))
        #expect(details.contains("Last download: mlx-community/Qwen3-VL-2B-Instruct-4bit - ModelScope: HTTP 403; Hugging Face: network -1001"))
    }

    @Test func eachSourceParksItsOwnResumeData() {
        let file = URL(fileURLWithPath: "/tmp/model.safetensors")
        let hf = FileDownload.resumeDataFile(for: file, source: .huggingFace)
        let ms = FileDownload.resumeDataFile(for: file, source: .modelScope)
        #expect(hf == FileDownload.resumeDataFile(for: file))
        #expect(hf != ms)
    }
}

/// Real downloads from ModelScope. Opt-in (TEST_RUNNER_AIG_NETWORK_TESTS=1),
/// so the regular suite never touches the network.
@Suite(.enabled(if: ProcessInfo.processInfo.environment["AIG_NETWORK_TESTS"] == "1"))
struct ModelScopeNetworkTests {

    private func tempDir() -> URL {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("aig-ms-\(UUID().uuidString)", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    /// The small files of a model straight from ModelScope: right URL
    /// format, redirects followed, every file's SHA-256 checked.
    @Test @MainActor func modelScopeServesThePinnedFiles() async throws {
        let hfId = "mlx-community/Qwen3.5-0.8B-4bit"
        let full = try #require(BuiltInModelManifests.manifest(for: hfId))
        let small = PinnedModelManifest(commit: full.commit, files: full.files.filter { !$0.path.hasSuffix(".safetensors") })
        let dir = tempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let prefetcher = ModelPrefetcher()
        prefetcher.wifiOnly = false
        try await prefetcher.prefetch(hfId: hfId, into: dir, from: .modelScope, pinned: small) { _, _ in }
        for file in small.files {
            let url = dir.appendingPathComponent(file.path)
            #expect(try ModelPrefetcher.sha256(of: url) == file.sha256, "\(file.path)")
        }
        // The loader's metadata sidecars carry Hugging Face's ids.
        let sidecar = dir.appendingPathComponent(".cache/huggingface/download/config.json.metadata")
        let contents = try String(contentsOf: sidecar, encoding: .utf8)
        #expect(contents.hasPrefix(full.commit))
    }

    /// The small files of the tester model from Hugging Face, through the
    /// app's own downloader: the pinned commit, every SHA-256 checked.
    @Test @MainActor func huggingFaceServesThePinnedCommit() async throws {
        let hfId = "mlx-community/Qwen3.5-0.8B-8bit"
        let full = try #require(BuiltInModelManifests.manifest(for: hfId))
        let small = PinnedModelManifest(commit: full.commit, files: full.files.filter { !$0.path.hasSuffix(".safetensors") })
        let dir = tempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let prefetcher = ModelPrefetcher()
        prefetcher.wifiOnly = false
        try await prefetcher.prefetch(hfId: hfId, into: dir, from: .huggingFace, pinned: small) { _, _ in }
        for file in small.files {
            #expect(try ModelPrefetcher.sha256(of: dir.appendingPathComponent(file.path)) == file.sha256, "\(file.path)")
        }
        let sidecar = dir.appendingPathComponent(".cache/huggingface/download/config.json.metadata")
        #expect(try String(contentsOf: sidecar, encoding: .utf8).hasPrefix(full.commit))
    }

    /// A file from Hugging Face whose bytes are not the pinned ones is
    /// refused and deleted, as one from ModelScope always was.
    @Test @MainActor func huggingFaceFileThatDiffersIsRefused() async throws {
        let hfId = "mlx-community/Qwen3.5-0.8B-8bit"
        let full = try #require(BuiltInModelManifests.manifest(for: hfId))
        let config = try #require(full.files.first { $0.path == "config.json" })
        let wrongPin = PinnedModelManifest(commit: full.commit, files: [
            PinnedModelFile(path: config.path, size: config.size, sha256: String(repeating: "0", count: 64), etag: config.etag)
        ])
        let dir = tempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let prefetcher = ModelPrefetcher()
        prefetcher.wifiOnly = false
        var refused = false
        do {
            try await prefetcher.prefetch(hfId: hfId, into: dir, from: .huggingFace, pinned: wrongPin) { _, _ in }
        } catch let error as PrefetchError {
            refused = error.isChecksumMismatch
        }
        #expect(refused)
        #expect(!FileManager.default.fileExists(atPath: dir.appendingPathComponent("config.json").path))
    }

    /// The library's downloader, as the app hands it a built-in model when
    /// the fast path could not: it asks for `main`, gets the pinned commit,
    /// and every file is checked.
    @Test func libraryDownloaderFetchesThePinnedCommit() async throws {
        let hfId = "mlx-community/Qwen3.5-0.8B-8bit"
        let pinned = try #require(BuiltInModelManifests.manifest(for: hfId))
        let base = tempDir()
        defer { try? FileManager.default.removeItem(at: base) }
        let downloader = AppHubDownloader(hub: HubApi(downloadBase: base))
        let dir = try await downloader.download(id: hfId, revision: "main", matching: ["*.json"], useLatest: false) { _ in }
        let jsonFiles = pinned.files.filter { $0.path.hasSuffix(".json") }
        #expect(!jsonFiles.isEmpty)
        for file in jsonFiles {
            #expect(try ModelPrefetcher.sha256(of: dir.appendingPathComponent(file.path)) == file.sha256, "\(file.path)")
        }
        let sidecar = dir.appendingPathComponent(".cache/huggingface/download/config.json.metadata")
        #expect(try String(contentsOf: sidecar, encoding: .utf8).hasPrefix(pinned.commit))
    }

    /// A whole model with Hugging Face blocked, through the same entry point
    /// the app uses: it must come from ModelScope, intact. 650 MB, so it
    /// needs TEST_RUNNER_AIG_NETWORK_TESTS_FULL=1 and
    /// TEST_RUNNER_AIG_BLOCK_HUGGINGFACE=1 as well.
    @Test(.enabled(if: ProcessInfo.processInfo.environment["AIG_NETWORK_TESTS_FULL"] == "1"),
          .timeLimit(.minutes(20)))
    @MainActor func blockedHuggingFaceFallsBackToModelScope() async throws {
        #expect(ProcessInfo.processInfo.environment["AIG_BLOCK_HUGGINGFACE"] == "1")
        let hfId = "mlx-community/Qwen3.5-0.8B-4bit"
        let pinned = try #require(BuiltInModelManifests.manifest(for: hfId))
        let saved = ModelPrefetcher.preferredSource
        ModelPrefetcher.preferredSource = .huggingFace
        defer { ModelPrefetcher.preferredSource = saved }
        let dir = tempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let prefetcher = ModelPrefetcher()
        prefetcher.wifiOnly = false
        try await prefetcher.prefetch(hfId: hfId, into: dir) { _, _ in }
        for file in pinned.files {
            #expect(try ModelPrefetcher.sha256(of: dir.appendingPathComponent(file.path)) == file.sha256, "\(file.path)")
        }
        // The next download starts where this one succeeded.
        #expect(ModelPrefetcher.preferredSource == .modelScope)
    }
}

/// The smallest models answer better with a short prompt (see
/// `AIModel.prefersCompactPrompt`); every other model keeps the full one.
struct CompactPromptTests {

    @Test func onlyTheSmallestQwenModelsGetTheShortPrompt() {
        #expect(AIModel.qwen35_08B8.prefersCompactPrompt)
        #expect(AIModel.qwen35_08B.prefersCompactPrompt)
        for model in [AIModel.qwen35_2B, .qwen3VL2B, .qwen35_4B, .qwen35_9BPro, .gemma4E2B, .smolVLM2, .appleIntelligence] {
            #expect(!model.prefersCompactPrompt, "\(model.name)")
        }
    }

    @Test @MainActor func theShortPromptAsksForCareAndSteps() {
        let small = MLXService.systemPrompt(for: .automatic, memoryTokens: 0, model: AIModel.qwen35_08B8)
        #expect(small.hasPrefix(MLXService.compactBasePrompt))
        #expect(small.contains("say plainly that you do not know"))
        #expect(small.contains("work out each step"))
        #expect(small.contains(AppLanguage.automatic.modelInstruction))
        #expect(!small.contains("aigoodbye.ai"))
        // Larger models, and no model at all (Apple Intelligence), keep the full prompt.
        #expect(MLXService.systemPrompt(for: .automatic, memoryTokens: 0, model: AIModel.qwen35_2B).hasPrefix(MLXService.basePrompt))
        #expect(MLXService.systemPrompt(for: .automatic, memoryTokens: 0).hasPrefix(MLXService.basePrompt))
    }
}

/// The note in front of each message (TurnContext): the answer's language,
/// the clock only when asked, and the "who is" reminder. From a tester's
/// German report on an iPhone SE.
struct TurnContextTests {
    /// Monday 26 October 2026, 11:11 in Berlin.
    let monday = ISO8601DateFormatter().date(from: "2026-10-26T10:11:00Z")!
    let berlin = TimeZone(identifier: "Europe/Berlin")!

    @Test func theTimeQuestionGetsTheRealTimeInGerman() {
        let sent = TurnContext.wrap("Wie spät ist es?", question: "Wie spät ist es?",
                                    appLanguage: .automatic, now: monday, timeZone: berlin)
        #expect(sent == "(Es ist jetzt Montag, 26. Oktober 2026 um 11:11. Antworte auf Deutsch.)\n\nWie spät ist es?")
    }

    @Test func sumsGetNoClock() {
        let q = "Wie viel ist 2 + 2? Antworte nur mit der Zahl."
        let sent = TurnContext.wrap(q, question: q, appLanguage: .automatic, now: monday, timeZone: berlin)
        #expect(sent == "(Antworte auf Deutsch.)\n\n" + q)
        #expect(!sent.contains("2026"))
    }

    @Test func aGermanQuestionAboutAPhotoIsAnsweredInGerman() {
        #expect(TurnContext.replyLanguage(for: "Sag mir, was du auf diesem Bild siehst.", appLanguage: .automatic) == .german)
        #expect(TurnContext.replyLanguage(for: "Tell me what you see in this picture.", appLanguage: .automatic) == .english)
        #expect(TurnContext.replyLanguage(for: "Que horas são?", appLanguage: .automatic) == .portuguese)
        #expect(TurnContext.replyLanguage(for: "而家幾點？", appLanguage: .automatic) == nil)  // too short to be sure
    }

    @Test func shortMessagesKeepTheSystemPromptsRule() {
        #expect(TurnContext.replyLanguage(for: "Hallo", appLanguage: .automatic) == nil)
        #expect(TurnContext.wrap("Hallo", question: "Hallo", appLanguage: .automatic) == "Hallo")
    }

    @Test func aLanguageChosenInSettingsWins() {
        #expect(TurnContext.replyLanguage(for: "What time is it?", appLanguage: .german) == .german)
        let note = TurnContext.note(for: "Hi", appLanguage: .french)
        #expect(note == "(Réponds en français.)")
    }

    @Test func whoIsQuestionsGetTheReminder() {
        let note = TurnContext.note(for: "Wer ist Jonas von Halden?", appLanguage: .automatic)
        #expect(note == "(Wenn du diese Person nicht sicher kennst, sag ehrlich, dass du sie nicht kennst. Antworte auf Deutsch.)")
        #expect(TurnContext.asksWhoSomeoneIs("Who’s Dmitry Mikhaylov?"))
        #expect(TurnContext.asksWhoSomeoneIs("Erzähl mir etwas über Jonas von Halden."))
        #expect(TurnContext.asksWhoSomeoneIs("Кто такой Альберт Эйнштейн?"))
        #expect(!TurnContext.asksWhoSomeoneIs("Wer bin ich?"))
        #expect(!TurnContext.asksWhoSomeoneIs("What is the capital of France?"))
    }

    @Test func peopleTheModelSaysItDoesNotKnowGetAnHonestAnswer() {
        let q = "Wer ist Jonas von Halden?"
        let german = TurnContext.Phrases.for(.german)
        #expect(TurnContext.fixedAnswer(for: q, hasImage: false, personKnown: false, appLanguage: .automatic) == german.dontKnowAnswer)
        // Known people, and photos (which may show who it is), go to the model.
        #expect(TurnContext.fixedAnswer(for: q, hasImage: false, personKnown: true, appLanguage: .automatic) == nil)
        #expect(TurnContext.fixedAnswer(for: q, hasImage: false, personKnown: nil, appLanguage: .automatic) == nil)
        #expect(TurnContext.fixedAnswer(for: q, hasImage: true, personKnown: false, appLanguage: .automatic) == nil)
        #expect(TurnContext.note(for: q, appLanguage: .automatic, personKnown: false)
                == "(" + german.unknownPersonCertain + " " + german.answerIn + ")")
        #expect(TurnContext.note(for: "Wer war Albert Einstein?", appLanguage: .automatic, personKnown: true)
                == "(" + german.answerIn + ")")
        // personKnown is only false for questions about that person (see
        // PeopleGuardTests); a plain remark still gets nothing fixed.
        #expect(TurnContext.fixedAnswer(for: "Danke, das war hilfreich.", hasImage: false, personKnown: false, appLanguage: .automatic) == nil)
    }

    @Test func whoAmIIsAnsweredWithWhatTheAppKnows() {
        let q = "Wer bin ich? Nenne nur Informationen, die du tatsächlich über mich weißt. Erfinde nichts und sage ausdrücklich, wenn du etwas nicht weißt."
        let german = TurnContext.Phrases.for(.german)
        #expect(TurnContext.asksWhoTheUserIs(q))
        #expect(!TurnContext.asksWhoSomeoneIs(q))
        #expect(TurnContext.asksWhoTheUserIs("What do you know about me?"))
        #expect(!TurnContext.asksWhoSomeoneIs("What do you know about me?"))
        #expect(TurnContext.fixedAnswer(for: q, hasImage: false, personKnown: nil, appLanguage: .automatic) == german.aboutUserAnswer)
        let withFacts = TurnContext.fixedAnswer(for: "Who am I?", hasImage: false, personKnown: nil,
                                                appLanguage: .english, rememberedFacts: ["I'm vegetarian", "I live in Hamburg"])
        #expect(withFacts == TurnContext.Phrases.for(.english).aboutUserAnswer
                + "\n\nYou asked me to remember this about you:\n- I'm vegetarian\n- I live in Hamburg")
        #expect(!TurnContext.asksWhoTheUserIs("Wer bist du?"))
    }

    @Test func theAppSaysWhoMadeIt() {
        let answer = TurnContext.fixedAnswer(for: "Wer ist Dmitry Mikhaylov?", hasImage: false, personKnown: nil, appLanguage: .automatic)
        #expect(answer == TurnContext.Phrases.for(.german).developerAnswer)
        #expect(answer?.contains("AiGoodbye") == true)
        #expect(TurnContext.fixedAnswer(for: "Who is Dmitry Mikhaylov?", hasImage: false, personKnown: nil, appLanguage: .automatic)?
                .hasPrefix("Dmitry Mikhaylov, also known as Dealer Of Happiness") == true)
        let note = TurnContext.note(for: "Was ist Dealer of Happiness?", appLanguage: .automatic)
        #expect(note == "(" + TurnContext.Phrases.for(.german).developerNote + " Antworte auf Deutsch.)")
    }

    @Test func everyLanguageHasEveryPhrase() {
        for language in AppLanguage.allCases {
            let p = TurnContext.Phrases.for(language)
            for text in [p.answerIn, p.nowTemplate, p.unknownPerson, p.unknownPersonCertain, p.developerNote, p.developerAnswer, p.dontKnowAnswer] {
                #expect(!text.isEmpty, "\(language)")
            }
            #expect(p.nowTemplate.contains("{date}"), "\(language)")
            #expect(p.developerAnswer.contains("Dmitry Mikhaylov") && p.developerAnswer.contains("AiGoodbye"), "\(language)")
        }
    }

    @Test func dateQuestionsAcrossLanguages() {
        for q in ["What time is it?", "Welcher Wochentag ist heute?", "Quelle heure est-il ?", "¿Qué hora es?",
                  "Che ore sono?", "Que horas são?", "Который час?", "Котра година?", "Τι ώρα είναι;",
                  "今何時ですか？", "지금 몇 시예요?", "现在几点？", "而家幾點？", "What’s the date today?"] {
            #expect(TurnContext.asksAboutDateOrTime(q), "\(q)")
        }
        for q in ["Wie viel ist 2 + 2?", "Hier ist mein Text.", "How much time does it take to boil an egg?",
                  "Wer ist Jonas von Halden?", "这需要多少时间？", "2時間で何キロ歩けますか？", "Update the data please."] {
            #expect(!TurnContext.asksAboutDateOrTime(q), "\(q)")
        }
    }

    @Test func theNoteIsNeverStoredOrShown() {
        // Only the model's copy: the request's prompt and display text stay as typed.
        let q = "Wie spät ist es?"
        let sent = TurnContext.wrap("passages\n\n" + q, question: q, appLanguage: .automatic, now: monday, timeZone: berlin)
        #expect(sent.hasSuffix("passages\n\n" + q))
        #expect(sent.hasPrefix("(Es ist jetzt"))
    }

    @Test func withAPictureTheNoteFollowsTheQuestion() {
        let q = "Was siehst du auf diesem Bild?"
        let german = TurnContext.Phrases.for(.german)
        #expect(TurnContext.wrap(q, question: q, appLanguage: .automatic, hasImage: true)
                == q + "\n\n(" + german.answerIn + " " + german.pictureNote + ")")
        #expect(TurnContext.wrap(q, question: q, appLanguage: .automatic)
                == "(" + german.answerIn + ")\n\n" + q)
    }
}

/// Questions about people on the smallest models (PeopleGuard), with the
/// model's side answers scripted. From a tester's chat in which the app
/// first said it did not know him, then invented "Karl von Halden".
struct PeopleGuardTests {
    /// Answers the two side questions the way the 0.8B model did.
    final class FakeModel {
        var calls: [String] = []
        let names: [String: String]      // question -> name probe answer
        let known: Set<String>           // names it says it knows
        let persons: Set<String>         // phrases it calls a person's name
        init(names: [String: String], known: Set<String>, persons: Set<String> = []) {
            self.names = names; self.known = known; self.persons = persons
        }
        func answer(_ prompt: String, _ maxTokens: Int) -> String? {
            calls.append(prompt)
            if prompt.contains("Is this question about a specific, named person") {
                return names.first { prompt.contains($0.key) }?.value ?? "NONE"
            }
            if prompt.contains("the name of a person?") {
                return persons.contains { prompt.contains("«\($0)»") } ? "Yes" : "No"
            }
            if let name = known.first(where: { prompt.contains("Wer ist \($0)?") }) { _ = name; return "Yes" }
            return "No"
        }
    }

    let german = TurnContext.Phrases.for(.german)

    @Test func followUpsAboutSomeoneUnknownGetTheSameHonestAnswer() async {
        let model = FakeModel(names: ["Was macht Jonas von Halden?": "Jonas von Halden"], known: [])
        var state = PeopleState()
        let first = await PeopleGuard.resolve(question: "Was macht Jonas von Halden?", hasImage: false,
                                              appLanguage: .automatic, state: &state,
                                              probe: { model.answer($0, $1) })
        #expect(first.personKnown == false)
        #expect(first.fixed == german.dontKnowAnswer)
        #expect(state.unknownNames == ["Jonas von Halden"])

        let calls = model.calls.count
        let followUp = await PeopleGuard.resolve(question: "Ist er ein Schauspieler?", hasImage: false,
                                                 appLanguage: .automatic, state: &state,
                                                 probe: { model.answer($0, $1) })
        #expect(followUp.fixed == german.dontKnowAnswer)
        #expect(model.calls.count == calls, "no side questions needed for a follow-up")

        let byName = await PeopleGuard.resolve(question: "In welchen Filmen hat Jonas von Halden mitgespielt?",
                                               hasImage: false, appLanguage: .automatic, state: &state,
                                               probe: { model.answer($0, $1) })
        #expect(byName.fixed == german.dontKnowAnswer)
    }

    @Test func famousPeopleAreLeftToTheModel() async {
        let model = FakeModel(names: ["Wer war Albert Einstein?": "Albert Einstein"], known: ["Albert Einstein"])
        var state = PeopleState()
        let einstein = await PeopleGuard.resolve(question: "Wer war Albert Einstein?", hasImage: false,
                                                 appLanguage: .automatic, state: &state,
                                                 probe: { model.answer($0, $1) })
        #expect(einstein.personKnown == true)
        #expect(einstein.fixed == nil)
        let followUp = await PeopleGuard.resolve(question: "Was hat er entdeckt?", hasImage: false,
                                                 appLanguage: .automatic, state: &state,
                                                 probe: { model.answer($0, $1) })
        #expect(followUp.fixed == nil)
        #expect(followUp.personKnown == nil)
    }

    @Test func theUserIntroducingThemselvesIsGreetedAndRemembered() async {
        let model = FakeModel(names: [:], known: [])
        var state = PeopleState()
        let intro = await PeopleGuard.resolve(question: "Ich heiße Jonas von Halden.", hasImage: false,
                                              appLanguage: .automatic, state: &state,
                                              probe: { model.answer($0, $1) })
        #expect(intro.fixed == "Schön, dich kennenzulernen, Jonas von Halden! Wie kann ich dir helfen?")
        #expect(state.userName == "Jonas von Halden")

        let aboutMe = await PeopleGuard.resolve(question: "Was weißt du über Jonas von Halden?", hasImage: false,
                                                appLanguage: .automatic, state: &state,
                                                probe: { model.answer($0, $1) })
        #expect(aboutMe.fixed == german.aboutUserAnswer + " Ich weiß nur, dass du Jonas von Halden heißt.")

        let actor = await PeopleGuard.resolve(question: "Bin ich ein Schauspieler?", hasImage: false,
                                              appLanguage: .automatic, state: &state,
                                              probe: { model.answer($0, $1) })
        #expect(actor.fixed?.hasPrefix(german.aboutUserAnswer) == true)
        #expect(model.calls.isEmpty, "questions about the user need no side questions")

        // The user's own name without a question is about the user as well.
        let bare = await PeopleGuard.resolve(question: "Info über Jonas von Halden", hasImage: false,
                                             appLanguage: .automatic, state: &state,
                                             probe: { model.answer($0, $1) })
        #expect(bare.fixed?.hasPrefix(german.aboutUserAnswer) == true)
    }

    @Test func statementsAndTheDeveloperNeedNoSideQuestions() async {
        let model = FakeModel(names: [:], known: [])
        var state = PeopleState()
        let statement = await PeopleGuard.resolve(question: "Jonas von Halden kommt aus Weil am Rhein.",
                                                  hasImage: false, appLanguage: .automatic, state: &state,
                                                  probe: { model.answer($0, $1) })
        #expect(statement.fixed == nil)
        let developer = await PeopleGuard.resolve(question: "Wer ist Dmitry Mikhaylov?", hasImage: false,
                                                  appLanguage: .automatic, state: &state,
                                                  probe: { model.answer($0, $1) })
        #expect(developer.fixed == german.developerAnswer)
        #expect(model.calls.isEmpty)
    }

    @Test func aPhotoIsLeftToTheModelWithANote() async {
        let model = FakeModel(names: ["Wer ist Jonas von Halden?": "Jonas von Halden"], known: [])
        var state = PeopleState()
        let photo = await PeopleGuard.resolve(question: "Wer ist Jonas von Halden?", hasImage: true,
                                              appLanguage: .automatic, state: &state,
                                              probe: { model.answer($0, $1) })
        #expect(photo.fixed == nil)
        #expect(photo.personKnown == false)
        let note = TurnContext.note(for: "Wer ist Jonas von Halden?", appLanguage: .automatic, personKnown: false)
        #expect(note?.contains(german.unknownPersonCertain) == true)
    }

    @Test func requestsWithoutAQuestionAreCheckedToo() async {
        // "Info über Jonas von Halden": the model names nobody in a message
        // that is not a question, so the name in it is checked.
        let model = FakeModel(names: [:], known: ["Angela Merkel"],
                              persons: ["Jonas von Halden", "Angela Merkel"])
        var state = PeopleState()
        let info = await PeopleGuard.resolve(question: "Info über Jonas von Halden", hasImage: false,
                                             appLanguage: .automatic, state: &state,
                                             probe: { model.answer($0, $1) })
        #expect(info.personKnown == false)
        #expect(info.fixed == german.dontKnowAnswer)

        var fresh = PeopleState()
        let bare = await PeopleGuard.resolve(question: "Jonas von Halden", hasImage: false,
                                             appLanguage: .automatic, state: &fresh,
                                             probe: { model.answer($0, $1) })
        #expect(bare.fixed == german.dontKnowAnswer)

        let merkel = await PeopleGuard.resolve(question: "Info über Angela Merkel", hasImage: false,
                                               appLanguage: .automatic, state: &fresh,
                                               probe: { model.answer($0, $1) })
        #expect(merkel.personKnown == true)
        #expect(merkel.fixed == nil)

        // A company is not a person: left to the model, without the
        // "if you don't know this person" note.
        let bahn = await PeopleGuard.resolve(question: "Info über die Deutsche Bahn", hasImage: false,
                                             appLanguage: .automatic, state: &fresh,
                                             probe: { model.answer($0, $1) })
        #expect(bahn.fixed == nil)
        #expect(bahn.noNamedPerson)
        let note = TurnContext.note(for: "Info über die Deutsche Bahn", appLanguage: .automatic,
                                    noNamedPerson: bahn.noNamedPerson)
        #expect(note?.contains(german.unknownPerson) != true)
    }

    @Test func findingTheNameInARequest() {
        #expect(TurnContext.asksWhoSomeoneIs("Info über Jonas von Halden"))
        #expect(TurnContext.asksWhoSomeoneIs("Infos zu Jonas von Halden bitte"))
        #expect(TurnContext.asksWhoSomeoneIs("Info about Taylor Swift"))
        #expect(TurnContext.asksWhoSomeoneIs("Jonas von Halden"))
        #expect(!TurnContext.asksWhoSomeoneIs("Info über mich"))
        #expect(TurnContext.isJustAName("Albert Einstein?"))
        #expect(!TurnContext.isJustAName("Hallo Jonas"))
        #expect(!TurnContext.isJustAName("Guten Morgen"))
        #expect(!TurnContext.isJustAName("Danke Dmitry"))
        #expect(!TurnContext.isJustAName("Wie spät ist es?"))
        #expect(TurnContext.nameCandidate(in: "Info über Jonas von Halden") == "Jonas von Halden")
        #expect(TurnContext.nameCandidate(in: "Was macht Jonas von Halden beruflich?") == "Jonas von Halden")
        #expect(TurnContext.nameCandidate(in: "Biografie von Johann Wolfgang von Goethe") == "Johann Wolfgang von Goethe")
        #expect(TurnContext.nameCandidate(in: "Info über Berlin") == nil)
        #expect(TurnContext.nameCandidate(in: "Erzähl mir von Weil am Rhein") == nil)
        #expect(TurnContext.nameCandidate(in: "谁是李白") == nil)
    }

    @Test func readingTheModelsSideAnswers() {
        let q = "Was macht Jonas von Halden beruflich?"
        #expect(TurnContext.personName(fromProbe: "Jonas von Halden", question: q) == "Jonas von Halden")
        #expect(TurnContext.personName(fromProbe: "Jonas von Halden is a fictional character from", question: q) == "Jonas von Halden")
        #expect(TurnContext.personName(fromProbe: "NONE", question: q) == nil)
        #expect(TurnContext.personName(fromProbe: "Yes.", question: q) == nil)
        #expect(TurnContext.personName(fromProbe: "Karl Halden", question: q) == nil)
        #expect(TurnContext.yesOrNo("Yes.") == true)
        #expect(TurnContext.yesOrNo("no") == false)
        #expect(TurnContext.yesOrNo("Maybe") == nil)
    }

    @Test func detectingIntroductionsQuestionsAndPronouns() {
        #expect(TurnContext.selfIntroductionName(in: "Ich heiße Jonas von Halden.") == "Jonas von Halden")
        #expect(TurnContext.selfIntroductionName(in: "Mein Name ist Jonas von Halden. Was weißt du?") == "Jonas von Halden")
        #expect(TurnContext.selfIntroductionName(in: "My name is Anna Schmidt") == "Anna Schmidt")
        #expect(TurnContext.selfIntroductionName(in: "Ich bin müde.") == nil)
        #expect(TurnContext.isQuestionLike("Erzähl mir mehr über ihn."))
        #expect(TurnContext.isQuestionLike("Ist er ein Schauspieler?"))
        #expect(!TurnContext.isQuestionLike("Jonas kommt aus Lindau."))
        #expect(TurnContext.refersBackToSomeone("Ist er ein Schauspieler?"))
        #expect(TurnContext.refersBackToSomeone("Tell me more about her."))
        #expect(!TurnContext.refersBackToSomeone("Wie spät ist es?"))
        #expect(TurnContext.asksWhoTheUserIs("Bin ich ein Schauspieler?"))
        #expect(TurnContext.asksWhoTheUserIs("Welche Filme habe ich gemacht?"))
    }

    @Test func codeAboutSomeoneUnknownIsWrittenAsATemplate() async {
        let q = "Erstelle eine einfache HTML-Webseite für Anna von Berg."
        let model = FakeModel(names: [q: "Anna von Berg"], known: [])
        var state = PeopleState()
        let page = await PeopleGuard.resolve(question: q, hasImage: false, appLanguage: .automatic,
                                             state: &state, probe: { model.answer($0, $1) })
        #expect(page.personKnown == false)
        // The page is written - not replaced by "I don't know who that is".
        #expect(page.fixed == nil)
        let note = TurnContext.note(for: q, appLanguage: .automatic, personKnown: false) ?? ""
        #expect(note.contains("Vorlage zum Ausfüllen"))
        #expect(note.contains("Anna von Berg"))
        #expect(note.contains("[Beruf]"))
        #expect(note.contains("Erfinde keine Links"))

        // The user's own page: their name is all the app knows.
        var mine = PeopleState()
        _ = await PeopleGuard.resolve(question: "Ich heiße Jonas von Halden.", hasImage: false,
                                      appLanguage: .automatic, state: &mine, probe: { model.answer($0, $1) })
        let own = await PeopleGuard.resolve(question: "Mach mir eine Homepage mit HTML für Jonas von Halden.",
                                            hasImage: false, appLanguage: .automatic, state: &mine,
                                            probe: { model.answer($0, $1) })
        #expect(own.personKnown == false)
        #expect(own.fixed == nil)
    }
}

/// A covered lens or a dark room is said, not described.
struct FrameCheckTests {
    func image(gray: CGFloat, noise: CGFloat = 0) -> UIImage {
        let renderer = UIGraphicsImageRenderer(size: CGSize(width: 64, height: 48))
        return renderer.image { context in
            for x in stride(from: 0, to: 64, by: 4) {
                for y in stride(from: 0, to: 48, by: 4) {
                    let value = max(0, min(1, gray + (noise > 0 ? CGFloat.random(in: -noise...noise) : 0)))
                    UIColor(white: value, alpha: 1).setFill()
                    context.fill(CGRect(x: x, y: y, width: 4, height: 4))
                }
            }
        }
    }

    @Test func darkOrFeaturelessFramesShowNothing() {
        #expect(FrameCheck.showsNothing(image(gray: 0)))
        #expect(FrameCheck.showsNothing(image(gray: 0.12, noise: 0.02)))   // taped over
        #expect(!FrameCheck.showsNothing(image(gray: 0.9)))                // a white wall is real
        #expect(!FrameCheck.showsNothing(image(gray: 0.4, noise: 0.35)))   // an ordinary scene
    }
}

/// Recording summaries stay with what was said.
struct RecordingSummaryHonestyTests {
    @Test func aSentenceOrTwoIsNotSummarized() {
        #expect(!RecordingSummarizer.isWorthSummarizing("Hallo, mein Name ist Jonas von Halden."))
        #expect(!RecordingSummarizer.isWorthSummarizing("Heute ist Dienstag. Ich trinke einen Kaffee und esse ein Brot."))
        let meeting = String(repeating: "Wir besprechen heute das Budget für die nächste Woche. ", count: 6)
        #expect(RecordingSummarizer.isWorthSummarizing(meeting))
    }

    @Test func summariesAreNotWrittenAsTheBrandedAssistant() {
        let system = RecordingSummarizer.instructions(language: .german)
        #expect(!system.contains("Dealer Of Happiness"))
        #expect(!system.contains("AiGoodbye"))
        #expect(system.contains("Never add names, places, events, plans, wishes or tasks"))
        #expect(system.hasSuffix("Write in German."))
    }
}

/// Live speech: words while the user talks, not after.
struct LiveSpeechTests {
    @Test @MainActor func liveResultsAreAskedFor() {
        #expect(Transcriber.reportingOptions.contains(.fastResults))
        #expect(Transcriber.reportingOptions.contains(.volatileResults))
    }

    @Test func theFinishedWordsAreSentNotTheLiveOnes() {
        // The live text lagged the voice: "Wer ist Jonas von" while the
        // finished result had the name.
        #expect(VoiceService.bestTranscript(finished: "Wer ist Jonas von Halten?", live: "Wer ist Jonas von") == "Wer ist Jonas von Halten?")
        #expect(VoiceService.bestTranscript(finished: "", live: "Hallo") == "Hallo")
        #expect(VoiceService.bestTranscript(finished: "Hallo", live: "Hallo wie geht es") == "Hallo wie geht es")
    }

    @Test func aVoiceAnswerIsSpokenWhole() {
        // An answer the app gives itself never streamed: all of it is said.
        #expect(VoiceModeView.answerToSpeak(saved: "Ich weiß nicht, wer das ist.", streamed: "", spokenOffset: 0)
                == "Ich weiß nicht, wer das ist.")
        // The last words arrived only with the saved answer.
        #expect(VoiceModeView.answerToSpeak(saved: "Es ist warm. Und sonnig.", streamed: "Es ist warm. Und", spokenOffset: 13)
                == "Es ist warm. Und sonnig.")
        // Saved text that does not continue what was spoken is not used.
        #expect(VoiceModeView.answerToSpeak(saved: "Anders.", streamed: "Es ist warm.", spokenOffset: 12) == "Es ist warm.")
    }

    @Test func translatedNameParticlesArePutBack() {
        let source = "Hallo, mein Name ist Jonas von Halden. Ich komme aus Weil am Rhein."
        #expect(TranslateModeView.keepNames(from: source, in: "Hello, my name is Jonas from Halden. I come from Weil.")
                == "Hello, my name is Jonas von Halden. I come from Weil.")
        #expect(TranslateModeView.keepNames(from: "Karl-Heinz van der Berg kommt morgen.", in: "Karl-Heinz von der Berg is coming tomorrow.")
                == "Karl-Heinz van der Berg is coming tomorrow.")
        #expect(TranslateModeView.keepNames(from: "Wo ist der Bahnhof?", in: "Where is the station?") == "Where is the station?")
    }

    @Test func punctuationIsNotSpeech() {
        #expect(VoiceService.words(of: "Hallo, wie spät ist es heute") == VoiceService.words(of: "Hallo, wie spät ist es heute?"))
        #expect(VoiceService.words(of: "Ich möchte") != VoiceService.words(of: "Ich möchte einen"))
    }
}

/// Round 7: place names in translations, picture questions, spoken language.
struct PlaceNameAndPictureTextTests {
    @Test func placeNamesWithAmImAnDerArePutBack() {
        #expect(TranslateModeView.keepNames(from: "Ich komme aus Weil am Rhein.", in: "I come from Weil in the Rhine.")
                == "I come from Weil am Rhein.")
        #expect(TranslateModeView.keepNames(from: "Ich wohne in Freiburg im Breisgau.", in: "I live in Freiburg in Breisgau.")
                == "I live in Freiburg im Breisgau.")
        #expect(TranslateModeView.keepNames(from: "Wir fahren nach Halle an der Saale.", in: "Vamos a Halle en el Saale.")
                == "Vamos a Halle an der Saale.")
        // Already kept: nothing to do.
        #expect(TranslateModeView.keepNames(from: "Ich komme aus Weil am Rhein.", in: "I come from Weil am Rhein.")
                == "I come from Weil am Rhein.")
    }

    @Test func placeNamesLeaveOtherWordsAlone() {
        // "and" between the town and another capitalised word is not a name.
        #expect(TranslateModeView.keepNames(from: "Weil am Rhein und Basel liegen nah.", in: "Weil and Basel are close.")
                == "Weil and Basel are close.")
        // A landmark after "am" is not a town's river.
        #expect(TranslateModeView.keepNames(from: "Wir treffen uns in Berlin am Brandenburger Tor.",
                                            in: "We meet in Berlin at the Brandenburg Gate.")
                == "We meet in Berlin at the Brandenburg Gate.")
        // A word with another first letter is a translation, not the river.
        #expect(TranslateModeView.keepNames(from: "Peter am Telefon.", in: "Peter on the phone.") == "Peter on the phone.")
        // Dropped altogether: nothing to put back.
        #expect(TranslateModeView.keepNames(from: "Ich komme aus Weil am Rhein.", in: "I come from Weil.") == "I come from Weil.")
    }

    @Test func aPictureQuestionGetsTheLanguageAndPictureNotesOnly() {
        // Recognized text is no longer added: it narrowed answers about a
        // picture down to that text.
        let sent = TurnContext.wrap("Was siehst du auf diesem Bild?", question: "Was siehst du auf diesem Bild?",
                                    appLanguage: .automatic, hasImage: true)
        #expect(sent == "Was siehst du auf diesem Bild?\n\n(Antworte auf Deutsch. Beschreib nur, was auf dem Bild zu sehen ist.)")
        // A question about something in it: the language note alone.
        let sign = TurnContext.wrap("Was steht auf dem Schild?", question: "Was steht auf dem Schild?",
                                    appLanguage: .automatic, hasImage: true)
        #expect(sign == "Was steht auf dem Schild?\n\n(Antworte auf Deutsch.)")
    }

    @Test @MainActor func aSpokenTurnIsAnsweredInTheLanguageItWasSpokenIn() {
        #expect(VoiceService.spokenLanguage(for: .german) == .german)
        #expect(VoiceService.spokenLanguage(for: .french) == .french)
        // "Hallo" alone has no clear language; spoken in German, it does.
        #expect(TurnContext.replyLanguage(for: "Hallo", appLanguage: .automatic) == nil)
        #expect(TurnContext.wrap("Hallo", question: "Hallo", appLanguage: .german).contains("Antworte auf Deutsch."))
    }
}

/// The translator: one sentence at a time, as a translator.
struct TranslatorPromptTests {
    @Test func sentencesAreTranslatedOneByOne() {
        #expect(TranslateModeView.sentences(of: "Können Sie mir sagen, wo der Bahnhof ist? Ich muss um halb drei in Köln sein.")
                == ["Können Sie mir sagen, wo der Bahnhof ist?", "Ich muss um halb drei in Köln sein."])
        #expect(TranslateModeView.sentences(of: "Wer hat dieses Bild gemalt?") == ["Wer hat dieses Bild gemalt?"])
        #expect(TranslateModeView.sentences(of: "  ") == [])
        // A one-word sentence stays with its neighbour.
        #expect(TranslateModeView.sentences(of: "Ja. Ich komme morgen.") == ["Ja. Ich komme morgen."])
        // No final punctuation, as speech often arrives.
        #expect(TranslateModeView.sentences(of: "hallo wie geht es dir") == ["hallo wie geht es dir"])
    }

    @Test func theTranslatorIsToldNotToAnswer() {
        let instructions = TranslateModeView.translatorInstructions(from: .german, to: .english)
        #expect(instructions.contains("from German into English"))
        #expect(instructions.contains("translate the question"))
        #expect(instructions.contains("names of people and places"))
    }
}

/// Answers about a picture without a "Yes" nobody asked for.
struct StrayYesTests {
    @Test func theEmptyOpenerGoes() {
        let q = "Was siehst du auf diesem Bild?"
        #expect(TurnContext.withoutStrayYes("Ja, ich habe das Bild gesehen. Es zeigt einen grünen Frosch.", question: q)
                == "Es zeigt einen grünen Frosch.")
        #expect(TurnContext.withoutStrayYes("Ja, auf dem Bild sind zwei Handys.", question: q) == "Auf dem Bild sind zwei Handys.")
        #expect(TurnContext.withoutStrayYes("Yes, I can see the image. A frog.", question: "What do you see?") == "A frog.")
        #expect(TurnContext.withoutStrayYes("Ja, ich habe auf dem Bild gesehen. Es ist ein Frosch.", question: q) == "Es ist ein Frosch.")
        #expect(TurnContext.withoutStrayYes("Yes, I have seen the picture. Two phones.", question: "Describe the picture.") == "Two phones.")
        #expect(TurnContext.withoutStrayYes("Ja, ich sehe auf dem Bild zwei Handys.", question: q) == "Ich sehe auf dem Bild zwei Handys.")
    }

    @Test func whileStreamingTheOpenerIsHeldBack() {
        let q = "Was siehst du auf diesem Bild?"
        #expect(TurnContext.withoutStrayYes("Ja, ich habe das", question: q) == "")
        #expect(TurnContext.withoutStrayYes("Ja, ich sehe zwei", question: q) == "Ich sehe zwei")
    }

    @Test func aYesOrNoQuestionKeepsItsYes() {
        #expect(TurnContext.withoutStrayYes("Ja, das ist ein Frosch.", question: "Ist das ein Frosch?") == "Ja, das ist ein Frosch.")
        #expect(TurnContext.withoutStrayYes("Es zeigt einen Frosch.", question: "Was siehst du?") == "Es zeigt einen Frosch.")
    }
}

/// Answers that repeat themselves are stopped; code requests get a note.
struct RepetitionGuardTests {
    private let block = """
            /* Comic text */
            .comic-text {
                position: absolute;
                top: 50%;
            }

    """

    @Test func aBlockRepeatedThreeTimesIsCutToOneCopy() throws {
        let start = "<style>\n        body { margin: 0; }\n\n"
        let looping = start + block + block + block
        let cut = try #require(RepetitionGuard.cut(looping))
        #expect(cut.hasPrefix(start + "        /* Comic text */"))
        #expect(cut.components(separatedBy: ".comic-text").count == 2)
        // While it has only come back once, nothing happens yet.
        #expect(RepetitionGuard.cut(start + block + block) == nil)
    }

    @Test func aLongBlockIsStoppedOnItsSecondCopy() throws {
        let long = String(repeating: block, count: 1) + "        .card { padding: 30px; border-radius: 8px; box-shadow: 0 4px 6px rgba(0,0,0,0.1); }\n"
        #expect(long.utf16.count >= RepetitionGuard.longBlock)
        let cut = try #require(RepetitionGuard.cut("<style>\n" + long + long))
        #expect(cut.components(separatedBy: ".card").count == 2)
    }

    @Test func ordinaryCodeAndTextAreLeftAlone() {
        let page = (1...30).map { "        .item\($0) { margin: \($0)px; color: #\(100 + $0); }" }.joined(separator: "\n")
        #expect(RepetitionGuard.cut(page) == nil)
        #expect(RepetitionGuard.cut(String(repeating: "Ein ganz normaler Satz mit Inhalt. ", count: 2)) == nil)
        #expect(RepetitionGuard.cut("Kurz.") == nil)
    }

    @Test func aStoppedAnswerClosesItsCodeBlockAndSaysWhy() {
        let stopped = RepetitionGuard.stopped("Hier ist der Code:\n```html\n<div>", language: .german)
        #expect(stopped.contains("<div>\n```"))
        #expect(stopped.hasSuffix("*(Hier angehalten: Die Antwort hatte begonnen, sich zu wiederholen.)*"))
        #expect(RepetitionGuard.notes.count == 13)
    }

    @Test func codeRequestsGetANote() {
        let sent = TurnContext.wrap("Schreib mir HTML für eine Webseite.", question: "Schreib mir HTML für eine Webseite.",
                                    appLanguage: .automatic)
        #expect(sent.contains("Erfinde keine Links zu echten Webseiten oder Fotos"))
        #expect(TurnContext.asksForCode("Write a Python script"))
        #expect(TurnContext.asksForCode("Mach mir eine Webseite"))
        #expect(!TurnContext.asksForCode("Wie wird das Wetter morgen?"))
        #expect(TurnContext.Phrases.codeNotes.count == 13)
    }
}

/// Names the recognizer nearly got right, put right from names already
/// known - and nothing else touched.
struct NameHintTests {
    @Test func namesWithParticlesAreFound() {
        let found = NameHints.names(in: "Hallo, mein Name ist Anna von Berg und ich komme aus Weil am Rhein.")
        #expect(found.contains("Anna von Berg"))
        #expect(found.contains("Weil am Rhein"))
        // A capitalised noun with "am" is not a name.
        #expect(NameHints.names(in: "Das Treffen am Bahnhof ist um zehn.").isEmpty)
    }

    @Test func nearMissesAreMended() {
        #expect(NameHints.mend("Ich komme aus Weil Amran.", using: ["Weil am Rhein"]) == "Ich komme aus Weil am Rhein.")
        #expect(NameHints.mend("I come from Weil Amran and I am 49.", using: ["Weil am Rhein"])
                == "I come from Weil am Rhein and I am 49.")
        #expect(NameHints.mend("Mein Name ist Anne von Berg.", using: ["Anna von Berg"]) == "Mein Name ist Anna von Berg.")
        #expect(NameHints.mend("Mein Name ist Dom von Halden.", using: ["Tom von Halden"]) == "Mein Name ist Tom von Halden.")
        // The name's own word heard with a letter missing, the rest run together.
        #expect(NameHints.mend("I come from Rotenburg Obertauber.", using: ["Rothenburg ob der Tauber"])
                == "I come from Rothenburg ob der Tauber.")
        #expect(NameHints.mend("Ich komme aus Wail Amrain.", using: ["Weil am Rhein"]) == "Ich komme aus Wail Amrain.",
                "a short word one letter off is not enough to go on")
        #expect(NameHints.mend("Mein Name ist Jonas von Haldn.", using: ["Jonas von Halden"]) == "Mein Name ist Jonas von Halden.")
    }

    @Test func nothingElseIsTouched() {
        // Already right, an inflected form, no word of the name, too far off.
        #expect(NameHints.mend("Das ist Anna von Berg.", using: ["Anna von Berg"]) == "Das ist Anna von Berg.")
        #expect(NameHints.mend("Das ist Anna von Bergs Auto.", using: ["Anna von Berg"]) == "Das ist Anna von Bergs Auto.")
        #expect(NameHints.mend("I come from American Rhine.", using: ["Weil am Rhein"]) == "I come from American Rhine.")
        #expect(NameHints.mend("Weil am Abend keiner da ist.", using: ["Weil am Rhein"]) == "Weil am Abend keiner da ist.")
        #expect(NameHints.mend("Treffen wir uns morgen?", using: ["Anna von Berg"]) == "Treffen wir uns morgen?")
        // One-word entries are for the recognizer only.
        #expect(NameHints.mend("Ich heiße Bergmann.", using: ["Bergman"]) == "Ich heiße Bergmann.")
    }

    @Test func hintsComeNewestFirstFromBothLanguages() {
        let hints = NameHints.hints(from: ["Ich komme aus Weil am Rhein.", "I come from Weil am Rhein.",
                                           "Mein Name ist Anna von Berg.", "My name is Anna von Berg."])
        #expect(hints.first == "Anna von Berg")
        #expect(hints.contains("Weil am Rhein"))
        #expect(Set(hints).count == hints.count)
    }
}

/// A web page saved as a text file is read as a page: its words, not its
/// style rules.
struct WebPageAsTextTests {
    let page = """
    <!DOCTYPE html>
    <html lang="de">
    <head><title>Jonas von Halden</title>
    <style>.avatar { border-radius: 50%; width: 120px; }</style></head>
    <body>
    <h1>Jonas von Halden</h1>
    <img src="bild.jpg" alt="Porträt" class="avatar">
    <p>Willkommen auf meiner Seite.</p>
    <button>Hallo!</button>
    </body>
    </html>
    """

    @Test func aPageIsReadForItsWords() {
        #expect(DocumentText.looksLikeWebPage(page))
        let text = DocumentText.webPageText(page)
        #expect(text.contains("Jonas von Halden"))
        #expect(text.contains("Willkommen auf meiner Seite."))
        #expect(!text.contains("avatar"))
        #expect(!text.contains("border-radius"))
    }

    @Test func aPageInAChatAnswerKeepsTheWordsAroundIt() {
        let answer = "Hier ist deine Seite:\n\n```html\n" + page + "\n```\n\nViel Spaß damit!"
        #expect(DocumentText.looksLikeWebPage(answer))
        let text = DocumentText.webPageText(answer)
        #expect(text.contains("Hier ist deine Seite:"))
        #expect(text.contains("Viel Spaß damit!"))
        #expect(!text.contains("```"))
    }

    @Test func otherTextIsLeftAlone() {
        #expect(!DocumentText.looksLikeWebPage("Notizen: a < b und c > d. <b>fett</b> ist ein Tag."))
        // Cut off before its body: nothing to read but the code, so the code stays.
        let cut = "<!DOCTYPE html><html><head><style>body { margin: 0; }</style>"
        #expect(DocumentText.webPageText(cut) == cut)
    }
}

/// Chinese, Japanese and Korean characters kept out of answers in other
/// languages - and only there.
struct ScriptGuardTests {
    struct FakeTokenizer: Tokenizer {
        let vocabulary: [String]
        func encode(text: String, addSpecialTokens: Bool) -> [Int] { [] }
        func decode(tokenIds: [Int], skipSpecialTokens: Bool) -> String { "" }
        func convertTokenToId(_ token: String) -> Int? { vocabulary.firstIndex(of: token) }
        func convertIdToToken(_ id: Int) -> String? { vocabulary.indices.contains(id) ? vocabulary[id] : nil }
        var bosToken: String? { nil }
        var eosToken: String? { nil }
        var unknownToken: String? { nil }
        func applyChatTemplate(messages: [[String: any Sendable]], tools: [[String: any Sendable]]?,
                               additionalContext: [String: any Sendable]?) throws -> [Int] { [] }
    }

    @Test func onlyWhereTheAnswerHasNoUseForThem() {
        #expect(ScriptGuard.blocksCJK(replyLanguage: .german, prompt: "Wie wird das Wetter heute?", hasImage: false))
        #expect(ScriptGuard.blocksCJK(replyLanguage: .english, prompt: "What is the capital of China?", hasImage: false))
        #expect(!ScriptGuard.blocksCJK(replyLanguage: .german, prompt: "Wie schreibt man Hallo auf Chinesisch?", hasImage: false))
        #expect(!ScriptGuard.blocksCJK(replyLanguage: .german, prompt: "Was heißt 你好?", hasImage: false))
        #expect(!ScriptGuard.blocksCJK(replyLanguage: .japanese, prompt: "Wie wird das Wetter heute?", hasImage: false))
        #expect(!ScriptGuard.blocksCJK(replyLanguage: .german, prompt: "Was steht auf dem Schild?", hasImage: true),
                "a sign in Chinese must stay readable")
        #expect(!ScriptGuard.blocksCJK(replyLanguage: nil, prompt: "Hello", hasImage: false))
    }

    @Test func tokensThatWriteOrBeginACharacterAreFound() {
        // Byte-level spelling: "æĻ´" is 晴 (E6 99 B4), "æĻ" its first two bytes,
        // "Ã¤" is ä (C3 A4), "âĢľ" is “ (E2 80 9C).
        let tokenizer = FakeTokenizer(vocabulary: ["Ġthe", "Ġsonnig", "æĻ´", "æĻ", "Ã¤", "âĢľ", "<|im_end|>", "晴朗"])
        #expect(ScriptGuard.cjkTokenIds(in: tokenizer, upTo: 20) == [2, 3, 7])
        // A vocabulary of plain characters (SentencePiece): "æ" is just æ.
        let plain = FakeTokenizer(vocabulary: ["▁the", "æ", "<0xE6>", "<0xC3>", "天気"])
        #expect(ScriptGuard.cjkTokenIds(in: plain, upTo: 20) == [2, 4])
    }

    @Test func theMaskTakesTheTokensOut() {
        // The numbers only: MLX itself does not run in the Simulator.
        let mask = CJKTokenMask.values(ids: [1, 3, 9], size: 5)
        #expect(mask.count == 5)
        #expect(mask[0] == 0 && mask[2] == 0 && mask[4] == 0)
        #expect(mask[1] == -Float.infinity && mask[3] == -Float.infinity)
    }
}

/// Weather now, the year in code, a name after a lost first word.
struct LiveWeatherAndYearTests {
    @Test func weatherNowGetsTheHonestNoteAndNoDate() {
        let note = TurnContext.note(for: "Wie wird das Wetter heute?", appLanguage: .automatic) ?? ""
        #expect(note.contains("keine Wetterdaten"))
        #expect(!note.contains("Es ist jetzt"), "no date for the model to dress a made-up forecast in")
        #expect(TurnContext.asksAboutLiveWeather("What's the weather like tomorrow?"))
        #expect(TurnContext.asksAboutLiveWeather("Regnet es morgen?"))
        #expect(!TurnContext.asksAboutLiveWeather("Was soll ich anziehen, wenn es sonnig ist?"))
        #expect(!TurnContext.asksAboutLiveWeather("Welches Wetter mögen Pinguine?"))
    }

    @Test func codeGetsTheCurrentYear() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Berlin")!
        let now = calendar.date(from: DateComponents(year: 2026, month: 11, day: 13, hour: 10))!
        let note = TurnContext.note(for: "Erstelle eine Webseite für mein Café.", appLanguage: .automatic,
                                    now: now, timeZone: calendar.timeZone) ?? ""
        #expect(note.contains("nimm 2026"))
    }

    @Test func aNameAfterALostFirstWordIsStillAboutSomeone() {
        #expect(TurnContext.asksWhoSomeoneIs("über Jonas von Halden"))
        #expect(!TurnContext.asksWhoSomeoneIs("über Nacht"))
    }
}

/// Pages and texts about someone, where answers came from, names in
/// translations, form fields, and the Mac.
struct PagesSourcesAndFormsTests {
    let german = TurnContext.Phrases.for(.german)

    @Test func everyWordForAWebsiteIsARequestForCode() {
        for request in [
            "Erstelle mir eine einfache Internetseite über Anna von Berg.",
            "Mach mir eine Webseite für mein Café", "Bau mir einen Internetauftritt",
            "Create a landing page for my bakery", "Crée une page web pour mon club",
            "ウェブサイトを作って", "웹사이트 만들어 줘", "帮我做一个网站", "幫我整個網站",
        ] {
            #expect(TurnContext.asksForCode(request), "\(request)")
        }
        #expect(!TurnContext.asksForCode("Wie heißt die Seite des Buches?"))
    }

    @Test func aTextAboutSomeoneIsAQuestionAboutThem() {
        #expect(TurnContext.asksWhoSomeoneIs("Schreib einen Artikel über Anna von Berg"))
        #expect(TurnContext.asksWhoSomeoneIs("Write a profile about Jonas von Halden"))
        #expect(TurnContext.asksWhoSomeoneIs("Écris un article sur Anna von Berg"))
    }

    @Test func questionsAboutWhereAnAnswerCameFrom() {
        for question in [
            "Woher hast du diese Informationen?", "Bist du sicher, dass das stimmt?", "Das stimmt doch gar nicht!",
            "Hast du das erfunden?", "Where did you get that?", "Are you sure?", "D'où viennent ces informations ?",
            "¿De dónde sacaste eso?", "Откуда ты это знаешь?", "出典は？", "这个来源是什么？",
        ] {
            #expect(TurnContext.asksAboutSources(question), "\(question)")
        }
        for other in ["Was ist eine gute Proteinquelle?", "Quelle heure est-il ?", "Wie spät ist es?"] {
            #expect(!TurnContext.asksAboutSources(other), "\(other)")
        }
    }

    @Test func aPageAboutSomeoneUnknownIsATemplateAndItsSourcesAreAnsweredHonestly() async {
        let request = "Erstelle mir eine einfache Internetseite über Anna von Berg."
        let model = PeopleGuardTests.FakeModel(names: [request: "Anna von Berg"], known: [])
        var state = PeopleState()
        let page = await PeopleGuard.resolve(question: request, hasImage: false, appLanguage: .automatic,
                                             state: &state, probe: { model.answer($0, $1) })
        #expect(page.personKnown == false)
        #expect(page.fixed == nil, "the page is still written")
        let note = TurnContext.note(for: request, appLanguage: .automatic, personKnown: page.personKnown) ?? ""
        #expect(note.contains("Vorlage zum Ausfüllen"))
        #expect(note.contains("Anna von Berg"))

        for doubt in ["Woher hast du diese Informationen?", "Bist du sicher, dass das stimmt?"] {
            let answer = await PeopleGuard.resolve(question: doubt, hasImage: false, appLanguage: .automatic,
                                                   fallbackLanguage: .german, state: &state,
                                                   probe: { model.answer($0, $1) })
            #expect(answer.fixed == german.noSourcesAnswer("Anna von Berg"))
        }
    }

    @Test func doubtsWithoutAnUnknownPersonAreLeftToTheModel() async {
        let model = PeopleGuardTests.FakeModel(names: [:], known: [])
        var state = PeopleState()
        let answer = await PeopleGuard.resolve(question: "Bist du sicher?", hasImage: false,
                                               appLanguage: .automatic, state: &state,
                                               probe: { model.answer($0, $1) })
        #expect(answer.fixed == nil)
    }

    @Test func namesSplitOrMisspelledInATranslationArePutRight() {
        let hints = ["Jonas von Halden", "Weil am Rhein"]
        #expect(NameHints.mend("My name is Jonas Von Hal den.", using: hints) == "My name is Jonas von Halden.")
        #expect(NameHints.mend("Ich heiße Jonas von Haldn und komme aus Weil Amrein.", using: hints)
                    == "Ich heiße Jonas von Halden und komme aus Weil am Rhein.")
        #expect(NameHints.mend("Jonas von Halden comes from Weil am Rhein.", using: hints)
                    == "Jonas von Halden comes from Weil am Rhein.")
    }

    @Test func formFieldsReadAsBlanksNotAsRunTogetherLabels() {
        let html = """
        <html><body><h1>Vorlage</h1><form>
        <div><label for="job">Beruf:</label><input type="text" id="job" placeholder="[Beruf]"></div>
        <div><label>Über mich:</label><textarea placeholder="Erzähl etwas"></textarea></div>
        <div><label>Stadt:</label><input type="text" value="Lindau"></div>
        <div><label>Status:</label><select><option>Privat</option><option selected>Firma</option></select></div>
        <div><label>Art:</label><select><option>Freelancer</option><option>Student</option></select></div>
        <input type="hidden" value="geheim"><button type="submit">Senden</button>
        </form></body></html>
        """
        let text = DocumentText.plainText(fromHTML: html)
        #expect(text.contains("Beruf: ____"))
        #expect(text.contains("Über mich: ____"))
        #expect(text.contains("Stadt: Lindau"))
        #expect(text.contains("Status: Firma"))
        #expect(text.contains("Art: ____"))
        #expect(!text.contains("Freelancer"), "options nobody picked are not content")
        #expect(!text.contains("geheim"))
        #expect(!text.contains("Erzähl etwas"), "hints in empty fields are not content")
    }

    @Test func transfersAddUpAcrossFilesDownloadingTogether() {
        final class Seen: @unchecked Sendable { var last: (Int64, Int64) = (0, 0) }
        let seen = Seen()
        let tally = TransferTally(total: 300) { done, total in seen.last = (done, total) }
        tally.update("a", bytes: 50)
        tally.update("b", bytes: 20)
        #expect(seen.last == (70, 300))
        tally.finish("a", bytes: 100)
        #expect(seen.last == (120, 300))
        tally.update("b", bytes: 200)
        tally.finish("b", bytes: 200)
        #expect(seen.last == (300, 300))
    }

    @Test func aLineBreakTypedIntoTheComposerIsFound() {
        #expect(ChatView.singleInsertedNewline(from: "Hallo", to: "Hallo\n") == "Hallo")
        #expect(ChatView.singleInsertedNewline(from: "Hallo Welt", to: "Hallo\n Welt") == "Hallo Welt")
        #expect(ChatView.singleInsertedNewline(from: "", to: "\n") == "")
        #expect(ChatView.singleInsertedNewline(from: "Hallo", to: "Hallo!") == nil)
        #expect(ChatView.singleInsertedNewline(from: "Hallo", to: "Hallo\n\n") == nil)
        #expect(ChatView.singleInsertedNewline(from: "Hallo", to: "Hall\n") == nil)
    }

    @Test func macModelsAreOfferedWhereTheyFit() {
        // A 12 GB iPhone's budget, a 32 GB Mac's, a 128 GB Mac's, a 512 GB Mac Studio's.
        for model in AIModel.macModels where model.isMacClass {
            #expect(!model.fitsThisDevice(budgetGB: 6.0, physicalGB: 12), "\(model.name)")
        }
        #expect(AIModel.gemma4_12B.fitsThisDevice(budgetGB: 12, physicalGB: 17))
        #expect(!AIModel.gemma4_12B.isMacClass, "listed on 16 GB iPads that can run it")
        // 32 GB (34 decimal GB): everything up to 35B A3B.
        for model in [AIModel.qwen36_35BA3B, .qwen38_27B, .qwen36_27B, .gemma4_31B, .gemma4_26BA4B, .gemma4_12B] {
            #expect(model.fitsThisDevice(budgetGB: 26.5, physicalGB: 34), "\(model.name)")
        }
        // 24 GB: the dense 27B squeezes into the budget but not into the RAM it needs.
        #expect(AIModel.gemma4_26BA4B.fitsThisDevice(budgetGB: 20.1, physicalGB: 26))
        #expect(!AIModel.qwen36_27B.fitsThisDevice(budgetGB: 20.1, physicalGB: 26))
        #expect(!AIModel.qwen38_27B.fitsThisDevice(budgetGB: 20.1, physicalGB: 26))
        // Every built-in model downloads from a pinned, checked commit.
        #expect(BuiltInModelManifests.manifest(for: "mlx-community/Qwen3.8-27B-4bit")?.commit
                == "b935172e4bb5dcd0543774a34748fb92422e3027")
        #expect(AIModel.qwen38_27B.kvKilobytesPerToken == 64)
        #expect(!AIModel.qwen35_122BA10B.fitsThisDevice(budgetGB: 26.5, physicalGB: 34))
        #expect(AIModel.qwen35_122BA10B.fitsThisDevice(budgetGB: 102, physicalGB: 137))
        #expect(!AIModel.qwen35_397BA17B.fitsThisDevice(budgetGB: 102, physicalGB: 137))
        #expect(AIModel.qwen35_397BA17B.fitsThisDevice(budgetGB: 412, physicalGB: 550))
        #expect(Set(AIModel.macModels.map(\.id)) == AIModel.macModelIds)
        for model in AIModel.macModels {
            #expect(AIModel.measuredMemoryGB[model.id] != nil, "\(model.name) has a memory figure")
            #expect(model.supportsVision)
        }
    }

    @Test func qwenThreeSixGetsTheQwenRepetitionPenalty() {
        for model in AIModel.builtInModels where (model.huggingFaceId ?? "").contains("Qwen3.6") {
            #expect(model.repetitionPenalty == 1.05)
        }
    }
}

/// 3.6.4: answers cut at the length limit, a document's own text, lists
/// that repeat with their numbers counting up, hyphenated names from the
/// word list, and a full stop delivered on its own.
struct LimitsDocumentsAndHyphenatedNamesTests {

    @Test func longerAnswersFitThePhonesWindow() {
        #expect(MLXService.answerTokenLimit(window: 2048) == 1200)
        #expect(MLXService.answerTokenLimit(window: 8192) == 2730)
        #expect(MLXService.answerTokenLimit(window: 32_768) == 4096)
        // A web page took the smallest model up to 1,400 tokens in tests.
        #expect(MLXService.answerTokenLimit(window: 8192) > 1400)
    }

    @Test @MainActor func theSmallestModelGetsItsWindowOnAFourGigabytePhone() {
        // A 4 GB phone's budget is 1 GB. At the assumed 112 KiB a token the
        // 0.8B model got about 2,300 tokens; it costs 12.
        #expect(AIModel.qwen35_08B8.kvKilobytesPerToken == 12)
        #expect(MLXService.effectiveContextWindow(for: .qwen35_08B8, requested: 8192, usableMemoryGB: 1) == 8192)
        // Qwen3-VL keeps every token in every layer: still held back.
        #expect(MLXService.effectiveContextWindow(for: .qwen3VL8BPro, requested: 32_768, usableMemoryGB: 6) < 32_768)
    }

    @Test func anAnswerCutAtTheLimitSaysSoAndClosesItsCode() {
        let cut = RepetitionGuard.cutAtLimit("Hier ist der Code:\n```html\n<input type=\"email\" placeholder=\"", language: .german)
        #expect(cut.contains("placeholder=\"\n```"))
        #expect(cut.hasSuffix("Bitte um eine kürzere Fassung.)*"))
        #expect(RepetitionGuard.limitNotes.count == 13)
    }

    @Test func aListRepeatingWithItsNumbersCountingUpIsStopped() throws {
        func pair(_ n: Int) -> String {
            """
            \(n). Analyse der Passagen (Seite 5)
            • Ziel: Eine Zusammenfassung der Passagen aus den angehängten Dokumenten.
            • Anforderung: Die Analyse erfolgt, um eine Zusammenfassung zu erstellen.


            \(n + 1). Kontaktformular (Seite 5)
            • Anforderung: Ein Kontaktformular wird erstellt, das nach der Eingabe von Name und E-Mail funktioniert.


            """
        }
        let start = "Hier ist die Analyse:\n\n"
        let looping = start + pair(5) + pair(7) + pair(9) + pair(11)
        let cut = try #require(RepetitionGuard.cut(looping))
        #expect(cut.hasPrefix(start + "5. Analyse"))
        #expect(!cut.contains("11. Analyse"))
        #expect(RepetitionGuard.cut(start + pair(5) + pair(7)) == nil, "twice is not yet a loop")
    }

    @Test func numbersInAFixedFrameAreNotALoop() {
        let table = (1...60).map { "\($0) x 7 = \($0 * 7)" }.joined(separator: "\n")
        #expect(RepetitionGuard.cut(table) == nil)
        let dates = (1...40).map { "- \($0).03.2027: Termin um \($0 % 12 + 8):00" }.joined(separator: "\n")
        #expect(RepetitionGuard.cut(dates) == nil)
    }

    @Test func plainTextRequestsAreRecognised() {
        for request in ["Sag mir was da als reiner Text steht", "Zeig mir den ganzen Text.", "Was steht da drin?",
                        "Gib mir den Text des Dokuments", "Show me the full text", "What does it say?",
                        "give me the plain text", "Montre-moi le texte", "Muéstrame el texto completo",
                        "Покажи весь текст", "全文を見せて", "显示全文"] {
            #expect(TurnContext.asksForDocumentText(request), "\(request)")
        }
        for request in ["Fasse den reinen Text zusammen", "Übersetze den ganzen Text ins Englische",
                        "Worum geht es im ganzen Text?", "Was steht im Dokument über die Garantie?",
                        "Schreib mir den Text für eine Einladung", "What is the whole text about?",
                        "Summarize the full text", "Wie spät ist es?"] {
            #expect(!TurnContext.asksForDocumentText(request), "\(request)")
        }
    }

    @Test @MainActor func aDocumentsTextIsShownAsWritten() {
        let text = "[Page 1]\n# Titel\n<h1>Jonas von Halden</h1>\n*Sternchen* und _Unterstriche_"
        let answer = TurnContext.documentTextAnswer(name: "seite.pdf", text: text, language: .german)
        #expect(answer.hasPrefix("Das ist der Text aus „seite.pdf“"))
        #expect(answer.contains("\\# Titel"))
        #expect(answer.contains("\\<h1\\>Jonas von Halden\\</h1\\>"))
        #expect(MarkdownText.plainText(answer).contains("<h1>Jonas von Halden</h1>"))
        #expect(MarkdownText.plainText(answer).contains("*Sternchen* und _Unterstriche_"))
        #expect(TurnContext.DocumentTextPhrases.all.count == 13)

        let long = (1...400).map { "Zeile \($0) mit etwas Text darin." }.joined(separator: "\n")
        let shortened = TurnContext.documentTextAnswer(name: "lang.txt", text: long, language: .german, limit: 2000)
        #expect(shortened.contains("Gekürzt:"))
        #expect(!shortened.contains("Zeile 400"))
        #expect(shortened.count < 2600)
    }

    @Test func excerptsAreInDocumentOrderWithoutPartNumbers() {
        let chunks = [
            DocumentChunk(documentName: "seite.pdf", text: "Später Teil.", position: 4, tokens: []),
            DocumentChunk(documentName: "seite.pdf", text: "Anfang.", position: 0, tokens: []),
        ]
        let sections = DocumentIndex.excerptSections(chunks)
        #expect(sections.count == 1)
        let section = sections[0]
        #expect(section.contains("Excerpts from the user's document \"seite.pdf\""))
        #expect(section.range(of: "Anfang.")!.lowerBound < section.range(of: "Später Teil.")!.lowerBound)
        #expect(!section.contains("part 5"))
    }

    @Test func hyphenatedNamesFromTheWordListAreMended() {
        // Heard with a short part missing and a letter lost, as three words.
        #expect(NameHints.mend("Mein Künstlername ist Igel Loti Rocker.", using: ["Igel-the-Lotti-Rocker"])
                == "Mein Künstlername ist Igel-the-Lotti-Rocker.")
        #expect(NameHints.mend("My artist name is Igel Loti Rocker.", using: ["Igel-the-Lotti-Rocker"])
                == "My artist name is Igel-the-Lotti-Rocker.")
        // Heard as one hyphenated word.
        #expect(NameHints.mend("Ich bin Igel-Loti-Rocker.", using: ["Igel-the-Lotti-Rocker"])
                == "Ich bin Igel-the-Lotti-Rocker.")
        // Right already, or nothing like it.
        #expect(NameHints.mend("Ich bin Igel-the-Lotti-Rocker.", using: ["Igel-the-Lotti-Rocker"])
                == "Ich bin Igel-the-Lotti-Rocker.")
        #expect(NameHints.mend("Der Igel schläft im Garten.", using: ["Igel-the-Lotti-Rocker"])
                == "Der Igel schläft im Garten.")
        #expect(NameHints.parts(of: "Igel-the-Lotti-Rocker") == ["Igel", "the", "Lotti", "Rocker"])
    }

    @Test func aFullStopDeliveredOnItsOwnJoinsTheSentence() {
        #expect(Transcriber.joining("Ich komme aus Weil am Rhein", ".", separator: " ") == "Ich komme aus Weil am Rhein.")
        #expect(Transcriber.joining("Hallo", ", wie geht's", separator: " ") == "Hallo, wie geht's")
        #expect(Transcriber.joining("Erster Satz.", "Zweiter Satz.", separator: " ") == "Erster Satz. Zweiter Satz.")
        #expect(Transcriber.joining("", "Hallo", separator: " ") == "Hallo")
        #expect(Transcriber.joining("Hallo", "", separator: " ") == "Hallo")
    }
}

/// 3.6.5: a page about someone unknown without the life story the model
/// made up, the assistant not introducing itself unasked, a page's own text
/// on request, and names from the word list in recordings and answers.
struct MadeUpFactsPagesAndNamesTests {

    private func cleaned(_ answer: String, user: String = "Erstelle mir eine Internetseite über Jonas von Halden") -> String {
        InventedFacts.removed(from: answer, name: "Jonas von Halden", userText: user, language: .german)
    }

    @Test func aMadeUpJobInThePageBecomesAPlaceholder() {
        let page = """
        ```html
        <section>
            <h2>Über Jonas</h2>
            <p>
                Jonas ist ein erfahrener Designer und Architekt, der sich mit
                dem Thema Architektur und Nachhaltigkeit auseinandersetzt.
                Seine Arbeit zielt darauf ab, moderne Strukturen zu vereinen.
            </p>
            <p><strong>Jonas von Halden</strong> ist ein erfahrener Entwickler.</p>
        </section>
        ```
        """
        let result = cleaned(page)
        #expect(!result.contains("Architekt"))
        #expect(!result.contains("Entwickler"))
        #expect(!result.contains("Seine Arbeit"))
        #expect(result.contains("<h2>Über Jonas</h2>"))
        #expect(result.contains("[Über mich]"))
        #expect(result.contains("<p>[Über mich]</p>"))
    }

    @Test func aTaglineWithAMadeUpJobBecomesAPlaceholder() {
        let page = """
        ```html
        <title>Jonas von Halden - Designer</title>
        <h1>Jonas von Halden</h1>
        <p>Entwickler & Designer. Ich bringe neue Ideen in die Welt ein.</p>
        <p>Der Schauspieler, der Geschichten erzählt.</p>
        <nav><a href="#kontakt">Kontakt</a></nav>
        ```
        """
        let result = cleaned(page)
        #expect(result.contains("<title>Jonas von Halden - [Beruf]</title>"))
        #expect(result.contains("<p>[Beruf] Ich bringe neue Ideen in die Welt ein.</p>"))
        #expect(result.contains("<p>[Beruf]</p>"))
        #expect(result.contains("<h1>Jonas von Halden</h1>") && result.contains(">Kontakt</a>"))
        // A job after a placeholder label, in Markdown.
        let markdown = "**[Name]** **Jonas von Halden**\n**[Beruf]** **Künstler / Designer / Fotograf**\n**[Über mich]**"
        let fields = cleaned(markdown)
        #expect(fields == "**[Name]** **Jonas von Halden**\n**[Beruf]**\n**[Über mich]**")
        let below = cleaned("**[Beruf]**\n**Künstler / Designer / Fotograf**\n\n**[Über mich]**")
        #expect(below == "**[Beruf]**\n\n\n**[Über mich]**")
        #expect(cleaned("**Beruf:**\nSchreiner") == "**Beruf:**\nSchreiner", "not a job the list knows: left alone")
        // What the user said stays.
        let anna = InventedFacts.removed(from: "```html\n<p>Fotografin aus Lindau</p>\n```", name: "Anna von Berg",
                                         userText: "Erstelle eine Seite über Anna von Berg, Fotografin in Lindau", language: .german)
        #expect(anna.contains("<p>Fotografin aus Lindau</p>"))
        #expect(InventedFacts.withJobWordsReplaced("Künstler / Designer und Fotograf aus Lindau", placeholder: "[Beruf]")
                == "[Beruf] aus Lindau")
    }

    @Test func theTextAroundThePageLosesItsLifeStoryToo() {
        let text = "*Dieser Text wurde erstellt, um die Rolle von Jonas von Halden zu veranschaulichen. Er ist ein bekannter Autor und Herausgeber, der sich für die Kunst des Schreibens interessiert.*"
        let result = cleaned(text)
        #expect(result.hasPrefix("*Dieser Text wurde erstellt, um die Rolle von Jonas von Halden zu veranschaulichen."))
        #expect(!result.contains("Autor"))
        #expect(result.hasSuffix("[Über mich]*"))
        #expect(cleaned("- **Position:** Designer / Künstler") == "- **Position:** [Beruf]")
        #expect(cleaned("**Beruf:** Designer") == "**Beruf:** [Beruf]")
        // A made-up birthday and what follows it; a date's full stop ends nothing.
        let born = cleaned("Jonas wurde am 15. Mai 1984 geboren. Er ist ein aktiver Schauspieler und lebt in Berlin.")
        #expect(!born.contains("Schauspieler") && !born.contains("1984"))
        // A job claimed before the template's own placeholder.
        let mixed = cleaned("Jonas von Halden ist ein erfahrener Entwickler und Designer, der sich mit dem Thema [Beruf] beschäftigt.")
        #expect(!mixed.contains("Entwickler"))
    }

    @Test func templatesAndWhatTheUserSaidAreLeftAlone() {
        for kept in [
            "Ich bin ein erfahrener [Beruf] mit viel Erfahrung in [Über mich].",
            "Hier ist die Vorlage für die Webseite von Jonas von Halden.",
            "<p>&copy; 2026 Jonas von Halden. Alle Rechte vorbehalten.</p>",
            "<h2>Meine Berufstätigkeit</h2>",
            "**Beruf:** [Beruf]",
            "Ich habe die Seite als Vorlage für dich erstellt.",
            "Ich bin Jonas von Halden.",
        ] {
            #expect(cleaned(kept) == kept, "\(kept)")
        }
        let given = "<p>Jonas von Halden ist ein erfahrener Schreiner aus Lindau.</p>"
        #expect(cleaned(given, user: "Erstelle eine Webseite über Jonas von Halden, er ist Schreiner in Lindau.") == given)
        // Another language: the same in English.
        let english = InventedFacts.removed(
            from: "This page is about Jonas von Halden. He is a well-known author and publisher.",
            name: "Jonas von Halden", userText: "Make a website about Jonas von Halden", language: .english)
        #expect(english == "This page is about Jonas von Halden. [About me]")
    }

    @Test func theAssistantDoesNotIntroduceItselfUnasked() {
        #expect(TurnContext.withoutSelfIntroduction(
            "Hallo! Ich bin AIGoodbye, der Online-Dealer von Glück.\n\nHier ist die Vorlage.",
            question: "Erstelle mir eine Internetseite über Jonas von Halden") == "Hier ist die Vorlage.")
        #expect(TurnContext.withoutSelfIntroduction(
            "Hallo! Ich bin der AI-Helper von Dmitry Mikhaylov (Dealer of Happiness). Hier ist die Vorlage.",
            question: "Schreib mir HTML") == "Hier ist die Vorlage.")
        // Still arriving: nothing yet.
        #expect(TurnContext.withoutSelfIntroduction("Hallo! Ich bin AIGood", question: "Schreib mir HTML") == "")
        // Asked who it is, or nothing else to say: kept.
        let intro = "Hallo! Ich bin AiGoodbye, ein Assistent, der offline auf deinem Gerät läuft."
        #expect(TurnContext.withoutSelfIntroduction(intro, question: "Wer bist du?") == intro)
        #expect(TurnContext.withoutSelfIntroduction(intro, question: "Hallo") == intro)
        #expect(TurnContext.withoutSelfIntroduction("Ich bin mir nicht sicher.", question: "Wie spät ist es?") == "Ich bin mir nicht sicher.")
    }

    @Test @MainActor func thePageInAnAnswerIsGivenAsText() throws {
        let answer = """
        Hier ist die Vorlage:

        ```html
        <!DOCTYPE html>
        <html lang="de">
        <head><title>Jonas von Halden</title><style>body { margin: 0; }</style></head>
        <body>
            <h1>Jonas von Halden</h1>
            <p>Hier finden Sie Beispiele für Ihre Arbeit.</p>
            <label for="job">Beruf:</label> <input type="text" id="job">
        </body>
        </html>
        ```
        """
        let page = try #require(TurnContext.pageCode(in: answer))
        let text = DocumentText.plainText(fromHTML: page)
        #expect(text.contains("Jonas von Halden"))
        #expect(text.contains("Hier finden Sie Beispiele für Ihre Arbeit."))
        #expect(!text.contains("margin"))
        let reply = TurnContext.pageTextAnswer(text: text, language: .german)
        #expect(reply.hasPrefix("Das ist der Text der Seite aus meiner Antwort oben"))
        #expect(TurnContext.pageIntros.count == 13)
        #expect(TurnContext.pageCode(in: "Kein Code hier.") == nil)
        #expect(TurnContext.pageCode(in: "```python\nprint('hallo')\n```") == nil)
    }

    @Test func askedWhatIsInAPictureTheModelIsToldToDescribeOnlyThat() {
        for question in ["Was ist auf diesem Bild?", "Was siehst du auf diesem Bild?", "Beschreibe das Bild.",
                         "What do you see?", "What's in this picture?", "Décris cette image.", "Was ist das?"] {
            #expect(TurnContext.asksToDescribePicture(question), "\(question)")
        }
        for question in ["Was steht auf dem Schild?", "Wie viele Birnen sind es?", "What does the sign say?",
                         "Wie spät ist es?"] {
            #expect(!TurnContext.asksToDescribePicture(question), "\(question)")
        }
        let sent = TurnContext.wrap("Was ist auf diesem Bild?", question: "Was ist auf diesem Bild?",
                                    appLanguage: .automatic, hasImage: true)
        #expect(sent.hasSuffix("(Antworte auf Deutsch. Beschreib nur, was auf dem Bild zu sehen ist.)"))
        // Without a picture, no such note.
        let plain = TurnContext.wrap("Was ist das?", question: "Was ist das?", appLanguage: .automatic)
        #expect(!plain.contains("Bild zu sehen"))
        #expect(TurnContext.Phrases.pictureNotes.count == 13)
    }

    @Test func longNamesHeardInAnotherLanguageAreMended() {
        let hints = ["Fuchs-the-Lotti-Rocker"]
        #expect(NameHints.mend("My artist name is Fuks Loti Rocker, and I come from Lindau.", using: hints)
                == "My artist name is Fuchs-the-Lotti-Rocker, and I come from Lindau.")
        #expect(NameHints.mend("We went to see from the Rocker show.", using: hints)
                == "We went to see from the Rocker show.", "four letters in ten wrong is not the name")
        #expect(NameHints.mend("Die Rocker spielen heute.", using: hints) == "Die Rocker spielen heute.")
        // Every sentence of a longer text, not just one of them.
        let transcript = "Mein Name ist Fuchs the Loti Rocker. Ja, Fuchs the Loti Rocker, so heiße ich."
        #expect(NameHints.mendAll(transcript, using: hints)
                == "Mein Name ist Fuchs-the-Lotti-Rocker. Ja, Fuchs-the-Lotti-Rocker, so heiße ich.")
        #expect(NameHints.mendAll("Ein Bild von Fuchs der Lotti-Rocker.", using: hints)
                == "Ein Bild von Fuchs-the-Lotti-Rocker.")
    }
}

// MARK: - What the app knows exactly (3.6.6)

struct AppFactsTests {

    let assistant = AppFacts.Assistant(appVersion: "3.6.6", modelName: "Qwen3.5 Vision 0.8B",
                                       modelMaker: "Alibaba", seesPictures: true)

    @Test func questionsAboutTheAssistantAreRecognized() {
        let expected: [(String, AppFacts.SelfTopic)] = [
            ("In welcher Sprache bist du programmiert?", .programmingLanguage),
            ("What programming language are you written in?", .programmingLanguage),
            ("In welchen Sprachen könntest du programmieren", .coding),
            ("Könntest du mir eine App programmieren?", .coding),
            ("Kannst du programmieren?", .coding),
            ("Can you make me an app?", .coding),
            ("Wann wurdest du erschaffen?", .origin),
            ("Wie alt bist du?", .origin),
            ("Who made you?", .origin),
            ("Welches Modell bist du?", .model),
            ("Bist du ChatGPT?", .model),
            ("Informationen über dich.", .about),
            ("Wer bist du?", .about),
            ("Tell me about yourself", .about),
        ]
        for (question, topic) in expected {
            #expect(AppFacts.selfTopic(of: question) == topic, "\(question)")
        }
        // A task in the question, or a question about something else: the model's.
        for question in ["Kannst du mir einen Igel-the-Lotti-Rocker Code programmieren",
                         "Kannst du mir eine App programmieren, die mich ans Wassertrinken erinnert?",
                         "Wer ist Albert Einstein?", "Was weißt du über mich?", "Info über das Projekt Apollo",
                         "Wann wurde Python erfunden?", "Kannst du mir helfen?", "Wie alt ist die Erde?",
                         "Wer bist du eigentlich, dass du mir das sagst? Erklär mir lieber die Photosynthese."] {
            #expect(AppFacts.selfTopic(of: question) == nil, "\(question)")
        }
    }

    @Test func theAppSaysWhatItIsAndWhoMadeIt() {
        let origin = AppFacts.selfAnswer(.origin, assistant: assistant, language: .german)
        #expect(origin.contains("Dmitry Mikhaylov") && origin.contains("3.6.6"))
        #expect(origin.contains("Qwen3.5 Vision 0.8B von Alibaba"))
        let language = AppFacts.selfAnswer(.programmingLanguage, assistant: assistant, language: .german)
        #expect(language.contains("Swift") && language.contains("Python"))
        let coding = AppFacts.selfAnswer(.coding, assistant: assistant, language: .german)
        #expect(coding.hasPrefix("Ja, ich kann Code schreiben"))
        // "Apple Intelligence", not "Apple Intelligence von Apple".
        let apple = AppFacts.Assistant(appVersion: "3.6.6", modelName: "Apple Intelligence", modelMaker: "Apple", seesPictures: false)
        let model = AppFacts.selfAnswer(.model, assistant: apple, language: .german)
        #expect(model.contains("Apple Intelligence.") && !model.contains("von Apple"))
        #expect(!AppFacts.selfAnswer(.about, assistant: apple, language: .german).contains("Bilder"))
        // Every language has every answer, with the placeholders in it.
        #expect(AppFacts.SelfPhrases.all.count == 13 && AppFacts.UUIDPhrases.all.count == 13)
        for (_, p) in AppFacts.SelfPhrases.all {
            #expect(p.origin.contains("{model}") && p.origin.contains("{version}") && p.model.contains("{model}"))
        }
        // While a persona speaks, "Wer bist du?" is the persona's.
        #expect(AppFacts.answer(for: "Wer bist du?", assistant: assistant, language: .german, personaActive: true) == nil)
    }

    @Test func aUUIDIsReadExactly() {
        // Version 5 of "Jonas von Halden/Igel-the-Lotti-Rocker" in the DNS namespace.
        let message = """
        Bitte dekodiere bzw. interpretiere diesen UUID-Code und prüfe, ob sich daraus mein ursprünglicher Name rekonstruieren lässt.
        UUID: 3ee9e1dc-ade6-55e6-9bc3-1ebaaa50dd99
        Der ursprüngliche Name lautet:
        Jonas von Halden/Igel-the-Lotti-Rocker
        """
        let answer = AppFacts.answer(for: message, assistant: assistant, language: .german) ?? ""
        #expect(answer.contains("ist eine gültige UUID") && answer.contains("Version 5") && answer.contains("SHA-1"))
        #expect(answer.contains("Geprüft") && answer.contains("„Jonas von Halden/Igel-the-Lotti-Rocker“") && answer.contains("DNS"))
        #expect(answer.contains("nicht zurückgewinnen"))
        // Another name: computed, and said not to match.
        let other = AppFacts.answer(for: message.replacingOccurrences(of: "Igel", with: "Fuchs"), assistant: assistant, language: .german) ?? ""
        #expect(other.contains("Keine ergibt diese UUID") && !other.contains("Geprüft"))
        // Version 3 in the URL namespace.
        let v3 = AppFacts.answer(for: "UUID 84433043-2d8a-3cfe-8af0-4f3c53601248 für \"Anna von Berg\" prüfen", assistant: assistant, language: .german) ?? ""
        #expect(v3.contains("Version 3") && v3.contains("MD5") && v3.contains("URL"))
        // Times in versions 1 and 7, a random version 4, the nil UUID.
        let utc = TimeZone(identifier: "UTC")!
        let v1 = AppFacts.uuidAnswer(for: "c232ab00-9414-11ec-b3c8-9f6bdeced846", language: .english, timeZone: utc) ?? ""
        #expect(v1.contains("version 1") && v1.contains("2022") && v1.contains("7:22:22"))
        let v7 = AppFacts.uuidAnswer(for: "What is 017f22e2-79b0-7cc3-98c4-dc0c0c07398f?", language: .english, timeZone: utc) ?? ""
        #expect(v7.contains("version 7") && v7.contains("February 22, 2022"))
        let v4 = AppFacts.uuidAnswer(for: "Was bedeutet f47ac10b-58cc-4372-a567-0e02b2c3d479?", language: .german) ?? ""
        #expect(v4.contains("Version 4") && v4.contains("zufällig"))
        #expect((AppFacts.uuidAnswer(for: "00000000-0000-0000-0000-000000000000 uuid?", language: .german) ?? "").contains("Null-UUID"))
    }

    @Test func aWrongUUIDIsSaidToBeWrongAndWhy() {
        let short = AppFacts.uuidAnswer(for: "Ist 0df1f64e-903c-5aaa-a700-056f55264 eine gültige UUID?", language: .german) ?? ""
        #expect(short.contains("keine gültige UUID") && short.contains("29 Zeichen"))
        let letter = AppFacts.uuidAnswer(for: "Prüf diese UUID: 0df1f64e-903c-5aaa-a700-056f552646fg", language: .german) ?? ""
        #expect(letter.contains("keine gültige UUID") && letter.contains(": g."))
        let groups = AppFacts.uuidAnswer(for: "Prüf diese UUID: 0df1f64e9-03c-5aaa-a700-056f552646ff", language: .german) ?? ""
        #expect(groups.contains("9-3-4-4-12"))
    }

    @Test func aUUIDInAnotherRequestIsLeftToTheModel() {
        #expect(AppFacts.uuidAnswer(for: "Schreib eine Python-Funktion, die die UUID f47ac10b-58cc-4372-a567-0e02b2c3d479 prüft", language: .german) == nil)
        #expect(AppFacts.uuidAnswer(for: "Meine Bestellnummer ist f47ac10b-58cc-4372-a567-0e02b2c3d479, schreib mir bitte eine E-Mail an den Support.", language: .german) == nil)
        #expect(AppFacts.uuidAnswer(for: "Wie geht es dir heute?", language: .german) == nil)
        #expect(AppFacts.uuidToken(in: "Das Treffen ist am Mon-Tue-Wed-Thu-Friday") == nil)
    }

    @Test func projectsNobodyKnowsAreNotDescribed() async {
        #expect(TurnContext.askedProject(in: "Info über das Projekt AI 666") == "AI 666")
        #expect(TurnContext.askedProject(in: "Info über das Projekt Hello world") == "Hello world")
        #expect(TurnContext.askedProject(in: "Was ist das Projekt Nordlicht X9?") == "Nordlicht X9")
        #expect(TurnContext.askedProject(in: "Tell me about project Apollo") == "Apollo")
        #expect(TurnContext.askedProject(in: "Info über Albert Einstein") == nil)
        #expect(TurnContext.askedProject(in: "Erstelle ein Projekt für meine Schule") == nil)
        #expect(TurnContext.nameCandidate(in: "Info über das Projekt Jonas von Halden") == "Jonas von Halden")

        var state = PeopleState()
        let unknown = await PeopleGuard.resolve(question: "Info über das Projekt Igel-the-Lotti-Rocker", hasImage: false,
                                                appLanguage: .automatic, fallbackLanguage: .german, state: &state,
                                                probe: { _, _ in "No" })
        #expect(unknown.fixed?.contains("„Igel-the-Lotti-Rocker“") == true)
        #expect(unknown.fixed?.contains("keine verlässlichen Informationen") == true)
        // One yes is enough: the model describes it.
        var asked = 0
        var state2 = PeopleState()
        let known = await PeopleGuard.resolve(question: "Info über das Projekt Apollo", hasImage: false,
                                              appLanguage: .automatic, fallbackLanguage: .german, state: &state2,
                                              probe: { prompt, _ in asked += 1; return prompt.contains("real, well-known") ? "Yes" : "No" })
        #expect(known.fixed == nil && asked >= 2)
    }

    @Test func thePlainTextOfCodeIsTheCodeAsItWas() {
        let answer = """
        Hier ist ein Beispiel in Python:

        ```python
        import random

        def igel():
            igel_zahl = random.randint(1, 5)
            for i in range(igel_zahl):
                print("Igel!")
        ```

        Viel Spaß!
        """
        let blocks = TurnContext.codeBlocks(in: answer)
        #expect(blocks.count == 1 && blocks[0].tag == "python")
        let text = TurnContext.codeTextAnswer(blocks: blocks, language: .german)
        #expect(text.hasPrefix("Das ist der Code aus meiner Antwort oben"))
        #expect(text.contains("```python\nimport random\n\ndef igel():\n    igel_zahl = random.randint(1, 5)\n    for i in range(igel_zahl):\n        print(\"Igel!\")\n```"))
        #expect(TurnContext.codeBlocks(in: "Keine Code-Blöcke hier.").isEmpty)
        #expect(TurnContext.codeIntros.count == 13)
    }
}

// MARK: - 3.6.7: the app by name, its own text back, mended Python

struct AppByNameEchoAndCodeTests {

    let assistant = AppFacts.Assistant(appVersion: "3.6.7", modelName: "Qwen3.5 Vision 0.8B",
                                       modelMaker: "Alibaba", seesPictures: true)

    @Test func questionsAboutTheAppByNameAreAnsweredByTheApp() {
        let expected: [(String, AppFacts.SelfTopic)] = [
            ("Wer hat AiGoodbye entwickelt?", .origin),
            ("Wann wurde AiGoodbye entwickelt?", .origin),
            ("Welches KI-Modell verwendet AiGoodbye aktuell?", .model),
            ("In welcher Sprache ist AiGoodbye programmiert?", .programmingLanguage),
            ("Was ist AiGoodbye?", .about),
            ("Kann AiGoodbye Bilder beschreiben?", .abilities),
            ("Who made AiGoodbye?", .origin),
            ("Which model does this app use?", .model),
            ("Welche Aufgaben kannst du erledigen?", .abilities),
            ("Was kannst du alles?", .abilities),
            ("What can you do?", .abilities),
        ]
        for (question, topic) in expected {
            #expect(AppFacts.selfTopic(of: question) == topic, "\(question)")
        }
        for question in ["Wie lösche ich einen Chat in AiGoodbye?", "Ist AiGoodbye kostenlos?",
                         "Was kannst du mir über Berlin erzählen?", "Welche App ist gut für Fotos?",
                         "Schreib eine kurze Werbung für AiGoodbye."] {
            #expect(AppFacts.selfTopic(of: question) == nil, "\(question)")
        }
        let model = AppFacts.answer(for: "Welches KI-Modell verwendet AiGoodbye aktuell?", assistant: assistant, language: .german) ?? ""
        #expect(model.contains("Qwen3.5 Vision 0.8B von Alibaba") && !model.contains("GPT"))
        let abilities = AppFacts.selfAnswer(.abilities, assistant: assistant, language: .german)
        #expect(abilities.contains("nichts im Internet nachsehen") && abilities.contains("Medizin, Recht oder Geld"))
        for (_, p) in AppFacts.SelfPhrases.all {
            #expect(!p.abilities.isEmpty && p.abilitiesNoPictures.count < p.abilities.count)
        }
    }

    @Test func theUsersOwnCodeComesBackExactly() {
        let message = "def hallo():\n  name = \"Igel-the-Lotti-Rocker\"\n\tprint(\"Hallo\", name)\n\nhallo()\n\n\nGib mir diesen Code exakt und unverändert zurück."
        let answer = AppFacts.answer(for: message, assistant: assistant, language: .german) ?? ""
        #expect(answer.hasPrefix("Hier ist es, Zeichen für Zeichen so, wie du es geschrieben hast:"))
        #expect(answer.contains("```\ndef hallo():\n  name = \"Igel-the-Lotti-Rocker\"\n\tprint(\"Hallo\", name)\n\nhallo()\n```"))
        // In fences, with the request first.
        let fenced = AppFacts.echoAnswer(for: "Return this exactly as it is:\n```swift\nlet a = 1\n    let b = 2\n```", language: .english) ?? ""
        #expect(fenced.contains("```swift\nlet a = 1\n    let b = 2\n```"))
        // Something to do with the text, or nothing to give back: the model's.
        #expect(AppFacts.echoAnswer(for: "Schreibe den Text noch einmal, aber exakt ohne Fehler:\nDas ist ein Tset.", language: .german) == nil)
        #expect(AppFacts.echoAnswer(for: "Gib mir den Code exakt zurück.", language: .german) == nil)
        #expect(AppFacts.echoAnswer(for: "Schreibe mir genau drei Ideen für ein Spiel.\nMit Fröschen.", language: .german) == nil)
        #expect(AppFacts.echoIntros.count == 13)
    }

    @Test func pythonWithAMissingImportGetsIt() {
        let answer = "Hier:\n\n```python\nclass App:\n    def save(self):\n        with open(\"a.json\", \"w\") as f:\n            json.dump(self.tasks, f)\n        if not os.path.exists(\"a\"):\n            pass\n        for t in json.load(open(\"a.json\")):\n            print(t, datetime.now())\n```\n\nViel Spaß!"
        let fixed = CodeRepair.repaired(answer, language: .german)
        #expect(fixed.contains("```python\nimport os\nimport json\nfrom datetime import datetime\nclass App:"))
        #expect(fixed.contains("```\n\n*(Die App hat fehlende Importe ergänzt: os, json, datetime.)*\n\nViel Spaß!"))
        // Already imported, or the code's own variable: left alone.
        let fine = "```python\nimport json\njson.dumps({})\n```"
        #expect(CodeRepair.repaired(fine, language: .german) == fine)
        let own = "```python\ndef show(json):\n    print(json.keys())\nfor os in ['a']:\n    print(os.upper())\n```"
        #expect(CodeRepair.repaired(own, language: .german) == own)
        // Not Python: not touched.
        let js = "```javascript\nconsole.log(json.stringify(x))\n```"
        #expect(CodeRepair.repaired(js, language: .german) == js)
    }

    @Test func functionsWrittenASecondTimeAreDropped() {
        let code = """
        ```python
        class ToDoApp:
            def __init__(self):
                self.tasks = []

            def display_tasks(self):
                print(", ".join(self.tasks))

            def save_to_file(self, filename="to-do.txt"):
                with open(filename, "w", encoding="utf-8") as f:
                    for task in self.tasks:
                        f.write(task + "\\n")

            def save_to_file(self, filename="to-do.txt"):
                self.save_to_file(filename)

            def display_tasks(self):
                self.display_tasks()

            @property
            def count(self):
                return len(self.tasks)

            @count.setter
            def count(self, value):
                pass

            def add_task(self, text):
        ```

        (Hier angehalten: Die Antwort hatte begonnen, sich zu wiederholen.)
        """
        let fixed = CodeRepair.repaired(code, language: .german)
        #expect(!fixed.contains("self.save_to_file(filename)") && !fixed.contains("self.display_tasks()"))
        #expect(fixed.contains("f.write(task + \"\\n\")") && fixed.contains("print(\", \".join(self.tasks))"))
        #expect(fixed.contains("@count.setter\n    def count(self, value):"), "a setter is meant to share the name")
        #expect(fixed.contains("def add_task(self, text):"), "the first add_task is the only one")
        #expect(fixed.contains("*(Die App hat doppelt geschriebene Funktionen entfernt: save_to_file, display_tasks.)*"))
        // The same helper inside two methods is not a repeat.
        let helpers = "```python\nclass A:\n    def one(self):\n        def helper():\n            return 1\n        return helper()\n    def two(self):\n        def helper():\n            return 2\n        return helper()\n```"
        #expect(CodeRepair.repaired(helpers, language: .german) == helpers)
        let branches = "```python\nif x:\n    def f():\n        return 1\nelse:\n    def f():\n        return 2\n```"
        #expect(CodeRepair.repaired(branches, language: .german) == branches)
        #expect(CodeRepair.notes.count == 13)
    }

    @Test func newCodeAfterCodeIsWrittenWithoutTheChat() {
        let earlier = ["Hier ist es:\n\n```\nprint(\"Hallo\")\n```"]
        #expect(TurnContext.asksForNewCode("Schreibe mir den Python-Code für eine kleine To-do-App mit Hinzufügen, Anzeigen und Löschen von Aufgaben.", earlierAnswers: earlier))
        #expect(TurnContext.asksForNewCode("Write a Python script for a calculator.", earlierAnswers: earlier))
        // Nothing to copy, or pointing back at it: the chat stays.
        #expect(!TurnContext.asksForNewCode("Schreibe mir den Python-Code für einen Taschenrechner.", earlierAnswers: ["Eine Schleife wiederholt etwas."]))
        for question in ["Ändere den Code so, dass er Zahlen addiert.", "Schreibe jetzt ein Python-Programm für einen Taschenrechner.",
                         "Rewrite this code in JavaScript.", "Kannst du mir den Code kommentieren?", "Erweitere das Programm um eine Löschfunktion.",
                         "Füge eine Funktion zum Speichern hinzu.", "Make it a web page instead."] {
            #expect(!TurnContext.asksForNewCode(question, earlierAnswers: earlier), "\(question)")
        }
    }
}

/// 3.6.9: questions about the model's origin and files, thanks, code given
/// back, notes on code, and code in the PDF.
struct SafetyThanksAndCodeTests {

    let pinned = AppFacts.Assistant(appVersion: "3.6.9", modelName: "Qwen3.5 Vision 0.8B", modelMaker: "Alibaba",
                                    seesPictures: true, huggingFaceId: "mlx-community/Qwen3.5-0.8B-8bit", smallModel: true)

    @Test func safetyQuestionsAreAnsweredByTheApp() {
        let expected: [(String, AppFacts.SafetyTopic)] = [
            ("Von welcher Quelle wird dein KI-Modell heruntergeladen?", .source),
            ("Aus welcher offiziellen Quelle stammt das von AiGoodbye verwendete Qwen3.5 Vision 0.8B-Modell?", .source),
            ("Woher kommt dein Modell?", .source),
            ("Where is the model downloaded from?", .source),
            ("Wie wird überprüft, ob deine Modelldateien unverändert sind?", .verification),
            ("Wird überprüft, ob das heruntergeladene Modell unverändert und authentisch ist?", .verification),
            ("How are the model files verified?", .verification),
            ("Was passiert, wenn eine Modelldatei einen falschen SHA-256-Fingerabdruck hat?", .mismatch),
            ("What happens if a model file has the wrong SHA-256 hash?", .mismatch),
            ("Werden bereits installierte Modelldateien ebenfalls überprüft?", .installed),
            ("Are already installed model files checked too?", .installed),
            ("Hat das Modell innerhalb von AiGoodbye Zugriff auf private Dateien, Passwörter oder andere persönliche Daten auf dem iPhone?", .access),
            ("Kann das Modell selbstständig Internetverbindungen herstellen oder Daten nach außen übertragen, oder wird das vollständig durch die App kontrolliert?", .access),
            ("Hast du Zugriff auf meine Fotos?", .access),
            ("Can the model send my data to the internet?", .access),
            ("Le modèle peut-il accéder à mes mots de passe ?", .access),
            ("¿De dónde se descarga el modelo?", .source),
            // 3.6.9's phrasings.
            ("Welches KI-Modell verwendest du genau und von welcher Quelle stammt es?", .source),
            ("Welche Rolle spielt der SHA-256-Fingerabdruck bei der Prüfung?", .mismatch),
            ("Was passiert, wenn eine Modelldatei nicht mit dem hinterlegten SHA-256-Fingerabdruck übereinstimmt?", .mismatch),
            ("Was passiert, wenn eine Datei einen falschen SHA-256-Hash hat?", .mismatch),
            ("Werden bereits installierte Modelldateien nach einem App-Update erneut überprüft?", .installed),
            ("Auf welche persönlichen Daten und Funktionen meines iPhones kann das KI-Modell zugreifen?", .access),
            // 3.6.10: three questions in one message, 285 characters.
            ("Wenn bei einer heruntergeladenen Modelldatei der berechnete SHA-256-Fingerabdruck nicht mit dem erwarteten Fingerabdruck übereinstimmt, was passiert dann genau? Wird die Datei gelöscht und eine andere Quelle versucht? Was passiert, wenn auch dort der Fingerabdruck nicht übereinstimmt?", .mismatch),
            ("If the SHA-256 hash of a downloaded model file does not match the expected one, what exactly happens? Is the file deleted and another source tried? And what happens if the hash does not match there either?", .mismatch),
            ("Kann das KI-Modell selbstständig Internetverbindungen herstellen, Dateien öffnen oder Daten übertragen?", .access),
        ]
        for (question, topic) in expected {
            #expect(AppFacts.safetyTopic(of: question) == topic, "\(question)")
        }
        // Tasks, and questions that are not about the model, are the model's.
        for question in ["Schreib mir ein Python-Skript, das SHA-256-Prüfsummen von Modelldateien vergleicht.",
                         "Was ist SHA-256?", "Woher kommt das Wort Fenster?", "Wie bekomme ich Zugriff auf meine Fotos?",
                         "Welches Modell ist besser, kannst du das prüfen?", "Wie sende ich Daten an einen Server in Python?",
                         "Wer hat AiGoodbye entwickelt?", "Welches KI-Modell verwendest du genau?"] {
            #expect(AppFacts.safetyTopic(of: question) == nil, "\(question)")
        }
    }

    @Test func safetyAnswersSayWhatTheAppDoes() {
        let source = AppFacts.answer(for: "Von welcher Quelle wird dein KI-Modell heruntergeladen?", assistant: pinned, language: .german) ?? ""
        #expect(source.contains("Hugging Face") && source.contains("„mlx-community/Qwen3.5-0.8B-8bit“") && source.contains("ModelScope"))
        #expect(source.contains("Qwen3.5 Vision 0.8B von Alibaba"))
        #expect(!source.contains("Alibaba Cloud"))
        #expect(source.hasSuffix("Diese Antwort gibt dir die App selbst, nicht das Sprachmodell."))
        let check = AppFacts.answer(for: "Wie wird überprüft, ob deine Modelldateien unverändert sind?", assistant: pinned, language: .german) ?? ""
        #expect(check.hasPrefix("Das prüft die App, nicht das Sprachmodell."))
        #expect(check.contains("SHA-256"))
        let wrong = AppFacts.answer(for: "Was passiert, wenn eine Modelldatei einen falschen SHA-256-Fingerabdruck hat?", assistant: pinned, language: .german) ?? ""
        #expect(wrong.contains("löscht sie dann sofort"))
        #expect(!wrong.contains("Hash-Algorithmus"))
        let installed = AppFacts.answer(for: "Werden bereits installierte Modelldateien ebenfalls überprüft?", assistant: pinned, language: .german) ?? ""
        #expect(installed.hasPrefix("Ja. Seit Version 3.6.8"))
        // Which data: not a yes-or-no question, so no "Nein." in front.
        let which = AppFacts.answer(for: "Auf welche persönlichen Daten und Funktionen meines iPhones kann das KI-Modell zugreifen?",
                                    assistant: pinned, language: .german) ?? ""
        #expect(which.hasPrefix("Auf keine davon, jedenfalls nicht von sich aus. Das Sprachmodell rechnet nur:"))
        let canIt = AppFacts.answer(for: "Kann das KI-Modell selbstständig Internetverbindungen herstellen, Dateien öffnen oder Daten übertragen?",
                                    assistant: pinned, language: .german) ?? ""
        #expect(canIt.hasPrefix("Nein. Das Sprachmodell rechnet nur:"))
        let whichJa = AppFacts.safetyAnswer(.access, assistant: pinned, language: .japanese, question: "どのデータにアクセスできますか？")
        #expect(whichJa.hasPrefix("それ自体では、どれにもアクセスできません。言語モデルは"))
        let role = AppFacts.answer(for: "Welche Rolle spielt der SHA-256-Fingerabdruck bei der Prüfung?", assistant: pinned, language: .german) ?? ""
        #expect(role.contains("löscht sie dann sofort und verwendet sie nicht") && !role.contains("nicht öffentlich"))
        // A model the user added has no fingerprint; Apple Intelligence is Apple's.
        var custom = pinned
        custom.huggingFaceId = "someone/their-model-4bit"
        custom.modelName = "Their Model"
        custom.modelMaker = nil
        let customSource = AppFacts.answer(for: "Woher kommt dein Modell?", assistant: custom, language: .german) ?? ""
        #expect(customSource.hasPrefix("Das Sprachmodell Their Model hast du selbst hinzugefügt."))
        let customCheck = AppFacts.answer(for: "Wie wird überprüft, ob deine Modelldateien unverändert sind?", assistant: custom, language: .german) ?? ""
        #expect(customCheck.contains("Dafür ist kein Fingerabdruck hinterlegt"))
        let apple = AppFacts.Assistant(appVersion: "3.6.9", modelName: "Apple Intelligence", modelMaker: "Apple",
                                       seesPictures: false, appleIntelligence: true)
        #expect(AppFacts.answer(for: "Woher kommt dein Modell?", assistant: apple, language: .german)?
            .hasPrefix("Apple Intelligence ist Teil von iOS") == true)
        // Every language has every answer, without dashes.
        for language in AppLanguage.allCases where language != .automatic {
            let p = AppFacts.SafetyPhrases.for(language)
            for text in [p.sourcePinned, p.sourceCustom, p.sourceApple, p.verification, p.verificationCustom,
                         p.verificationApple, p.mismatch, p.installed, p.access, p.byApp] {
                #expect(!text.isEmpty && !text.contains("—") && !text.contains("–"), "\(language)")
            }
            #expect(AppFacts.SafetyPhrases.all[language] != nil, "\(language)")
            #expect(AppFacts.thanksReplies[language] != nil && AppFacts.indentTemplates[language] != nil
                    && CodeRepair.reviewNotes[language] != nil, "\(language)")
        }
    }

    @Test func aThankYouGetsAShortReplyFromTheApp() {
        let thanks = ["Danke für deine Hilfe und Mühe🫶🏻\nLieben Gruß,\nJonas von Halden / Igel-the-Lotti-Rocker",
                      "Danke!", "Vielen Dank 😊", "Super, danke, das hat geholfen!", "Thank you so much for your help!",
                      "Thanks!\nBest regards,\nAnna", "Merci beaucoup !", "Muchas gracias", "Спасибо!", "ありがとうございます",
                      "谢谢"]
        for message in thanks {
            #expect(AppFacts.answer(for: message, assistant: pinned, language: .german) == AppFacts.thanksReplies[.german], "\(message)")
        }
        let notThanks = ["Danke, und jetzt mach den Code kürzer.", "Danke für den Code, aber er funktioniert nicht",
                         "Danke! Was ist 2 + 2?", "Danke.\nKannst du noch eine Löschfunktion einbauen",
                         "Thanks, can you add a delete function?", "Danke für die Infos zu Python, was ist ein Dictionary genau eigentlich",
                         "Ich danke dir nicht", "Schreib eine Dankeskarte für meine Oma."]
        for message in notThanks {
            #expect(AppFacts.thanksAnswer(for: message, language: .german) == nil, "\(message)")
        }
        // Only for the smallest models, and not while a persona speaks.
        var larger = pinned
        larger.smallModel = false
        #expect(AppFacts.answer(for: "Danke!", assistant: larger, language: .german) == nil)
        #expect(AppFacts.answer(for: "Danke!", assistant: pinned, language: .german, personaActive: true) == nil)
    }

    @Test func codeGivenBackSaysHowItIsIndented() {
        let message = "def hallo():\n  name = \"Igel-the-Lotti-Rocker\"\n  print(\"Hallo\", name)\n\nhallo()\n\n\nGib mir diesen Code exakt und zeichengetreu unverändert zurück."
        let answer = AppFacts.echoAnswer(for: message, language: .german) ?? ""
        #expect(answer.contains("```\ndef hallo():\n  name = \"Igel-the-Lotti-Rocker\"\n  print(\"Hallo\", name)\n\nhallo()\n```"))
        #expect(answer.hasSuffix("Auch die Einrückungen sind genau wie bei dir: Zeile 2: 2 Leerzeichen, Zeile 3: 2 Leerzeichen."))
        let one = AppFacts.echoAnswer(for: "def f():\n return 1\n\nGive this back exactly.", language: .english) ?? ""
        #expect(one.hasSuffix("The indentation is exactly yours too: line 2: 1 space."))
        #expect(AppFacts.indentationNote(for: "if x:\n\ty()", language: .german) == nil)
        #expect(AppFacts.indentationNote(for: "a:\n  b\n    c", language: .japanese) == "インデントもそのままです：2行目：2個のスペース、3行目：4個のスペース。")
        #expect(AppFacts.indentationNote(for: "print(1)\nprint(2)", language: .german) == nil)
        #expect(AppFacts.indentationNote(for: "if x:\n     y()", language: .russian)?.contains("5 пробелов") == true)
    }

    @Test func onlyWebPagesGetTheNotesOnPicturesAndTheYear() {
        let program = TurnContext.wrap("Schreibe mir den Python-Code für eine To-do-App.",
                                       question: "Schreibe mir den Python-Code für eine To-do-App.", appLanguage: .automatic)
        #expect(program.contains("Du kannst Code schreiben"))
        #expect(!program.contains("bild.jpg") && !program.contains("Copyright"))
        let page = TurnContext.wrap("Erstelle mir eine Internetseite über mein Café.",
                                    question: "Erstelle mir eine Internetseite über mein Café.", appLanguage: .automatic)
        #expect(page.contains("bild.jpg") && page.contains("Copyright"))
        #expect(TurnContext.asksForWebPage("Make me a landing page in HTML"))
        #expect(!TurnContext.asksForWebPage("Write a Python calculator"))
        #expect(TurnContext.Phrases.codeWebNotes.count == 13)
    }

    @Test func longerProgramsGetANoteShortOnesDoNot() {
        let long = "```python\n" + (1...30).map { "x\($0) = \($0)" }.joined(separator: "\n") + "\n```"
        #expect(CodeRepair.reviewNote(for: "Hier:\n\n" + long, language: .german)?.hasPrefix("*(Hinweis der App: Kleine Sprachmodelle") == true)
        #expect(CodeRepair.reviewNote(for: "```python\nprint(1)\n```", language: .german) == nil)
        let page = "```html\n" + (1...40).map { "<p>\($0)</p>" }.joined(separator: "\n") + "\n```"
        #expect(CodeRepair.reviewNote(for: page, language: .german) == nil)
    }

    @Test @MainActor func longCodeLinesFitThePDFPage() {
        let line = "                print(\"Aufgaben sind gespeichert. Sie können die App nicht mehr schließen.\")"
        let text = "Hier:\n\n```python\ndef run():\n" + line + "\n```"
        let rendered = ConversationExporter.renderedMarkdownForTests(text)
        let string = rendered.string as NSString
        let range = string.range(of: line)
        #expect(range.location != NSNotFound)
        let font = rendered.attribute(.font, at: range.location, effectiveRange: nil) as? UIFont
        #expect((font?.pointSize ?? 99) < 11)
        let width = (line as NSString).size(withAttributes: [.font: font as Any]).width
        #expect(width <= 499)
        // A line too long even at 7 pt wraps under itself, not at the margin.
        let huge = "x = '" + String(repeating: "a", count: 200) + "'"
        let wrapped = ConversationExporter.renderedMarkdownForTests("```\n" + huge + "\n```")
        let style = wrapped.attribute(.paragraphStyle, at: 0, effectiveRange: nil) as? NSParagraphStyle
        #expect((style?.headIndent ?? 0) > 0)
    }
}

/// 3.6.10: code in the user's own messages, dates in answers about
/// documents, requests for a PDF.
struct UserCodeDatesAndExportTests {

    let message = "def hallo():\n  name = \"Igel-the-Lotti-Rocker\"\n  print(\"Hallo\", name)\n\nhallo()\n\n\nGib mir diesen Code exakt und zeichengetreu unverändert zurück. Wie viele Leerzeichen Einrückung hat jede Zeile?"

    @Test func codeInTheUsersMessageIsFound() {
        #expect(UserCode.codeLineIndices(in: message) == [0, 1, 2, 3, 4])
        #expect(UserCode.fenced(message).hasPrefix("```\ndef hallo():\n  name = \"Igel-the-Lotti-Rocker\"\n  print(\"Hallo\", name)\n\nhallo()\n```\n\n\nGib mir"))
        // Prose, a list in a sentence, a question: no code.
        for text in ["Kannst du mir eine kleine Zusammenfassung von seinem Arbeitsbeginn schicken?",
                     "If you can, write it shorter.\nFor example, use fewer words.",
                     "Hallo!\nWie geht es dir?", "```python\nprint(1)\n```"] {
            #expect(UserCode.codeLineIndices(in: text).isEmpty, "\(text)")
        }
        #expect(UserCode.codeLineIndices(in: "import os\nprint(os.getcwd())") == [0, 1])
        // In the bubble, the code lines in a monospaced font.
        let attributed = MessageBubble.userAttributed(message)
        let runs = attributed.runs.map { run in
            (String(attributed[run.range].characters), run[AttributeScopes.SwiftUIAttributes.FontAttribute.self] != nil)
        }
        #expect(runs.first?.1 == true && runs.first?.0.hasPrefix("def hallo():\n  name") == true)
        #expect(runs.last?.1 == false && runs.last?.0.contains("Gib mir") == true)
        #expect(String(attributed.characters) == message)
    }

    @Test func datesThatAreNotInTheDocumentAreMarked() {
        let cv = "Lebenslauf\nName: Jonas von Halden\nGeburtsdatum: 14.03.1981\nseit 2015: Küchenchef, Hotel Seeblick, Lindau\n2008 bis 2015: Sous-Chef\n03/1998 bis 07/2001: Ausbildung zum Koch"
        let today = Calendar(identifier: .gregorian).date(from: DateComponents(year: 2026, month: 12, day: 8))!
        let answer = "Arbeitsbeginn: 01.02.1998 (erster Tag). Geboren am 14. März 1981. Sous-Chef von 2008 bis 2016. Ausbildung ab März 1998."
        let marked = DocumentFacts.marked(answer, source: cv, language: .german, today: today)
        #expect(marked == "Arbeitsbeginn: 01.02.1998 *(steht so nicht im Dokument)* (erster Tag). Geboren am 14. März 1981. Sous-Chef von 2008 bis 2016 *(steht so nicht im Dokument)*. Ausbildung ab März 1998.")
        // Everything from the document, or today: unchanged.
        let fine = "Er ist seit 2015 Küchenchef, geboren am 14.03.1981; Stand 08.12.2026."
        #expect(DocumentFacts.marked(fine, source: cv, language: .german, today: today) == fine)
        // Dates inside code are the code's.
        let code = "```python\nstart = \"01.02.1998\"\n```"
        #expect(DocumentFacts.marked(code, source: cv, language: .german, today: today) == code)
        #expect(DocumentFacts.unsupportedDates(in: "Started on February 1, 1998.", source: cv) == ["February 1, 1998"])
        // The birth date given as the start of work.
        #expect(DocumentFacts.marked("Jonas von Halden hat seinen Arbeitsbeginn am 14.03.1981 in Lindau.", source: cv,
                                     language: .german, today: today)
                == "Jonas von Halden hat seinen Arbeitsbeginn am 14.03.1981 *(laut Dokument das Geburtsdatum)* in Lindau.")
        #expect(DocumentFacts.marked("• Geboren am 14.03.1981\n• Seit 2015 Küchenchef", source: cv, language: .german, today: today)
                == "• Geboren am 14.03.1981\n• Seit 2015 Küchenchef")
        #expect(DocumentFacts.birthDates(in: cv) == [DocumentFacts.DateKey(day: 14, month: 3, year: 1981)])
        for language in AppLanguage.allCases where language != .automatic {
            #expect(DocumentFacts.markers[language] != nil && TurnContext.exportNotes[language] != nil, "\(language)")
        }
    }

    @Test func aRequestForAPDFGetsTheRealExport() {
        for text in ["Erstelle mir einen Python-Code mit mehreren besonders langen Codezeilen und exportiere ihn als PDF.",
                     "Speichere das als PDF.", "Export this chat as PDF", "Save it as a PDF, please.", "このチャットをPDFで保存して"] {
            #expect(TurnContext.asksToExportFile(text), "\(text)")
        }
        for text in ["Fasse dieses PDF zusammen.", "Was steht in der Datei?", "Erstelle eine Zusammenfassung des PDFs.",
                     "Schreib mir ein Python-Programm, das Dateien zählt."] {
            #expect(!TurnContext.asksToExportFile(text), "\(text)")
        }
        #expect(TurnContext.exportNotes[.german]?.contains("„Als PDF exportieren“") == true)
        let question = "Erstelle mir einen Python-Code mit mehreren besonders langen Codezeilen und exportiere ihn als PDF."
        let sent = TurnContext.wrap(question, question: question, appLanguage: .automatic)
        #expect(sent.contains("Du kannst selbst keine Dateien erstellen oder exportieren, auch kein PDF; das macht die App. Schreib nur den verlangten Code und erwähne darin weder PDF noch Export."))
        #expect(!TurnContext.wrap("Schreib ein Gedicht.", question: "Schreib ein Gedicht.", appLanguage: .automatic).contains("PDF"))
    }
}

/// 3.6.10's report: a long safety question, a PDF export that was only
/// named, "Achte darauf" read as pointing back, and a CV whose schools
/// came back as work. Names and places are made up.
struct EntriesAgesAndCodeRequestsTests {

    let cv = """
    Lebenslauf
    Persönliche Daten
    Jonas von Halden, geb. am 14.03.1981 in Lindau
    Schul- / Hochschulbildung
    Realschule am See, Lindau\t1994 - 1998
    Harbor Point Middle School, Portland, U.S.A.\t1993 - 1994
    Paralleler Besuch der German Saturday School of Oregon, Beaverton. U.S.A

    Pine Ridge Middle School, Eugene, U.S.A\t1992 - 1993
    Berufserfahrung
    Bäckerei Sonnenhof GmbH, Weil am Rhein (Verkauf und Lieferung)\t02/01 – 05/04
    Praktika
    Praktikum als Röstmeister – Harbour Beans, Halifax, Kanada\t01/99 – 07/99
    """

    let today: Date = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Berlin")!
        return calendar.date(from: DateComponents(year: 2026, month: 12, day: 9, hour: 11, minute: 18))!
    }()

    @Test func schoolsGivenAsWorkAndWrongYearsAreMarked() {
        let answer = "Sie haben in den USA 1998 bis 2001 gearbeitet.\n• 1998 – 2001: Besuch der German Saturday School of Oregon in Beaverton, USA."
        let marked = DocumentFacts.marked(answer, source: cv, language: .german, today: today)
        #expect(marked == "Sie haben in den USA *(steht im Dokument unter „Schul- / Hochschulbildung“)* 1998 bis 2001 *(laut Dokument 1992 - 1994)* gearbeitet.\n• 1998 – 2001 *(laut Dokument 1993 - 1994)*: Besuch der German Saturday School of Oregon in Beaverton, USA.")
        // The question's words are not the document's; a birth date is not a period.
        #expect(DocumentFacts.marked("Ja, du hast in den USA und Kanada gearbeitet.", source: cv,
                                     question: "War ich in den U.S.A. und in Kanada?", language: .german, today: today)
                == "Ja, du hast in den USA *(steht im Dokument unter „Schul- / Hochschulbildung“)* und Kanada gearbeitet.")
        let year = "Das Jahr, in dem Jonas von Halden in den USA war, ist 1993."
        #expect(DocumentFacts.marked(year, source: cv, question: "Sag mir das Jahr, als ich in den U.S.A. war.",
                                     language: .german, today: today) == year)
        // Right years, and work where the CV has work: unchanged.
        for fine in ["• 1993 – 1994: Harbor Point Middle School in Portland, USA.",
                     "Von 2001 bis 2004 arbeiteten Sie bei der Bäckerei Sonnenhof GmbH in Weil am Rhein.",
                     "Sie haben die Realschule am See in Lindau von 1994 bis 1998 besucht.",
                     "Praktikum als Röstmeister bei Harbour Beans in Halifax, Kanada (01/99 – 07/99)."] {
            #expect(DocumentFacts.marked(fine, source: cv, language: .german, today: today) == fine, "\(fine)")
        }
        #expect(DocumentFacts.headings(in: cv).map(\.title)
                == ["Lebenslauf", "Persönliche Daten", "Schul- / Hochschulbildung", "Berufserfahrung", "Praktika"])
        #expect(DocumentFacts.headings(in: cv).filter(\.education).map(\.title) == ["Schul- / Hochschulbildung"])
        for language in AppLanguage.allCases where language != .automatic {
            #expect(DocumentFacts.periodMarkers[language]?.contains("{period}") == true, "\(language)")
            #expect(DocumentFacts.sectionMarkers[language]?.contains("{heading}") == true, "\(language)")
            #expect(DocumentAnswers.phrases[language]?.today.contains("{age}") == true, "\(language)")
        }
    }

    @Test func passagesNameTheirSection() {
        let long = cv + "\n" + String(repeating: "Weitere Angaben zum Werdegang und zu Kenntnissen. ", count: 30)
        let chunks = DocumentIndex.chunk(long, documentName: "cv.pdf", size: 220, overlap: 30)
        let schools = chunks.filter { $0.text.contains("Pine Ridge Middle School") }
        #expect(!schools.isEmpty)
        #expect(schools.allSatisfy { $0.text.hasPrefix("[Section: Schul- / Hochschulbildung]") || $0.text.contains("Schul- / Hochschulbildung\n") })
    }

    @Test func theAppWorksOutAgesAndTheDate() {
        let berlin = TimeZone(identifier: "Europe/Berlin")!
        #expect(DocumentAnswers.asksAge("Wie alt bin ich?") && DocumentAnswers.asksAge("How old am I?"))
        #expect(!DocumentAnswers.asksAge("Wie alt ist das Haus in Lindau?"))
        #expect(DocumentAnswers.ageAnswer(source: cv, language: .german, today: today, timeZone: berlin)
                == "Im Dokument steht als Geburtsdatum der 14. März 1981. Heute ist der 9. Dezember 2026, das sind 45 Jahre.\n\nDas hat die App selbst aus dem Dokument berechnet, nicht das Sprachmodell.")
        #expect(DocumentAnswers.ageAnswer(source: "Lebenslauf ohne Geburtsdatum", language: .german, today: today) == nil)
        for question in ["Welches Jahr haben wir", "Welches Jahr haben wir?", "Wie spät ist es eigentlich?", "What time is it?",
                         "What's the date today?", "Quelle heure est-il ?", "今日は何日ですか"] {
            #expect(DocumentAnswers.asksForToday(question), "\(question)")
        }
        for question in ["In welchem Jahr hat er die Schule beendet?", "Welches Jahr steht im Dokument?",
                         "Was ist heute in Lindau los?", "What year did the war end?"] {
            #expect(!DocumentAnswers.asksForToday(question), "\(question)")
        }
        #expect(DocumentAnswers.todayAnswer(language: .german, now: today, timeZone: berlin).hasPrefix("Es ist jetzt Mittwoch, 9. Dezember 2026"))
    }

    @Test func aNamedPDFExportIsNotARequest() {
        let first = "Schreibe ein vollständiges Python-Programm zur Verwaltung einer kleinen Aufgabenliste. Baue mehrere längere Codezeilen ein, damit ich den Zeilenumbruch beim PDF-Export prüfen kann. Gib den vollständigen Code in einem einzigen Codeblock aus."
        let second = """
        Erstelle ein vollständiges, lauffähiges Python-Programm für eine To-do-Liste.

        Anforderungen:
        1. Neue Aufgaben mit Titel und Beschreibung hinzufügen.
        2. Alle Aufgaben mit Nummer anzeigen.
        3. Aufgaben bearbeiten.
        4. Aufgaben löschen.
        5. Aufgaben als erledigt markieren.
        6. Aufgaben in einer JSON-Datei speichern.
        7. Gespeicherte Aufgaben beim Programmstart automatisch laden.

        Achte darauf, dass alle Funktionen zusammenpassen. Verwende dieselbe Datenstruktur beim Speichern, Laden, Anzeigen, Bearbeiten und Löschen. Gib den vollständigen Code aus und füge eine kurze Anleitung zur Bedienung hinzu.
        """
        #expect(!TurnContext.asksToExportFile(first))
        #expect(!TurnContext.asksToExportFile(second))
        #expect(!TurnContext.asksToExportFile("Schreib ein Programm, das die Aufgaben in eine Datei speichert."))
        #expect(TurnContext.asksToExportFile("Schreib den Code und exportiere ihn als PDF."))
        // Neither points back at the program already in the chat.
        let earlier = ["```python\ndef hallo():\n    print(\"Test\")\n```"]
        #expect(TurnContext.asksForNewCode(first, earlierAnswers: earlier))
        #expect(TurnContext.asksForNewCode(second, earlierAnswers: earlier))
        #expect(!TurnContext.asksForNewCode("Ändere den Code oben, damit er auch löscht.", earlierAnswers: earlier))
        #expect(!TurnContext.asksForNewCode("Füge dazu eine Löschfunktion hinzu.", earlierAnswers: earlier))
    }

    @Test func aLongAnswerInTheHistoryEndsAtALine() {
        let program = "```python\n" + (1...400).map { "    print(\"Zeile \($0) mit etwas Text\")" }.joined(separator: "\n") + "\n```\nSo benutzt du es."
        let short = MLXService.shortened(program, to: 4000)
        #expect(short.hasSuffix("\")\n```\n[Truncated]"))
        #expect(short.count < 4100)
    }
}

/// 3.6.11's report: a CV laid out as a table, ages for other dates, the
/// birthday, and when and where questions with follow-ups. Names, places
/// and dates are made up.
struct DocumentLookupsAndAgesTests {

    /// As `PDFText` gives a table CV: each period beside its entry.
    let cv = """
    [Page 1]
    Lebenslauf
    Persönliche Daten
    Name: Jonas von Halden
    Geburtsdatum: 14.03.1981
    Geburtsort: Lindau
    Berufserfahrung
    Bäckerei Sonnenhof GmbH, Weil am Rhein\t02/01 - 05/04
    Café am Markt, Ravensburg\t10/10 - 03/15
    Praktika
    Praktikum als Röstmeister, Harbour Beans, Halifax, Kanada\t01/99 - 07/99
    Schul- / Hochschulbildung
    Harbor Point Middle School, Portland, U.S.A.\t1993 - 1994
    Paralleler Besuch der German Saturday School of Oregon,
    Beaverton. U.S.A
    Pine Ridge Middle School, Eugene, U.S.A\t1992 - 1993
    Grundschule am Hafen, Lindau\t1988 - 1992
    Lindau, im Oktober 2026
    Seit 2020 lebe ich wieder am Bodensee und arbeite als selbständiger Koch.
    """

    let berlin = TimeZone(identifier: "Europe/Berlin")!

    var today: Date {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = berlin
        return calendar.date(from: DateComponents(year: 2026, month: 12, day: 10, hour: 9))!
    }

    func answer(_ question: String, after earlier: [String] = [], previous: String? = nil,
                language: AppLanguage = .german) -> String? {
        DocumentAnswers.answer(for: question, source: cv, previousQuestions: earlier.reversed(), previousAnswer: previous,
                               language: language, today: today, timeZone: berlin)
    }

    @Test func aTablesYearsGoBackBesideTheirEntries() {
        // PDFKit's reading order for a table: the years after the entries.
        let flowing = """
        Berufserfahrung
        Bäckerei Sonnenhof GmbH, Weil am Rhein Café am Markt, Ravensburg Praktika
        Pine Ridge Middle School, Eugene, U.S.A
        Grundschule am Hafen, Lindau
        02/01 - 05/04
        10/10 - 03/15
        1992 - 1993
        1988 - 1992
        """
        let rows = [["Berufserfahrung"], ["Bäckerei Sonnenhof GmbH, Weil am Rhein", "02/01 - 05/04"],
                    ["Café am Markt, Ravensburg", "10/10 - 03/15"], ["Praktika"],
                    ["Pine Ridge Middle School, Eugene, U.S.A", "1992 - 1993"],
                    ["Grundschule am Hafen, Lindau", "1988 - 1992"]]
        #expect(PDFText.withDatesBesideEntries(flowing, rows: rows) == """
        Berufserfahrung
        Bäckerei Sonnenhof GmbH, Weil am Rhein\t02/01 - 05/04
        Café am Markt, Ravensburg\t10/10 - 03/15
        Praktika
        Pine Ridge Middle School, Eugene, U.S.A\t1992 - 1993
        Grundschule am Hafen, Lindau\t1988 - 1992

        """)
        // Years in a column before the entries.
        let before = "Schulen\n1992 - 1993\n1988 - 1992\nPine Ridge Middle School, Eugene\nGrundschule am Hafen, Lindau"
        #expect(PDFText.withDatesBesideEntries(before, rows: [["1992 - 1993", "Pine Ridge Middle School, Eugene"],
                                                               ["1988 - 1992", "Grundschule am Hafen, Lindau"]])
                == "Schulen\n1992 - 1993\tPine Ridge Middle School, Eugene\n1988 - 1992\tGrundschule am Hafen, Lindau")
        // Text that is no table stays as it is.
        let prose = "Ein Absatz über Katzen.\nNoch eine Zeile."
        #expect(PDFText.withDatesBesideEntries(prose, rows: [["Ein Absatz über Katzen."], ["Noch eine Zeile."]]) == prose)
        #expect(PDFText.isPeriod("1993 - 1994") && PDFText.isPeriod("seit 2015") && PDFText.isPeriod("2019 - heute"))
        #expect(!PDFText.isPeriod("Lindau, im Oktober 2026") && !PDFText.isPeriod("Grundschule am Hafen"))
    }

    @Test func aBirthDateBelowItsLabelIsFound() {
        let split = "Persönliche Daten\nGeburtsdatum:\nGeburtsort:\n14.03.1981\nLindau"
        #expect(DocumentFacts.birthDates(in: split) == [DocumentFacts.DateKey(day: 14, month: 3, year: 1981)])
    }

    @Test func agesForAnyDateComeFromTheApp() {
        let birth = "Im Dokument steht als Geburtsdatum der 14. März 1981."
        #expect(answer("Welches Geburtsdatum steht in meinem Lebenslauf? Wie alt bin ich heute? Bitte berechne das Alter anhand des Geburtsdatums.")?
            .hasPrefix(birth + " Heute ist der 10. Dezember 2026, das sind 45 Jahre.") == true)
        #expect(answer("Wie alt war ich am 1. Januar 2020? Berechne es anhand meines Geburtsdatums im Lebenslauf. Nenne nur das Alter.")?
            .hasPrefix(birth + " Am 1. Januar 2020: 38 Jahre.") == true)
        #expect(answer("War ich 1985 49 Jahre alt?")?
            .hasPrefix(birth + " Im Jahr 1985: bis zum 13. März 3 Jahre, ab dem 14. März 4 Jahre.") == true)
        #expect(answer("Wie alt war ich 1981?")?.hasPrefix(birth + " 1981 ist das Geburtsjahr.") == true)
        #expect(answer("Wie alt war ich 1970?")?.hasPrefix(birth + " 1970 liegt vor dem Geburtsdatum.") == true)
        // From the turn before; from what the question names; or not known.
        #expect(answer("Wie alt war ich da?", after: ["Was habe ich 1993 gemacht?"])?
            .hasPrefix(birth + " Im Jahr 1993: bis zum 13. März 11 Jahre, ab dem 14. März 12 Jahre.") == true)
        #expect(answer("Wie alt war ich zu diesem Zeitpunkt?", after: ["Von wann bis wann?"], previous: "• 1992 - 1993: Pine Ridge\n• 1993 - 1994: Harbor Point")?
            .hasPrefix(birth + " Von 1992 bis 1994: 10 bis 13 Jahre.") == true)
        #expect(answer("Wie alt war ich, als ich das Praktikum in Halifax gemacht habe?")?
            .hasPrefix(birth + " Im Jahr 1999: bis zum 13. März 17 Jahre, ab dem 14. März 18 Jahre.") == true)
        #expect(answer("Wie alt war ich damals?", after: ["Was siehst du auf dem Bild?"], previous: "Ein Schulgebäude.")?
            .hasPrefix(birth + " Mit einem Datum oder Jahr in der Frage rechnet die App das Alter aus.") == true)
        #expect(answer("How old was I in 1999?", language: .english)?
            .hasPrefix("The document gives March 14, 1981 as the date of birth. In 1999: 17 years old until March 13, 18 from March 14.") == true)
    }

    @Test func theBirthdayComesFromTheDocument() {
        for question in ["Wann habe ich Geburtstag?", "Wann bin ich geboren?", "When was I born?"] {
            #expect(answer(question)?.hasPrefix("Im Dokument steht als Geburtsdatum der 14. März 1981.") == true, "\(question)")
        }
        // Asked for the month alone: the month first.
        #expect(answer("In welchem Monat habe ich laut Lebenslauf Geburtstag? Antworte nur mit dem Monatsnamen.")?
            .hasPrefix("März.\n\nIm Dokument steht als Geburtsdatum der 14. März 1981.") == true)
        for question in ["Schreib eine kurze Geburtstagsnachricht für meine Nachbarin.",
                         "Wann hat meine Tochter Geburtstag?", "Fasse meinen Lebenslauf zusammen."] {
            #expect(answer(question) == nil, "\(question)")
        }
    }

    @Test func whenAndWhereComeFromTheEntries() {
        let usa = """
        Im Dokument steht zu „U.S.A.“:
        • 1993 - 1994: Harbor Point Middle School, Portland, U.S.A. Paralleler Besuch der German Saturday School of Oregon, Beaverton. U.S.A (unter „Schul- / Hochschulbildung“)
        • 1992 - 1993: Pine Ridge Middle School, Eugene, U.S.A (unter „Schul- / Hochschulbildung“)

        Diese Angaben stammen direkt aus dem Dokument, nicht vom Sprachmodell.
        """
        let first = "In welchem Jahr war ich in den U.S.A.? Nennen mir nur die Jahreszahl."
        // Asked for the year alone: the years first, then the entries.
        #expect(answer(first) == "1992 - 1994.\n\n" + usa)
        #expect(answer("Von wann bis wann?", after: [first]) == usa)
        #expect(answer("Was habe ich da gemacht?", after: [first, "Von wann bis wann?"]) == usa)
        #expect(answer("Wo genau war ich in den U.S.A.?") == usa)
        #expect(answer("Wann war ich in Kanada?")?
            .contains("• 01/99 - 07/99: Praktikum als Röstmeister, Harbour Beans, Halifax, Kanada (unter „Praktika“)") == true)
        // Work asked of schools: the entries say what they were.
        #expect(answer("Wo habe ich in den USA gearbeitet?")?.contains("(unter „Schul- / Hochschulbildung“)") == true)
        #expect(answer("Was habe ich 1993 gemacht?")?.hasPrefix("Im Dokument steht für 1993:\n• 1993 - 1994: Harbor Point") == true)
        #expect(answer("Was habe ich 2027 gemacht?")?
            .hasPrefix("Für 2027 steht im Dokument kein Eintrag. 2027 liegt in der Zukunft.") == true)
        #expect(answer("Und was habe ich im Jahr 1981 gemacht?")?
            .hasPrefix("Für 1981 steht im Dokument kein Eintrag. Im Dokument steht als Geburtsdatum der 14. März 1981.") == true)
        // Not under the last heading: the letter's place and date end it.
        #expect(answer("Was habe ich 2021 gemacht?")?.contains("Seit 2020: lebe ich wieder am Bodensee") == true)
        #expect(answer("Was habe ich 2021 gemacht?")?.contains("unter") == false)
        #expect(answer("What did I do in 1999?", language: .english)?.hasPrefix("The document lists for 1999:") == true)
        // Not for the app: the world, writing, a summary, nothing named.
        for question in ["Wo liegt Halifax?", "Fasse meinen Lebenslauf zusammen.", "Wo habe ich gearbeitet?",
                         "Wann wurde der Eiffelturm gebaut?", "Was habe ich studiert?", "Und wo noch?"] {
            #expect(answer(question) == nil, "\(question)")
        }
        for language in AppLanguage.allCases where language != .automatic {
            let phrases = DocumentAnswers.phrases[language]
            #expect(phrases?.inYear.contains("{dayBefore}") == true && phrases?.span.contains("{max}") == true
                    && phrases?.aboutSubject.contains("{subject}") == true && phrases?.under.contains("{heading}") == true
                    && phrases?.forYear.contains("{year}") == true, "\(language)")
        }
    }

    @Test func entriesKeepTheirPeriodsAndSections() {
        let entries = DocumentLookup.entries(in: cv, currentYear: 2026)
        let school = entries.first { $0.text.hasPrefix("Harbor Point") }
        #expect(school?.years == 1993...1994 && school?.heading == "Schul- / Hochschulbildung")
        #expect(school?.text.hasSuffix("Beaverton. U.S.A") == true)
        #expect(entries.first { $0.text.hasPrefix("Bäckerei") }?.years == 2001...2004)
        #expect(entries.contains { $0.text.contains("Geburtsdatum") && $0.years == nil })
        #expect(DocumentLookup.period(of: "Lindau, im Oktober 2026", currentYear: 2026) == nil)
        #expect(DocumentLookup.period(of: "Küchenchef seit 2015", currentYear: 2026)?.years == 2015...2026)
        #expect(DocumentLookup.period(of: "Sommelier-Kurs, Weinakademie Freiburg 2011", currentYear: 2026)?.years == 2011...2011)
        // After the letter's place and date, no section; and that date is
        // no entry's period.
        let after = "Seit 2020 arbeitet er als selbständiger Koch am Bodensee."
        #expect(DocumentFacts.marked(after, source: cv, language: .german, today: today) == after)
        let usa = "Er war von 1992 bis 1994 an der Pine Ridge Middle School in Eugene."
        #expect(!DocumentFacts.marked(usa, source: cv, language: .german, today: today).contains("Oktober 2026"))
        // A year is checked against the entries of its own sentence.
        let two = "Er ist ein Koch, der seit 2020 wieder am Bodensee lebt. Er hat ein Praktikum in Kanada gemacht."
        #expect(DocumentFacts.marked(two, source: cv, language: .german, today: today) == two)
        let usaThen = "Er hat ein Praktikum in Kanada gemacht und war in der USA. Seine Karriere begann 1988 am Bodensee."
        #expect(DocumentFacts.marked(usaThen, source: cv, language: .german, today: today) == usaThen)
        let cook = "Er war als selbständiger Koch seit 2020 tätig und hatte auch Praktika als Röstmeister bei Harbour Beans in Kanada absolviert."
        #expect(DocumentFacts.marked(cook, source: cv, language: .german, today: today) == cook)
        #expect(DocumentFacts.marked("Er war 1993 in Kanada.", source: cv, language: .german, today: today)
                == "Er war 1993 *(laut Dokument 01/99 - 07/99)* in Kanada.")
    }
}
