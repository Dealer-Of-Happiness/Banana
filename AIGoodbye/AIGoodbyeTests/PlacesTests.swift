//
//  PlacesTests.swift
//  AIGoodbyeTests
//
//  The app's own answers to "Auf welchem Kontinent liegt ...?", and the
//  note it puts after a sentence that puts a place on the wrong continent
//  (`Places`).
//

import Testing
import Foundation
@testable import AIGoodbye

struct PlacesTests {

    // MARK: - Questions

    @Test func mallorcaWithOnlyTheContinent() {
        // Asked this, the smallest model answered "Mallorca liegt im Südamerika."
        #expect(Places.answer(for: "Auf welchem Kontinent liegt Mallorca? Antworte nur mit dem Kontinent.",
                              language: .german) == "Europa.")
        #expect(Places.answer(for: "Auf welchem Kontinent liegt Mallorca? Antworte in einem Wort.",
                              language: .german) == "Europa.")
        #expect(Places.answer(for: "¿En qué continente está Mallorca? Responde solo con el continente.",
                              language: .spanish) == "Europa.")
        #expect(Places.answer(for: "What continent is Memphis in? Answer with just the continent.",
                              language: .english) == "North America.")
    }

    @Test func fullSentence() {
        #expect(Places.answer(for: "Auf welchem Kontinent liegt Mallorca?", language: .german)
                == "Mallorca liegt in Europa (Spanien).")
        #expect(Places.answer(for: "Mallorca liegt auf welchem Kontinent?", language: .german)
                == "Mallorca liegt in Europa (Spanien).")
        #expect(Places.answer(for: "Auf welchem Kontinent liegt die Insel Mallorca eigentlich?", language: .german)
                == "Mallorca liegt in Europa (Spanien).")
        #expect(Places.answer(for: "Welcher Kontinent ist Kenia?", language: .german) == "Kenia liegt in Afrika.")
        #expect(Places.answer(for: "Auf welchem Erdteil liegt Australien?", language: .german)
                == "Australien liegt in Ozeanien.")
        // Articles and plural verbs where German needs them.
        #expect(Places.answer(for: "Auf welchem Kontinent liegt die Schweiz?", language: .german)
                == "Die Schweiz liegt in Europa.")
        #expect(Places.answer(for: "Auf welchem Kontinent liegen die Azoren?", language: .german)
                == "Die Azoren liegen in Europa (Portugal).")
        #expect(Places.answer(for: "Auf welchem Kontinent liegen die USA?", language: .german)
                == "Die Vereinigten Staaten liegen in Nordamerika.")
        // No "this answer comes from the app" footer: the answer is the sentence.
        #expect(Places.answer(for: "Hallo! Auf welchem Kontinent liegt Sansibar?", language: .german)
                == "Sansibar liegt in Afrika (Tansania).")
    }

    @Test func otherLanguages() {
        #expect(Places.answer(for: "What continent is Kenya in?", language: .english) == "Kenya is in Africa.")
        #expect(Places.answer(for: "On which continent is Majorca?", language: .english)
                == "Mallorca is in Europe (Spain).")
        #expect(Places.answer(for: "What continent is the U.S.A. in?", language: .english)
                == "The United States is in North America.")
        #expect(Places.answer(for: "Sur quel continent se trouve le Kenya ?", language: .french) == "Kenya : Afrique.")
        #expect(Places.answer(for: "Sur quel continent se trouve Majorque ?", language: .french)
                == "Majorque : Europe (Espagne).")
        #expect(Places.answer(for: "¿En qué continente está Kenia?", language: .spanish) == "Kenia está en África.")
        #expect(Places.answer(for: "In quale continente si trova Maiorca?", language: .italian)
                == "Maiorca: Europa (Spagna).")
        #expect(Places.answer(for: "Em que continente fica o Quênia?", language: .portuguese) == "Quênia: África.")
        #expect(Places.answer(for: "На каком континенте находится Мальорка?", language: .russian)
                == "Мальорка находится в Европе (Испания).")
        #expect(Places.answer(for: "На каком континенте находятся США?", language: .russian)
                == "США находятся в Северной Америке.")
        #expect(Places.answer(for: "На якому континенті знаходиться Мальорка?", language: .ukrainian)
                == "Мальорка знаходиться в Європі (Іспанія).")
        #expect(Places.answer(for: "Σε ποια ήπειρο βρίσκεται η Μαγιόρκα;", language: .greek)
                == "Μαγιόρκα: Ευρώπη (Ισπανία).")
        #expect(Places.answer(for: "マヨルカ島はどの大陸にありますか？", language: .japanese)
                == "マヨルカ島はヨーロッパ（スペイン）にあります。")
        #expect(Places.answer(for: "ケニアはどの大陸にありますか？", language: .japanese) == "ケニアはアフリカにあります。")
        #expect(Places.answer(for: "마요르카는 어느 대륙에 있나요?", language: .korean)
                == "마요르카섬은 유럽(스페인)에 있습니다.")
        #expect(Places.answer(for: "케냐는 어느 대륙에 있나요?", language: .korean) == "케냐는 아프리카에 있습니다.")
        #expect(Places.answer(for: "马略卡岛位于哪个大洲？", language: .mandarin) == "马略卡岛位于欧洲（西班牙）。")
        #expect(Places.answer(for: "肯尼亞喺邊個洲？", language: .cantonese) == "肯尼亞喺非洲。")
        // The answer is in the app's language, whatever the question's.
        #expect(Places.answer(for: "What continent is Kenya in?", language: .german) == "Kenia liegt in Afrika.")
        #expect(Places.answer(for: "What continent is Kenya in?", language: .automatic) == "Kenya is in Africa.")
    }

    @Test func countryQuestions() {
        // Asked for the country, the country comes first.
        #expect(Places.answer(for: "In welchem Land liegt Sizilien?", language: .german)
                == "Sizilien liegt in Italien (Europa).")
        #expect(Places.answer(for: "In welchem Land liegt Sizilien? Nur das Land.", language: .german) == "Italien.")
        #expect(Places.answer(for: "In which country is Sicily? Just the country.", language: .english) == "Italy.")
        #expect(Places.answer(for: "Which country is Sicily in?", language: .english) == "Sicily is in Italy (Europe).")
        #expect(Places.answer(for: "In welchem Land liegt London?", language: .german)
                == "London liegt im Vereinigten Königreich (Europa).")
        #expect(Places.answer(for: "В какой стране находится Сицилия?", language: .russian)
                == "Сицилия: Италия (Европа).")
        #expect(Places.answer(for: "シチリア島はどの国にありますか？", language: .japanese)
                == "シチリア島はイタリア（ヨーロッパ）にあります。")
        // A country is in no other country; Borneo is in three.
        #expect(Places.answer(for: "In welchem Land liegt Kenia?", language: .german) == nil)
        #expect(Places.answer(for: "In welchem Land liegt Borneo?", language: .german) == nil)
    }

    @Test func transcontinentalCountries() {
        #expect(Places.answer(for: "Auf welchem Kontinent liegt Russland?", language: .german)
                == "Russland liegt in Europa und Asien.")
        #expect(Places.answer(for: "Auf welchem Kontinent liegt die Türkei?", language: .german)
                == "Die Türkei liegt in Europa und Asien.")
        #expect(Places.answer(for: "Auf welchem Kontinent liegt die Türkei? Nur den Kontinent bitte.", language: .german)
                == "Europa und Asien.")
        #expect(Places.answer(for: "Auf welchem Kontinent liegt Ägypten?", language: .german)
                == "Ägypten liegt in Afrika und Asien.")
        #expect(Places.answer(for: "Which continent does Egypt belong to?", language: .english)
                == "Egypt is in Africa and Asia.")
        #expect(Places.answer(for: "Sur quel continent se trouve la Russie ? Réponds seulement par le continent.",
                              language: .french) == "Europe et Asie.")
        #expect(Places.answer(for: "ロシアはどの大陸にありますか？大陸名だけ答えてください。", language: .japanese)
                == "ヨーロッパとアジア。")
        #expect(Places.answer(for: "러시아는 어느 대륙에 있나요?", language: .korean) == "러시아는 유럽과 아시아에 있습니다.")
        #expect(Places.answer(for: "埃及位于哪个大洲？只回答大洲。", language: .mandarin) == "非洲和亚洲。")
    }

    @Test func cities() {
        #expect(Places.answer(for: "Auf welchem Kontinent liegt Memphis?", language: .german)
                == "Memphis liegt in Nordamerika (Vereinigte Staaten).")
        #expect(Places.answer(for: "Auf welchem Kontinent liegt Menlo Park?", language: .german)
                == "Menlo Park liegt in Nordamerika (Vereinigte Staaten).")
        // Egypt reaches into Asia; Cairo does not.
        #expect(Places.answer(for: "Auf welchem Kontinent liegt Kairo?", language: .german)
                == "Kairo liegt in Afrika (Ägypten).")
        #expect(Places.answer(for: "На каком континенте находится Москва?", language: .russian)
                == "Москва находится в Европе (Россия).")
        #expect(Places.answer(for: "What continent is Vancouver in?", language: .english)
                == "Vancouver is in North America (Canada).")
        #expect(Places.answer(for: "Auf welchem Kontinent liegt Rio de Janeiro?", language: .german)
                == "Rio de Janeiro liegt in Südamerika (Brasilien).")
        #expect(Places.answer(for: "Auf welchem Kontinent liegt Tokio?", language: .german)
                == "Tokio liegt in Asien (Japan).")
        #expect(Places.answer(for: "Auf welchem Kontinent liegt Sydney?", language: .german)
                == "Sydney liegt in Ozeanien (Australien).")
    }

    @Test func lowerCaseQuestions() {
        #expect(Places.answer(for: "auf welchem kontinent liegt mallorca", language: .german)
                == "Mallorca liegt in Europa (Spanien).")
        // "island" is not Iceland ("Island" in German), "turkey" may be the bird.
        #expect(Places.answer(for: "What continent is the island in?", language: .english) == nil)
        #expect(Places.answer(for: "what continent is turkey in", language: .english) == nil)
    }

    @Test func otherQuestionsAreLeftToTheModel() {
        #expect(Places.answer(for: "Auf welchem Kontinent leben die meisten Menschen?", language: .german) == nil)
        #expect(Places.answer(for: "Wo liegt mein Schlüssel?", language: .german) == nil)
        // "Wo liegt Mallorca?" and "Is Mallorca in Europe?" are answered now
        // (PlacesGermanyTests).
        // More asked than the continent.
        #expect(Places.answer(for: "Auf welchem Kontinent liegt Mallorca? Und wie ist das Wetter dort?",
                              language: .german) == nil)
        #expect(Places.answer(for: "What continent is Kenya in? Explain why.", language: .english) == nil)
        #expect(Places.answer(for: "Auf welchem Kontinent liegt das Land mit der Hauptstadt Paris?",
                              language: .german) == nil)
        // Two places, or one the table leaves out (Greenland: North America
        // on the map, Denmark in politics).
        #expect(Places.answer(for: "Auf welchem Kontinent liegt Mallorca und Kreta?", language: .german) == nil)
        #expect(Places.answer(for: "Auf welchem Kontinent liegt Grönland?", language: .german) == nil)
        #expect(Places.answer(for: "Auf welchem Kontinent liegen die Kanaren?", language: .german) == nil)
        #expect(Places.answer(for: "", language: .german) == nil)
    }

    // MARK: - Corrections

    @Test func correctionOfTheReportedSentence() {
        #expect(Places.correction(in: "Mallorca liegt im Südamerika.", language: .german)
                == "Mallorca liegt in Europa, nicht in Südamerika.")
        #expect(Places.correction(in: "Mallorca befindet sich in Südamerika.", language: .german)
                == "Mallorca liegt in Europa, nicht in Südamerika.")
        #expect(Places.correction(in: "Mallorca ist eine spanische Insel in Südamerika.", language: .german)
                == "Mallorca liegt in Europa, nicht in Südamerika.")
        #expect(Places.correction(in: "In Südamerika liegt Mallorca.", language: .german)
                == "Mallorca liegt in Europa, nicht in Südamerika.")
        #expect(Places.correction(in: "**Mallorca** liegt in **Südamerika**.", language: .german)
                == "Mallorca liegt in Europa, nicht in Südamerika.")
        #expect(Places.correction(in: "Die USA liegen in Europa.", language: .german)
                == "Die Vereinigten Staaten liegen in Nordamerika, nicht in Europa.")
        #expect(Places.correction(in: "Moskau liegt in Asien.", language: .german)
                == "Moskau liegt in Europa, nicht in Asien.")
        #expect(Places.correction(in: "Spanien liegt in Amerika.", language: .german)
                == "Spanien liegt in Europa, nicht in Amerika.")
        #expect(Places.correction(in: "Majorca is in South America.", language: .english)
                == "Mallorca is in Europe, not in South America.")
        #expect(Places.correction(in: "Mexico is in South America.", language: .english)
                == "Mexico is in North America, not in South America.")
        #expect(Places.correction(in: "Mallorca está en Sudamérica.", language: .spanish)
                == "Mallorca está en Europa, no en América del Sur.")
        #expect(Places.correction(in: "Majorque se trouve en Amérique du Sud.", language: .french)
                == "Majorque : Europe, pas Amérique du Sud.")
        #expect(Places.correction(in: "Мальорка находится в Южной Америке.", language: .russian)
                == "Мальорка находится в Европе, а не в Южной Америке.")
        #expect(Places.correction(in: "マヨルカ島は南アメリカにあります。", language: .japanese)
                == "マヨルカ島は南アメリカではなく、ヨーロッパにあります。")
        #expect(Places.correction(in: "마요르카는 남아메리카에 있습니다.", language: .korean)
                == "마요르카섬은 남아메리카가 아니라 유럽에 있습니다.")
        #expect(Places.correction(in: "马略卡岛位于南美洲。", language: .mandarin) == "马略卡岛位于欧洲，而不是南美洲。")
    }

    @Test func australiaAsTheContinentsName() {
        #expect(Places.correction(in: "Mallorca liegt in Australien.", language: .german)
                == "Mallorca liegt in Europa, nicht in Australien.")
        #expect(Places.correction(in: "Australien liegt in Europa.", language: .german)
                == "Australien liegt in Ozeanien, nicht in Europa.")
        #expect(Places.correction(in: "Sydney liegt in Australien.", language: .german) == nil)
        #expect(Places.correction(in: "Neuseeland liegt in Australien.", language: .german) == nil)
    }

    @Test func markedRightAfterTheSentence() {
        #expect(Places.marked("Mallorca liegt im Südamerika.", language: .german)
                == "Mallorca liegt im Südamerika. *(Mallorca liegt in Europa.)*")
        #expect(Places.marked("Das ist richtig. Mallorca liegt im Südamerika. Schöne Grüße!", language: .german)
                == "Das ist richtig. Mallorca liegt im Südamerika. *(Mallorca liegt in Europa.)* Schöne Grüße!")
        #expect(Places.marked("Mallorca liegt im Südamerika. Kreta liegt in Asien.", language: .german)
                == "Mallorca liegt im Südamerika. *(Mallorca liegt in Europa.)* Kreta liegt in Asien. *(Kreta liegt in Europa.)*")
        #expect(Places.marked("The U.S.A. are in Europe.", language: .english)
                == "The U.S.A. are in Europe. *(The United States is in North America.)*")
        // Going through twice adds nothing.
        let once = Places.marked("Mallorca liegt im Südamerika.", language: .german)
        #expect(Places.marked(once, language: .german) == once)
    }

    @Test func summaryLineIsMarked() {
        // The document summary that repeated the mistake.
        #expect(Places.marked("Kontinent: Südamerika (Mallorca)", language: .german)
                == "Kontinent: Südamerika (Mallorca) *(Mallorca liegt in Europa.)*")
        #expect(Places.marked("Zusammenfassung:\n- **Kontinent:** Südamerika (Mallorca)\n- Bewertung: korrekt",
                              language: .german)
                == "Zusammenfassung:\n- **Kontinent:** Südamerika (Mallorca) *(Mallorca liegt in Europa.)*\n- Bewertung: korrekt")
        #expect(Places.correction(in: "Mallorca: Südamerika", language: .german)
                == "Mallorca liegt in Europa, nicht in Südamerika.")
    }

    @Test func negatedAndCorrectSentencesStayUnmarked() {
        for sentence in [
            "Mallorca liegt nicht in Südamerika.",
            "Mallorca liegt in Europa.",
            "Russland liegt in Asien.",
            "Ägypten liegt in Asien.",
            "Istanbul liegt in Asien.",
            "Brasilien liegt in Amerika.",
            // Madeira lies on the African plate; Memphis was also Egypt's capital.
            "Madeira liegt in Afrika.",
            "Memphis is in Africa.",
            "Indonesia is in Oceania.",
        ] {
            #expect(Places.marked(sentence, language: .german) == sentence)
            #expect(Places.correction(in: sentence, language: .german) == nil)
        }
    }

    @Test func uncheckableSentencesStayUnmarked() {
        for sentence in [
            // Two places, two continents, or a continent inside a name.
            "Mallorca und Kreta liegen in Südamerika.",
            "Mallorca (Spanien) liegt in Südamerika.",
            "Mallorca liegt in Europa oder Südamerika.",
            "Der Europa-Park liegt in Berlin.",
            "Hotel Asia is in Berlin.",
            "Bank of America opened an office in Paris.",
            // A place and a continent in passing.
            "Sushi aus Japan ist in Europa beliebt.",
            "Mallorca ist in Europa sehr beliebt.",
            "Die Hauptstadt von Mallorca liegt in Südamerika.",
            "Tokyo is the capital of Japan and is in Asia.",
            "Mount Kenya is in Africa.",
            "Mallorca ist eine Insel im Mittelmeer und gehört zu Spanien.",
            "Viele Touristen aus Europa und Amerika besuchen Mallorca.",
            // A question, or a sentence that calls itself wrong.
            "Mallorca liegt in Südamerika?",
            "Falsch: Mallorca liegt in Südamerika.",
            // Names that are something else too.
            "New Guinea is in Oceania.",
            "New South Wales is in Oceania.",
            "Georgia is in Europe.",
            "The turkey is native to North America.",
            "The island is in Asia.",
            "Il monaco si trova in Asia.",
            "Granada está en Europa.",
            // Places the table leaves out.
            "Grönland liegt in Europa.",
            "Hawaii liegt in Europa.",
            "Die Kanaren liegen in Afrika.",
            "Kontinent: Südamerika",
            "| Mallorca | Südamerika |",
        ] {
            #expect(Places.marked(sentence, language: .german) == sentence)
            #expect(Places.correction(in: sentence, language: .german) == nil)
        }
        // "スペイン語" is the language, not Spain.
        #expect(Places.correction(in: "スペイン語は南アメリカで話されています。", language: .japanese) == nil)
        #expect(Places.correction(in: "西班牙语在南美洲使用。", language: .mandarin) == nil)
    }

    @Test func codeBlocksStayAsTheyAre() {
        let answer = "```python\nprint(\"Majorca is in South America.\")\n```\nMajorca is in South America."
        #expect(Places.marked(answer, language: .english)
                == "```python\nprint(\"Majorca is in South America.\")\n```\nMajorca is in South America. *(Mallorca is in Europe.)*")
        let code = "```\nMallorca liegt im Südamerika.\n```"
        #expect(Places.marked(code, language: .german) == code)
    }

    // MARK: - The tables

    @Test func everySpotHasThirteenNames() {
        for spot in Places.spots + Places.townSpots {
            #expect(spot.names.components(separatedBy: "|").count == Places.fieldOrder.count, "\(spot.names)")
        }
        // Thirteen names in a row; the fourteenth language, Traditional
        // Chinese for Taiwan, takes the Hong Kong name unless
        // `Places.taiwanNames` has Taiwan's own (TraditionalChineseTests).
        #expect(Set(Places.fieldOrder).count == 13)
        #expect(Set(Places.fieldOrder).union([.traditionalChinese]) == Set(Places.appLanguages))
    }

    @Test func everyCountryHasAContinentAndANameInEveryLanguage() {
        for code in Places.countryAreas.keys {
            #expect(Places.countryAreas[code]?.isEmpty == false)
            for language in Places.appLanguages {
                #expect(!Places.countryName(code, language: language).isEmpty)
            }
        }
        #expect(Places.countryAreas.count > 190)
    }

    @Test func countryNamesFindTheirCountry() {
        // Each name the app writes for a country, read again, is that
        // country; the few left out on purpose are not read at all.
        for (code, id) in Places.table.byCode {
            for language in Places.appLanguages {
                let name = Places.countryName(code, language: language)
                guard !Places.excludedNames.contains(name) else { continue }
                let found = Places.Scan(name, strict: false).mentions.map(\.kind)
                #expect(found == [.place(id)], "\(code) \(language.rawValue) \(name)")
            }
        }
    }

    @Test func phrasesHaveEveryContinentAndNoDashes() {
        for language in Places.appLanguages {
            let phrases = Places.Phrases.for(language)
            #expect(phrases.names.count == Places.Area.allCases.count)
            #expect(phrases.locatives.isEmpty || phrases.locatives.count == Places.Area.allCases.count)
            let text = ([phrases.statement, phrases.correction, phrases.mark] + phrases.names + phrases.locatives).joined()
            #expect(!text.contains("\u{2013}") && !text.contains("\u{2014}"))
        }
    }
}
