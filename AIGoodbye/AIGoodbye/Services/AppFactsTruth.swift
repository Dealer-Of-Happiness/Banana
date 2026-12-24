//
//  AppFactsTruth.swift
//  AIGoodbye
//
//  What the app says about going online and about where chats are kept,
//  for the settings as they are now. Until 4.0 the app never went online
//  for an answer and kept everything on the device, and its own answers
//  said so in thirteen languages: "I can't look anything up online", "what
//  you write stays on the device", "I have no internet access". With
//  Online lookup switched on, or iCloud sync, those sentences were false.
//
//  Four switches decide, all off unless the user turns them on:
//
//  - Online lookup (Settings > Privacy Center, `OnlineLookup.enabledKey`)
//  - iCloud sync (Settings > Your data, `SyncCoordinator.enabledKey`)
//  - Use models from my other devices (Settings > Devices,
//    `DeviceLink.askingKey`): a question, with what the app adds to it for
//    the model, can leave this device for another of the user's
//  - Share this device's models (Settings > Devices,
//    `DeviceLink.sharingKey`): questions of the user's other devices come
//    here to be answered. Nothing of this device's own goes anywhere, so
//    it is a different fact from the one above and has its own sentence.
//
//  The answers about the assistant (`AppFacts.SelfPhrases`) carry the
//  placeholders {lookup} and {stored}; the sentences for them are here,
//  one for each state of a switch. Off, the sentence says that it is off
//  and where it would be turned on; on, it names the switch. The app's
//  other fixed answers that mention the internet (`TurnContext`,
//  `AppFacts.SafetyPhrases`) are true as they stand while the switches are
//  off and are rewritten here when one is on (`adjusted`). So are the
//  sentences that say the model "runs right on your device" when the
//  model that answers is on another device (`AppFactsTruthDevices`). What
//  the model itself is told is in `AssistantPrompt.opening(_:onlineLookup:)`.
//
//  Pure: the settings come in as a value, so every language and every
//  state can be tested.
//

import Foundation

nonisolated enum AppTruth {

    /// The four switches.
    struct Settings: Equatable, Sendable {
        var onlineLookup: Bool
        var iCloudSync: Bool
        /// "Use models from my other devices": with it on, a question as
        /// the app prepares it for the model (with the memory notes and
        /// document passages picked for it) can go to another of the
        /// user's devices.
        var usesOtherDevices: Bool
        /// "Share this device's models with my other devices": this
        /// device answers questions that arrive from the user's others.
        var sharesModels: Bool

        init(onlineLookup: Bool = false, iCloudSync: Bool = false, usesOtherDevices: Bool = false, sharesModels: Bool = false) {
            self.onlineLookup = onlineLookup
            self.iCloudSync = iCloudSync
            self.usesOtherDevices = usesOtherDevices
            self.sharesModels = sharesModels
        }

        /// As the app ships: all off.
        static let defaults = Settings()

        /// As they are set now.
        static func current(in defaults: UserDefaults = .standard) -> Settings {
            Settings(
                onlineLookup: OnlineLookup.isEnabled(in: defaults),
                iCloudSync: defaults.bool(forKey: iCloudSyncKey),
                usesOtherDevices: defaults.bool(forKey: usesOtherDevicesKey),
                sharesModels: defaults.bool(forKey: sharesModelsKey))
        }

        /// Nothing is switched on: the sentences that say "never leaves
        /// this device", "everything stays" and "100% on device" are true
        /// then, and only then are they said.
        var everythingStaysHere: Bool { self == .defaults }

        /// What is kept here is kept nowhere else and handed to no other
        /// device: no copy in iCloud, and no model on another device that
        /// is sent notes or passages for an answer. Decides "stored on
        /// this device only". A lookup sends search words and a shared
        /// model receives another device's questions; neither touches
        /// what is stored here.
        var keptOnlyHere: Bool { !iCloudSync && !usesOtherDevices }

        /// Every combination of the four, for the tests.
        static let allCombinations: [Settings] = (0..<16).map {
            Settings(onlineLookup: $0 & 1 != 0, iCloudSync: $0 & 2 != 0, usesOtherDevices: $0 & 4 != 0, sharesModels: $0 & 8 != 0)
        }
    }

    /// `SyncCoordinator.enabledKey`, repeated here so that this file has
    /// nothing of the sync engine in it (a test holds the two together).
    static let iCloudSyncKey = "icloud_sync_enabled"
    /// `DeviceLink.askingKey` and `DeviceLink.sharingKey`, for the same
    /// reason and held by the same test.
    static let usesOtherDevicesKey = "deviceLinkAsking"
    static let sharesModelsKey = "deviceLinkSharing"
    /// When iCloud sync was last switched off on this device, written by
    /// `SyncCoordinator`. The Privacy Center's sentence about the last 30
    /// days must not say "nothing has left this device" for days on which
    /// sync was still on.
    static let iCloudSyncEndedKey = "icloud_sync_ended"

    /// Whether iCloud sync is on, or was on within the last `days` days.
    static func syncedRecently(in defaults: UserDefaults = .standard, days: Int, now: Date = Date()) -> Bool {
        if defaults.bool(forKey: iCloudSyncKey) { return true }
        guard let ended = defaults.object(forKey: iCloudSyncEndedKey) as? Date else { return false }
        return now.timeIntervalSince(ended) < TimeInterval(days * 24 * 60 * 60)
    }

    // MARK: - Filling and rewriting

    /// `text` with {lookup} and {stored} filled in for `settings`.
    static func filled(_ text: String, language: AppLanguage, settings: Settings) -> String {
        let phrases = Phrases.for(language)
        return text
            .replacingOccurrences(of: "{lookup}", with: settings.onlineLookup ? phrases.lookupOn : phrases.lookupOff)
            .replacingOccurrences(of: "{stored}", with: stored(language: language, settings: settings))
    }

    /// Where chats are kept, for {stored}. "Only on this device" is said
    /// while neither iCloud sync nor the use of another device is on; with
    /// the latter, what travels to that device is said after it.
    static func stored(language: AppLanguage, settings: Settings) -> String {
        let phrases = Phrases.for(language)
        guard settings.usesOtherDevices else {
            return settings.iCloudSync ? phrases.storedSynced : phrases.storedLocal
        }
        let devices = DevicePhrases.for(language)
        // Japanese and Chinese set one sentence against the next.
        let space = [AppLanguage.japanese, .mandarin, .cantonese, .traditionalChinese].contains(language) ? "" : " "
        return (settings.iCloudSync ? phrases.storedSynced : devices.storedHere) + space + devices.travels
    }

    /// One of the app's fixed answers as it is true for `settings`:
    /// unchanged while everything is off; with a switch on, the sentences
    /// that say the app never goes online are replaced.
    ///
    /// - Parameters:
    ///   - language: the language the answer is written in.
    ///   - modelOnAnotherDevice: the model that answers this chat runs on
    ///     another of the user's devices. "It runs right on your device"
    ///     is then said as it is (`DevicePhrases.claims`).
    static func adjusted(_ text: String, language: AppLanguage, settings: Settings,
                         modelOnAnotherDevice: Bool = false) -> String {
        guard settings.onlineLookup || settings.iCloudSync || modelOnAnotherDevice else { return text }
        let phrases = Phrases.for(language)
        var result = text
        if modelOnAnotherDevice {
            for claim in DevicePhrases.for(language).claims {
                result = result.replacingOccurrences(of: claim.says, with: claim.whenOnAnotherDevice)
            }
        }
        if settings.onlineLookup {
            for claim in phrases.offlineClaims {
                result = result.replacingOccurrences(of: claim.says, with: claim.whenLookupIsOn)
            }
        }
        // "Only the app itself goes online, and only to download models".
        if settings.onlineLookup || settings.iCloudSync, result.contains(phrases.onlyForModels) {
            var reasons = [phrases.reasonModels]
            if settings.onlineLookup { reasons.append(phrases.reasonLookup) }
            if settings.iCloudSync { reasons.append(phrases.reasonSync) }
            result = result.replacingOccurrences(
                of: phrases.onlyForModels,
                with: phrases.goesOnlineFor.replacingOccurrences(of: "{reasons}", with: reasons.joined(separator: phrases.reasonSeparator)))
        }
        return result
    }

    // MARK: - The sentences

    /// A sentence one of the app's fixed answers says while Online lookup
    /// is off, and what stands in its place when it is on.
    struct Claim: Sendable, Equatable {
        var says: String
        var whenLookupIsOn: String
    }

    struct Phrases: Sendable {
        /// {lookup} while Online lookup is off: says so, and that it stays
        /// off unless turned on.
        let lookupOff: String
        /// {lookup} while it is on: names the switch and what goes online.
        let lookupOn: String
        /// {stored} while iCloud sync is off.
        let storedLocal: String
        /// {stored} while it is on: names the switch.
        let storedSynced: String
        /// `TurnContext`'s answers that say "no internet access".
        let offlineClaims: [Claim]
        /// `SafetyPhrases.access`: the clause that the app goes online
        /// only to download models, as it stands there.
        let onlyForModels: String
        /// The same clause with its reasons listed. {reasons}
        let goesOnlineFor: String
        let reasonModels: String
        let reasonLookup: String
        let reasonSync: String
        let reasonSeparator: String

        static func `for`(_ language: AppLanguage) -> Phrases {
            all[language] ?? all[.english]!
        }

        static let all: [AppLanguage: Phrases] = [
            .english: Phrases(
                lookupOff: "I can't look anything up online: Online lookup is switched off, as it is unless you turn it on in Settings.",
                lookupOn: "Online lookup is switched on in Settings: when you choose \"Look Up Online\" for a message, send a link, or ask about someone or something I don't know, the app fetches a Wikipedia article or that page, and I answer from that text. Only the words to look up, or the link, go online for that.",
                storedLocal: "Your chats are stored only on this device.",
                storedSynced: "Your chats are stored on this device and, because iCloud sync is switched on in Settings, end-to-end encrypted in your iCloud.",
                offlineClaims: [
                    Claim(says: "I have no internet access and no sources I could check.",
                          whenLookupIsOn: "I have not looked this up online and have no sources of my own that I could check."),
                    Claim(says: ", and I have no internet access to look it up", whenLookupIsOn: ", and nothing was looked up online about it"),
                    Claim(says: "I have no access to your data, your accounts or the internet, so I can't look anything up about you.",
                          whenLookupIsOn: "I have no access to your data or your accounts."),
                ],
                onlyForModels: "Only the app itself goes online, and only to download models",
                goesOnlineFor: "Only the app itself goes online: {reasons}",
                reasonModels: "to download models",
                reasonLookup: "for an online lookup, because Online lookup is switched on",
                reasonSync: "to keep the encrypted copy in your iCloud up to date, because iCloud sync is switched on",
                reasonSeparator: "; "),
            .german: Phrases(
                lookupOff: "Ich kann nichts im Internet nachsehen: Die Online-Suche ist ausgeschaltet, und das bleibt sie, solange du sie nicht in den Einstellungen einschaltest.",
                lookupOn: "Die Online-Suche ist in den Einstellungen eingeschaltet: Wenn du für eine Nachricht „Online nachschlagen“ wählst, einen Link schickst oder nach jemandem oder etwas fragst, das ich nicht kenne, holt die App einen Wikipedia-Artikel oder diese Seite, und ich antworte aus diesem Text. Dafür gehen nur die Suchwörter oder der Link ins Internet.",
                storedLocal: "Deine Chats sind nur auf diesem Gerät gespeichert.",
                storedSynced: "Deine Chats sind auf diesem Gerät gespeichert und, weil iCloud-Sync in den Einstellungen eingeschaltet ist, Ende-zu-Ende-verschlüsselt in deiner iCloud.",
                offlineClaims: [
                    Claim(says: "Ich habe keinen Internetzugang und keine Quellen, in denen ich nachsehen könnte.",
                          whenLookupIsOn: "Ich habe dazu nichts online nachgeschlagen und habe keine eigenen Quellen, in denen ich nachsehen könnte."),
                    Claim(says: ", und ich habe keinen Internetzugang, um nachzusehen", whenLookupIsOn: ", und online wurde dazu nichts nachgeschlagen"),
                    Claim(says: "Ich habe keinen Zugriff auf deine Daten, deine Konten oder das Internet und kann deshalb nichts über dich nachschlagen.",
                          whenLookupIsOn: "Ich habe keinen Zugriff auf deine Daten oder deine Konten."),
                ],
                onlyForModels: "Ins Internet geht nur die App selbst, und nur, um Modelle herunterzuladen",
                goesOnlineFor: "Ins Internet geht nur die App selbst: {reasons}",
                reasonModels: "um Modelle herunterzuladen",
                reasonLookup: "für eine Online-Suche, weil die Online-Suche eingeschaltet ist",
                reasonSync: "um die verschlüsselte Kopie in deiner iCloud aktuell zu halten, weil iCloud-Sync eingeschaltet ist",
                reasonSeparator: "; "),
            .french: Phrases(
                lookupOff: "Je ne peux rien chercher en ligne : la Recherche en ligne est désactivée, et elle le reste tant que tu ne l'actives pas dans les Réglages.",
                lookupOn: "La Recherche en ligne est activée dans les Réglages : quand tu choisis « Rechercher en ligne » pour un message, que tu envoies un lien ou que tu demandes qui ou ce qu'est quelque chose que je ne connais pas, l'app récupère un article de Wikipédia ou cette page, et je réponds à partir de ce texte. Seuls les mots à rechercher, ou le lien, partent en ligne pour cela.",
                storedLocal: "Tes conversations sont enregistrées uniquement sur cet appareil.",
                storedSynced: "Tes conversations sont enregistrées sur cet appareil et, comme la Synchronisation iCloud est activée dans les Réglages, chiffrées de bout en bout dans ton iCloud.",
                offlineClaims: [
                    Claim(says: "Je n'ai pas accès à Internet ni à aucune source que je pourrais vérifier.",
                          whenLookupIsOn: "Je n'ai rien recherché en ligne à ce sujet et je n'ai aucune source à moi que je pourrais vérifier."),
                    Claim(says: ", et je n'ai pas accès à Internet pour vérifier", whenLookupIsOn: ", et rien n'a été recherché en ligne à ce sujet"),
                    Claim(says: "Je n'ai accès ni à tes données, ni à tes comptes, ni à Internet, donc je ne peux rien chercher sur toi.",
                          whenLookupIsOn: "Je n'ai accès ni à tes données ni à tes comptes."),
                ],
                onlyForModels: "Seule l'app elle-même va en ligne, et uniquement pour télécharger des modèles",
                goesOnlineFor: "Seule l'app elle-même va en ligne : {reasons}",
                reasonModels: "pour télécharger des modèles",
                reasonLookup: "pour une recherche en ligne, parce que la Recherche en ligne est activée",
                reasonSync: "pour tenir à jour la copie chiffrée dans ton iCloud, parce que la Synchronisation iCloud est activée",
                reasonSeparator: " ; "),
            .spanish: Phrases(
                lookupOff: "No puedo buscar nada en línea: la Búsqueda en línea está desactivada, y lo sigue estando mientras no la actives en Ajustes.",
                lookupOn: "La Búsqueda en línea está activada en Ajustes: cuando eliges «Buscar en línea» para un mensaje, envías un enlace o preguntas por alguien o algo que no conozco, la app trae un artículo de Wikipedia o esa página, y respondo a partir de ese texto. Para eso solo salen a internet las palabras de búsqueda o el enlace.",
                storedLocal: "Tus chats se guardan solo en este dispositivo.",
                storedSynced: "Tus chats se guardan en este dispositivo y, como la Sincronización con iCloud está activada en Ajustes, cifrados de extremo a extremo en tu iCloud.",
                offlineClaims: [
                    Claim(says: "No tengo acceso a internet ni fuentes que pueda consultar.",
                          whenLookupIsOn: "No he buscado esto en línea y no tengo fuentes propias que pueda consultar."),
                    Claim(says: " ni acceso a internet para consultarlo", whenLookupIsOn: ", y no se ha buscado nada en línea sobre él"),
                    Claim(says: "No tengo acceso a tus datos, tus cuentas ni a internet, así que no puedo buscar nada sobre ti.",
                          whenLookupIsOn: "No tengo acceso a tus datos ni a tus cuentas."),
                ],
                onlyForModels: "Solo la propia app se conecta, y únicamente para descargar modelos",
                goesOnlineFor: "Solo la propia app se conecta: {reasons}",
                reasonModels: "para descargar modelos",
                reasonLookup: "para una búsqueda en línea, porque la Búsqueda en línea está activada",
                reasonSync: "para mantener al día la copia cifrada en tu iCloud, porque la Sincronización con iCloud está activada",
                reasonSeparator: "; "),
            .italian: Phrases(
                lookupOff: "Non posso cercare nulla online: la Ricerca online è disattivata, e lo resta finché non la attivi nelle Impostazioni.",
                lookupOn: "La Ricerca online è attivata nelle Impostazioni: quando scegli «Cerca online» per un messaggio, invii un link o chiedi di qualcuno o qualcosa che non conosco, l'app recupera un articolo di Wikipedia o quella pagina, e io rispondo da quel testo. Per questo vanno online solo le parole da cercare o il link.",
                storedLocal: "Le tue chat sono salvate solo su questo dispositivo.",
                storedSynced: "Le tue chat sono salvate su questo dispositivo e, poiché la Sincronizzazione iCloud è attivata nelle Impostazioni, cifrate end-to-end nel tuo iCloud.",
                offlineClaims: [
                    Claim(says: "Non ho accesso a internet né fonti che potrei controllare.",
                          whenLookupIsOn: "Non ho cercato nulla online al riguardo e non ho fonti mie che potrei controllare."),
                    Claim(says: " e non ho accesso a internet per verificare", whenLookupIsOn: " e non è stato cercato nulla online al riguardo"),
                    Claim(says: "Non ho accesso ai tuoi dati, ai tuoi account né a internet, quindi non posso cercare nulla su di te.",
                          whenLookupIsOn: "Non ho accesso ai tuoi dati né ai tuoi account."),
                ],
                onlyForModels: "Va online solo l'app stessa, e solo per scaricare modelli",
                goesOnlineFor: "Va online solo l'app stessa: {reasons}",
                reasonModels: "per scaricare modelli",
                reasonLookup: "per una ricerca online, perché la Ricerca online è attivata",
                reasonSync: "per tenere aggiornata la copia cifrata nel tuo iCloud, perché la Sincronizzazione iCloud è attivata",
                reasonSeparator: "; "),
            .portuguese: Phrases(
                lookupOff: "Não consigo pesquisar nada online: a Busca online está desativada, e continua assim enquanto você não a ativar nos Ajustes.",
                lookupOn: "A Busca online está ativada nos Ajustes: quando você escolhe “Buscar online” para uma mensagem, envia um link ou pergunta sobre alguém ou algo que eu não conheço, o app busca um artigo da Wikipédia ou essa página, e eu respondo a partir desse texto. Para isso, só as palavras da busca ou o link vão para a internet.",
                storedLocal: "Seus chats ficam guardados só neste dispositivo.",
                storedSynced: "Seus chats ficam guardados neste dispositivo e, como a Sincronização com o iCloud está ativada nos Ajustes, criptografados de ponta a ponta no seu iCloud.",
                offlineClaims: [
                    Claim(says: "Não tenho acesso à internet nem fontes que eu possa consultar.",
                          whenLookupIsOn: "Não pesquisei isso online e não tenho fontes próprias que eu possa consultar."),
                    Claim(says: " e não tenho acesso à internet para pesquisar", whenLookupIsOn: " e nada foi pesquisado online sobre ele"),
                    Claim(says: "Não tenho acesso aos seus dados, às suas contas nem à internet, então não posso pesquisar nada sobre você.",
                          whenLookupIsOn: "Não tenho acesso aos seus dados nem às suas contas."),
                ],
                onlyForModels: "Só o próprio app acessa a internet, e só para baixar modelos",
                goesOnlineFor: "Só o próprio app acessa a internet: {reasons}",
                reasonModels: "para baixar modelos",
                reasonLookup: "para uma busca online, porque a Busca online está ativada",
                reasonSync: "para manter atualizada a cópia criptografada no seu iCloud, porque a Sincronização com o iCloud está ativada",
                reasonSeparator: "; "),
            .russian: Phrases(
                lookupOff: "Я не могу ничего искать в интернете: «Поиск в интернете» выключен и остаётся выключенным, пока ты не включишь его в Настройках.",
                lookupOn: "«Поиск в интернете» включён в Настройках: когда ты выбираешь «Найти в интернете» для сообщения, присылаешь ссылку или спрашиваешь о ком-то или о чём-то, чего я не знаю, приложение загружает статью из Википедии или эту страницу, и я отвечаю по этому тексту. Для этого в интернет уходят только слова для поиска или ссылка.",
                storedLocal: "Твои чаты хранятся только на этом устройстве.",
                storedSynced: "Твои чаты хранятся на этом устройстве и, поскольку в Настройках включена «Синхронизация iCloud», со сквозным шифрованием в твоём iCloud.",
                offlineClaims: [
                    Claim(says: "У меня нет доступа к интернету и нет источников, которые я мог бы проверить.",
                          whenLookupIsOn: "Я ничего не искал об этом в интернете, и у меня нет собственных источников, которые я мог бы проверить."),
                    Claim(says: ", и у меня нет доступа к интернету, чтобы это проверить", whenLookupIsOn: ", и в интернете о нём ничего не искали"),
                    Claim(says: "У меня нет доступа к твоим данным, аккаунтам или интернету, поэтому я ничего не могу о тебе узнать.",
                          whenLookupIsOn: "У меня нет доступа к твоим данным и аккаунтам."),
                ],
                onlyForModels: "В интернет выходит только само приложение, и только чтобы скачивать модели",
                goesOnlineFor: "В интернет выходит только само приложение: {reasons}",
                reasonModels: "чтобы скачивать модели",
                reasonLookup: "для поиска в интернете, потому что «Поиск в интернете» включён",
                reasonSync: "чтобы обновлять зашифрованную копию в твоём iCloud, потому что «Синхронизация iCloud» включена",
                reasonSeparator: "; "),
            .ukrainian: Phrases(
                lookupOff: "Я не можу нічого шукати в інтернеті: «Пошук в інтернеті» вимкнено, і так буде, доки ти не ввімкнеш його в Налаштуваннях.",
                lookupOn: "«Пошук в інтернеті» ввімкнено в Налаштуваннях: коли ти вибираєш «Знайти в інтернеті» для повідомлення, надсилаєш посилання або питаєш про когось чи щось, чого я не знаю, застосунок завантажує статтю з Вікіпедії або цю сторінку, і я відповідаю за цим текстом. Для цього в інтернет ідуть лише слова для пошуку або посилання.",
                storedLocal: "Твої чати зберігаються лише на цьому пристрої.",
                storedSynced: "Твої чати зберігаються на цьому пристрої і, оскільки в Налаштуваннях увімкнено «Синхронізацію iCloud», із наскрізним шифруванням у твоєму iCloud.",
                offlineClaims: [
                    Claim(says: "У мене немає доступу до інтернету й немає джерел, які я міг би перевірити.",
                          whenLookupIsOn: "Я нічого не шукав про це в інтернеті, і в мене немає власних джерел, які я міг би перевірити."),
                    Claim(says: ", і я не маю доступу до інтернету, щоб це перевірити", whenLookupIsOn: ", і в інтернеті про нього нічого не шукали"),
                    Claim(says: "Я не маю доступу до твоїх даних, облікових записів чи інтернету, тож нічого не можу про тебе дізнатися.",
                          whenLookupIsOn: "Я не маю доступу до твоїх даних і облікових записів."),
                ],
                onlyForModels: "В інтернет виходить лише сам застосунок, і лише щоб завантажувати моделі",
                goesOnlineFor: "В інтернет виходить лише сам застосунок: {reasons}",
                reasonModels: "щоб завантажувати моделі",
                reasonLookup: "для пошуку в інтернеті, бо «Пошук в інтернеті» ввімкнено",
                reasonSync: "щоб оновлювати зашифровану копію у твоєму iCloud, бо «Синхронізацію iCloud» увімкнено",
                reasonSeparator: "; "),
            .greek: Phrases(
                lookupOff: "Δεν μπορώ να ψάξω τίποτα στο διαδίκτυο: η Διαδικτυακή αναζήτηση είναι απενεργοποιημένη και μένει έτσι μέχρι να την ενεργοποιήσεις στις Ρυθμίσεις.",
                lookupOn: "Η Διαδικτυακή αναζήτηση είναι ενεργοποιημένη στις Ρυθμίσεις: όταν επιλέγεις «Αναζήτηση στο διαδίκτυο» για ένα μήνυμα, στέλνεις έναν σύνδεσμο ή ρωτάς για κάποιον ή κάτι που δεν γνωρίζω, η εφαρμογή φέρνει ένα άρθρο της Βικιπαίδειας ή αυτή τη σελίδα, και απαντώ από αυτό το κείμενο. Για αυτό, στο διαδίκτυο φεύγουν μόνο οι λέξεις αναζήτησης ή ο σύνδεσμος.",
                storedLocal: "Οι συνομιλίες σου αποθηκεύονται μόνο σε αυτή τη συσκευή.",
                storedSynced: "Οι συνομιλίες σου αποθηκεύονται σε αυτή τη συσκευή και, επειδή ο Συγχρονισμός iCloud είναι ενεργοποιημένος στις Ρυθμίσεις, κρυπτογραφημένες από άκρο σε άκρο στο iCloud σου.",
                offlineClaims: [
                    Claim(says: "Δεν έχω πρόσβαση στο διαδίκτυο ούτε πηγές που θα μπορούσα να ελέγξω.",
                          whenLookupIsOn: "Δεν έψαξα κάτι στο διαδίκτυο γι' αυτό και δεν έχω δικές μου πηγές που θα μπορούσα να ελέγξω."),
                    Claim(says: " και δεν έχω πρόσβαση στο διαδίκτυο για να το ελέγξω", whenLookupIsOn: " και δεν έγινε καμία αναζήτηση στο διαδίκτυο γι' αυτό"),
                    Claim(says: "Δεν έχω πρόσβαση στα δεδομένα σου, στους λογαριασμούς σου ή στο διαδίκτυο, οπότε δεν μπορώ να αναζητήσω τίποτα για σένα.",
                          whenLookupIsOn: "Δεν έχω πρόσβαση στα δεδομένα σου ούτε στους λογαριασμούς σου."),
                ],
                onlyForModels: "Στο διαδίκτυο βγαίνει μόνο η ίδια η εφαρμογή, και μόνο για να κατεβάσει μοντέλα",
                goesOnlineFor: "Στο διαδίκτυο βγαίνει μόνο η ίδια η εφαρμογή: {reasons}",
                reasonModels: "για να κατεβάσει μοντέλα",
                reasonLookup: "για μια διαδικτυακή αναζήτηση, επειδή η Διαδικτυακή αναζήτηση είναι ενεργοποιημένη",
                reasonSync: "για να κρατά ενημερωμένο το κρυπτογραφημένο αντίγραφο στο iCloud σου, επειδή ο Συγχρονισμός iCloud είναι ενεργοποιημένος",
                reasonSeparator: "· "),
            .japanese: Phrases(
                lookupOff: "インターネットで調べることはできません。「オンライン検索」はオフで、設定でオンにしない限りオフのままです。",
                lookupOn: "「オンライン検索」が設定でオンになっています。メッセージに「オンラインで調べる」を選んだとき、リンクを送ったとき、私の知らない人や物事について尋ねたときに、アプリが Wikipedia の記事やそのページを取得し、私はその文章をもとに答えます。そのためにインターネットへ送られるのは、検索する言葉かリンクだけです。",
                storedLocal: "チャットはこのデバイスにだけ保存されます。",
                storedSynced: "チャットはこのデバイスに保存され、設定で「iCloud同期」がオンになっているため、エンドツーエンドで暗号化されてあなたの iCloud にも保存されます。",
                offlineClaims: [
                    Claim(says: "私はインターネットにアクセスできず、確認できる情報源もありません。",
                          whenLookupIsOn: "これについてオンラインでは調べておらず、確認できる自分の情報源もありません。"),
                    Claim(says: "、インターネットで調べることもできません", whenLookupIsOn: "、オンラインでも調べていません"),
                    Claim(says: "あなたのデータやアカウント、インターネットにはアクセスできないため、あなたについて調べることはできません。",
                          whenLookupIsOn: "あなたのデータやアカウントにはアクセスできません。"),
                ],
                onlyForModels: "インターネットに接続するのはアプリ自身だけで、それもモデルのダウンロードのためだけです",
                goesOnlineFor: "インターネットに接続するのはアプリ自身だけです（{reasons}）",
                reasonModels: "モデルのダウンロード",
                reasonLookup: "「オンライン検索」がオンのときのオンライン検索",
                reasonSync: "「iCloud同期」がオンのときの、iCloud 上の暗号化されたコピーの更新",
                reasonSeparator: "、"),
            .korean: Phrases(
                lookupOff: "인터넷에서 찾아볼 수 없습니다. ‘온라인 검색’이 꺼져 있으며, 설정에서 켜지 않는 한 꺼진 상태로 유지됩니다.",
                lookupOn: "‘온라인 검색’이 설정에서 켜져 있습니다. 메시지에 ‘온라인으로 찾아보기’를 선택하거나, 링크를 보내거나, 제가 모르는 사람이나 대상에 대해 물으시면 앱이 위키백과 문서나 해당 페이지를 가져오고, 저는 그 글을 바탕으로 답합니다. 이를 위해 인터넷으로 나가는 것은 검색어나 링크뿐입니다.",
                storedLocal: "채팅은 이 기기에만 저장됩니다.",
                storedSynced: "채팅은 이 기기에 저장되며, 설정에서 ‘iCloud 동기화’가 켜져 있어 종단간 암호화된 상태로 iCloud에도 저장됩니다.",
                offlineClaims: [
                    Claim(says: "저는 인터넷에 접속할 수 없고 확인할 수 있는 출처도 없습니다.",
                          whenLookupIsOn: "이에 대해 온라인으로 찾아보지 않았고, 확인할 수 있는 저만의 출처도 없습니다."),
                    Claim(says: ", 인터넷으로 찾아볼 수도 없습니다", whenLookupIsOn: ", 온라인으로 찾아본 것도 없습니다"),
                    Claim(says: "당신의 데이터나 계정, 인터넷에 접근할 수 없어서 당신에 대해 찾아볼 수 없습니다.",
                          whenLookupIsOn: "당신의 데이터나 계정에는 접근할 수 없습니다."),
                ],
                onlyForModels: "인터넷에 연결하는 것은 앱 자신뿐이며, 그것도 모델을 내려받을 때만입니다",
                goesOnlineFor: "인터넷에 연결하는 것은 앱 자신뿐입니다({reasons})",
                reasonModels: "모델 내려받기",
                reasonLookup: "‘온라인 검색’이 켜져 있을 때의 온라인 검색",
                reasonSync: "‘iCloud 동기화’가 켜져 있을 때의 iCloud 암호화 사본 업데이트",
                reasonSeparator: ", "),
            .mandarin: Phrases(
                lookupOff: "我不能上网查资料：“在线查询”处于关闭状态，除非你在设置里打开，否则一直关闭。",
                lookupOn: "“在线查询”已在设置里打开：当你为一条消息选择“在线查询”、发来链接，或者问到我不认识的人或事物时，应用会获取一篇维基百科文章或该网页，我根据这段文字回答。为此只有要查询的词语或链接会发送到网上。",
                storedLocal: "你的聊天只保存在这台设备上。",
                storedSynced: "你的聊天保存在这台设备上；由于设置里打开了“iCloud 同步”，它们也会以端到端加密的方式保存在你的 iCloud 中。",
                offlineClaims: [
                    Claim(says: "我无法上网，也没有可以查证的来源。", whenLookupIsOn: "我没有就此在线查询过，也没有自己可以查证的来源。"),
                    Claim(says: "，也无法上网查询", whenLookupIsOn: "，也没有在线查询过"),
                    Claim(says: "我无法访问你的数据、账户或互联网，所以无法查找关于你的任何信息。", whenLookupIsOn: "我无法访问你的数据或账户。"),
                ],
                onlyForModels: "只有应用本身会联网，而且只用于下载模型",
                goesOnlineFor: "只有应用本身会联网：{reasons}",
                reasonModels: "下载模型",
                reasonLookup: "在线查询（因为“在线查询”已打开）",
                reasonSync: "更新你 iCloud 中的加密副本（因为“iCloud 同步”已打开）",
                reasonSeparator: "，"),
            .traditionalChinese: Phrases(
                lookupOff: "我無法上網查資料：「線上查詢」目前是關閉的；除非你在「設定」中開啟，否則一直都是關閉的。",
                lookupOn: "「線上查詢」已在「設定」中開啟：當你為某則訊息選擇「線上查詢」、傳來連結，或問到我不認識的人或事物時，App 會取得一篇維基百科條目或那個網頁，我再根據那段文字回答。這時只有要查詢的字詞或那個連結會送上網路。",
                storedLocal: "你的聊天只儲存在這部裝置上。",
                storedSynced: "你的聊天儲存在這部裝置上；另外，因為「設定」中開啟了「iCloud 同步」，它們也會以端對端加密的方式存放在你的 iCloud。",
                offlineClaims: [
                    Claim(says: "我無法上網，也沒有可以查證的來源。", whenLookupIsOn: "我沒有在線上查詢過這件事，也沒有自己可以查證的來源。"),
                    Claim(says: "，也無法上網查詢", whenLookupIsOn: "，也沒有在線上查詢過"),
                    Claim(says: "我無法存取你的資料、帳號或網際網路，因此查不到任何關於你的事。", whenLookupIsOn: "我無法存取你的資料或帳號。"),
                ],
                onlyForModels: "只有 App 本身會連上網路，而且只用來下載模型",
                goesOnlineFor: "只有 App 本身會連上網路：{reasons}",
                reasonModels: "下載模型",
                reasonLookup: "進行線上查詢（因為「線上查詢」已開啟）",
                reasonSync: "讓你 iCloud 中的加密副本保持最新（因為「iCloud 同步」已開啟）",
                reasonSeparator: "，"),
            .cantonese: Phrases(
                lookupOff: "我上唔到網查資料：「網上查詢」而家係熄咗，除非你喺設定度開返，否則會一直熄住。",
                lookupOn: "「網上查詢」已經喺設定度開咗：當你為一條訊息揀「網上查詢」、傳條連結嚟，或者問到我唔識嘅人或者嘢嘅時候，App 會攞一篇維基百科文章或者嗰版網頁，我就根據嗰段文字回答。為咗咁，只有要查嘅字眼或者條連結會傳上網。",
                storedLocal: "你嘅對話只會儲存喺呢部機度。",
                storedSynced: "你嘅對話儲存喺呢部機度；因為設定度開咗「iCloud 同步」，佢哋亦會以端對端加密嘅方式儲存喺你嘅 iCloud 入面。",
                offlineClaims: [
                    Claim(says: "我上唔到網，亦冇可以查證嘅來源。", whenLookupIsOn: "我冇就呢樣嘢上網查過，亦冇自己可以查證嘅來源。"),
                    Claim(says: "，亦上唔到網查", whenLookupIsOn: "，亦冇上網查過"),
                    Claim(says: "我冇辦法存取你嘅資料、帳戶或者互聯網，所以查唔到關於你嘅任何嘢。", whenLookupIsOn: "我冇辦法存取你嘅資料或者帳戶。"),
                ],
                onlyForModels: "只有 App 本身會上網，而且只係用嚟下載模型",
                goesOnlineFor: "只有 App 本身會上網：{reasons}",
                reasonModels: "下載模型",
                reasonLookup: "網上查詢（因為「網上查詢」開咗）",
                reasonSync: "更新你 iCloud 入面嘅加密副本（因為「iCloud 同步」開咗）",
                reasonSeparator: "，"),
        ]
    }
}
