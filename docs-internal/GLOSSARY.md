# AiGoodbye glossary: the product's words in 13 languages

The app ships in English, German, French, Spanish, Italian, Brazilian
Portuguese, Russian, Ukrainian, Greek, Japanese, Korean, Simplified Chinese
(zh-Hans) and Cantonese in Traditional characters (zh-HK). This file fixes
the word each language uses for the things the app has a name for, and the
tone each language speaks in. New strings follow it; where an older string
differed, the catalog was changed to match (4.0).

The machine-readable copy is `tools/l10n_glossary.json`. `tools/l10n_check.py`
lists every translation whose English contains a term while the expected
word is missing (a warning, because inflected forms and rephrasings exist),
and fails on the hard rules in `tools/l10n_rules.json`.

## Hard rules (the check fails on these)

1. **The app is free.** No price, no "purchase", no "one-time" wording in
   any language. The one sentence that mentions purchases says there are
   none ("AiGoodbye is free. There are no subscriptions, no in-app purchases
   and no ads.").
2. **Folders are called projects.** A translation must not say Ordner,
   dossier, carpeta, cartella, pasta, папка, φάκελος, フォルダ, 폴더, 文件夹
   or 資料夾 unless the English is about a real folder in Files.
3. **No em dash and no en dash** in any language. Use a colon, a comma or
   two sentences; a range of numbers is written with a hyphen ("1-6 GB").
   French keeps its space before a colon ("Projet : %@").
4. **Format specifiers match the English**: the same "%@" and "%lld", and
   numbered ("%1$@ ... %2$@") as soon as the order changes.
5. **The right script**: no Simplified characters in zh-HK, no Traditional
   or Cantonese characters in zh-Hans, no Russian letters (ы э ъ ё) in
   Ukrainian and no Ukrainian letters (і ї є ґ) in Russian.

## Tone

How the interface addresses the user, decided by what the bulk of the
catalog did before 4.0:

| Language | Address | Example |
|---|---|---|
| German | informal, **du** | "Wähle ein Modell" |
| French | formal, **vous** | "Choisissez un modèle" |
| Spanish | informal, **tú** | "Elige un modelo" |
| Italian | informal, **tu** | "Scegli un modello" |
| Portuguese (Brazil) | **você** | "Escolha um modelo" |
| Russian | formal, **вы** | «Выберите модель» |
| Ukrainian | formal, **ви** | «Виберіть модель» |
| Greek | informal, **εσύ** | «Διάλεξε μοντέλο» |
| Japanese | polite です/ます, no pronoun | 「モデルを選んでください」 |
| Korean | polite 합니다/하세요 | "모델을 선택하세요" |
| Chinese (Simplified) | 你, neutral written style | “请选择模型” |
| Cantonese (zh-HK) | 你, written Cantonese (嘅, 喺, 唔, 冇, 咗), not formal written Chinese | 「請揀一個模型」 |

Two things are not the interface speaking and keep their own tone:

- **A placeholder in the composer is the interface speaking** ("Ask, and
  look it up online..." is «Спросите, и поищем в интернете...», "Posez
  votre question, avec recherche en ligne..."), not the user.
- **What the user says to the assistant** is informal in every language:
  the example instructions of a persona or a project ("Agis comme un
  relecteur attentif", «Ты помогаешь мне планировать ремонт кухни»), the
  App Shortcut phrases spoken to Siri ("Demande à AiGoodbye"; always an
  imperative, and each contains the app name token) and the memory
  commands ("Retiens que ...", «Запомни, что ...»).
- **What the assistant writes into a chat** (the phrase tables in
  `Services/*Phrases.swift`) addresses the user informally, also in Russian
  and Ukrainian («на твоём устройстве»): it is the assistant's voice in a
  conversation, not a label.

Names of system screens and actions are spelled as the system spells them in
that language, in that language's quotation marks: «Параметри» for the iOS
Settings app in Ukrainian and «Системні параметри» on the Mac (the app's own
screen is «Налаштування»), 「私隱與保安」 in zh-HK.

## Terms

| English | de | fr | es | it | pt-BR | ru | uk | el | ja | ko | zh-Hans | zh-HK |
|---|---|---|---|---|---|---|---|---|---|---|---|---|
| Project | Projekt | Projet | Proyecto | Progetto | Projeto | Проект | Проєкт | Έργο | プロジェクト | 프로젝트 | 项目 | 項目 |
| Projects | Projekte | Projets | Proyectos | Progetti | Projetos | Проекты | Проєкти | Έργα | プロジェクト | 프로젝트 | 项目 | 項目 |
| Chat | Chat | Conversation | Chat | Chat | Conversa | Чат | Чат | Συνομιλία | チャット | 채팅 | 聊天 | 聊天 |
| Private chat | Privater Chat | Conversation privée | Chat privado | Chat privata | Conversa privada | Приватный чат | Приватний чат | Ιδιωτική συνομιλία | プライベートチャット | 비공개 채팅 | 私密聊天 | 私密聊天 |
| Conversation (the old word for a chat) | Chats | Conversations | Chats | Chat | Conversas | Чаты | Чати | Συνομιλίες | チャット | 채팅 | 聊天 | 聊天 |
| Voice Conversation | Sprachunterhaltung | Conversation vocale | Conversación de voz | Conversazione vocale | Conversa por voz | Голосовая беседа | Голосова розмова | Φωνητική συνομιλία | 音声会話 | 음성 대화 | 语音对话 | 語音對話 |
| Memory (the feature) | Gedächtnis | Mémoire | Memoria | Memoria | Memória | Память | Пам'ять | Μνήμη | 記憶 | 기억 | 记忆 | 記憶 |
| a memory (one item the app used) | Erinnerung | souvenir | recuerdo | ricordo | memória | воспоминание | спогад | ανάμνηση | 記憶 | 기억 | 记忆 | 記憶 |
| memory (RAM of the device) | Speicher, Arbeitsspeicher | mémoire | memoria | memoria | memória | память | пам'ять | μνήμη | メモリ | 메모리 | 内存 | 記憶體 |
| Note (a remembered note, a project note) | Notiz | note | nota | nota | nota | заметка | нотатка | σημείωση | メモ | 메모 | 备注 | 備註 |
| Pinned (note) | Angepinnt | Épinglée | Fijada | Fissata | Fixada | Закреплено | Закріплено | Καρφιτσωμένη | ピン留め済み | 고정됨 | 已置顶 | 已置頂 |
| Instructions (of a project) | Anweisungen | Instructions | Instrucciones | Istruzioni | Instruções | Инструкции | Інструкції | Οδηγίες | 指示 | 지시문 | 指令 | 指示 |
| Files (of a project) | Dateien | Fichiers | Archivos | File | Arquivos | Файлы | Файли | Αρχεία | ファイル | 파일 | 文件 | 檔案 |
| Model | Modell | modèle | modelo | modello | modelo | модель | модель | μοντέλο | モデル | 모델 | 模型 | 模型 |
| Persona | Personas | Personnalités | Personalidades | Personalità | Personalidades | Роли | Ролі | Χαρακτήρες | ペルソナ | 페르소나 | 角色 | 角色 |
| Knowledge Library | Wissensbibliothek | Bibliothèque de connaissances | Biblioteca de conocimiento | Libreria di conoscenza | Biblioteca de conhecimento | База знаний | База знань | Βιβλιοθήκη γνώσης | ナレッジライブラリ | 지식 라이브러리 | 知识库 | 知識庫 |
| Document | Dokument | document | documento | documento | documento | документ | документ | έγγραφο | 書類 | 문서 | 文稿 | 文件 |
| Sources (of an answer) | Quellen | Sources | Fuentes | Fonti | Fontes | Источники | Джерела | Πηγές | 出典 | 출처 | 来源 | 來源 |
| Recording | Aufnahmen | Enregistrements | Grabaciones | Registrazioni | Gravações | Записи | Записи | Ηχογραφήσεις | 録音 | 녹음 | 录音 | 錄音 |
| Transcript | Transkript | Transcription | Transcripción | Trascrizione | Transcrição | Расшифровка | Розшифровка | Απομαγνητοφώνηση | 文字起こし | 텍스트 기록 | 文字记录 | 文字記錄 |
| Summary | Zusammenfassung | Résumé | Resumen | Riassunto | Resumo | Резюме | Підсумок | Περίληψη | 要約 | 요약 | 摘要 | 摘要 |
| Translate | Übersetzen | Traduire | Traducir | Traduci | Traduzir | Перевод | Переклад | Μετάφραση | 翻訳 | 번역 | 翻译 | 翻譯 |
| Online lookup | Online-Suche | Recherche en ligne | Búsqueda en línea | Ricerca online | Busca online | Поиск в интернете | Пошук в інтернеті | Διαδικτυακή αναζήτηση | オンライン検索 | 온라인 검색 | 在线查询 | 網上查詢 |
| Devices (the feature) | Geräte | Appareils | Dispositivos | Dispositivi | Dispositivos | Устройства | Пристрої | Συσκευές | デバイス | 기기 | 设备 | 裝置 |
| paired (device) | gekoppelt | jumelé | enlazado | abbinato | emparelhado | сопряжённое | спарений | συζευγμένη | ペアリング済み | 페어링된 | 已配对 | 已配對 |
| this device | dieses Gerät | cet appareil | este dispositivo | questo dispositivo | este dispositivo | это устройство | цей пристрій | αυτή η συσκευή | このデバイス | 이 기기 | 这台设备 | 呢部裝置 |
| Backup | Backup | Sauvegarde | Copia de seguridad | Backup | Backup | Резервная копия | Резервна копія | Αντίγραφο ασφαλείας | バックアップ | 백업 | 备份 | 備份 |
| iCloud sync | iCloud-Sync | Synchronisation iCloud | Sincronización con iCloud | Sincronizzazione iCloud | Sincronização com o iCloud | Синхронизация iCloud | Синхронізація iCloud | Συγχρονισμός iCloud | iCloud同期 | iCloud 동기화 | iCloud 同步 | iCloud 同步 |
| Your data | Deine Daten | Vos données | Tus datos | I tuoi dati | Seus dados | Ваши данные | Ваші дані | Τα δεδομένα σου | あなたのデータ | 내 데이터 | 你的数据 | 你嘅資料 |
| Privacy Center | Datenschutz-Center | Centre de confidentialité | Centro de privacidad | Centro privacy | Central de privacidade | Центр конфиденциальности | Центр конфіденційності | Κέντρο απορρήτου | プライバシーセンター | 개인정보 보호 센터 | 隐私中心 | 私隱中心 |
| Settings (in the app) | Einstellungen | Réglages | Ajustes | Impostazioni | Ajustes | Настройки | Налаштування | Ρυθμίσεις | 設定 | 설정 | 设置 | 設定 |
| Settings (the system app) | Einstellungen | Réglages | Ajustes | Impostazioni | Ajustes | Настройки | Параметри | Ρυθμίσεις | 設定 | 설정 | 设置 | 設定 |
| download (verb) | laden, herunterladen | télécharger | descargar | scaricare | baixar | загрузить | завантажити | λήψη, κατεβάζω | ダウンロード | 다운로드 | 下载 | 下載 |
| AI | KI | IA | IA | IA | IA | ИИ | ШІ | AI | AI | AI | AI | AI |
| app | App | app | app | app | app | приложение | застосунок | εφαρμογή | アプリ | 앱 | App, 应用 | App, 應用程式 |

Notes on the choices:

- **Chat and conversation.** New English strings say "chat", older ones say
  "conversation", and both name the same thing, sometimes side by side in
  one menu ("Copy Conversation" above "Clear Chat"). Every language now
  uses its chat word for both (German Chat, Russian чат, Japanese チャット,
  Chinese 聊天; French conversation, Portuguese conversa and Greek συνομιλία
  never had two). Only the spoken feature keeps the other word: Voice
  Conversation is Sprachunterhaltung, голосовая беседа, 音声会話, 语音对话.
  French "discussion" and Greek "συζήτηση" are no longer used.
- **Private chat.** No string says "incognito" any more, in English or in
  a translation; the check's screenshots pass looks for it too.
- **Memory** is the feature and never the device's RAM in the same string;
  Japanese (記憶 / メモリ), Korean (기억 / 메모리) and Chinese (记忆 / 内存,
  記憶 / 記憶體) keep the two apart with different words, the other
  languages by context ("free memory", "GB of memory").
- **Note** is the word for what memory and a project hold. Chinese uses
  备注 / 備註, not 笔记 / 筆記.
- **Persona** is "Persona" in German, Japanese and Korean, a "personality"
  in the Romance languages (personnalité, personalidad, personalità,
  personalidade), a "role" in Russian and Ukrainian (роль), a "character"
  in Greek (χαρακτήρας) and Chinese (角色).
- **Knowledge Library** shortens to "library" in English; Russian and
  Ukrainian keep "база знаний" / "база знань", Chinese 知识库 / 知識庫, in
  both forms.
- **Recording** in Greek is ηχογράφηση for the noun and the action
  (not εγγραφή). **Summary** is περίληψη in Greek, riassunto in Italian,
  резюме in Russian and підсумок in Ukrainian for a recording; the short
  retelling of earlier messages in a long chat is пересказ / переказ.
- **Download** is 다운로드 in Korean (not 내려받기). **This device** is
  このデバイス in Japanese (not 端末) and "dispositivo" in Portuguese (not
  "aparelho").
- **App**: Ukrainian "застосунок" (not "програма"), Russian "приложение".

## The Mac: no touch words where a mouse is used

The Mac app shows the same strings as the iPhone app. A string can carry a
wording of its own for the Mac (a device variation in the catalog; it is
delivered in a `<branch>.mac-variants.json` file, see the top of
`tools/l10n_merge.py`), and it needs one as soon as it names a touch:
"Tap to talk" is "Click to talk" on a Mac. The check fails on an English
string that says "tap" without a Mac wording, and on a translation that
names a touch where the Mac would show it.

Not every language needs a second wording, because some have a verb that
fits a finger and a mouse. The rule per language (the patterns are
`touch_wording` in `tools/l10n_rules.json`, and a test keeps them):

| Language | Names a touch: needs a Mac wording | Fits both: one wording is enough | On the Mac |
|---|---|---|---|
| English | tap, double-tap | press, choose, select | click |
| German | tippen, antippen, doppeltippen ("Tippe eine Frage" is typing and is let through) | drücken, wählen | klicken |
| French | touchez, toucher, tapez sur | appuyez sur, choisissez | cliquez |
| Spanish | toca, tocar, un toque | pulsa, elige | haz clic |
| Italian | tocca, toccare, doppio tocco | premi, scegli | fai clic |
| Portuguese (Brazil) | toque em, tocar em, um toque (not "o toque", the ringer) | pressione, escolha | clique |
| Russian | коснитесь, касание | **нажмите** | нажмите |
| Ukrainian | торкніться, дотик | **натисніть** | натисніть |
| Greek | άγγιξε, αγγίζω | **πάτησε** | κάνε κλικ |
| Japanese | タップ | 押す, 選ぶ | クリック |
| Korean | 탭하다, 두 번 탭 | **누르다, 눌러** | 클릭 |
| Chinese (Simplified) | 轻点, 轻触 | **点按**, 点击 | 点按 |
| Cantonese (zh-HK) | 點一下, 輕點 | **撳** | 撳 |

So Russian, Ukrainian, Greek and Cantonese strings say нажмите, натисніть,
πάτησε and 撳 and rarely need a Mac wording at all; German, French,
Spanish, Italian, Portuguese, Japanese and Korean (when it says 탭) always
do. New strings: prefer the word of the third column where it reads
naturally, and the string needs no second wording.

VoiceOver hints ("Double tap to edit") are a case of their own: on a Mac
VoiceOver is driven from the keyboard, so their Mac wording names no
gesture in any language and says what happens instead ("Opens it for
editing"). `touch_wording_ok` in the rules file lists the keys that may
keep a touch word, with the reason (the haptics row, which a Mac does not
show).

## zh-HK: one register, Hong Kong's words

zh-HK is written Cantonese throughout (嘅, 喺, 唔, 冇, 咗, 緊, 而家), also in
error messages: 載入唔到, 儲存唔到, 用唔到, not 無法載入. A rule that swaps
的 for 嘅 is not enough; these are the points a rule got wrong in 4.0 and
a reader put right:

- "from" is 由 (由 Hugging Face 加入), not 喺; a set phrase keeps its
  characters (各有不同, not 各唔相同); 除咗, not 除了.
- "cannot be undone" is 呢個動作冇得還原 everywhere.
- A tap is 撳 (not 㩒, not 點一下): it also fits a mouse, see above.
- Hong Kong's words where Taiwan or the mainland have another: 網絡 (not
  網路), 相片 (not 照片), 質素 (not 品質), 儲存 (not 保存), 上載 (not 上傳),
  免提 (not 免持), 本機網絡 (not 本地網絡), iCloud 雲碟.
- The app is "App" with a space on each side inside Chinese text, as the
  system writes it; 應用程式 is not used.
- A question is asked without 嗎: 刪除呢個項目？
- Standard actions are the system's own words: 設定, 取消, 刪除, 完成,
  儲存, 拷貝, 分享.

## Quotation marks

One pair per language, the one the system uses: German „ “, French « »
with spaces inside, Spanish « », Italian « », Portuguese “ ”, Russian and
Ukrainian « », Greek « », Japanese 「 」, Korean ‘ ’, Simplified Chinese
“ ”, zh-HK 「 」.

## English wording that should change in the code

These are English keys, so only the code can change them. The translations
already use the right term.

- "Never" is one key for two meanings: the last backup date in
  `Views/Settings/YourDataView.swift` ("never backed up") and the choice
  "never suggest memories" in `Views/Settings/MemoryView.swift`. Japanese,
  Korean and Chinese need different words for the two; they now share a
  neutral "none". A key of its own for the backup row ("Not yet") would let
  both be exact.
- "Added" is one key for a count ("Added: 12" after a restore) and for a
  date ("Added: 3 May" on a note and on an intent entity). The Romance
  languages and Greek had to settle for a noun that fits both.
- The permission texts in the project (the `INFOPLIST_KEY_...UsageDescription`
  build settings and `NSLocalNetworkUsageDescription` in
  `AIGoodbye/Info.plist`) carry the English of `InfoPlist.xcstrings` word for
  word; the check lists the ones that differ under "permission texts".
  Camera, Face ID and local network were copied over on fix/truth. The
  speech text was shortened in the catalog there ("... on this device
  only.", without "Nothing is sent anywhere.") and its build setting
  `INFOPLIST_KEY_NSSpeechRecognitionUsageDescription` still has the old
  sentence: copy the catalog's English into it.

Done on fix/truth, kept here so nobody brings the old wording back:

- "private conversations" meant "your chats, which are private", and since
  4.0 "Private chat" is the name of another feature. The app lock now asks
  to "Unlock your chats"; the widgets say "Start a chat, instantly." and
  "Start a voice conversation."
- "Read more" and "Talk out loud" each existed in two capitalisations. One
  key each now, in title case ("Read More", "Talk Out Loud"); the goals of
  Setup are title case with it ("Chat and Write", "Ask About Documents").
  "Talk Out Loud" carries the form that fits a list of goals and a card
  (Spanish and Italian the infinitive, Greek, Japanese and Korean the noun).
- "Upload PDF or text files" is "Add PDF or text files": nothing is uploaded.
- "Restore" stays the button; the screen it opens is titled "Restore from a
  Backup".

## The memory command a screen may quote

`MemoryExtractor.rememberRequest(_:forProject:language:)` returns the
sentence the app understands in each language ("Remember for this project
that ...", "Merk dir für dieses Projekt, dass ...", «Запомни для этого
проекта, что ...»). Quote that, with "..." as the fact, and not a
translation made by hand: a test keeps the sentences and the patterns of
`MemoryExtractor` together.
