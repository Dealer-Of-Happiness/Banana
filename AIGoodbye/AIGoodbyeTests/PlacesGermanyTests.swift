//
//  PlacesGermanyTests.swift
//  AIGoodbyeTests
//
//  "Wo liegt ...?", "In welchem Bundesland liegt ...?", "Liegt ... in
//  ...?" answered by the app, names that are no places, and towns put in
//  the wrong Land in an answer (`Places`, PlacesGermany.swift).
//

import Testing
import Foundation
@testable import AIGoodbye

struct PlacesGermanyTests {

    // MARK: - Where

    @Test func whereIsATown() {
        // Asked this, the smallest model put the town in Baden-Württemberg.
        #expect(Places.answer(for: "Wo ist Emmerich am Rhein?", language: .german)
                == "Emmerich am Rhein liegt in Nordrhein-Westfalen, Deutschland (Europa).")
        #expect(Places.answer(for: "Wo liegt Bocholt?", language: .german)
                == "Bocholt liegt in Nordrhein-Westfalen, Deutschland (Europa).")
        #expect(Places.answer(for: "Wo befindet sich Weil am Rhein?", language: .german)
                == "Weil am Rhein liegt in Baden-Württemberg, Deutschland (Europa).")
        #expect(Places.answer(for: "Weißt du, wo Bocholt liegt?", language: .german)
                == "Bocholt liegt in Nordrhein-Westfalen, Deutschland (Europa).")
        #expect(Places.answer(for: "wo liegt bocholt", language: .german)
                == "Bocholt liegt in Nordrhein-Westfalen, Deutschland (Europa).")
        // The short name where no other town has it; the answer names the town.
        #expect(Places.answer(for: "Wo liegt Lindau?", language: .german)
                == "Lindau (Bodensee) liegt in Bayern, Deutschland (Europa).")
        #expect(Places.answer(for: "Wo liegt Emmerich?", language: .german)
                == "Emmerich am Rhein liegt in Nordrhein-Westfalen, Deutschland (Europa).")
        // Other ways to write a name.
        #expect(Places.answer(for: "Wo liegt Castrop Rauxel?", language: .german)
                == "Castrop-Rauxel liegt in Nordrhein-Westfalen, Deutschland (Europa).")
        #expect(Places.answer(for: "Wo liegt Sankt Ingbert?", language: .german)
                == "St. Ingbert liegt im Saarland, Deutschland (Europa).")
        #expect(Places.answer(for: "Wo liegt Halle/Saale?", language: .german)
                == "Halle (Saale) liegt in Sachsen-Anhalt, Deutschland (Europa).")
        #expect(Places.answer(for: "Wo liegt Muenster?", language: .german)
                == "Münster liegt in Nordrhein-Westfalen, Deutschland (Europa).")
        #expect(Places.answer(for: "Wo liegt Kufstein?", language: .german)
                == "Kufstein liegt in Tirol, Österreich (Europa).")
        #expect(Places.answer(for: "Where is Bocholt?", language: .english)
                == "Bocholt is in North Rhine-Westphalia, Germany (Europe).")
        #expect(Places.answer(for: "Where is Cologne?", language: .english)
                == "Cologne is in North Rhine-Westphalia, Germany (Europe).")
    }

    @Test func whereIsAnythingElse() {
        // The country first, as for "In welchem Land liegt ...?".
        #expect(Places.answer(for: "Wo liegt Mallorca?", language: .german) == "Mallorca liegt in Spanien (Europa).")
        #expect(Places.answer(for: "Wo liegt Zürich?", language: .german) == "Zürich liegt in der Schweiz (Europa).")
        #expect(Places.answer(for: "Wo liegt Bayern?", language: .german) == "Bayern liegt in Deutschland (Europa).")
        #expect(Places.answer(for: "Wo liegt Spanien?", language: .german) == "Spanien liegt in Europa.")
        #expect(Places.answer(for: "Wo liegt Borneo?", language: .german) == "Borneo liegt in Asien.")
        // In Germany, but which Frankfurt is not said.
        #expect(Places.answer(for: "Wo liegt Frankfurt?", language: .german)
                == "Frankfurt liegt in Deutschland (Europa).")
        #expect(Places.answer(for: "Where is Majorca?", language: .english) == "Mallorca is in Spain (Europe).")
    }

    @Test func whereInEveryLanguage() {
        #expect(Places.answer(for: "Où se trouve Bocholt ?", language: .french)
                == "Bocholt : Rhénanie-du-Nord-Westphalie, Allemagne (Europe).")
        #expect(Places.answer(for: "¿Dónde está Bocholt?", language: .spanish)
                == "Bocholt está en Renania del Norte-Westfalia, Alemania (Europa).")
        #expect(Places.answer(for: "Dove si trova Bocholt?", language: .italian)
                == "Bocholt: Renania Settentrionale-Vestfalia, Germania (Europa).")
        #expect(Places.answer(for: "Onde fica Bocholt?", language: .portuguese)
                == "Bocholt: Renânia do Norte-Vestfália, Alemanha (Europa).")
        #expect(Places.answer(for: "Где находится Мюнхен?", language: .russian)
                == "Мюнхен: Бавария, Германия (Европа).")
        #expect(Places.answer(for: "Де знаходиться Мюнхен?", language: .ukrainian)
                == "Мюнхен: Баварія, Німеччина (Європа).")
        #expect(Places.answer(for: "Πού βρίσκεται το Μόναχο;", language: .greek)
                == "Μόναχο: Βαυαρία, Γερμανία (Ευρώπη).")
        #expect(Places.answer(for: "ミュンヘンはどこにありますか？", language: .japanese)
                == "ミュンヘンはドイツのバイエルン州（ヨーロッパ）にあります。")
        #expect(Places.answer(for: "뮌헨은 어디에 있나요?", language: .korean)
                == "뮌헨은 독일 바이에른주(유럽)에 있습니다.")
        #expect(Places.answer(for: "慕尼黑在哪里？", language: .mandarin) == "慕尼黑位于德国巴伐利亚州（欧洲）。")
        #expect(Places.answer(for: "慕尼黑喺邊度？", language: .cantonese) == "慕尼黑喺德國巴伐利亞州（歐洲）。")
        // A town without a name of its own in a language keeps its German one.
        #expect(Places.answer(for: "Where is Bocholt?", language: .japanese)
                == "Bocholtはドイツのノルトライン＝ヴェストファーレン州（ヨーロッパ）にあります。")
    }

    // MARK: - Land and country

    @Test func whichLand() {
        #expect(Places.answer(for: "In welchem Bundesland liegt Bocholt?", language: .german)
                == "Bocholt liegt in Nordrhein-Westfalen, Deutschland (Europa).")
        #expect(Places.answer(for: "Zu welchem Bundesland gehört Lindau?", language: .german)
                == "Lindau (Bodensee) liegt in Bayern, Deutschland (Europa).")
        #expect(Places.answer(for: "In welchem Bundesland liegt Weil am Rhein? Nur das Bundesland.", language: .german)
                == "Baden-Württemberg.")
        #expect(Places.answer(for: "Which state is Bocholt in?", language: .english)
                == "Bocholt is in North Rhine-Westphalia, Germany (Europe).")
        #expect(Places.answer(for: "In welchem Bundesland liegt Graz?", language: .german)
                == "Graz liegt in der Steiermark, Österreich (Europa).")
        #expect(Places.answer(for: "In welchem Bundesland liegt Bremerhaven?", language: .german)
                == "Bremerhaven liegt in Bremen, Deutschland (Europa).")
        #expect(Places.answer(for: "In welchem Bundesland liegt Frankfurt am Main?", language: .german)
                == "Frankfurt am Main liegt in Hessen, Deutschland (Europa).")
        #expect(Places.answer(for: "In welchem Bundesland liegt Frankfurt (Oder)?", language: .german)
                == "Frankfurt (Oder) liegt in Brandenburg, Deutschland (Europa).")
        // A city that is a Land.
        #expect(Places.answer(for: "In welchem Bundesland liegt Berlin?", language: .german)
                == "Berlin ist selbst ein Bundesland (Deutschland).")
        #expect(Places.answer(for: "In which state is Vienna?", language: .english)
                == "Vienna is a state of its own (Austria).")
        // Not in the table: Mallorca's region, a Land for "Frankfurt".
        #expect(Places.answer(for: "In welchem Bundesland liegt Mallorca?", language: .german) == nil)
        #expect(Places.answer(for: "In welchem Bundesland liegt Frankfurt?", language: .german) == nil)
    }

    @Test func countryFirstWhenTheCountryIsAsked() {
        // Asked this, the app said "Mallorca liegt in Europa (Spanien)."
        #expect(Places.answer(for: "In welchem Land liegt Mallorca?", language: .german)
                == "Mallorca liegt in Spanien (Europa).")
        #expect(Places.answer(for: "In welchem Land liegt Bocholt?", language: .german)
                == "Bocholt liegt in Deutschland (Europa).")
        #expect(Places.answer(for: "In welchem Land liegt Nordrhein-Westfalen?", language: .german)
                == "Nordrhein-Westfalen liegt in Deutschland (Europa).")
        #expect(Places.answer(for: "Which country is Mallorca in?", language: .english)
                == "Mallorca is in Spain (Europe).")
        #expect(Places.answer(for: "In welchem Land liegt Innsbruck? Nur das Land.", language: .german) == "Österreich.")
    }

    // MARK: - Yes or no

    @Test func yesOrNo() {
        // The tester's second question: the model said no.
        #expect(Places.answer(for: "Ist Emmerich am Rhein nicht in Nordrhein Westfalen?", language: .german)
                == "Doch, Emmerich am Rhein liegt in Nordrhein-Westfalen (Deutschland).")
        #expect(Places.answer(for: "Liegt Bocholt in Nordrhein-Westfalen?", language: .german)
                == "Ja, Bocholt liegt in Nordrhein-Westfalen (Deutschland).")
        #expect(Places.answer(for: "Liegt Bocholt in Bayern?", language: .german)
                == "Nein, Bocholt liegt in Nordrhein-Westfalen (Deutschland).")
        #expect(Places.answer(for: "Liegt Bocholt nicht in Bayern?", language: .german)
                == "Nein, Bocholt liegt in Nordrhein-Westfalen (Deutschland).")
        #expect(Places.answer(for: "Gehört Weil am Rhein zu Baden-Württemberg?", language: .german)
                == "Ja, Weil am Rhein liegt in Baden-Württemberg (Deutschland).")
        #expect(Places.answer(for: "Ist Lindau in NRW?", language: .german)
                == "Nein, Lindau (Bodensee) liegt in Bayern (Deutschland).")
        #expect(Places.answer(for: "Liegt Bocholt in Deutschland?", language: .german)
                == "Ja, Bocholt liegt in Nordrhein-Westfalen, Deutschland (Europa).")
        #expect(Places.answer(for: "Liegt Mallorca in Europa?", language: .german) == "Ja, Mallorca liegt in Europa (Spanien).")
        #expect(Places.answer(for: "Liegt Mallorca in Südamerika?", language: .german)
                == "Nein, Mallorca liegt in Europa (Spanien).")
        #expect(Places.answer(for: "Liegt Mallorca in Italien?", language: .german)
                == "Nein, Mallorca liegt in Spanien (Europa).")
        #expect(Places.answer(for: "Liegt Bayern in Deutschland?", language: .german)
                == "Ja, Bayern liegt in Deutschland (Europa).")
        // Berlin is surrounded by Brandenburg, but not in it.
        #expect(Places.answer(for: "Liegt Berlin in Brandenburg?", language: .german)
                == "Nein, Berlin ist selbst ein Bundesland (Deutschland).")
        #expect(Places.answer(for: "Is Bocholt in Bavaria?", language: .english)
                == "No, Bocholt is in North Rhine-Westphalia (Germany).")
        #expect(Places.answer(for: "Is Bocholt in North Rhine-Westphalia?", language: .english)
                == "Yes, Bocholt is in North Rhine-Westphalia (Germany).")
        #expect(Places.answer(for: "Isn't Bocholt in Bavaria?", language: .english)
                == "No, Bocholt is in North Rhine-Westphalia (Germany).")
        #expect(Places.answer(for: "Is Mallorca in Europe?", language: .english) == "Yes, Mallorca is in Europe (Spain).")
    }

    @Test func yesOrNoInEveryLanguage() {
        #expect(Places.answer(for: "Bocholt se trouve-t-il en Bavière ?", language: .french)
                == "Non, Bocholt : Rhénanie-du-Nord-Westphalie (Allemagne).")
        #expect(Places.answer(for: "¿Está Bocholt en Baviera?", language: .spanish)
                == "No, Bocholt está en Renania del Norte-Westfalia (Alemania).")
        #expect(Places.answer(for: "Bocholt si trova in Baviera?", language: .italian)
                == "No, Bocholt: Renania Settentrionale-Vestfalia (Germania).")
        #expect(Places.answer(for: "Bocholt fica na Baviera?", language: .portuguese)
                == "Não, Bocholt: Renânia do Norte-Vestfália (Alemanha).")
        #expect(Places.answer(for: "Мюнхен находится в Баварии?", language: .russian) == "Да, Мюнхен: Бавария (Германия).")
        #expect(Places.answer(for: "Чи знаходиться Мюнхен у Баварії?", language: .ukrainian)
                == "Так, Мюнхен: Баварія (Німеччина).")
        #expect(Places.answer(for: "Βρίσκεται το Μόναχο στη Βαυαρία;", language: .greek)
                == "Ναι, Μόναχο: Βαυαρία (Γερμανία).")
        #expect(Places.answer(for: "ミュンヘンはバイエルン州にありますか？", language: .japanese)
                == "はい、ミュンヘンはドイツのバイエルン州にあります。")
        #expect(Places.answer(for: "뮌헨은 바이에른주에 있나요?", language: .korean) == "네, 뮌헨은 독일 바이에른주에 있습니다.")
        #expect(Places.answer(for: "慕尼黑在巴伐利亚州吗？", language: .mandarin) == "是的，慕尼黑位于德国巴伐利亚州。")
        #expect(Places.answer(for: "慕尼黑喺唔喺巴伐利亞州？", language: .cantonese) == "係，慕尼黑喺德國巴伐利亞州。")
    }

    @Test func yesOrNoLeftAloneWhenUnsure() {
        // There is a village called Lindau in Schleswig-Holstein.
        #expect(Places.answer(for: "Liegt Lindau in Schleswig-Holstein?", language: .german) == nil)
        #expect(Places.answer(for: "Liegt Lindau (Bodensee) in Schleswig-Holstein?", language: .german)
                == "Nein, Lindau (Bodensee) liegt in Bayern (Deutschland).")
        // There is a Bocholt in Belgium: no "no", only the town the app knows.
        #expect(Places.answer(for: "Liegt Bocholt in Belgien?", language: .german)
                == "Das Bocholt, das ich kenne, liegt in Nordrhein-Westfalen, Deutschland (Europa).")
        #expect(Places.answer(for: "Is Bocholt in Belgium?", language: .english)
                == "The Bocholt I know is in North Rhine-Westphalia, Germany (Europe).")
        // Madeira sits on the African plate; "Frankfurt" is in two Länder.
        #expect(Places.answer(for: "Liegt Madeira in Afrika?", language: .german) == nil)
        #expect(Places.answer(for: "Liegt Frankfurt in Hessen?", language: .german) == nil)
        // Two places, or more asked.
        #expect(Places.answer(for: "Liegt Bocholt in Bayern oder in Hessen?", language: .german) == nil)
        #expect(Places.answer(for: "Liegt Bocholt in Bayern? Und wie viele Einwohner hat es?", language: .german) == nil)
    }

    // MARK: - Ambiguous and unknown names

    @Test func ambiguousNamesAreLeftAlone() {
        // Halle (Saale) and Halle (Westf.); Naumburg (Saale) and Naumburg in
        // Hessen; many towns called Neustadt; Lichtenau in two Länder.
        #expect(Places.answer(for: "In welchem Bundesland liegt Halle?", language: .german) == nil)
        #expect(Places.answer(for: "In welchem Bundesland liegt Naumburg?", language: .german) == nil)
        #expect(Places.answer(for: "Wo liegt Neustadt?", language: .german) == nil)
        #expect(Places.answer(for: "Wo liegt Lichtenau?", language: .german) == nil)
        // Bergen in Norway; Munster in Ireland.
        #expect(Places.answer(for: "Wo liegt Bergen?", language: .german) == nil)
        #expect(Places.answer(for: "Where is Munster?", language: .english) == nil)
        // Words, not towns: "Wo ist Achim?" asks for a man.
        #expect(Places.answer(for: "Wo ist Achim?", language: .german) == nil)
        #expect(Places.answer(for: "Wo liegt Achim?", language: .german)
                == "Achim liegt in Niedersachsen, Deutschland (Europa).")
        #expect(Places.answer(for: "Wo liegt Achim?", language: .german, knownNames: ["Achim"]) == nil)
        #expect(Places.answer(for: "Ist Achim in Bayern?", language: .german) == nil)
        #expect(Places.answer(for: "Where is Chad?", language: .english) == nil)
        #expect(Places.answer(for: "Where is Chad located?", language: .english) == "Chad is in Africa.")
        #expect(Places.answer(for: "Wo ist das Essen?", language: .german) == nil)
        #expect(Places.answer(for: "Wo ist mein Schlüssel?", language: .german) == nil)
        #expect(Places.answer(for: "Wo kann man in Bocholt gut essen?", language: .german) == nil)
        #expect(Places.answer(for: "Wo liegt Gummibärchenhausen?", language: .german) == nil)
    }

    @Test func namesThatAreNoPlaces() {
        // The model copied the app's answer from the turn before for this.
        #expect(Places.answer(for: "Auf welchem Kontinent liegt Igel-the-Lotti-Rocker?", language: .german)
                == "Igel-the-Lotti-Rocker ist ein Name und kein Ort, den ich kenne. Einen Kontinent oder ein Land kann ich dafür nicht nennen.")
        #expect(Places.answer(for: "What continent is Igel-the-Lotti-Rocker on?", language: .english)
                == "Igel-the-Lotti-Rocker is a name, not a place I know, so I can't give a continent or country for it.")
        #expect(Places.answer(for: "Liegt Igel-the-Lotti-Rocker in Europa?", language: .german)
                == "Igel-the-Lotti-Rocker ist ein Name und kein Ort, den ich kenne. Einen Kontinent oder ein Land kann ich dafür nicht nennen.")
        // A name from the word list, in any case, written as in the list.
        let names = ["Jonas von Halden", "Igel-the-Lotti-Rocker"]
        #expect(Places.answer(for: "In welchem Land liegt Jonas von Halden?", language: .german, knownNames: names)
                == "Jonas von Halden ist ein Name und kein Ort, den ich kenne. Einen Kontinent oder ein Land kann ich dafür nicht nennen.")
        #expect(Places.answer(for: "wo liegt jonas von halden", language: .english, knownNames: names)
                == "Jonas von Halden is a name, not a place I know, so I can't give a continent or country for it.")
        #expect(Places.answer(for: "Auf welchem Kontinent liegt Jönas von Halden?", language: .german,
                              knownNames: names)?.hasPrefix("Jonas von Halden ist ein Name") == true)
        #expect(Places.answer(for: "In welchem Land liegt Jonas von Halden?", language: .german) == nil)
        // A town in the word list is still the town.
        #expect(Places.answer(for: "Wo ist Emmerich am Rhein?", language: .german, knownNames: ["Emmerich am Rhein"])
                == "Emmerich am Rhein liegt in Nordrhein-Westfalen, Deutschland (Europa).")
        // Real places with a hyphen stay places, or are left to the model.
        #expect(Places.answer(for: "Auf welchem Kontinent liegt Baden-Baden?", language: .german)
                == "Baden-Baden liegt in Europa (Deutschland).")
        #expect(Places.answer(for: "Wo liegt Castrop-Rauxel?", language: .german)
                == "Castrop-Rauxel liegt in Nordrhein-Westfalen, Deutschland (Europa).")
        #expect(Places.answer(for: "Where is Stratford-upon-Avon?", language: .english) == nil)
        #expect(Places.answer(for: "What continent is Stow-on-the-Wold in?", language: .english) == nil)
        // Every language says it, with the name as written.
        for language in Places.appLanguages {
            let answer = Places.answer(for: "Auf welchem Kontinent liegt Igel-the-Lotti-Rocker?", language: language)
            #expect(answer?.contains("Igel-the-Lotti-Rocker") == true, "\(language.rawValue)")
        }
    }

    // MARK: - Marks in answers

    @Test func townInTheWrongLandIsMarked() {
        // The reported answer.
        #expect(Places.marked("Emmerich liegt im Bundesland Baden-Württemberg, Deutschland.", language: .german)
                == "Emmerich liegt im Bundesland Baden-Württemberg, Deutschland. *(Emmerich am Rhein liegt in Nordrhein-Westfalen.)*")
        #expect(Places.marked("Bocholt liegt in Bayern.", language: .german)
                == "Bocholt liegt in Bayern. *(Bocholt liegt in Nordrhein-Westfalen.)*")
        #expect(Places.marked("Weil am Rhein ist eine Stadt in Hessen.", language: .german)
                == "Weil am Rhein ist eine Stadt in Hessen. *(Weil am Rhein liegt in Baden-Württemberg.)*")
        #expect(Places.marked("Lindau (Bodensee) liegt im Bundesland Hessen.", language: .german)
                == "Lindau (Bodensee) liegt im Bundesland Hessen. *(Lindau (Bodensee) liegt in Bayern.)*")
        #expect(Places.marked("Graz liegt in Kärnten.", language: .german)
                == "Graz liegt in Kärnten. *(Graz liegt in der Steiermark.)*")
        #expect(Places.marked("Bocholt is located in Bavaria, Germany.", language: .english)
                == "Bocholt is located in Bavaria, Germany. *(Bocholt is in North Rhine-Westphalia.)*")
        #expect(Places.correction(in: "Bocholt liegt in Bayern.", language: .german)
                == "Bocholt liegt in Nordrhein-Westfalen, nicht in Bayern.")
        #expect(Places.correction(in: "Bocholt is in Bavaria.", language: .english)
                == "Bocholt is in North Rhine-Westphalia, not in Bavaria.")
        #expect(Places.correction(in: "Bocholt liegt in Bayern.", language: .japanese)
                == "Bocholtはバイエルン州ではなく、ノルトライン＝ヴェストファーレン州にあります。")
        // Going through twice adds nothing.
        let once = Places.marked("Bocholt liegt in Bayern.", language: .german)
        #expect(Places.marked(once, language: .german) == once)
        // A town on the wrong continent, as for any place.
        #expect(Places.marked("Bocholt liegt in Asien.", language: .german)
                == "Bocholt liegt in Asien. *(Bocholt liegt in Europa.)*")
    }

    @Test func townSaidNotToBeInItsLandIsMarked() {
        #expect(Places.marked("Bocholt gehört nicht zu Nordrhein-Westfalen.", language: .german)
                == "Bocholt gehört nicht zu Nordrhein-Westfalen. *(Bocholt liegt in Nordrhein-Westfalen.)*")
        // The tester's answer: "es" is the town of the sentence before.
        let answer = "Nein, Emmerich am Rhein ist ein Stadtteil von Düsseldorf. Es gehört nicht zu Nordrhein-Westfalen."
        #expect(Places.marked(answer, language: .german)
                == answer + " *(Emmerich am Rhein liegt in Nordrhein-Westfalen.)*")
        #expect(Places.marked("Bocholt is not in North Rhine-Westphalia.", language: .english)
                == "Bocholt is not in North Rhine-Westphalia. *(Bocholt is in North Rhine-Westphalia.)*")
    }

    @Test func rightOrUncertainSentencesStayUnmarked() {
        for sentence in [
            // Right, also with "nicht".
            "Bocholt liegt nicht in Bayern.",
            "Bocholt liegt in Nordrhein-Westfalen.",
            "Emmerich am Rhein liegt in Nordrhein-Westfalen, Deutschland.",
            "Weil am Rhein gehört nicht zu Hessen.",
            // A municipality of that name is there: Lindau in
            // Schleswig-Holstein, Münster in Bayern, Essen in Niedersachsen.
            "Lindau liegt in Schleswig-Holstein.",
            "Münster liegt in Bayern.",
            "Essen liegt in Niedersachsen.",
            // Two towns called Frankfurt, two called Halle.
            "Frankfurt liegt in Brandenburg.",
            "Halle liegt in Nordrhein-Westfalen.",
            // A man, a farm.
            "Achim ist in Bayern.",
            "Achim ist in Asien.",
            "Der Hof liegt in Hessen.",
            // Two towns, a question, a sentence that calls itself wrong.
            "Bocholt und Lindau liegen in Bayern.",
            "Bocholt liegt in Bayern?",
            "Falsch: Bocholt liegt in Bayern.",
            // In passing.
            "Bocholt liegt an der Grenze zu den Niederlanden.",
            "Viele Menschen aus Bayern besuchen Bocholt.",
            "Innsbruck is not far from South Tyrol.",
            // "Es" with no town before it.
            "Es gehört nicht zu Nordrhein-Westfalen.",
        ] {
            #expect(Places.marked(sentence, language: .german) == sentence)
            #expect(Places.correction(in: sentence, language: .german) == nil)
        }
    }

    // MARK: - The tables

    @Test func everyTownFindsItsLand() {
        // Each official name, read again, is that town, in its Land; the
        // names left out and the names of two towns are not read at all.
        var found = 0
        var unread: Set<String> = []
        for (code, names) in Places.townLists {
            for name in names.components(separatedBy: "|") {
                let mentions = Places.Scan(name, strict: true).mentions
                if mentions.count == 1, mentions[0].folded == 0..<Places.folded(name).count,
                   case .place(let id) = mentions[0].kind {
                    #expect(Places.table.places[id].region == code, "\(name)")
                    found += 1
                } else {
                    unread.insert(name)
                }
            }
        }
        #expect(found > 2_180)
        let twoTowns: Set<String> = ["Arnstein", "Freudenberg", "Friedland", "Friedberg", "Lichtenau", "Lichtenfels",
                                     "Lorch", "Neunkirchen", "Waldenburg"]
        #expect(unread == Places.townsLeftOut.intersection(unread).union(twoTowns), "\(unread.sorted())")
    }

    @Test func regionsHaveThirteenNamesFoundAgain() {
        #expect(Places.regionInfos.count == 25)
        for info in Places.regionInfos {
            #expect(info.names.components(separatedBy: "|").count == Places.fieldOrder.count, "\(info.code)")
            guard let id = Places.table.regions[info.code] else {
                Issue.record("\(info.code) missing")
                continue
            }
            for language in Places.appLanguages {
                let name = Places.table.places[id].bareName(language)
                let found = Places.Scan(name, strict: false).mentions.map(\.kind)
                #expect(found == [.place(id)], "\(info.code) \(language.rawValue) \(name)")
            }
        }
    }

    @Test func phrasesForEveryLanguageWithoutDashes() {
        for language in Places.appLanguages {
            let locating = Places.Locating.for(language)
            #expect(Places.locatings[language] != nil, "\(language.rawValue)")
            let text = [locating.statement, locating.correction, locating.ownRegion, locating.onlyKnown,
                        locating.notAPlace].joined()
            #expect(!text.contains("\u{2013}") && !text.contains("\u{2014}"))
        }
        let data = Places.regionInfos.map { $0.names + $0.also }.joined() + Places.townLists.map(\.names).joined()
        #expect(!data.contains("\u{2013}") && !data.contains("\u{2014}"))
    }
}
