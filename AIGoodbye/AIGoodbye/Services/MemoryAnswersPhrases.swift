//
//  MemoryAnswersPhrases.swift
//  AIGoodbye
//
//  The sentences of the answers the app gives about its memory
//  (`MemoryAnswers`), in every app language. "Memory" and "Settings" are
//  the words the app's screens use in that language.
//

import Foundation

nonisolated extension MemoryAnswers {

    struct Phrases: Sendable {
        /// {fact}
        let saved: String
        /// {project} {fact}
        let savedToProject: String
        /// {old} {fact}
        let replaced: String
        /// {fact}
        let alreadyKnown: String
        let nothingToSave: String
        let memoryOff: String
        /// "Remember that ..." said in a private chat.
        let privateChat: String
        let whereToFind: String
        /// {fact}
        let forgotOne: String
        /// {count}; the facts follow as a list.
        let forgotMany: String
        /// {count}
        let forgotAll: String
        /// {count}
        let forgetAllQuestion: String
        /// {query}
        let nothingFound: String
        let listGlobal: String
        /// {project}
        let listProject: String
        let listEmpty: String
        let pinned: String
        /// {count}
        let andMore: String
        let fromApp: String

        /// The phrases of `language`; with Automatic, of the language the
        /// app itself is shown in.
        static func `for`(_ language: AppLanguage) -> Phrases {
            MemoryAnswers.phrases[language]
                ?? MemoryAnswers.phrases[TurnContext.uiLanguage(language)]
                ?? MemoryAnswers.phrases[.english]!
        }
    }

    static let phrases: [AppLanguage: Phrases] = [
        .english: Phrases(
            saved: "Saved to memory: “{fact}”.",
            savedToProject: "Saved to the memory of the project “{project}”: “{fact}”.",
            replaced: "Updated in memory: “{old}” is now “{fact}”.",
            alreadyKnown: "That is already in memory: “{fact}”.",
            nothingToSave: "There was nothing to save. Write what to remember after “Remember that”.",
            memoryOff: "Memory is switched off, so this was not saved. You can turn it on in Settings under Memory.",
            privateChat: "This is a private chat, so nothing from it is saved to memory. Tap “Keep this chat” first, or say it in an ordinary chat.",
            whereToFind: "You can see, change and delete what is remembered in Settings under Memory.",
            forgotOne: "Forgotten: “{fact}”.",
            forgotMany: "Forgotten ({count}):",
            forgotAll: "Memory is empty now. {count} entries were deleted.",
            forgetAllQuestion: "Delete everything in memory, {count} entries in all? This cannot be undone.",
            nothingFound: "Nothing in memory matches “{query}”.",
            listGlobal: "This is what is remembered about you:",
            listProject: "For the project “{project}”:",
            listEmpty: "Nothing is saved in memory yet. Write “Remember that ...” and it will be.",
            pinned: "(pinned)",
            andMore: "and {count} more",
            fromApp: "This list comes straight from the app's memory, not from the language model."),
        .german: Phrases(
            saved: "Im Gedächtnis gespeichert: „{fact}“.",
            savedToProject: "Im Gedächtnis des Projekts „{project}“ gespeichert: „{fact}“.",
            replaced: "Im Gedächtnis aktualisiert: Aus „{old}“ wurde „{fact}“.",
            alreadyKnown: "Das steht schon im Gedächtnis: „{fact}“.",
            nothingToSave: "Es gab nichts zu speichern. Schreib nach „Merke dir, dass“, was gemerkt werden soll.",
            memoryOff: "Das Gedächtnis ist ausgeschaltet, deshalb wurde nichts gespeichert. Du kannst es in den Einstellungen unter „Gedächtnis“ einschalten.",
            privateChat: "Das ist ein privater Chat, deshalb wird nichts daraus im Gedächtnis gespeichert. Tippe zuerst auf „Diesen Chat behalten“ oder sag es in einem normalen Chat.",
            whereToFind: "Was gemerkt ist, kannst du in den Einstellungen unter „Gedächtnis“ ansehen, ändern und löschen.",
            forgotOne: "Vergessen: „{fact}“.",
            forgotMany: "Vergessen ({count}):",
            forgotAll: "Das Gedächtnis ist jetzt leer. {count} Einträge wurden gelöscht.",
            forgetAllQuestion: "Wirklich alles im Gedächtnis löschen, insgesamt {count} Einträge? Das lässt sich nicht rückgängig machen.",
            nothingFound: "Im Gedächtnis steht nichts, das zu „{query}“ passt.",
            listGlobal: "Das ist über dich gemerkt:",
            listProject: "Für das Projekt „{project}“:",
            listEmpty: "Im Gedächtnis ist noch nichts gespeichert. Schreib „Merke dir, dass ...“, dann wird es gemerkt.",
            pinned: "(angeheftet)",
            andMore: "und {count} weitere",
            fromApp: "Diese Liste kommt direkt aus dem Gedächtnis der App, nicht vom Sprachmodell."),
        .french: Phrases(
            saved: "Enregistré dans la mémoire : « {fact} ».",
            savedToProject: "Enregistré dans la mémoire du projet « {project} » : « {fact} ».",
            replaced: "Mémoire mise à jour : « {old} » devient « {fact} ».",
            alreadyKnown: "C'est déjà dans la mémoire : « {fact} ».",
            nothingToSave: "Il n'y avait rien à enregistrer. Écris ce qu'il faut retenir après « Retiens que ».",
            memoryOff: "La mémoire est désactivée, donc rien n'a été enregistré. Tu peux l'activer dans Réglages, sous Mémoire.",
            privateChat: "C'est une conversation privée, donc rien n'en est enregistré dans la mémoire. Touche d'abord « Garder cette conversation », ou dis-le dans une conversation ordinaire.",
            whereToFind: "Tu peux voir, modifier et supprimer ce qui est retenu dans Réglages, sous Mémoire.",
            forgotOne: "Oublié : « {fact} ».",
            forgotMany: "Oublié ({count}) :",
            forgotAll: "La mémoire est maintenant vide. {count} entrées ont été supprimées.",
            forgetAllQuestion: "Supprimer tout le contenu de la mémoire, soit {count} entrées ? Cette action est irréversible.",
            nothingFound: "Rien dans la mémoire ne correspond à « {query} ».",
            listGlobal: "Voici ce qui est retenu à ton sujet :",
            listProject: "Pour le projet « {project} » :",
            listEmpty: "Rien n'est encore enregistré dans la mémoire. Écris « Retiens que ... » pour y ajouter quelque chose.",
            pinned: "(épinglé)",
            andMore: "et {count} de plus",
            fromApp: "Cette liste vient directement de la mémoire de l'app, pas du modèle de langage."),
        .spanish: Phrases(
            saved: "Guardado en la memoria: «{fact}».",
            savedToProject: "Guardado en la memoria del proyecto «{project}»: «{fact}».",
            replaced: "Memoria actualizada: «{old}» ahora es «{fact}».",
            alreadyKnown: "Eso ya está en la memoria: «{fact}».",
            nothingToSave: "No había nada que guardar. Escribe lo que hay que recordar después de «Recuerda que».",
            memoryOff: "La memoria está desactivada, así que no se ha guardado nada. Puedes activarla en Ajustes, en Memoria.",
            privateChat: "Este es un chat privado, así que nada de él se guarda en la memoria. Toca primero «Conservar este chat» o dilo en un chat normal.",
            whereToFind: "Puedes ver, cambiar y borrar lo que se recuerda en Ajustes, en Memoria.",
            forgotOne: "Olvidado: «{fact}».",
            forgotMany: "Olvidado ({count}):",
            forgotAll: "La memoria está vacía ahora. Se han borrado {count} entradas.",
            forgetAllQuestion: "¿Borrar todo lo que hay en la memoria, {count} entradas en total? No se puede deshacer.",
            nothingFound: "No hay nada en la memoria que coincida con «{query}».",
            listGlobal: "Esto es lo que se recuerda sobre ti:",
            listProject: "Para el proyecto «{project}»:",
            listEmpty: "Todavía no hay nada guardado en la memoria. Escribe «Recuerda que ...» y se guardará.",
            pinned: "(fijado)",
            andMore: "y {count} más",
            fromApp: "Esta lista sale directamente de la memoria de la app, no del modelo de lenguaje."),
        .italian: Phrases(
            saved: "Salvato nella memoria: «{fact}».",
            savedToProject: "Salvato nella memoria del progetto «{project}»: «{fact}».",
            replaced: "Memoria aggiornata: «{old}» ora è «{fact}».",
            alreadyKnown: "È già nella memoria: «{fact}».",
            nothingToSave: "Non c'era niente da salvare. Scrivi cosa ricordare dopo «Ricorda che».",
            memoryOff: "La memoria è disattivata, quindi non è stato salvato nulla. Puoi attivarla in Impostazioni, alla voce Memoria.",
            privateChat: "Questa è una chat privata, quindi nulla viene salvato nella memoria. Tocca prima «Conserva questa chat» oppure dillo in una chat normale.",
            whereToFind: "Puoi vedere, modificare ed eliminare ciò che è ricordato in Impostazioni, alla voce Memoria.",
            forgotOne: "Dimenticato: «{fact}».",
            forgotMany: "Dimenticato ({count}):",
            forgotAll: "Ora la memoria è vuota. Sono state eliminate {count} voci.",
            forgetAllQuestion: "Eliminare tutto ciò che è nella memoria, {count} voci in tutto? L'operazione non si può annullare.",
            nothingFound: "Nella memoria non c'è nulla che corrisponda a «{query}».",
            listGlobal: "Ecco cosa è ricordato su di te:",
            listProject: "Per il progetto «{project}»:",
            listEmpty: "Nella memoria non è ancora salvato nulla. Scrivi «Ricorda che ...» e verrà salvato.",
            pinned: "(fissato)",
            andMore: "e altri {count}",
            fromApp: "Questo elenco viene direttamente dalla memoria dell'app, non dal modello linguistico."),
        .portuguese: Phrases(
            saved: "Salvo na memória: “{fact}”.",
            savedToProject: "Salvo na memória do projeto “{project}”: “{fact}”.",
            replaced: "Memória atualizada: “{old}” agora é “{fact}”.",
            alreadyKnown: "Isso já está na memória: “{fact}”.",
            nothingToSave: "Não havia nada para salvar. Escreva o que deve ser lembrado depois de “Lembre-se de que”.",
            memoryOff: "A memória está desativada, então nada foi salvo. Você pode ativá-la em Ajustes, em Memória.",
            privateChat: "Esta é uma conversa privada, então nada dela é salvo na memória. Toque primeiro em “Manter esta conversa” ou diga isso em uma conversa comum.",
            whereToFind: "Você pode ver, alterar e apagar o que é lembrado em Ajustes, em Memória.",
            forgotOne: "Esquecido: “{fact}”.",
            forgotMany: "Esquecido ({count}):",
            forgotAll: "A memória está vazia agora. {count} itens foram apagados.",
            forgetAllQuestion: "Apagar tudo o que está na memória, {count} itens no total? Isso não pode ser desfeito.",
            nothingFound: "Nada na memória corresponde a “{query}”.",
            listGlobal: "Isto é o que é lembrado sobre você:",
            listProject: "Para o projeto “{project}”:",
            listEmpty: "Ainda não há nada salvo na memória. Escreva “Lembre-se de que ...” e será salvo.",
            pinned: "(fixado)",
            andMore: "e mais {count}",
            fromApp: "Esta lista vem diretamente da memória do app, não do modelo de linguagem."),
        .russian: Phrases(
            saved: "Сохранено в память: «{fact}».",
            savedToProject: "Сохранено в память проекта «{project}»: «{fact}».",
            replaced: "Память обновлена: вместо «{old}» теперь «{fact}».",
            alreadyKnown: "Это уже есть в памяти: «{fact}».",
            nothingToSave: "Сохранять было нечего. Напиши после «Запомни, что», что нужно запомнить.",
            memoryOff: "Память выключена, поэтому ничего не сохранено. Включить её можно в Настройках, в разделе «Память».",
            privateChat: "Это приватный чат, поэтому из него ничего не сохраняется в память. Сначала нужно нажать «Сохранить этот чат» или сказать это в обычном чате.",
            whereToFind: "Посмотреть, изменить и удалить то, что запомнено, можно в Настройках, в разделе «Память».",
            forgotOne: "Забыто: «{fact}».",
            forgotMany: "Забыто ({count}):",
            forgotAll: "Память теперь пуста. Удалено записей: {count}.",
            forgetAllQuestion: "Удалить всё из памяти, записей: {count}? Отменить это нельзя.",
            nothingFound: "В памяти нет ничего, что подходит к «{query}».",
            listGlobal: "Вот что запомнено о тебе:",
            listProject: "Для проекта «{project}»:",
            listEmpty: "В памяти пока ничего не сохранено. Напиши «Запомни, что ...», и это будет сохранено.",
            pinned: "(закреплено)",
            andMore: "и ещё {count}",
            fromApp: "Этот список взят прямо из памяти приложения, а не от языковой модели."),
        .ukrainian: Phrases(
            saved: "Збережено в пам'ять: «{fact}».",
            savedToProject: "Збережено в пам'ять проєкту «{project}»: «{fact}».",
            replaced: "Пам'ять оновлено: замість «{old}» тепер «{fact}».",
            alreadyKnown: "Це вже є в пам'яті: «{fact}».",
            nothingToSave: "Зберігати було нічого. Напиши після «Запам'ятай, що», що треба запам'ятати.",
            memoryOff: "Пам'ять вимкнено, тому нічого не збережено. Увімкнути її можна в Налаштуваннях, у розділі «Пам'ять».",
            privateChat: "Це приватний чат, тому з нього нічого не зберігається в пам'ять. Спочатку треба натиснути «Зберегти цей чат» або сказати це у звичайному чаті.",
            whereToFind: "Переглянути, змінити й видалити те, що запам'ятано, можна в Налаштуваннях, у розділі «Пам'ять».",
            forgotOne: "Забуто: «{fact}».",
            forgotMany: "Забуто ({count}):",
            forgotAll: "Пам'ять тепер порожня. Видалено записів: {count}.",
            forgetAllQuestion: "Видалити все з пам'яті, записів: {count}? Скасувати це не можна.",
            nothingFound: "У пам'яті немає нічого, що відповідає «{query}».",
            listGlobal: "Ось що запам'ятано про тебе:",
            listProject: "Для проєкту «{project}»:",
            listEmpty: "У пам'яті ще нічого не збережено. Напиши «Запам'ятай, що ...», і це буде збережено.",
            pinned: "(закріплено)",
            andMore: "і ще {count}",
            fromApp: "Цей список узято прямо з пам'яті застосунку, а не від мовної моделі."),
        .greek: Phrases(
            saved: "Αποθηκεύτηκε στη μνήμη: «{fact}».",
            savedToProject: "Αποθηκεύτηκε στη μνήμη του έργου «{project}»: «{fact}».",
            replaced: "Η μνήμη ενημερώθηκε: το «{old}» έγινε «{fact}».",
            alreadyKnown: "Αυτό υπάρχει ήδη στη μνήμη: «{fact}».",
            nothingToSave: "Δεν υπήρχε κάτι για αποθήκευση. Γράψε μετά το «Θυμήσου ότι» αυτό που θέλεις να αποθηκευτεί.",
            memoryOff: "Η μνήμη είναι απενεργοποιημένη, οπότε δεν αποθηκεύτηκε τίποτα. Μπορείς να την ενεργοποιήσεις στις Ρυθμίσεις, στη Μνήμη.",
            privateChat: "Αυτή είναι ιδιωτική συνομιλία, οπότε τίποτα από αυτήν δεν αποθηκεύεται στη μνήμη. Πάτησε πρώτα «Διατήρηση συνομιλίας» ή πες το σε μια κανονική συνομιλία.",
            whereToFind: "Μπορείς να δεις, να αλλάξεις και να διαγράψεις όσα έχουν αποθηκευτεί στις Ρυθμίσεις, στη Μνήμη.",
            forgotOne: "Ξεχάστηκε: «{fact}».",
            forgotMany: "Ξεχάστηκαν ({count}):",
            forgotAll: "Η μνήμη είναι πλέον άδεια. Διαγράφηκαν {count} καταχωρίσεις.",
            forgetAllQuestion: "Να διαγραφούν όλα από τη μνήμη, {count} καταχωρίσεις συνολικά; Αυτό δεν αναιρείται.",
            nothingFound: "Τίποτα στη μνήμη δεν ταιριάζει με «{query}».",
            listGlobal: "Αυτά είναι αποθηκευμένα για σένα:",
            listProject: "Για το έργο «{project}»:",
            listEmpty: "Δεν έχει αποθηκευτεί ακόμη τίποτα στη μνήμη. Γράψε «Θυμήσου ότι ...» και θα αποθηκευτεί.",
            pinned: "(καρφιτσωμένο)",
            andMore: "και {count} ακόμη",
            fromApp: "Αυτή η λίστα προέρχεται απευθείας από τη μνήμη της εφαρμογής, όχι από το γλωσσικό μοντέλο."),
        .japanese: Phrases(
            saved: "記憶に保存しました：「{fact}」",
            savedToProject: "プロジェクト「{project}」の記憶に保存しました：「{fact}」",
            replaced: "記憶を更新しました：「{old}」を「{fact}」に変更しました。",
            alreadyKnown: "すでに記憶にあります：「{fact}」",
            nothingToSave: "保存する内容がありませんでした。覚えてほしいことを書いてから「を覚えておいて」と続けてください。",
            memoryOff: "記憶がオフのため、保存されませんでした。「設定」の「記憶」でオンにできます。",
            privateChat: "これはプライベートチャットのため、内容は記憶に保存されません。先に「このチャットを残す」をタップするか、通常のチャットで伝えてください。",
            whereToFind: "覚えている内容は「設定」の「記憶」で確認、変更、削除できます。",
            forgotOne: "忘れました：「{fact}」",
            forgotMany: "忘れました（{count}件）：",
            forgotAll: "記憶は空になりました。{count}件を削除しました。",
            forgetAllQuestion: "記憶の内容をすべて（{count}件）削除しますか？この操作は取り消せません。",
            nothingFound: "記憶の中に「{query}」に当てはまるものはありません。",
            listGlobal: "あなたについて覚えていること：",
            listProject: "プロジェクト「{project}」について：",
            listEmpty: "記憶にはまだ何も保存されていません。「...を覚えておいて」と書くと保存されます。",
            pinned: "（固定）",
            andMore: "ほか{count}件",
            fromApp: "この一覧は言語モデルではなく、アプリの記憶から直接表示しています。"),
        .korean: Phrases(
            saved: "기억에 저장했습니다: “{fact}”",
            savedToProject: "프로젝트 “{project}”의 기억에 저장했습니다: “{fact}”",
            replaced: "기억을 업데이트했습니다: “{old}” 대신 이제 “{fact}”입니다.",
            alreadyKnown: "이미 기억에 있습니다: “{fact}”",
            nothingToSave: "저장할 내용이 없었습니다. 기억할 내용을 쓴 뒤 “기억해 줘”라고 덧붙여 주세요.",
            memoryOff: "기억이 꺼져 있어서 저장되지 않았습니다. 설정의 기억에서 켤 수 있습니다.",
            privateChat: "비공개 채팅이라서 이 채팅의 내용은 기억에 저장되지 않습니다. 먼저 ‘이 채팅 보관’을 누르거나 일반 채팅에서 말해 주세요.",
            whereToFind: "기억된 내용은 설정의 기억에서 보고, 바꾸고, 삭제할 수 있습니다.",
            forgotOne: "잊었습니다: “{fact}”",
            forgotMany: "잊었습니다({count}개):",
            forgotAll: "이제 기억이 비어 있습니다. {count}개를 삭제했습니다.",
            forgetAllQuestion: "기억에 있는 내용 전부({count}개)를 삭제할까요? 되돌릴 수 없습니다.",
            nothingFound: "기억에 “{query}”에 해당하는 내용이 없습니다.",
            listGlobal: "사용자에 대해 기억하고 있는 내용:",
            listProject: "프로젝트 “{project}”에 대해:",
            listEmpty: "아직 기억에 저장된 내용이 없습니다. “...를 기억해 줘”라고 쓰면 저장됩니다.",
            pinned: "(고정됨)",
            andMore: "외 {count}개",
            fromApp: "이 목록은 언어 모델이 아니라 앱의 기억에서 바로 가져온 것입니다."),
        .mandarin: Phrases(
            saved: "已存入记忆：“{fact}”。",
            savedToProject: "已存入项目“{project}”的记忆：“{fact}”。",
            replaced: "记忆已更新：“{old}”已改为“{fact}”。",
            alreadyKnown: "记忆里已经有这一条：“{fact}”。",
            nothingToSave: "没有可保存的内容。请在“记住”后面写上要记住的事。",
            memoryOff: "记忆已关闭，所以没有保存。你可以在“设置”的“记忆”中打开。",
            privateChat: "这是私密聊天，所以其中的内容不会保存到记忆。请先轻点“保留这个聊天”，或者在普通聊天中再说一次。",
            whereToFind: "你可以在“设置”的“记忆”中查看、修改和删除已记住的内容。",
            forgotOne: "已忘记：“{fact}”。",
            forgotMany: "已忘记（{count} 条）：",
            forgotAll: "记忆现在是空的。已删除 {count} 条。",
            forgetAllQuestion: "要删除记忆中的全部内容（共 {count} 条）吗？此操作无法撤销。",
            nothingFound: "记忆中没有与“{query}”相符的内容。",
            listGlobal: "关于你，记住了这些：",
            listProject: "关于项目“{project}”：",
            listEmpty: "记忆中还没有保存任何内容。写“记住……”就会保存。",
            pinned: "（已置顶）",
            andMore: "另有 {count} 条",
            fromApp: "这份列表直接来自应用的记忆，不是语言模型生成的。"),
        .traditionalChinese: Phrases(
            saved: "已存入記憶：「{fact}」。",
            savedToProject: "已存入專案「{project}」的記憶：「{fact}」。",
            replaced: "記憶已更新：「{old}」已改為「{fact}」。",
            alreadyKnown: "記憶裡已經有這一則：「{fact}」。",
            nothingToSave: "沒有可以儲存的內容。請在「記住」後面寫上要記住的事。",
            memoryOff: "記憶已關閉，所以沒有儲存。你可以在「設定」的「記憶」中開啟。",
            privateChat: "這是私密聊天，所以其中的內容不會存入記憶。請先選擇「保留這個聊天」，或在一般聊天中再說一次。",
            whereToFind: "你可以在「設定」的「記憶」中查看、更改和刪除已記住的內容。",
            forgotOne: "已忘記：「{fact}」。",
            forgotMany: "已忘記（{count} 則）：",
            forgotAll: "記憶現在是空的。已刪除 {count} 則。",
            forgetAllQuestion: "要刪除記憶中的所有內容（共 {count} 則）嗎？此動作無法還原。",
            nothingFound: "記憶中沒有與「{query}」相符的內容。",
            listGlobal: "關於你，目前記住了這些：",
            listProject: "關於專案「{project}」：",
            listEmpty: "記憶中還沒有儲存任何內容。寫「記住……」就會儲存。",
            pinned: "（已釘選）",
            andMore: "另有 {count} 則",
            fromApp: "這份列表直接來自 App 的記憶，不是語言模型產生的。"),
        .cantonese: Phrases(
            saved: "已存入記憶：「{fact}」。",
            savedToProject: "已存入項目「{project}」嘅記憶：「{fact}」。",
            replaced: "記憶已更新：「{old}」已改為「{fact}」。",
            alreadyKnown: "記憶入面已經有呢條：「{fact}」。",
            nothingToSave: "冇嘢可以儲存。請喺「記住」後面寫低要記住嘅嘢。",
            memoryOff: "記憶已關閉，所以冇儲存到。你可以喺「設定」嘅「記憶」度開返。",
            privateChat: "呢個係私密聊天，所以入面嘅內容唔會儲存到記憶。請先撳「保留呢個聊天」，或者喺普通聊天度再講一次。",
            whereToFind: "你可以喺「設定」嘅「記憶」度睇、改同刪除已記住嘅內容。",
            forgotOne: "已忘記：「{fact}」。",
            forgotMany: "已忘記（{count} 條）：",
            forgotAll: "記憶而家係空嘅。已刪除 {count} 條。",
            forgetAllQuestion: "要刪除記憶入面嘅全部內容（一共 {count} 條）嗎？呢個操作冇得還原。",
            nothingFound: "記憶入面冇同「{query}」相符嘅內容。",
            listGlobal: "關於你，記住咗呢啲：",
            listProject: "關於項目「{project}」：",
            listEmpty: "記憶入面仲未儲存任何內容。寫「記住……」就會儲存。",
            pinned: "（已置頂）",
            andMore: "另外仲有 {count} 條",
            fromApp: "呢份清單直接嚟自應用程式嘅記憶，唔係語言模型生成嘅。"),
    ]
}
