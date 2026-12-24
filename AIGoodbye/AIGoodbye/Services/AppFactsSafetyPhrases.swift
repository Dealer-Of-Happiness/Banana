//
//  AppFactsSafetyPhrases.swift
//  AIGoodbye
//
//  The wording of the app's answers about the model's origin, its files
//  and what it can reach, in the app's languages. `{model}` is the model
//  with its maker, `{repo}` its Hugging Face repository.
//

import Foundation

extension AppFacts {

    nonisolated struct SafetyPhrases {
        let sourcePinned: String
        let sourceCustom: String
        let sourceApple: String
        let verification: String
        let verificationCustom: String
        let verificationApple: String
        let mismatch: String
        let installed: String
        let access: String
        /// Instead of the first sentence of `access` (a no), for a question
        /// that asks which data it can reach.
        let accessOpenLead: String
        let byApp: String

        static func `for`(_ language: AppLanguage) -> SafetyPhrases {
            all[language] ?? all[.english]!
        }

        static let all: [AppLanguage: SafetyPhrases] = [
            .english: .init(
                sourcePinned: "The language model {model} is an open model. AiGoodbye downloads it once from Hugging Face, from the repository “{repo}”, and exactly the version that was tested before the app was released. Only if Hugging Face can't be reached, for example in China, do the same files come from ModelScope. After that the model runs on your device without the internet.",
                sourceCustom: "You added the language model {model} yourself. AiGoodbye downloads it from Hugging Face, from the repository “{repo}”, as it is there at the time. After that it runs on your device without the internet.",
                sourceApple: "Apple Intelligence is part of iOS and comes from Apple with the system. AiGoodbye doesn't download anything for it.",
                verification: "The app checks this, not the language model. For every file of every model AiGoodbye offers, the app contains a SHA-256 fingerprint of the tested version. After the download, the app calculates the fingerprint of each file and compares it with that value, whether the file came from Hugging Face or from ModelScope. Only a file whose fingerprint matches exactly is used.",
                verificationCustom: "You added the model that is selected right now yourself. There is no stored fingerprint for it; here the app only checks that every file arrived complete.",
                verificationApple: "Apple Intelligence is selected right now. It is part of iOS; Apple downloads and checks those files, not AiGoodbye.",
                mismatch: "A SHA-256 fingerprint is a check value calculated from every single byte of a file. Even the smallest change gives a completely different value. If the fingerprint calculated for a model file differs from the value stored in the app, the file is not exactly the tested one, for example because it is damaged, incomplete or altered. The app then deletes it at once and does not use it. It tries the other source (Hugging Face or ModelScope); if the file doesn't match there either, it stops the download and says that a file didn't match the original.",
                installed: "Yes. Since version 3.6.8 the app checks models that were installed before once in the background, with the same fingerprints. If a file differs, it is deleted. The model then counts as not installed, and the next download fetches exactly that file again and checks it. Everything downloaded since then is checked by the app during the download.",
                access: "No. The language model only calculates: it receives text, and a picture if needed, and returns text. It sees only what the app gives it for each answer: your message, the history of this chat, photos or documents you attach yourself, and the entries in Memory. It has no tools: it can't open files, run anything or connect to the internet. Only the app itself goes online, and only to download models; you can see every connection under Settings > Privacy Center. Passwords and other apps' data are protected by iOS from every app anyway.",
                accessOpenLead: "Not to any of them on its own.",
                byApp: "This answer comes from the app itself, not from the language model."),
            .german: .init(
                sourcePinned: "Das Sprachmodell {model} ist ein offenes Modell. AiGoodbye lädt es einmalig von Hugging Face herunter, aus dem Repository „{repo}“, und zwar genau die Version, die vor der Veröffentlichung der App getestet wurde. Nur wenn Hugging Face nicht erreichbar ist, etwa in China, kommen dieselben Dateien von ModelScope. Danach läuft das Modell ohne Internet auf deinem Gerät.",
                sourceCustom: "Das Sprachmodell {model} hast du selbst hinzugefügt. AiGoodbye lädt es von Hugging Face herunter, aus dem Repository „{repo}“, so wie es dort gerade liegt. Danach läuft es ohne Internet auf deinem Gerät.",
                sourceApple: "Apple Intelligence ist Teil von iOS und kommt von Apple mit dem System. AiGoodbye lädt dafür nichts herunter.",
                verification: "Das prüft die App, nicht das Sprachmodell. Für jede Datei jedes Modells, das AiGoodbye anbietet, ist in der App ein SHA-256-Fingerabdruck der getesteten Version hinterlegt. Nach dem Herunterladen berechnet die App den Fingerabdruck jeder Datei und vergleicht ihn mit diesem Wert, egal ob die Datei von Hugging Face oder von ModelScope kommt. Nur eine Datei, deren Fingerabdruck genau übereinstimmt, wird verwendet.",
                verificationCustom: "Das Modell, das gerade ausgewählt ist, hast du selbst hinzugefügt. Dafür ist kein Fingerabdruck hinterlegt; die App prüft hier nur, ob jede Datei vollständig angekommen ist.",
                verificationApple: "Gerade ist Apple Intelligence ausgewählt. Das gehört zu iOS; diese Dateien lädt und prüft Apple, nicht AiGoodbye.",
                mismatch: "Ein SHA-256-Fingerabdruck ist ein Prüfwert, der aus jedem einzelnen Byte einer Datei berechnet wird. Schon die kleinste Änderung ergibt einen völlig anderen Wert. Weicht der berechnete Fingerabdruck einer Modelldatei von dem Wert ab, der in der App hinterlegt ist, ist die Datei nicht genau die getestete, zum Beispiel weil sie beschädigt, unvollständig oder verändert ist. Die App löscht sie dann sofort und verwendet sie nicht. Sie versucht es bei der anderen Quelle (Hugging Face oder ModelScope); stimmt die Datei auch dort nicht, bricht sie den Download ab und meldet, dass eine Datei nicht mit dem Original übereinstimmte.",
                installed: "Ja. Seit Version 3.6.8 prüft die App Modelle, die schon vorher installiert waren, einmal im Hintergrund mit denselben Fingerabdrücken. Weicht eine Datei ab, wird sie gelöscht. Das Modell gilt dann als nicht installiert, und beim nächsten Download wird genau diese Datei neu geladen und wieder geprüft. Alles, was seitdem heruntergeladen wird, prüft die App gleich beim Download.",
                access: "Nein. Das Sprachmodell rechnet nur: Es bekommt Text, bei Bedarf ein Bild, und gibt Text zurück. Es sieht nur, was die App ihm für die jeweilige Antwort mitgibt: deine Nachricht, den Verlauf dieses Chats, Fotos oder Dokumente, die du selbst anhängst, und die Einträge im Gedächtnis. Es hat keine Werkzeuge: Es kann keine Dateien öffnen, nichts ausführen und keine Internetverbindung aufbauen. Ins Internet geht nur die App selbst, und nur, um Modelle herunterzuladen; jede Verbindung kannst du unter Einstellungen > Datenschutz-Center nachsehen. Passwörter und die Daten anderer Apps schützt iOS ohnehin vor jeder App.",
                accessOpenLead: "Auf keine davon, jedenfalls nicht von sich aus.",
                byApp: "Diese Antwort gibt dir die App selbst, nicht das Sprachmodell."),
            .french: .init(
                sourcePinned: "Le modèle de langage {model} est un modèle ouvert. AiGoodbye le télécharge une seule fois depuis Hugging Face, depuis le dépôt « {repo} », et précisément dans la version testée avant la sortie de l'app. Ce n'est que si Hugging Face est inaccessible, par exemple en Chine, que les mêmes fichiers viennent de ModelScope. Ensuite, le modèle fonctionne sur ton appareil sans Internet.",
                sourceCustom: "Tu as ajouté toi-même le modèle de langage {model}. AiGoodbye le télécharge depuis Hugging Face, depuis le dépôt « {repo} », tel qu'il s'y trouve à ce moment-là. Ensuite, il fonctionne sur ton appareil sans Internet.",
                sourceApple: "Apple Intelligence fait partie d'iOS et est fourni par Apple avec le système. AiGoodbye ne télécharge rien pour cela.",
                verification: "C'est l'app qui vérifie, pas le modèle de langage. Pour chaque fichier de chaque modèle proposé par AiGoodbye, l'app contient une empreinte SHA-256 de la version testée. Après le téléchargement, l'app calcule l'empreinte de chaque fichier et la compare à cette valeur, que le fichier vienne de Hugging Face ou de ModelScope. Seul un fichier dont l'empreinte correspond exactement est utilisé.",
                verificationCustom: "Le modèle sélectionné en ce moment, tu l'as ajouté toi-même. Aucune empreinte n'est enregistrée pour lui ; ici, l'app vérifie seulement que chaque fichier est arrivé complet.",
                verificationApple: "Apple Intelligence est sélectionné en ce moment. Il fait partie d'iOS ; c'est Apple qui télécharge et vérifie ces fichiers, pas AiGoodbye.",
                mismatch: "Une empreinte SHA-256 est une valeur de contrôle calculée à partir de chaque octet d'un fichier. La moindre modification donne une valeur complètement différente. Si l'empreinte calculée pour un fichier de modèle diffère de la valeur enregistrée dans l'app, le fichier n'est pas exactement celui qui a été testé, par exemple parce qu'il est endommagé, incomplet ou modifié. L'app le supprime alors immédiatement et ne l'utilise pas. Elle essaie l'autre source (Hugging Face ou ModelScope) ; si le fichier ne correspond pas non plus, elle arrête le téléchargement et indique qu'un fichier ne correspondait pas à l'original.",
                installed: "Oui. Depuis la version 3.6.8, l'app vérifie une fois en arrière-plan les modèles qui étaient déjà installés, avec les mêmes empreintes. Si un fichier diffère, il est supprimé. Le modèle est alors considéré comme non installé, et le prochain téléchargement récupère exactement ce fichier et le vérifie. Tout ce qui est téléchargé depuis est vérifié par l'app pendant le téléchargement.",
                access: "Non. Le modèle de langage ne fait que calculer : il reçoit du texte, et une image si besoin, et renvoie du texte. Il ne voit que ce que l'app lui transmet pour chaque réponse : ton message, l'historique de cette conversation, les photos ou documents que tu joins toi-même et les entrées de la Mémoire. Il n'a aucun outil : il ne peut ni ouvrir de fichiers, ni rien exécuter, ni se connecter à Internet. Seule l'app elle-même va en ligne, et uniquement pour télécharger des modèles ; tu peux voir chaque connexion dans Réglages > Centre de confidentialité. De toute façon, iOS protège les mots de passe et les données des autres apps contre toute app.",
                accessOpenLead: "À aucune, du moins pas de lui-même.",
                byApp: "Cette réponse vient de l'app elle-même, pas du modèle de langage."),
            .spanish: .init(
                sourcePinned: "El modelo de lenguaje {model} es un modelo abierto. AiGoodbye lo descarga una sola vez de Hugging Face, del repositorio «{repo}», y justo en la versión que se probó antes de publicar la app. Solo si no se puede acceder a Hugging Face, por ejemplo en China, los mismos archivos vienen de ModelScope. Después, el modelo funciona en tu dispositivo sin internet.",
                sourceCustom: "El modelo de lenguaje {model} lo añadiste tú. AiGoodbye lo descarga de Hugging Face, del repositorio «{repo}», tal como está allí en ese momento. Después funciona en tu dispositivo sin internet.",
                sourceApple: "Apple Intelligence forma parte de iOS y viene de Apple con el sistema. AiGoodbye no descarga nada para ello.",
                verification: "Lo comprueba la app, no el modelo de lenguaje. Para cada archivo de cada modelo que ofrece AiGoodbye, la app guarda una huella SHA-256 de la versión probada. Tras la descarga, la app calcula la huella de cada archivo y la compara con ese valor, venga el archivo de Hugging Face o de ModelScope. Solo se usa un archivo cuya huella coincide exactamente.",
                verificationCustom: "El modelo seleccionado ahora lo añadiste tú. Para él no hay ninguna huella guardada; aquí la app solo comprueba que cada archivo haya llegado completo.",
                verificationApple: "Ahora está seleccionado Apple Intelligence. Forma parte de iOS; esos archivos los descarga y comprueba Apple, no AiGoodbye.",
                mismatch: "Una huella SHA-256 es un valor de control calculado a partir de cada byte de un archivo. El más mínimo cambio da un valor completamente distinto. Si la huella calculada de un archivo del modelo no coincide con el valor guardado en la app, el archivo no es exactamente el probado, por ejemplo porque está dañado, incompleto o modificado. La app lo borra al instante y no lo usa. Prueba con la otra fuente (Hugging Face o ModelScope); si el archivo tampoco coincide allí, detiene la descarga e indica que un archivo no coincidía con el original.",
                installed: "Sí. Desde la versión 3.6.8, la app comprueba una vez en segundo plano los modelos que ya estaban instalados, con las mismas huellas. Si un archivo no coincide, se borra. El modelo pasa a figurar como no instalado, y la próxima descarga vuelve a bajar justo ese archivo y lo comprueba. Todo lo que se descarga desde entonces la app lo comprueba durante la descarga.",
                access: "No. El modelo de lenguaje solo calcula: recibe texto, y una imagen si hace falta, y devuelve texto. Solo ve lo que la app le pasa para cada respuesta: tu mensaje, el historial de este chat, las fotos o documentos que tú adjuntas y las entradas de la Memoria. No tiene herramientas: no puede abrir archivos, ejecutar nada ni conectarse a internet. Solo la propia app se conecta, y únicamente para descargar modelos; puedes ver cada conexión en Ajustes > Centro de privacidad. Además, iOS protege las contraseñas y los datos de otras apps frente a cualquier app.",
                accessOpenLead: "A ninguno, al menos no por sí mismo.",
                byApp: "Esta respuesta la da la propia app, no el modelo de lenguaje."),
            .italian: .init(
                sourcePinned: "Il modello linguistico {model} è un modello aperto. AiGoodbye lo scarica una sola volta da Hugging Face, dal repository «{repo}», e proprio nella versione testata prima della pubblicazione dell'app. Solo se Hugging Face non è raggiungibile, per esempio in Cina, gli stessi file arrivano da ModelScope. Dopo, il modello funziona sul tuo dispositivo senza internet.",
                sourceCustom: "Il modello linguistico {model} l'hai aggiunto tu. AiGoodbye lo scarica da Hugging Face, dal repository «{repo}», così com'è lì in quel momento. Dopo funziona sul tuo dispositivo senza internet.",
                sourceApple: "Apple Intelligence fa parte di iOS e arriva da Apple con il sistema. AiGoodbye non scarica nulla per questo.",
                verification: "Lo controlla l'app, non il modello linguistico. Per ogni file di ogni modello offerto da AiGoodbye, l'app contiene un'impronta SHA-256 della versione testata. Dopo il download, l'app calcola l'impronta di ogni file e la confronta con quel valore, che il file venga da Hugging Face o da ModelScope. Viene usato solo un file la cui impronta corrisponde esattamente.",
                verificationCustom: "Il modello selezionato ora l'hai aggiunto tu. Per questo non c'è un'impronta salvata; qui l'app controlla solo che ogni file sia arrivato completo.",
                verificationApple: "Ora è selezionato Apple Intelligence. Fa parte di iOS; quei file li scarica e controlla Apple, non AiGoodbye.",
                mismatch: "Un'impronta SHA-256 è un valore di controllo calcolato da ogni singolo byte di un file. Anche la minima modifica dà un valore completamente diverso. Se l'impronta calcolata per un file del modello non corrisponde al valore salvato nell'app, il file non è esattamente quello testato, per esempio perché è danneggiato, incompleto o modificato. L'app lo elimina subito e non lo usa. Prova l'altra fonte (Hugging Face o ModelScope); se il file non corrisponde nemmeno lì, interrompe il download e segnala che un file non corrispondeva all'originale.",
                installed: "Sì. Dalla versione 3.6.8, l'app controlla una volta in background i modelli già installati, con le stesse impronte. Se un file non corrisponde, viene eliminato. Il modello risulta allora non installato, e il download successivo riscarica proprio quel file e lo controlla. Tutto ciò che viene scaricato da allora l'app lo controlla durante il download.",
                access: "No. Il modello linguistico fa solo calcoli: riceve testo, e un'immagine se serve, e restituisce testo. Vede solo ciò che l'app gli passa per ogni risposta: il tuo messaggio, la cronologia di questa chat, le foto o i documenti che alleghi tu e le voci della Memoria. Non ha strumenti: non può aprire file, eseguire nulla né collegarsi a internet. Va online solo l'app stessa, e solo per scaricare modelli; puoi vedere ogni connessione in Impostazioni > Centro privacy. In ogni caso, iOS protegge le password e i dati delle altre app da qualsiasi app.",
                accessOpenLead: "A nessuno, almeno non da solo.",
                byApp: "Questa risposta viene dall'app stessa, non dal modello linguistico."),
            .portuguese: .init(
                sourcePinned: "O modelo de linguagem {model} é um modelo aberto. O AiGoodbye o baixa uma única vez do Hugging Face, do repositório “{repo}”, e exatamente na versão que foi testada antes do lançamento do app. Só se o Hugging Face não estiver acessível, por exemplo na China, os mesmos arquivos vêm do ModelScope. Depois disso, o modelo roda no seu dispositivo sem internet.",
                sourceCustom: "Você mesmo adicionou o modelo de linguagem {model}. O AiGoodbye o baixa do Hugging Face, do repositório “{repo}”, do jeito que ele está lá no momento. Depois disso, ele roda no seu dispositivo sem internet.",
                sourceApple: "O Apple Intelligence faz parte do iOS e vem da Apple com o sistema. O AiGoodbye não baixa nada para ele.",
                verification: "Quem verifica é o app, não o modelo de linguagem. Para cada arquivo de cada modelo que o AiGoodbye oferece, o app guarda uma impressão digital SHA-256 da versão testada. Depois do download, o app calcula a impressão digital de cada arquivo e a compara com esse valor, venha o arquivo do Hugging Face ou do ModelScope. Só é usado um arquivo cuja impressão digital confere exatamente.",
                verificationCustom: "O modelo selecionado agora foi você que adicionou. Para ele não há impressão digital guardada; aqui o app só verifica se cada arquivo chegou completo.",
                verificationApple: "Agora o Apple Intelligence está selecionado. Ele faz parte do iOS; quem baixa e verifica esses arquivos é a Apple, não o AiGoodbye.",
                mismatch: "Uma impressão digital SHA-256 é um valor de verificação calculado a partir de cada byte de um arquivo. A menor alteração gera um valor completamente diferente. Se a impressão digital calculada de um arquivo do modelo não confere com o valor guardado no app, o arquivo não é exatamente o testado, por exemplo porque está danificado, incompleto ou alterado. O app o apaga na hora e não o usa. Ele tenta a outra fonte (Hugging Face ou ModelScope); se o arquivo também não conferir lá, interrompe o download e avisa que um arquivo não conferia com o original.",
                installed: "Sim. Desde a versão 3.6.8, o app verifica uma vez em segundo plano os modelos que já estavam instalados, com as mesmas impressões digitais. Se um arquivo não confere, ele é apagado. O modelo passa a constar como não instalado, e o próximo download baixa exatamente esse arquivo de novo e o verifica. Tudo o que é baixado desde então o app verifica durante o download.",
                access: "Não. O modelo de linguagem só faz cálculos: recebe texto, e uma imagem se for preciso, e devolve texto. Ele só vê o que o app passa para cada resposta: sua mensagem, o histórico deste chat, fotos ou documentos que você mesmo anexa e as entradas da Memória. Ele não tem ferramentas: não consegue abrir arquivos, executar nada nem se conectar à internet. Só o próprio app acessa a internet, e só para baixar modelos; você pode ver cada conexão em Ajustes > Central de privacidade. Além disso, o iOS protege senhas e dados de outros apps contra qualquer app.",
                accessOpenLead: "A nenhum, pelo menos não por conta própria.",
                byApp: "Esta resposta vem do próprio app, não do modelo de linguagem."),
            .russian: .init(
                sourcePinned: "Языковая модель {model} открытая: её веса опубликованы. AiGoodbye один раз скачивает её с Hugging Face, из репозитория «{repo}», причём именно ту версию, которую проверили перед выпуском приложения. Только если Hugging Face недоступен, например в Китае, те же файлы приходят с ModelScope. После этого модель работает на твоём устройстве без интернета.",
                sourceCustom: "Языковую модель {model} ты добавил сам. AiGoodbye скачивает её с Hugging Face, из репозитория «{repo}», в том виде, в каком она там лежит на тот момент. После этого она работает на твоём устройстве без интернета.",
                sourceApple: "Apple Intelligence входит в iOS и поставляется Apple вместе с системой. AiGoodbye ничего для неё не скачивает.",
                verification: "Это проверяет приложение, а не языковая модель. Для каждого файла каждой модели, которую предлагает AiGoodbye, в приложении хранится отпечаток SHA-256 проверенной версии. После загрузки приложение вычисляет отпечаток каждого файла и сравнивает его с этим значением, неважно, пришёл файл с Hugging Face или с ModelScope. Используется только файл, отпечаток которого совпадает в точности.",
                verificationCustom: "Модель, выбранную сейчас, ты добавил сам. Для неё отпечаток не хранится; здесь приложение проверяет только, что каждый файл пришёл целиком.",
                verificationApple: "Сейчас выбран Apple Intelligence. Он входит в iOS; эти файлы скачивает и проверяет Apple, а не AiGoodbye.",
                mismatch: "Отпечаток SHA-256 это контрольное значение, вычисленное по каждому байту файла. Малейшее изменение даёт совсем другое значение. Если вычисленный отпечаток файла модели не совпадает со значением, хранящимся в приложении, файл не в точности тот, что проверяли, например потому, что он повреждён, неполон или изменён. Тогда приложение сразу удаляет его и не использует. Оно пробует другой источник (Hugging Face или ModelScope); если файл не совпадает и там, загрузка прерывается, и приложение сообщает, что файл не совпал с оригиналом.",
                installed: "Да. Начиная с версии 3.6.8 приложение один раз в фоне проверяет модели, установленные раньше, по тем же отпечаткам. Если файл не совпадает, он удаляется. Тогда модель считается неустановленной, и при следующей загрузке именно этот файл скачивается заново и проверяется. Всё, что скачивается с тех пор, приложение проверяет прямо при загрузке.",
                access: "Нет. Языковая модель только вычисляет: она получает текст, при необходимости изображение, и возвращает текст. Она видит только то, что приложение передаёт ей для ответа: твоё сообщение, историю этого чата, фото или документы, которые ты прикрепляешь сам, и записи в разделе «Память». У неё нет инструментов: она не может открывать файлы, что-либо запускать или подключаться к интернету. В интернет выходит только само приложение, и только чтобы скачивать модели; каждое подключение видно в разделе Настройки > Центр конфиденциальности. Пароли и данные других приложений iOS и так защищает от любого приложения.",
                accessOpenLead: "Ни к каким, по крайней мере сам по себе.",
                byApp: "Этот ответ даёт само приложение, а не языковая модель."),
            .ukrainian: .init(
                sourcePinned: "Мовна модель {model} відкрита: її ваги опубліковано. AiGoodbye один раз завантажує її з Hugging Face, з репозиторію «{repo}», причому саме ту версію, яку перевірили перед випуском застосунку. Лише якщо Hugging Face недоступний, наприклад у Китаї, ті самі файли надходять із ModelScope. Після цього модель працює на твоєму пристрої без інтернету.",
                sourceCustom: "Мовну модель {model} ти додав сам. AiGoodbye завантажує її з Hugging Face, з репозиторію «{repo}», у тому вигляді, в якому вона там є на той момент. Після цього вона працює на твоєму пристрої без інтернету.",
                sourceApple: "Apple Intelligence входить до iOS і надходить від Apple разом із системою. AiGoodbye нічого для неї не завантажує.",
                verification: "Це перевіряє застосунок, а не мовна модель. Для кожного файлу кожної моделі, яку пропонує AiGoodbye, у застосунку зберігається відбиток SHA-256 перевіреної версії. Після завантаження застосунок обчислює відбиток кожного файлу й порівнює його з цим значенням, байдуже, чи прийшов файл із Hugging Face, чи з ModelScope. Використовується лише файл, відбиток якого збігається точно.",
                verificationCustom: "Модель, вибрану зараз, ти додав сам. Для неї відбиток не зберігається; тут застосунок перевіряє лише, що кожен файл надійшов повністю.",
                verificationApple: "Зараз вибрано Apple Intelligence. Він входить до iOS; ці файли завантажує й перевіряє Apple, а не AiGoodbye.",
                mismatch: "Відбиток SHA-256 це контрольне значення, обчислене з кожного байта файлу. Найменша зміна дає зовсім інше значення. Якщо обчислений відбиток файлу моделі не збігається зі значенням, що зберігається в застосунку, файл не точно той, який перевіряли, наприклад тому, що він пошкоджений, неповний або змінений. Тоді застосунок одразу видаляє його й не використовує. Він пробує інше джерело (Hugging Face або ModelScope); якщо файл не збігається й там, завантаження переривається, і застосунок повідомляє, що файл не збігся з оригіналом.",
                installed: "Так. Починаючи з версії 3.6.8 застосунок один раз у фоні перевіряє моделі, встановлені раніше, за тими самими відбитками. Якщо файл не збігається, його видаляють. Тоді модель вважається невстановленою, і під час наступного завантаження саме цей файл завантажується знову й перевіряється. Усе, що завантажується відтоді, застосунок перевіряє одразу під час завантаження.",
                access: "Ні. Мовна модель лише обчислює: вона отримує текст, за потреби зображення, і повертає текст. Вона бачить лише те, що застосунок передає їй для відповіді: твоє повідомлення, історію цього чату, фото чи документи, які ти прикріплюєш сам, і записи в розділі «Пам'ять». У неї немає інструментів: вона не може відкривати файли, щось запускати чи підключатися до інтернету. В інтернет виходить лише сам застосунок, і лише щоб завантажувати моделі; кожне з'єднання видно в розділі Налаштування > Центр конфіденційності. Паролі та дані інших застосунків iOS і так захищає від будь-якого застосунку.",
                accessOpenLead: "До жодних, принаймні сам по собі.",
                byApp: "Цю відповідь дає сам застосунок, а не мовна модель."),
            .greek: .init(
                sourcePinned: "Το γλωσσικό μοντέλο {model} είναι ανοιχτό μοντέλο. Το AiGoodbye το κατεβάζει μία φορά από το Hugging Face, από το αποθετήριο «{repo}», και μάλιστα ακριβώς την έκδοση που δοκιμάστηκε πριν από την κυκλοφορία της εφαρμογής. Μόνο αν το Hugging Face δεν είναι προσβάσιμο, για παράδειγμα στην Κίνα, τα ίδια αρχεία έρχονται από το ModelScope. Μετά το μοντέλο τρέχει στη συσκευή σου χωρίς διαδίκτυο.",
                sourceCustom: "Το γλωσσικό μοντέλο {model} το πρόσθεσες εσύ. Το AiGoodbye το κατεβάζει από το Hugging Face, από το αποθετήριο «{repo}», όπως βρίσκεται εκεί εκείνη τη στιγμή. Μετά τρέχει στη συσκευή σου χωρίς διαδίκτυο.",
                sourceApple: "Το Apple Intelligence είναι μέρος του iOS και έρχεται από την Apple μαζί με το σύστημα. Το AiGoodbye δεν κατεβάζει τίποτα γι' αυτό.",
                verification: "Τον έλεγχο τον κάνει η εφαρμογή, όχι το γλωσσικό μοντέλο. Για κάθε αρχείο κάθε μοντέλου που προσφέρει το AiGoodbye, η εφαρμογή περιέχει ένα αποτύπωμα SHA-256 της δοκιμασμένης έκδοσης. Μετά τη λήψη, η εφαρμογή υπολογίζει το αποτύπωμα κάθε αρχείου και το συγκρίνει με αυτή την τιμή, είτε το αρχείο ήρθε από το Hugging Face είτε από το ModelScope. Χρησιμοποιείται μόνο αρχείο του οποίου το αποτύπωμα ταιριάζει ακριβώς.",
                verificationCustom: "Το μοντέλο που είναι επιλεγμένο τώρα το πρόσθεσες εσύ. Γι' αυτό δεν υπάρχει αποθηκευμένο αποτύπωμα· εδώ η εφαρμογή ελέγχει μόνο ότι κάθε αρχείο έφτασε ολόκληρο.",
                verificationApple: "Τώρα είναι επιλεγμένο το Apple Intelligence. Είναι μέρος του iOS· αυτά τα αρχεία τα κατεβάζει και τα ελέγχει η Apple, όχι το AiGoodbye.",
                mismatch: "Ένα αποτύπωμα SHA-256 είναι μια τιμή ελέγχου που υπολογίζεται από κάθε byte ενός αρχείου. Η παραμικρή αλλαγή δίνει εντελώς διαφορετική τιμή. Αν το αποτύπωμα που υπολογίστηκε για ένα αρχείο μοντέλου διαφέρει από την τιμή που είναι αποθηκευμένη στην εφαρμογή, το αρχείο δεν είναι ακριβώς το δοκιμασμένο, για παράδειγμα επειδή είναι κατεστραμμένο, ελλιπές ή αλλοιωμένο. Η εφαρμογή το διαγράφει αμέσως και δεν το χρησιμοποιεί. Δοκιμάζει την άλλη πηγή (Hugging Face ή ModelScope)· αν το αρχείο δεν ταιριάζει ούτε εκεί, σταματά τη λήψη και ενημερώνει ότι ένα αρχείο δεν ταίριαζε με το πρωτότυπο.",
                installed: "Ναι. Από την έκδοση 3.6.8 η εφαρμογή ελέγχει μία φορά στο παρασκήνιο τα μοντέλα που ήταν ήδη εγκατεστημένα, με τα ίδια αποτυπώματα. Αν ένα αρχείο διαφέρει, διαγράφεται. Το μοντέλο τότε θεωρείται μη εγκατεστημένο, και η επόμενη λήψη κατεβάζει ξανά ακριβώς αυτό το αρχείο και το ελέγχει. Ό,τι κατεβαίνει από τότε, η εφαρμογή το ελέγχει κατά τη λήψη.",
                access: "Όχι. Το γλωσσικό μοντέλο μόνο υπολογίζει: παίρνει κείμενο, και μια εικόνα αν χρειάζεται, και επιστρέφει κείμενο. Βλέπει μόνο ό,τι του δίνει η εφαρμογή για κάθε απάντηση: το μήνυμά σου, το ιστορικό αυτής της συνομιλίας, φωτογραφίες ή έγγραφα που επισυνάπτεις εσύ και τις καταχωρίσεις στη Μνήμη. Δεν έχει εργαλεία: δεν μπορεί να ανοίξει αρχεία, να εκτελέσει κάτι ή να συνδεθεί στο διαδίκτυο. Στο διαδίκτυο βγαίνει μόνο η ίδια η εφαρμογή, και μόνο για να κατεβάσει μοντέλα· κάθε σύνδεση τη βλέπεις στις Ρυθμίσεις > Κέντρο απορρήτου. Έτσι κι αλλιώς, το iOS προστατεύει τους κωδικούς και τα δεδομένα άλλων εφαρμογών από κάθε εφαρμογή.",
                accessOpenLead: "Σε κανένα, τουλάχιστον όχι από μόνο του.",
                byApp: "Αυτή την απάντηση τη δίνει η ίδια η εφαρμογή, όχι το γλωσσικό μοντέλο."),
            .japanese: .init(
                sourcePinned: "言語モデル {model} はオープンなモデルです。AiGoodbye はこれを Hugging Face のリポジトリ「{repo}」から一度だけダウンロードします。しかも、アプリの公開前にテストしたバージョンそのものです。Hugging Face に接続できない場合（たとえば中国）だけ、同じファイルを ModelScope から取得します。その後、モデルはインターネットなしで端末上で動作します。",
                sourceCustom: "言語モデル {model} はあなたが自分で追加したものです。AiGoodbye はこれを Hugging Face のリポジトリ「{repo}」から、その時点の状態のままダウンロードします。その後はインターネットなしで端末上で動作します。",
                sourceApple: "Apple Intelligence は iOS の一部で、システムとともに Apple から提供されます。AiGoodbye がそのために何かをダウンロードすることはありません。",
                verification: "確認するのはアプリで、言語モデルではありません。AiGoodbye が提供するすべてのモデルのすべてのファイルについて、テスト済みバージョンの SHA-256 フィンガープリントがアプリ内に保存されています。ダウンロード後、アプリは各ファイルのフィンガープリントを計算し、その値と照合します。ファイルが Hugging Face から来ても ModelScope から来ても同じです。フィンガープリントが完全に一致したファイルだけが使われます。",
                verificationCustom: "いま選ばれているモデルは、あなたが自分で追加したものです。このモデルにはフィンガープリントが保存されていないため、アプリは各ファイルが欠けずに届いたかどうかだけを確認します。",
                verificationApple: "いまは Apple Intelligence が選ばれています。これは iOS の一部で、そのファイルをダウンロードして確認するのは AiGoodbye ではなく Apple です。",
                mismatch: "SHA-256 フィンガープリントは、ファイルのすべてのバイトから計算される検査値です。ほんのわずかな変更でも、まったく違う値になります。モデルファイルについて計算したフィンガープリントがアプリ内に保存された値と一致しない場合、そのファイルはテスト済みのものと完全には同じではありません。たとえば、壊れている、欠けている、改変されているなどです。アプリはそのファイルをすぐに削除し、使いません。もう一方の取得元（Hugging Face または ModelScope）を試し、そこでも一致しなければダウンロードを中止して、ファイルがオリジナルと一致しなかったことを伝えます。",
                installed: "はい。バージョン 3.6.8 から、以前にインストールされたモデルも、同じフィンガープリントでバックグラウンドで一度確認します。一致しないファイルは削除されます。そのモデルは未インストール扱いになり、次のダウンロードでまさにそのファイルを取得し直して確認します。それ以降にダウンロードされるものは、ダウンロード時にアプリが確認します。",
                access: "いいえ。言語モデルは計算するだけです。テキスト（必要なら画像も）を受け取り、テキストを返します。見えるのは、アプリが回答のたびに渡すものだけです。つまり、あなたのメッセージ、このチャットの履歴、あなたが自分で添付した写真や書類、そして「記憶」の項目です。ツールは持っておらず、ファイルを開くことも、何かを実行することも、インターネットに接続することもできません。インターネットに接続するのはアプリ自身だけで、それもモデルのダウンロードのためだけです。すべての接続は 設定 > プライバシーセンター で確認できます。パスワードやほかのアプリのデータは、もともと iOS があらゆるアプリから守っています。",
                accessOpenLead: "それ自体では、どれにもアクセスできません。",
                byApp: "この回答は言語モデルではなく、アプリ自身によるものです。"),
            .korean: .init(
                sourcePinned: "언어 모델 {model}은(는) 공개 모델입니다. AiGoodbye는 이 모델을 Hugging Face의 저장소 “{repo}”에서 한 번만 내려받으며, 앱을 출시하기 전에 테스트한 바로 그 버전을 받습니다. Hugging Face에 연결할 수 없을 때(예: 중국)만 같은 파일을 ModelScope에서 받습니다. 그 후 모델은 인터넷 없이 기기에서 실행됩니다.",
                sourceCustom: "언어 모델 {model}은(는) 직접 추가하신 모델입니다. AiGoodbye는 이 모델을 Hugging Face의 저장소 “{repo}”에서 그 시점의 상태 그대로 내려받습니다. 그 후에는 인터넷 없이 기기에서 실행됩니다.",
                sourceApple: "Apple Intelligence는 iOS의 일부로, 시스템과 함께 Apple이 제공합니다. AiGoodbye는 이를 위해 아무것도 내려받지 않습니다.",
                verification: "확인은 언어 모델이 아니라 앱이 합니다. AiGoodbye가 제공하는 모든 모델의 모든 파일에 대해, 테스트한 버전의 SHA-256 지문이 앱 안에 저장되어 있습니다. 다운로드가 끝나면 앱은 각 파일의 지문을 계산해 이 값과 비교합니다. 파일이 Hugging Face에서 왔든 ModelScope에서 왔든 마찬가지입니다. 지문이 정확히 일치하는 파일만 사용됩니다.",
                verificationCustom: "지금 선택된 모델은 직접 추가하신 모델입니다. 이 모델에는 저장된 지문이 없어서, 앱은 각 파일이 빠짐없이 도착했는지만 확인합니다.",
                verificationApple: "지금은 Apple Intelligence가 선택되어 있습니다. 이는 iOS의 일부이며, 해당 파일을 내려받고 확인하는 것은 AiGoodbye가 아니라 Apple입니다.",
                mismatch: "SHA-256 지문은 파일의 모든 바이트로 계산한 검사값입니다. 아주 작은 변경만 있어도 완전히 다른 값이 나옵니다. 모델 파일에 대해 계산한 지문이 앱에 저장된 값과 다르면, 그 파일은 테스트한 파일과 정확히 같지 않은 것입니다. 예를 들어 손상되었거나, 불완전하거나, 변경된 경우입니다. 앱은 그 파일을 즉시 삭제하고 사용하지 않습니다. 다른 출처(Hugging Face 또는 ModelScope)를 시도하고, 거기서도 일치하지 않으면 다운로드를 중단하고 파일이 원본과 일치하지 않았다고 알려 줍니다.",
                installed: "네. 버전 3.6.8부터 앱은 이전에 설치된 모델도 같은 지문으로 백그라운드에서 한 번 확인합니다. 일치하지 않는 파일은 삭제됩니다. 그러면 해당 모델은 설치되지 않은 것으로 표시되고, 다음 다운로드 때 바로 그 파일을 다시 받아 확인합니다. 그 이후에 내려받는 모든 것은 다운로드할 때 앱이 확인합니다.",
                access: "아니요. 언어 모델은 계산만 합니다. 텍스트(필요하면 이미지도)를 받아 텍스트를 돌려줍니다. 모델이 보는 것은 앱이 답변마다 넘겨주는 것뿐입니다. 즉, 메시지, 이 채팅의 기록, 직접 첨부한 사진이나 문서, 그리고 ‘기억’에 있는 항목입니다. 모델에는 도구가 없어서 파일을 열거나, 무언가를 실행하거나, 인터넷에 연결할 수 없습니다. 인터넷에 연결하는 것은 앱 자신뿐이며, 그것도 모델을 내려받을 때만입니다. 모든 연결은 설정 > 개인정보 보호 센터에서 볼 수 있습니다. 비밀번호와 다른 앱의 데이터는 원래 iOS가 모든 앱으로부터 보호합니다.",
                accessOpenLead: "스스로는 어느 것에도 접근할 수 없습니다.",
                byApp: "이 답변은 언어 모델이 아니라 앱이 직접 드리는 것입니다."),
            .mandarin: .init(
                sourcePinned: "语言模型 {model} 是一个开放模型。AiGoodbye 只从 Hugging Face 的代码库“{repo}”下载一次，而且下载的正是应用发布前测试过的那个版本。只有在无法访问 Hugging Face 时（例如在中国），才会从 ModelScope 获取相同的文件。之后，模型在你的设备上离线运行。",
                sourceCustom: "语言模型 {model} 是你自己添加的。AiGoodbye 从 Hugging Face 的代码库“{repo}”按当时的样子下载它。之后它在你的设备上离线运行。",
                sourceApple: "Apple Intelligence 是 iOS 的一部分，由 Apple 随系统提供。AiGoodbye 不会为它下载任何东西。",
                verification: "检查由应用完成，而不是语言模型。对于 AiGoodbye 提供的每个模型的每个文件，应用里都保存着测试版本的 SHA-256 指纹。下载完成后，应用会计算每个文件的指纹并与这个值比对，无论文件来自 Hugging Face 还是 ModelScope。只有指纹完全一致的文件才会被使用。",
                verificationCustom: "当前选择的模型是你自己添加的。它没有保存的指纹，所以应用只检查每个文件是否完整下载。",
                verificationApple: "当前选择的是 Apple Intelligence。它是 iOS 的一部分，这些文件由 Apple 下载和检查，而不是 AiGoodbye。",
                mismatch: "SHA-256 指纹是根据文件每一个字节计算出的校验值。哪怕最微小的改动，也会得到完全不同的值。如果模型文件算出的指纹与应用中保存的值不一致，就说明这个文件和测试过的并不完全相同，例如它已损坏、不完整或被改动过。应用会立即删除它，不会使用。它会尝试另一个来源（Hugging Face 或 ModelScope）；如果那里的文件也不一致，就停止下载，并提示有文件与原始文件不一致。",
                installed: "是的。从 3.6.8 版开始，应用会在后台用同样的指纹把之前已安装的模型检查一次。不一致的文件会被删除。这个模型随后会显示为未安装，下次下载时会重新获取正是这个文件并进行检查。从那以后下载的所有内容，应用都会在下载时检查。",
                access: "不会。语言模型只负责计算：它接收文字（需要时还有图片），然后返回文字。它只能看到应用在每次回答时交给它的内容：你的消息、这个聊天的记录、你自己附加的照片或文档，以及“记忆”中的条目。它没有任何工具：不能打开文件，不能运行任何东西，也不能连接互联网。只有应用本身会联网，而且只用于下载模型；每一次连接都可以在 设置 > 隐私中心 里查看。此外，iOS 本来就会保护密码和其他应用的数据，不让任何应用访问。",
                accessOpenLead: "它自己无法访问任何一项。",
                byApp: "这个回答来自应用本身，而不是语言模型。"),
            .traditionalChinese: .init(
                sourcePinned: "語言模型 {model} 是開放模型。AiGoodbye 只會從 Hugging Face 的儲存庫「{repo}」下載一次，而且下載的正是 App 發佈前測試過的那個版本。只有在連不上 Hugging Face 時（例如在中國），才會從 ModelScope 取得相同的檔案。之後，模型就在你的裝置上離線執行。",
                sourceCustom: "語言模型 {model} 是你自己加入的。AiGoodbye 會從 Hugging Face 的儲存庫「{repo}」下載它當時的版本。之後它就在你的裝置上離線執行。",
                sourceApple: "Apple Intelligence 是 iOS 的一部分，由 Apple 隨系統提供。AiGoodbye 不會為它下載任何東西。",
                verification: "這項檢查是由 App 進行的，不是語言模型。對於 AiGoodbye 提供的每個模型的每個檔案，App 裡都存有測試版本的 SHA-256 指紋。下載完成後，App 會計算每個檔案的指紋並與這個值比對，不論檔案來自 Hugging Face 還是 ModelScope。只有指紋完全相符的檔案才會使用。",
                verificationCustom: "目前選取的模型是你自己加入的。它沒有預存的指紋，App 只會檢查每個檔案是否完整下載。",
                verificationApple: "目前選取的是 Apple Intelligence。它是 iOS 的一部分，那些檔案由 Apple 下載和檢查，不是 AiGoodbye。",
                mismatch: "SHA-256 指紋是根據檔案的每一個位元組計算出來的檢查值。即使是最細微的改動，也會得到完全不同的值。如果模型檔案算出的指紋與 App 裡存的值不同，就表示這個檔案和測試過的不完全一樣，例如損毀、不完整或遭到更改。App 會立刻刪除它，不會使用。接著 App 會改試另一個來源（Hugging Face 或 ModelScope）；如果那裡的檔案也不相符，就會停止下載，並告訴你有檔案與原始檔案不符。",
                installed: "會。從 3.6.8 版開始，App 會在背景用同樣的指紋，把先前已安裝的模型檢查一次。如果有檔案不相符，就會刪除。這個模型之後會視為尚未安裝，下次下載時會重新取得那個檔案並加以檢查。在那之後下載的所有內容，App 都會在下載時檢查。",
                access: "不會。語言模型只負責運算：它接收文字（需要時還有圖片），然後傳回文字。它只看得到 App 每次回答時交給它的內容：你的訊息、這個聊天的紀錄、你自己附加的照片或文件，以及「記憶」中的項目。它沒有任何工具：不能打開檔案、不能執行任何東西，也不能連上網際網路。只有 App 本身會連上網路，而且只用來下載模型；每一次連線都可以在「設定」>「隱私權中心」查看。另外，密碼和其他 App 的資料本來就受 iOS 保護，任何 App 都碰不到。",
                accessOpenLead: "它自己一樣都存取不了。",
                byApp: "這個回答來自 App 本身，而不是語言模型。"),
            .cantonese: .init(
                sourcePinned: "語言模型 {model} 係一個開放模型。AiGoodbye 只會由 Hugging Face 嘅存放庫「{repo}」下載一次，而且下載嘅正正係 App 推出之前測試過嗰個版本。只有喺連唔到 Hugging Face 嘅時候（例如喺中國），先會由 ModelScope 攞同一批檔案。之後模型就喺你部機度離線運行。",
                sourceCustom: "語言模型 {model} 係你自己加入嘅。AiGoodbye 會由 Hugging Face 嘅存放庫「{repo}」照當時嘅樣下載。之後佢就喺你部機度離線運行。",
                sourceApple: "Apple Intelligence 係 iOS 嘅一部分，由 Apple 跟系統一齊提供。AiGoodbye 唔會為佢下載任何嘢。",
                verification: "檢查嘅係 App，唔係語言模型。AiGoodbye 提供嘅每個模型嘅每個檔案，App 入面都儲存咗測試版本嘅 SHA-256 指紋。下載完之後，App 會計每個檔案嘅指紋，再同呢個值比對，無論檔案係嚟自 Hugging Face 定 ModelScope。只有指紋完全一致嘅檔案先會用。",
                verificationCustom: "而家揀咗嘅模型係你自己加入嘅。佢冇儲存指紋，所以 App 只會檢查每個檔案係咪完整下載。",
                verificationApple: "而家揀咗 Apple Intelligence。佢係 iOS 嘅一部分，呢啲檔案由 Apple 下載同檢查，唔係 AiGoodbye。",
                mismatch: "SHA-256 指紋係由檔案每一個位元組計出嚟嘅檢查值。就算最細微嘅改動，都會得出完全唔同嘅值。如果模型檔案計出嚟嘅指紋同 App 入面儲存嘅值唔一致，即係呢個檔案同測試過嗰個唔完全一樣，例如損壞咗、唔完整或者被改過。App 會即刻刪除佢，唔會用。佢會試另一個來源（Hugging Face 或者 ModelScope）；如果嗰度嘅檔案都唔一致，就會停止下載，並話你知有檔案同原本嘅唔一致。",
                installed: "係。由 3.6.8 版開始，App 會喺背景用同一批指紋，將之前已經安裝咗嘅模型檢查一次。唔一致嘅檔案會被刪除。之後呢個模型會顯示為未安裝，下次下載嘅時候會重新攞返正正呢個檔案再檢查。由嗰陣開始下載嘅所有嘢，App 都會喺下載時檢查。",
                access: "唔會。語言模型淨係負責計算：佢收文字（需要時仲有圖片），然後返回文字。佢只會見到 App 每次回答時交俾佢嘅內容：你嘅訊息、呢個對話嘅記錄、你自己附加嘅相片或者文件，同埋「記憶」入面嘅項目。佢冇任何工具：唔可以開檔案、唔可以運行任何嘢，亦唔可以連上網。只有 App 本身會上網，而且只係用嚟下載模型；每一次連線都可以喺 設定 > 私隱中心 睇到。另外，iOS 本身已經會保護密碼同其他 App 嘅資料，唔俾任何 App 存取。",
                accessOpenLead: "佢自己乜都存取唔到。",
                byApp: "呢個回答係 App 自己俾你嘅，唔係語言模型。"),
        ]
    }
}
