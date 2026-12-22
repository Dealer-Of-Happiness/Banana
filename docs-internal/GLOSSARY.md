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

- **What the user says to the assistant** is informal in every language:
  the example instructions of a persona or a project ("Agis comme un
  relecteur attentif", «Ты помогаешь мне планировать ремонт кухни»), the
  App Shortcut phrases spoken to Siri ("Demande à AiGoodbye") and the
  memory commands ("Retiens que ...", «Запомни, что ...»).
- **What the assistant writes into a chat** (the phrase tables in
  `Services/*Phrases.swift`) addresses the user informally, also in Russian
  and Ukrainian («на твоём устройстве»): it is the assistant's voice in a
  conversation, not a label.

Names of system screens and actions are spelled as the system spells them in
that language, in that language's quotation marks: «Параметри» for the iOS
Settings app in Ukrainian (the app's own screen is «Налаштування»),
「私隱與保安」 in zh-HK.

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
- **Private chat.** A few English strings still say "incognito chat" (see
  below); every translation says the private-chat term of the table.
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

## English wording that should change in the code

These are English keys, so only the code can change them. The translations
already use the right term.

- `Views/Settings/SettingsView.swift`: "This permanently deletes all your
  chats and folders. This cannot be undone." should say "projects".
- "Incognito chats" in three strings (the iCloud sync explanation in
  `Views/Settings/YourDataView.swift`, the description of the Search Chats
  intent and of the Spotlight setting): the interface calls it "Private
  chat".
- "Never" is one key for two meanings: the last backup date in
  `Views/Settings/YourDataView.swift` ("never backed up") and the choice
  "never suggest memories" in `Views/Settings/MemoryView.swift`. Japanese,
  Korean and Chinese need different words for the two; they now share a
  neutral "none". A key of its own for the backup row ("Not yet") would let
  both be exact.
- "Added" is one key for a count ("Added: 12" after a restore) and for a
  date ("Added: 3 May" on a note and on an intent entity). The Romance
  languages and Greek had to settle for a noun that fits both.

## The memory command a screen may quote

`MemoryExtractor.rememberRequest(_:forProject:language:)` returns the
sentence the app understands in each language ("Remember for this project
that ...", "Merk dir für dieses Projekt, dass ...", «Запомни для этого
проекта, что ...»). Quote that, with "..." as the fact, and not a
translation made by hand: a test keeps the sentences and the patterns of
`MemoryExtractor` together.
