# AiGoodbye glossary: the product's words in 14 languages

The app ships in English, German, French, Spanish, Italian, Brazilian
Portuguese, Russian, Ukrainian, Greek, Japanese, Korean, Simplified Chinese
(zh-Hans), Cantonese in Traditional characters (zh-HK) and, since 4.0.1,
Traditional Chinese in standard written Mandarin with Taiwan's vocabulary
(zh-Hant; why there are two Traditional Chinese versions, and which device
gets which, is in `CHINESE_VARIANTS.md`). This file fixes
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
5. **The right script**: no Simplified characters in zh-HK or zh-Hant, no
   Traditional or Cantonese characters in zh-Hans, no Russian letters
   (ы э ъ ё) in Ukrainian and no Ukrainian letters (і ї є ґ) in Russian.
6. **zh-Hant is not zh-HK and not zh-Hans in other characters**: no
   Cantonese wording (喺, 嘅, 咗, 唔, 嚟, 冇, 啲, 嗰, 佢, 乜, 咁, 哋, 畀, and
   係 as the Cantonese "is"), no mainland or Hong Kong term where Taiwan
   has its own (the list is below), full-width punctuation, 「 」, 你 and
   never 您, and 檔案 where the English says "file", 資料 where it says
   "data". The same rules are applied to the Taiwan entries of the phrase
   tables by `tools/l10n_phrases.py`.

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
| Chinese (Traditional, Taiwan; zh-Hant) | 你 (never 您), standard written Mandarin, calm and short like zh-Hans | 「請選擇模型」 |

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

| English | de | fr | es | it | pt-BR | ru | uk | el | ja | ko | zh-Hans | zh-HK | zh-Hant |
|---|---|---|---|---|---|---|---|---|---|---|---|---|---|
| Project | Projekt | Projet | Proyecto | Progetto | Projeto | Проект | Проєкт | Έργο | プロジェクト | 프로젝트 | 项目 | 項目 | 專案 |
| Projects | Projekte | Projets | Proyectos | Progetti | Projetos | Проекты | Проєкти | Έργα | プロジェクト | 프로젝트 | 项目 | 項目 | 專案 |
| Chat | Chat | Conversation | Chat | Chat | Conversa | Чат | Чат | Συνομιλία | チャット | 채팅 | 聊天 | 聊天 | 聊天 |
| Private chat | Privater Chat | Conversation privée | Chat privado | Chat privata | Conversa privada | Приватный чат | Приватний чат | Ιδιωτική συνομιλία | プライベートチャット | 비공개 채팅 | 私密聊天 | 私密聊天 | 私密聊天 |
| Conversation (the old word for a chat) | Chats | Conversations | Chats | Chat | Conversas | Чаты | Чати | Συνομιλίες | チャット | 채팅 | 聊天 | 聊天 | 聊天 |
| Voice Conversation | Sprachunterhaltung | Conversation vocale | Conversación de voz | Conversazione vocale | Conversa por voz | Голосовая беседа | Голосова розмова | Φωνητική συνομιλία | 音声会話 | 음성 대화 | 语音对话 | 語音對話 | 語音對話 |
| Memory (the feature) | Gedächtnis | Mémoire | Memoria | Memoria | Memória | Память | Пам'ять | Μνήμη | 記憶 | 기억 | 记忆 | 記憶 | 記憶 |
| a memory (one item the app used) | Erinnerung | souvenir | recuerdo | ricordo | memória | воспоминание | спогад | ανάμνηση | 記憶 | 기억 | 记忆 | 記憶 | 記憶 |
| memory (RAM of the device) | Speicher, Arbeitsspeicher | mémoire | memoria | memoria | memória | память | пам'ять | μνήμη | メモリ | 메모리 | 内存 | 記憶體 | 記憶體 |
| Note (a remembered note, a project note) | Notiz | note | nota | nota | nota | заметка | нотатка | σημείωση | メモ | 메모 | 备注 | 備註 | 備註 |
| Pinned (note) | Angepinnt | Épinglée | Fijada | Fissata | Fixada | Закреплено | Закріплено | Καρφιτσωμένη | ピン留め済み | 고정됨 | 已置顶 | 已置頂 | 已釘選 |
| Instructions (of a project) | Anweisungen | Instructions | Instrucciones | Istruzioni | Instruções | Инструкции | Інструкції | Οδηγίες | 指示 | 지시문 | 指令 | 指示 | 指示 |
| Files (of a project) | Dateien | Fichiers | Archivos | File | Arquivos | Файлы | Файли | Αρχεία | ファイル | 파일 | 文件 | 檔案 | 檔案 |
| Model | Modell | modèle | modelo | modello | modelo | модель | модель | μοντέλο | モデル | 모델 | 模型 | 模型 | 模型 |
| Persona | Personas | Personnalités | Personalidades | Personalità | Personalidades | Роли | Ролі | Χαρακτήρες | ペルソナ | 페르소나 | 角色 | 角色 | 角色 |
| Knowledge Library | Wissensbibliothek | Bibliothèque de connaissances | Biblioteca de conocimiento | Libreria di conoscenza | Biblioteca de conhecimento | База знаний | База знань | Βιβλιοθήκη γνώσης | ナレッジライブラリ | 지식 라이브러리 | 知识库 | 知識庫 | 知識庫 |
| Document | Dokument | document | documento | documento | documento | документ | документ | έγγραφο | 書類 | 문서 | 文稿 | 文件 | 文件 |
| Sources (of an answer) | Quellen | Sources | Fuentes | Fonti | Fontes | Источники | Джерела | Πηγές | 出典 | 출처 | 来源 | 來源 | 來源 |
| Recording | Aufnahmen | Enregistrements | Grabaciones | Registrazioni | Gravações | Записи | Записи | Ηχογραφήσεις | 録音 | 녹음 | 录音 | 錄音 | 錄音 |
| Transcript | Transkript | Transcription | Transcripción | Trascrizione | Transcrição | Расшифровка | Розшифровка | Απομαγνητοφώνηση | 文字起こし | 텍스트 기록 | 文字记录 | 文字記錄 | 逐字稿 |
| Summary | Zusammenfassung | Résumé | Resumen | Riassunto | Resumo | Резюме | Підсумок | Περίληψη | 要約 | 요약 | 摘要 | 摘要 | 摘要 |
| Translate | Übersetzen | Traduire | Traducir | Traduci | Traduzir | Перевод | Переклад | Μετάφραση | 翻訳 | 번역 | 翻译 | 翻譯 | 翻譯 |
| Online lookup | Online-Suche | Recherche en ligne | Búsqueda en línea | Ricerca online | Busca online | Поиск в интернете | Пошук в інтернеті | Διαδικτυακή αναζήτηση | オンライン検索 | 온라인 검색 | 在线查询 | 網上查詢 | 線上查詢 |
| Devices (the feature) | Geräte | Appareils | Dispositivos | Dispositivi | Dispositivos | Устройства | Пристрої | Συσκευές | デバイス | 기기 | 设备 | 裝置 | 裝置 |
| paired (device) | gekoppelt | jumelé | enlazado | abbinato | emparelhado | сопряжённое | спарений | συζευγμένη | ペアリング済み | 페어링된 | 已配对 | 已配對 | 已配對 |
| this device | dieses Gerät | cet appareil | este dispositivo | questo dispositivo | este dispositivo | это устройство | цей пристрій | αυτή η συσκευή | このデバイス | 이 기기 | 这台设备 | 呢部裝置 | 這部裝置 |
| Backup | Backup | Sauvegarde | Copia de seguridad | Backup | Backup | Резервная копия | Резервна копія | Αντίγραφο ασφαλείας | バックアップ | 백업 | 备份 | 備份 | 備份 |
| iCloud sync | iCloud-Sync | Synchronisation iCloud | Sincronización con iCloud | Sincronizzazione iCloud | Sincronização com o iCloud | Синхронизация iCloud | Синхронізація iCloud | Συγχρονισμός iCloud | iCloud同期 | iCloud 동기화 | iCloud 同步 | iCloud 同步 | iCloud 同步 |
| Your data | Deine Daten | Vos données | Tus datos | I tuoi dati | Seus dados | Ваши данные | Ваші дані | Τα δεδομένα σου | あなたのデータ | 내 데이터 | 你的数据 | 你嘅資料 | 你的資料 |
| Privacy Center | Datenschutz-Center | Centre de confidentialité | Centro de privacidad | Centro privacy | Central de privacidade | Центр конфиденциальности | Центр конфіденційності | Κέντρο απορρήτου | プライバシーセンター | 개인정보 보호 센터 | 隐私中心 | 私隱中心 | 隱私權中心 |
| Settings (in the app) | Einstellungen | Réglages | Ajustes | Impostazioni | Ajustes | Настройки | Налаштування | Ρυθμίσεις | 設定 | 설정 | 设置 | 設定 | 設定 |
| Settings (the system app) | Einstellungen | Réglages | Ajustes | Impostazioni | Ajustes | Настройки | Параметри | Ρυθμίσεις | 設定 | 설정 | 设置 | 設定 | 設定 |
| download (verb) | laden, herunterladen | télécharger | descargar | scaricare | baixar | загрузить | завантажити | λήψη, κατεβάζω | ダウンロード | 다운로드 | 下载 | 下載 | 下載 |
| AI | KI | IA | IA | IA | IA | ИИ | ШІ | AI | AI | AI | AI | AI | AI |
| app | App | app | app | app | app | приложение | застосунок | εφαρμογή | アプリ | 앱 | App, 应用 | App, 應用程式 | App |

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
| Chinese (Traditional, Taiwan) | 點一下, 點兩下, 輕點 | 選擇, 按 | 按一下 |

So Russian, Ukrainian, Greek and Cantonese strings say нажмите, натисніть,
πάτησε and 撳 and rarely need a Mac wording at all; German, French,
Spanish, Italian, Portuguese, Japanese, Korean (when it says 탭) and
Traditional Chinese for Taiwan always do: iOS itself says 點一下 there and
macOS 按一下, so zh-Hant has both wordings wherever the English has. New strings: prefer the word of the third column where it reads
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

## zh-Hant: standard written Mandarin, Taiwan's words

zh-Hant is what an iPhone set to 繁體中文（台灣）shows, and Traditional
Chinese anywhere outside Hong Kong. It was translated from the English
with the Simplified text beside it for the meaning, string by string, and
not converted from zh-Hans or zh-HK: conversion turns 软件 into 軟件 and
leaves 喺 alone, and both read as mistakes in Taipei. Where the system has
a word for something, the string says what iOS says in 繁體中文（台灣）:

| English | zh-Hant (as iOS in Taiwan says it) | not (zh-Hans, zh-HK or the mainland) |
|---|---|---|
| Settings, Cancel, Delete, Done | 設定, 取消, 刪除, 完成 | 設置 |
| Save, Copy, Paste, Share, Edit | 儲存, 拷貝, 貼上, 分享, 編輯 | 保存 (as a button), 粘貼 |
| Add, Create, Remove, Discard | 加入, 建立, 移除, 捨棄 | 添加, 創建 |
| Search, Rename, Reset, Undo | 搜尋, 重新命名, 重置, 還原 | 搜索, 撤銷 |
| Privacy, Privacy & Security | 隱私權, 「隱私權與安全性」 | 私隱 (Hong Kong) |
| network, Internet, local network | 網路, 網際網路, 區域網路 | 網絡, 互聯網, 本機網絡 |
| online, offline | 線上, 離線 | 在線, 網上 |
| software, program, code | 軟體, 程式, 程式碼 | 軟件, 程序, 代碼 |
| file, folder, document | 檔案, 資料夾, 文件 | 文件 (for a file), 文件夾, 文檔 |
| data, information, message | 資料, 資訊, 訊息 | 數據, 信息 |
| cellular data | 行動數據 (the system's own term, the one place 數據 stays) | 蜂窩數據, 流動數據 |
| video, photo, picture, screenshot | 影片 (視訊 for a call), 照片, 圖片, 截圖 | 視頻, 相片 |
| camera, microphone | 相機, 麥克風 | 攝像頭 |
| speech recognition, dictation | 語音辨識, 聽寫 | 語音識別 |
| screen, full screen, Lock Screen | 螢幕, 全螢幕, 鎖定畫面 | 屏幕, 熒幕, 全屏 |
| default, quality, user, account | 預設, 品質, 使用者, 帳號 | 默認, 質量, 質素, 用戶, 賬號 |
| memory (RAM), storage | 記憶體, 儲存空間 | 內存, 存儲 |
| load, run, support, background | 載入, 執行, 支援, 背景 | 加載, 運行, 支持, 後台 |
| export, import, upload | 匯出, 匯入, 上傳 | 導出, 導入, 上載 |
| backup, restore, sync | 備份, 回復, 同步 | 恢復 |
| link, server, sign in | 連結, 伺服器, 登入 | 鏈接, 服務器, 登錄 |
| menu, sidebar, window | 選單, 側邊欄, 視窗 | 菜單, 邊欄, 窗口 |
| hands-free, haptics, built in | 免持, 觸覺回饋, 內建 | 免提, 內置 |
| Shortcuts, widget, Live Activity | 捷徑, 小工具, 即時動態 | 快捷指令 |
| iCloud Drive, iCloud Keychain | iCloud 雲碟, iCloud 鑰匙圈 | iCloud 云盘, 钥匙串 |
| Airplane Mode | 飛航模式 | 飛行模式 |
| tap, double tap (iPhone); click (Mac) | 點一下, 點兩下; 按一下 | 輕點, 點按, 撳 |
| project (the feature) | 專案 | 項目 (in Taiwan an "item") |
| Pin, Pinned | 釘選, 已釘選 | 置頂 |
| transcript | 逐字稿 (as Voice Memos says) | 文字記錄 |
| passphrase (of a backup) | 通關密語 | 密碼短語 |
| chip, parameters, repository | 晶片, 參數, 儲存庫 | 芯片, 倉庫 |
| English, German, Italian ... | 英文, 德文, 義大利文 ... | 英語, 德語, 意大利語 |

Three choices are the app's own and not the system's:

- **匯出 / 匯入**, not the 輸出 / 輸入 that Pages and Numbers use in
  Taiwan: 輸入 is also "to type", and every other app a reader in Taiwan
  knows says 匯出.
- **圖片** for a picture or an image in a chat and **照片** for a photo
  that was taken; the system's 影像 reads as a term of art.
- **App** with a space on each side, as the system writes it (「這個 App」);
  應用程式 is not used.

A question in a dialog ends in 嗎 and starts with 要 where that reads
naturally (要刪除這個專案嗎？), an error says what could not be done and
then what to do (無法載入模型。請再試一次。), and "cannot be undone" is
此動作無法還原 everywhere. The ellipsis is one character (…). Names of
German and Austrian Länder end in 邦, not 州 (巴伐利亞邦), and places carry
Taiwan's names (雪梨, 舊金山, 杜塞道夫): `Places.taiwanNames`.

## Quotation marks

One pair per language, the one the system uses: German „ “, French « »
with spaces inside, Spanish « », Italian « », Portuguese “ ”, Russian and
Ukrainian « », Greek « », Japanese 「 」, Korean ‘ ’, Simplified Chinese
“ ”, zh-HK 「 」, zh-Hant 「 」.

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
  (Spanish the infinitive, Italian, Greek, Japanese and Korean the noun:
  Italian's cards are imperatives, "Registra una riunione", and its goals
  infinitives, so only "Conversazione a voce" sits well among both).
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
