//
//  AppFactsTruthDevices.swift
//  AIGoodbye
//
//  What the app's own answers say when a model on another of the user's
//  devices does the answering (Settings > Devices). Asked "which model
//  are you?" from an iPhone whose chat was being answered by the Mac's
//  model, the app said "It runs right on your device, without the
//  internet", and "Your chats are stored only on this device" while the
//  question, with the notes and passages picked for it, went to the Mac.
//
//  `claims` holds each of those sentences as the answers say it
//  (`AppFacts.SelfPhrases`, `DeveloperAnswers`) and what stands in its
//  place; a test holds the two files together, so an answer that is
//  reworded there fails here. `AppTruth.adjusted` applies them on the one
//  way every fixed answer takes to the chat.
//

import Foundation

extension AppTruth {

    /// A sentence, or part of one, that is true of a model on this device,
    /// and what is true when the model that answers is on another one.
    struct DeviceClaim: Sendable, Equatable {
        var says: String
        var whenOnAnotherDevice: String
    }

    struct DevicePhrases: Sendable {
        /// {stored} while "Use models from my other devices" is on and
        /// iCloud sync is off: where chats are kept, without "only".
        let storedHere: String
        /// Said after it: what travels to the other device, and that it
        /// is not kept there.
        let travels: String
        /// The answer to "where does the model come from?" when the model
        /// is on another device: this one downloaded nothing. {model}
        let sourceElsewhere: String
        /// Longest first where one contains another (Japanese).
        let claims: [DeviceClaim]

        static func `for`(_ language: AppLanguage) -> DevicePhrases {
            all[language] ?? all[.english]!
        }

        static let all: [AppLanguage: DevicePhrases] = [
            .english: DevicePhrases(
                storedHere: "Your chats are stored on this device.",
                travels: "When a model on another device of yours answers, your question travels there encrypted over your local network, with the memory notes and document passages picked for it, and is not stored there.",
                sourceElsewhere: "The language model {model} runs on another device of yours, which shares it with this one. Where its files come from and how they were checked, AiGoodbye on that device can tell you.",
                claims: [
                    DeviceClaim(says: "It runs right on your device, without the internet.",
                                whenOnAnotherDevice: "It runs on another device of yours: your question travels there encrypted over your local network, not over the internet."),
                    DeviceClaim(says: ", and it runs right here on your device.", whenOnAnotherDevice: ", and it runs on another device of yours."),
                    DeviceClaim(says: ", which runs right on your device.", whenOnAnotherDevice: ", which runs on another device of yours."),
                    DeviceClaim(says: "an AI assistant that runs entirely on your device.",
                                whenOnAnotherDevice: "an AI assistant that runs entirely on your own devices."),
                    DeviceClaim(says: "The language model runs on your device.", whenOnAnotherDevice: "The language model runs on another device of yours."),
                    DeviceClaim(says: "I run offline on your device and have no connection", whenOnAnotherDevice: "I run on your own devices and have no connection"),
                ]),
            .german: DevicePhrases(
                storedHere: "Deine Chats sind auf diesem Gerät gespeichert.",
                travels: "Wenn ein Modell auf einem anderen deiner Geräte antwortet, geht deine Frage verschlüsselt über dein lokales Netzwerk dorthin, zusammen mit den dafür ausgewählten Gedächtnisnotizen und Dokumentpassagen, und wird dort nicht gespeichert.",
                sourceElsewhere: "Das Sprachmodell {model} läuft auf einem anderen deiner Geräte, das es für dieses freigibt. Woher seine Dateien kommen und wie sie geprüft wurden, sagt dir AiGoodbye auf jenem Gerät.",
                claims: [
                    DeviceClaim(says: "Es läuft direkt auf deinem Gerät, ohne Internet.",
                                whenOnAnotherDevice: "Es läuft auf einem anderen deiner Geräte: Deine Frage geht verschlüsselt über dein lokales Netzwerk dorthin, nicht über das Internet."),
                    DeviceClaim(says: " und hier direkt auf deinem Gerät läuft.", whenOnAnotherDevice: " und auf einem anderen deiner Geräte läuft."),
                    DeviceClaim(says: ", das direkt auf deinem Gerät läuft.", whenOnAnotherDevice: ", das auf einem anderen deiner Geräte läuft."),
                    DeviceClaim(says: "ein KI-Assistent, der komplett auf deinem Gerät läuft.",
                                whenOnAnotherDevice: "ein KI-Assistent, der komplett auf deinen eigenen Geräten läuft."),
                    DeviceClaim(says: "Das Sprachmodell läuft auf deinem Gerät.", whenOnAnotherDevice: "Das Sprachmodell läuft auf einem anderen deiner Geräte."),
                    DeviceClaim(says: "Ich laufe offline auf deinem Gerät und habe", whenOnAnotherDevice: "Ich laufe auf deinen eigenen Geräten und habe"),
                ]),
            .french: DevicePhrases(
                storedHere: "Tes conversations sont enregistrées sur cet appareil.",
                travels: "Quand un modèle sur un autre de tes appareils répond, ta question y est envoyée chiffrée par ton réseau local, avec les notes de la mémoire et les passages de documents choisis pour elle, et n'y est pas enregistrée.",
                sourceElsewhere: "Le modèle de langage {model} fonctionne sur un autre de tes appareils, qui le partage avec celui-ci. D'où viennent ses fichiers et comment ils ont été vérifiés, AiGoodbye peut te le dire sur cet autre appareil.",
                claims: [
                    DeviceClaim(says: "Il fonctionne directement sur ton appareil, sans Internet.",
                                whenOnAnotherDevice: "Il fonctionne sur un autre de tes appareils : ta question y est envoyée chiffrée par ton réseau local, pas par Internet."),
                    DeviceClaim(says: ", qui fonctionne ici, directement sur ton appareil.", whenOnAnotherDevice: ", qui fonctionne sur un autre de tes appareils."),
                    DeviceClaim(says: ", qui fonctionne directement sur ton appareil.", whenOnAnotherDevice: ", qui fonctionne sur un autre de tes appareils."),
                    DeviceClaim(says: "un assistant IA qui fonctionne entièrement sur ton appareil.",
                                whenOnAnotherDevice: "un assistant IA qui fonctionne entièrement sur tes propres appareils."),
                    DeviceClaim(says: "Le modèle de langage fonctionne sur ton appareil.", whenOnAnotherDevice: "Le modèle de langage fonctionne sur un autre de tes appareils."),
                    DeviceClaim(says: "je fonctionne hors ligne sur ton appareil et je n'ai", whenOnAnotherDevice: "je fonctionne sur tes propres appareils et je n'ai"),
                ]),
            .spanish: DevicePhrases(
                storedHere: "Tus chats se guardan en este dispositivo.",
                travels: "Cuando responde un modelo de otro de tus dispositivos, tu pregunta viaja hasta él cifrada por tu red local, con las notas de la memoria y los pasajes de documentos elegidos para ella, y no se guarda allí.",
                sourceElsewhere: "El modelo de lenguaje {model} funciona en otro de tus dispositivos, que lo comparte con este. De dónde vienen sus archivos y cómo se comprobaron te lo dice AiGoodbye en ese otro dispositivo.",
                claims: [
                    DeviceClaim(says: "Funciona directamente en tu dispositivo, sin internet.",
                                whenOnAnotherDevice: "Funciona en otro de tus dispositivos: tu pregunta viaja hasta él cifrada por tu red local, no por internet."),
                    DeviceClaim(says: " que funciona aquí mismo, en tu dispositivo.", whenOnAnotherDevice: " que funciona en otro de tus dispositivos."),
                    DeviceClaim(says: ", que funciona directamente en tu dispositivo.", whenOnAnotherDevice: ", que funciona en otro de tus dispositivos."),
                    DeviceClaim(says: "un asistente de IA que funciona por completo en tu dispositivo.",
                                whenOnAnotherDevice: "un asistente de IA que funciona por completo en tus propios dispositivos."),
                    DeviceClaim(says: "El modelo de lenguaje funciona en tu dispositivo.", whenOnAnotherDevice: "El modelo de lenguaje funciona en otro de tus dispositivos."),
                    DeviceClaim(says: "funciono sin conexión en tu dispositivo y no tengo", whenOnAnotherDevice: "funciono en tus propios dispositivos y no tengo"),
                ]),
            .italian: DevicePhrases(
                storedHere: "Le tue chat sono salvate su questo dispositivo.",
                travels: "Quando risponde un modello su un altro dei tuoi dispositivi, la tua domanda ci arriva cifrata attraverso la tua rete locale, con le note della memoria e i passaggi dei documenti scelti per lei, e lì non viene salvata.",
                sourceElsewhere: "Il modello linguistico {model} funziona su un altro dei tuoi dispositivi, che lo condivide con questo. Da dove vengono i suoi file e come sono stati controllati te lo dice AiGoodbye su quell'altro dispositivo.",
                claims: [
                    DeviceClaim(says: "Funziona direttamente sul tuo dispositivo, senza internet.",
                                whenOnAnotherDevice: "Funziona su un altro dei tuoi dispositivi: la tua domanda ci arriva cifrata attraverso la tua rete locale, non via internet."),
                    DeviceClaim(says: " che funziona qui, direttamente sul tuo dispositivo.", whenOnAnotherDevice: " che funziona su un altro dei tuoi dispositivi."),
                    DeviceClaim(says: ", che funziona direttamente sul tuo dispositivo.", whenOnAnotherDevice: ", che funziona su un altro dei tuoi dispositivi."),
                    DeviceClaim(says: "un assistente IA che funziona interamente sul tuo dispositivo.",
                                whenOnAnotherDevice: "un assistente IA che funziona interamente sui tuoi dispositivi."),
                    DeviceClaim(says: "Il modello linguistico funziona sul tuo dispositivo.", whenOnAnotherDevice: "Il modello linguistico funziona su un altro dei tuoi dispositivi."),
                    DeviceClaim(says: "funziono offline sul tuo dispositivo e non ho", whenOnAnotherDevice: "funziono sui tuoi dispositivi e non ho"),
                ]),
            .portuguese: DevicePhrases(
                storedHere: "Seus chats ficam guardados neste dispositivo.",
                travels: "Quando um modelo em outro dispositivo seu responde, sua pergunta vai até ele criptografada pela sua rede local, com as notas da memória e os trechos de documentos escolhidos para ela, e não fica guardada lá.",
                sourceElsewhere: "O modelo de linguagem {model} roda em outro dispositivo seu, que o compartilha com este. De onde vêm os arquivos dele e como foram verificados, o AiGoodbye conta para você nesse outro dispositivo.",
                claims: [
                    DeviceClaim(says: "Ele roda direto no seu dispositivo, sem internet.",
                                whenOnAnotherDevice: "Ele roda em outro dispositivo seu: sua pergunta vai até ele criptografada pela sua rede local, não pela internet."),
                    DeviceClaim(says: " que roda aqui mesmo, no seu dispositivo.", whenOnAnotherDevice: " que roda em outro dispositivo seu."),
                    DeviceClaim(says: ", que roda direto no seu dispositivo.", whenOnAnotherDevice: ", que roda em outro dispositivo seu."),
                    DeviceClaim(says: "um assistente de IA que roda inteiramente no seu dispositivo.",
                                whenOnAnotherDevice: "um assistente de IA que roda inteiramente nos seus próprios dispositivos."),
                    DeviceClaim(says: "O modelo de linguagem roda no seu dispositivo.", whenOnAnotherDevice: "O modelo de linguagem roda em outro dispositivo seu."),
                    DeviceClaim(says: "funciono offline no seu aparelho e não tenho", whenOnAnotherDevice: "funciono nos seus próprios dispositivos e não tenho"),
                ]),
            .russian: DevicePhrases(
                storedHere: "Твои чаты хранятся на этом устройстве.",
                travels: "Когда отвечает модель на другом твоём устройстве, вопрос передаётся туда в зашифрованном виде по твоей локальной сети, вместе с подобранными к нему заметками из памяти и фрагментами документов, и там не сохраняется.",
                sourceElsewhere: "Языковая модель {model} работает на другом твоём устройстве, которое делится ею с этим. Откуда взяты её файлы и как они проверены, расскажет AiGoodbye на том устройстве.",
                claims: [
                    DeviceClaim(says: "Она работает прямо на твоём устройстве, без интернета.",
                                whenOnAnotherDevice: "Она работает на другом твоём устройстве: вопрос передаётся туда в зашифрованном виде по твоей локальной сети, не через интернет."),
                    DeviceClaim(says: ", и работает она прямо здесь, на твоём устройстве.", whenOnAnotherDevice: ", и работает она на другом твоём устройстве."),
                    DeviceClaim(says: ", которая работает прямо на твоём устройстве.", whenOnAnotherDevice: ", которая работает на другом твоём устройстве."),
                    DeviceClaim(says: "ИИ-ассистент, который работает полностью на твоём устройстве.",
                                whenOnAnotherDevice: "ИИ-ассистент, который работает полностью на твоих собственных устройствах."),
                    DeviceClaim(says: "Языковая модель работает на твоём устройстве.", whenOnAnotherDevice: "Языковая модель работает на другом твоём устройстве."),
                    DeviceClaim(says: "я работаю офлайн на твоём устройстве и не связан", whenOnAnotherDevice: "я работаю на твоих собственных устройствах и не связан"),
                ]),
            .ukrainian: DevicePhrases(
                storedHere: "Твої чати зберігаються на цьому пристрої.",
                travels: "Коли відповідає модель на іншому твоєму пристрої, запитання передається туди зашифрованим через твою локальну мережу, разом із дібраними до нього нотатками з пам'яті та фрагментами документів, і там не зберігається.",
                sourceElsewhere: "Мовна модель {model} працює на іншому твоєму пристрої, який ділиться нею з цим. Звідки взято її файли і як їх перевірено, розкаже AiGoodbye на тому пристрої.",
                claims: [
                    DeviceClaim(says: "Вона працює просто на твоєму пристрої, без інтернету.",
                                whenOnAnotherDevice: "Вона працює на іншому твоєму пристрої: запитання передається туди зашифрованим через твою локальну мережу, не через інтернет."),
                    DeviceClaim(says: ", і працює вона просто тут, на твоєму пристрої.", whenOnAnotherDevice: ", і працює вона на іншому твоєму пристрої."),
                    DeviceClaim(says: ", яка працює просто на твоєму пристрої.", whenOnAnotherDevice: ", яка працює на іншому твоєму пристрої."),
                    DeviceClaim(says: "ШІ-асистент, який працює повністю на твоєму пристрої.",
                                whenOnAnotherDevice: "ШІ-асистент, який працює повністю на твоїх власних пристроях."),
                    DeviceClaim(says: "Мовна модель працює на твоєму пристрої.", whenOnAnotherDevice: "Мовна модель працює на іншому твоєму пристрої."),
                    DeviceClaim(says: "я працюю офлайн на твоєму пристрої і не маю", whenOnAnotherDevice: "я працюю на твоїх власних пристроях і не маю"),
                ]),
            .greek: DevicePhrases(
                storedHere: "Οι συνομιλίες σου αποθηκεύονται σε αυτή τη συσκευή.",
                travels: "Όταν απαντά ένα μοντέλο σε μια άλλη δική σου συσκευή, η ερώτησή σου φτάνει εκεί κρυπτογραφημένη μέσω του τοπικού σου δικτύου, μαζί με τις σημειώσεις της μνήμης και τα αποσπάσματα εγγράφων που επιλέχθηκαν γι' αυτήν, και δεν αποθηκεύεται εκεί.",
                sourceElsewhere: "Το γλωσσικό μοντέλο {model} τρέχει σε μια άλλη δική σου συσκευή, που το μοιράζεται με αυτήν. Από πού προέρχονται τα αρχεία του και πώς ελέγχθηκαν μπορεί να σου το πει το AiGoodbye σε εκείνη τη συσκευή.",
                claims: [
                    DeviceClaim(says: "Τρέχει απευθείας στη συσκευή σου, χωρίς διαδίκτυο.",
                                whenOnAnotherDevice: "Τρέχει σε μια άλλη δική σου συσκευή: η ερώτησή σου φτάνει εκεί κρυπτογραφημένη μέσω του τοπικού σου δικτύου, όχι μέσω διαδικτύου."),
                    DeviceClaim(says: ", που τρέχει εδώ, απευθείας στη συσκευή σου.", whenOnAnotherDevice: ", που τρέχει σε μια άλλη δική σου συσκευή."),
                    DeviceClaim(says: ", που τρέχει απευθείας στη συσκευή σου.", whenOnAnotherDevice: ", που τρέχει σε μια άλλη δική σου συσκευή."),
                    DeviceClaim(says: "ένας βοηθός τεχνητής νοημοσύνης που τρέχει εξ ολοκλήρου στη συσκευή σου.",
                                whenOnAnotherDevice: "ένας βοηθός τεχνητής νοημοσύνης που τρέχει εξ ολοκλήρου στις δικές σου συσκευές."),
                    DeviceClaim(says: "Το γλωσσικό μοντέλο τρέχει στη συσκευή σου.", whenOnAnotherDevice: "Το γλωσσικό μοντέλο τρέχει σε μια άλλη δική σου συσκευή."),
                    DeviceClaim(says: "λειτουργώ εκτός σύνδεσης στη συσκευή σου και δεν έχω", whenOnAnotherDevice: "λειτουργώ στις δικές σου συσκευές και δεν έχω"),
                ]),
            .japanese: DevicePhrases(
                storedHere: "チャットはこのデバイスに保存されます。",
                travels: "あなたの別のデバイスのモデルが答えるときは、質問が、そのために選ばれた記憶のメモや書類の該当箇所と一緒に、暗号化されてローカルネットワーク経由でそのデバイスへ送られ、そこには保存されません。",
                sourceElsewhere: "言語モデル {model} は、あなたの別のデバイス上で動いていて、そのデバイスがこのデバイスと共有しています。ファイルの入手元や確認方法は、そのデバイスの AiGoodbye でお答えできます。",
                claims: [
                    DeviceClaim(says: "インターネットなしで、このデバイス上で直接動いています。",
                                whenOnAnotherDevice: "あなたの別のデバイス上で動いています。質問は暗号化され、インターネットではなくローカルネットワークを通ってそこへ送られます。"),
                    DeviceClaim(says: "このデバイス上で直接動いています。", whenOnAnotherDevice: "あなたの別のデバイス上で動いています。"),
                    DeviceClaim(says: "このデバイス上で直接動く言語モデル", whenOnAnotherDevice: "あなたの別のデバイス上で動く言語モデル"),
                    DeviceClaim(says: "デバイス上で動く AI アシスタントです。", whenOnAnotherDevice: "あなた自身のデバイスで動く AI アシスタントです。"),
                    DeviceClaim(says: "言語モデルはデバイス上で動きます。", whenOnAnotherDevice: "言語モデルはあなたの別のデバイス上で動きます。"),
                    DeviceClaim(says: "私はあなたのデバイス上でオフラインで動いていて、", whenOnAnotherDevice: "私はあなた自身のデバイスで動いていて、"),
                ]),
            .korean: DevicePhrases(
                storedHere: "채팅은 이 기기에 저장됩니다.",
                travels: "당신의 다른 기기에 있는 모델이 답할 때는 질문이 그에 맞게 고른 기억 메모와 문서의 해당 부분과 함께 암호화되어 로컬 네트워크로 그 기기에 전달되며, 그곳에는 저장되지 않습니다.",
                sourceElsewhere: "지금 쓰는 언어 모델은 {model}입니다. 이 모델은 당신의 다른 기기에서 실행되며, 그 기기가 이 기기와 공유하고 있습니다. 파일의 출처와 확인 방법은 그 기기의 AiGoodbye에서 알려 드립니다.",
                claims: [
                    DeviceClaim(says: "인터넷 없이 이 기기에서 직접 실행됩니다.",
                                whenOnAnotherDevice: "당신의 다른 기기에서 실행됩니다. 질문은 인터넷이 아니라 로컬 네트워크를 통해 암호화되어 그 기기로 전달됩니다."),
                    DeviceClaim(says: "바로 이 기기에서 직접 실행됩니다.", whenOnAnotherDevice: "당신의 다른 기기에서 실행됩니다."),
                    DeviceClaim(says: "이 기기에서 직접 실행되는 언어 모델", whenOnAnotherDevice: "당신의 다른 기기에서 실행되는 언어 모델"),
                    DeviceClaim(says: "기기에서 실행되는 AI 어시스턴트입니다.", whenOnAnotherDevice: "당신 자신의 기기들에서 실행되는 AI 어시스턴트입니다."),
                    DeviceClaim(says: "언어 모델은 기기에서 실행됩니다.", whenOnAnotherDevice: "언어 모델은 당신의 다른 기기에서 실행됩니다."),
                    DeviceClaim(says: "저는 기기에서 오프라인으로 실행되며", whenOnAnotherDevice: "저는 당신 자신의 기기들에서 실행되며"),
                ]),
            .mandarin: DevicePhrases(
                storedHere: "你的聊天保存在这台设备上。",
                travels: "当你另一台设备上的模型回答时，你的问题会连同为它挑选的记忆备注和文稿段落一起，加密后经你的本地网络发送到那台设备，并且不会保存在那里。",
                sourceElsewhere: "语言模型 {model} 在你的另一台设备上运行，由那台设备共享给这台设备。它的文件来自哪里、如何校验，可以在那台设备上的 AiGoodbye 里询问。",
                claims: [
                    DeviceClaim(says: "它直接在你的设备上运行，不需要联网。",
                                whenOnAnotherDevice: "它在你的另一台设备上运行：你的问题会加密后经你的本地网络发送过去，不经过互联网。"),
                    DeviceClaim(says: "就在你的设备上直接运行。", whenOnAnotherDevice: "在你的另一台设备上运行。"),
                    DeviceClaim(says: "直接在你设备上运行的语言模型", whenOnAnotherDevice: "在你另一台设备上运行的语言模型"),
                    DeviceClaim(says: "一个完全在你的设备上运行的 AI 助手。", whenOnAnotherDevice: "一个完全在你自己的设备上运行的 AI 助手。"),
                    DeviceClaim(says: "语言模型在你的设备上运行。", whenOnAnotherDevice: "语言模型在你的另一台设备上运行。"),
                    DeviceClaim(says: "我在你的设备上离线运行，", whenOnAnotherDevice: "我在你自己的设备上运行，"),
                ]),
            .traditionalChinese: DevicePhrases(
                storedHere: "你的聊天儲存在這部裝置上。",
                travels: "由你另一部裝置上的模型回答時，你的問題會連同為它挑選的記憶備註和文件段落，透過你的區域網路加密傳送到那部裝置，而且不會儲存在那裡。",
                sourceElsewhere: "語言模型 {model} 在你的另一部裝置上執行，由那部裝置共用給這部裝置。它的檔案從哪裡來、如何檢查，可以問那部裝置上的 AiGoodbye。",
                claims: [
                    DeviceClaim(says: "它直接在你的裝置上執行，不需要網路。",
                                whenOnAnotherDevice: "它在你的另一部裝置上執行：你的問題會透過你的區域網路加密傳送過去，不經過網際網路。"),
                    DeviceClaim(says: "就在你的裝置上直接執行。", whenOnAnotherDevice: "在你的另一部裝置上執行。"),
                    DeviceClaim(says: "直接在你裝置上執行的語言模型", whenOnAnotherDevice: "在你另一部裝置上執行的語言模型"),
                    DeviceClaim(says: "一個完全在你的裝置上執行的 AI 助理。", whenOnAnotherDevice: "一個完全在你自己的裝置上執行的 AI 助理。"),
                    DeviceClaim(says: "語言模型在你的裝置上執行。", whenOnAnotherDevice: "語言模型在你的另一部裝置上執行。"),
                    DeviceClaim(says: "我在你的裝置上離線執行，", whenOnAnotherDevice: "我在你自己的裝置上執行，"),
                ]),
            .cantonese: DevicePhrases(
                storedHere: "你嘅對話儲存喺呢部機度。",
                travels: "當你另一部裝置上面嘅模型回答嘅時候，你嘅問題會連同為佢揀嘅記憶備註同文件段落，加密咗經你嘅本機網絡傳去嗰部裝置，而且唔會儲存喺嗰度。",
                sourceElsewhere: "語言模型 {model} 喺你另一部裝置上面運行，由嗰部裝置共享畀呢部。佢啲檔案由邊度嚟、點樣核對，可以喺嗰部裝置嘅 AiGoodbye 度問。",
                claims: [
                    DeviceClaim(says: "佢直接喺你部機上面運行，唔使上網。",
                                whenOnAnotherDevice: "佢喺你另一部裝置上面運行：你嘅問題會加密咗，經你嘅本機網絡傳過去，唔經互聯網。"),
                    DeviceClaim(says: "就喺你部機上面直接運行。", whenOnAnotherDevice: "喺你另一部裝置上面運行。"),
                    DeviceClaim(says: "直接喺你部機運行嘅語言模型", whenOnAnotherDevice: "喺你另一部裝置運行嘅語言模型"),
                    DeviceClaim(says: "一個完全喺你部機上面運行嘅 AI 助手。", whenOnAnotherDevice: "一個完全喺你自己嘅裝置上面運行嘅 AI 助手。"),
                    DeviceClaim(says: "語言模型喺你部機上面運行。", whenOnAnotherDevice: "語言模型喺你另一部裝置上面運行。"),
                    DeviceClaim(says: "我喺你部機度離線運行，", whenOnAnotherDevice: "我喺你自己嘅裝置上面運行，"),
                ]),
        ]
    }
}
