# AiGoodbye 4.0.0: store copy

Everything the App Store shows in words for 4.0.0, for the 19 store locales and for both listings (iPhone and iPad, and the Mac). The texts are generated: `tools/store400_texts.py` holds every new sentence in 14 written forms, `tools/store400.py` joins them with the parts of the 3.6 descriptions that stay and checks every field, `tools/wn400.py` writes the What's New files. (`tools/` is the coordinator's folder outside this repository.)

Files here: `<locale>.json` with `name`, `subtitle`, `keywords`, `promo`, `whatsnew`, `description` and the Mac listing under `mac`; `review-notes.txt` for App Review; `privacy-answers.md` for the App Privacy questions.

## Rules every text was checked against

- Limits: description 4000, promotional text 170, keywords 100, subtitle 30, What's New 4000 characters.
- No em dash or en dash in any language.
- No price and no purchase wording. "Free" is said once, in the first line of each description, and nowhere else.
- The Mac texts do not name the iPhone, the iPad or iOS.
- Keywords: no word of the name or subtitle, no space wasted, no other app's or company's name.
- Speaker names in recordings are not in 4.0 and are not mentioned. No claim about accuracy is made.
- Online lookup, iCloud sync and the link between devices are called optional and off until turned on, with what leaves the device when they are on.

## Name and subtitle

Unchanged in all 19 locales (they are shared by both listings). English: **AiGoodbye: Offline AI Chat** / **Private, on-device assistant** (28 characters).

## English (U.S.), iPhone and iPad

### What's New (773 characters)

```
- Projects with their own instructions, notes and files
- Memory you control: read, edit, pin or delete every note
- Answers show their sources
- Edit a message to branch the chat, and switch between versions of an answer
- Several documents and pictures in one message
- Private chats: not remembered, deleted when you leave them
- Ask your recordings a question; export to Word, Markdown, text or subtitles
- Encrypted backup, and optional iCloud sync with end-to-end encryption
- Optional online lookup on Wikipedia, and reading of links you send
- Siri, Shortcuts and Spotlight
- Use the models on your Mac from your iPhone or iPad
- A native Mac app
- A redesigned interface

Online lookup, iCloud sync and the link between your devices are off until you turn them on.
```

### Promotional text (158 characters)

```
New in 4.0: projects, memory you control, answers that show their sources and a native Mac app. Chat, talk, record meetings and translate, all on your device.
```

### Keywords (98 characters)

```
local,llm,chatbot,voice,translator,recorder,transcribe,summarize,pdf,ocr,meeting,notes,vision,qwen
```

### Description (3256 characters)

```
Your private AI that lives on your device. Free, with no accounts, no subscriptions and no ads.

AiGoodbye runs powerful AI models right on your iPhone, iPad and Mac. Chat or talk with it, record a meeting, translate a conversation, scan a document or point the camera at the world. What you type, say or show it stays on your device, unless you turn on one of the optional features named below.

CHAT
- Projects with their own instructions, notes and files
- Memory you control: read, edit, pin or delete every note
- Answers show their sources
- Edit a message to branch the chat, and switch between versions of an answer
- Several documents and pictures in one message
- Private chats: not remembered, deleted when you leave them

TALK
- Hands-free voice conversations, fully offline
- Interrupt any time; if you like, it listens again on its own

RECORD MEETINGS
- Transcribes on your device as you speak, for hours
- One tap for a summary with key points and action items
- Ask your recordings a question; export to Word, Markdown, text or subtitles
- Keeps going with the screen locked; nothing is uploaded

TRANSLATE
- Two-way spoken translation between 13 languages, offline
- Hands-free mode for real conversations across a table

SEE
- Ask about photos, screenshots and handwritten notes
- Scan paper documents into text
- Describe Surroundings: hear what the camera sees, built for blind and low-vision users

READ YOUR DOCUMENTS
- Ask questions about PDFs and text files
- A private Knowledge Library the AI can draw on in every chat

MAKE IT YOURS
- Personas change how it answers
- Siri, Shortcuts, Spotlight, widgets, Control Center and the share sheet
- A native Mac app; your iPhone and iPad can use the larger models on your Mac over your own network
- Encrypted backups that only your passphrase opens

PRIVATE BY CONSTRUCTION
- Privacy Center shows what the app connects to, and when
- Face ID lock
- App Privacy label: Data Not Collected
- Optional and off until you turn them on: online lookup (your search words go to Wikipedia, or a link you send is opened at its site), iCloud sync (end-to-end encrypted) and the link between your own devices (encrypted, on your local network)

CHOOSE YOUR AI
- Apple Intelligence: instant, no download, on supported devices
- Qwen3 Vision 2B: recommended, understands images, 30+ languages
- Qwen3.5 Vision 4B: the smartest model for iPhone, including iPhone 17 Pro, iPhone 18 Pro and iPhone Duo
- Qwen3.5 Vision 9B Pro and Gemma 4 E4B: the most capable models for iPad, also on Mac
- For Macs with Apple silicon: Gemma 4 12B, 26B A4B and 31B, Qwen3.8 Vision 27B, Qwen3.6 Vision 27B and 35B A3B, and for Max and Ultra chips Qwen3.5 Vision 122B A10B and 397B A17B
- Also Qwen3.5 Vision 0.8B and 2B, Gemma 4 E2B from Google, Qwen3 Vision 8B and Smol Vision 500M
- Or bring your own model from Hugging Face

Downloaded models need 0.7 to 6 GB of free space on iPhone and iPad, and up to 224 GB for the largest Mac model (one-time download, Wi-Fi recommended). Apple Intelligence requires a supported device with Apple Intelligence turned on. AiGoodbye only offers the models your device can run.

Say goodbye to subscriptions, data tracking and cloud dependency. Say hello to AI that is truly yours.
```

## English (U.S.), Mac

### What's New (899 characters)

App Store Connect has no What's New field for the first version on a platform. This text is for the Mac listing if the field is offered, and for the first Mac update otherwise.

```
- A native app with a menu bar and keyboard shortcuts
- Drop documents and pictures onto a chat or a project
- Large models for Macs with Apple silicon
- Share this Mac's models with your other devices over your own network
- Projects with their own instructions, notes and files
- Memory you control: read, edit, pin or delete every note
- Answers show their sources
- Edit a message to branch the chat, and switch between versions of an answer
- Several documents and pictures in one message
- Private chats: not remembered, deleted when you leave them
- Ask your recordings a question; export to Word, Markdown, text or subtitles
- Encrypted backup, and optional iCloud sync with end-to-end encryption
- Optional online lookup on Wikipedia, and reading of links you send
- Siri, Shortcuts and Spotlight

Online lookup, iCloud sync and the link between your devices are off until you turn them on.
```

### Promotional text (156 characters)

```
Now a native Mac app. Run large AI models on your Mac, with projects, memory you control and answers that show their sources. Private, and it works offline.
```

### Keywords (95 characters)

```
local,llm,mlx,chatbot,voice,translator,recorder,transcribe,summarize,pdf,ocr,meeting,notes,qwen
```

### Description (2802 characters)

```
Your private AI that lives on your device. Free, with no accounts, no subscriptions and no ads.

AiGoodbye runs powerful AI models right on your Mac, from small and fast ones to the largest open models for Max and Ultra chips. Chat or talk with it, record a meeting or translate a conversation. What you type, say or show it stays on your Mac, unless you turn on one of the optional features named below.

MADE FOR THE MAC
- A native app with a menu bar and keyboard shortcuts
- Drop documents and pictures onto a chat or a project
- Share this Mac's models with your other devices over your own network

CHAT
- Projects with their own instructions, notes and files
- Memory you control: read, edit, pin or delete every note
- Answers show their sources
- Edit a message to branch the chat, and switch between versions of an answer
- Several documents and pictures in one message
- Private chats: not remembered, deleted when you leave them

TALK
- Hands-free voice conversations, fully offline
- Interrupt any time; if you like, it listens again on its own

RECORD MEETINGS
- Transcribes on your device as you speak, for hours
- One tap for a summary with key points and action items
- Ask your recordings a question; export to Word, Markdown, text or subtitles

TRANSLATE
- Two-way spoken translation between 13 languages, offline
- Hands-free mode for real conversations across a table

PICTURES AND DOCUMENTS
- Ask about photos, screenshots, PDFs and text files
- A private Knowledge Library the AI can draw on in every chat

MAKE IT YOURS
- Personas change how it answers
- Siri, Shortcuts and Spotlight
- Encrypted backups that only your passphrase opens

PRIVATE BY CONSTRUCTION
- Privacy Center shows what the app connects to, and when
- Lock with Touch ID or your password
- App Privacy label: Data Not Collected
- Optional and off until you turn them on: online lookup (your search words go to Wikipedia, or a link you send is opened at its site), iCloud sync (end-to-end encrypted) and the link between your own devices (encrypted, on your local network)

CHOOSE YOUR AI
- Apple Intelligence: instant, no download, on supported Macs
- Gemma 4 12B, 26B A4B and 31B, Qwen3.8 Vision 27B, Qwen3.6 Vision 27B and 35B A3B
- For Max and Ultra chips: Qwen3.5 Vision 122B A10B and 397B A17B
- Smaller and faster: Qwen3.5 Vision 0.8B, 2B, 4B and 9B Pro, Gemma 4 E2B and E4B, Qwen3 Vision 2B and 8B, Smol Vision 500M
- Or bring your own model from Hugging Face

Requires a Mac with Apple silicon. Downloaded models need 0.7 to 224 GB of free space (one-time download). Apple Intelligence requires a supported Mac with Apple Intelligence turned on. AiGoodbye only offers the models your Mac can run.

Say goodbye to subscriptions, data tracking and cloud dependency. Say hello to AI that is truly yours.
```

## Character counts, every locale

iPhone and iPad:

| Locale | Subtitle | Keywords | Promotional text | Description | What's New |
|---|---|---|---|---|---|
| en-US | 28 | 98 | 158 | 3256 | 773 |
| de-DE | 29 | 96 | 168 | 3659 | 860 |
| fr-FR | 27 | 98 | 168 | 3949 | 940 |
| es-ES | 25 | 96 | 165 | 3613 | 873 |
| it | 30 | 96 | 164 | 3562 | 871 |
| pt-BR | 29 | 100 | 162 | 3590 | 867 |
| ru | 27 | 98 | 152 | 3556 | 858 |
| uk | 28 | 98 | 155 | 3540 | 865 |
| el | 29 | 99 | 166 | 3849 | 975 |
| ja | 19 | 95 | 73 | 1818 | 391 |
| ko | 16 | 88 | 84 | 1907 | 392 |
| zh-Hans | 11 | 93 | 64 | 1492 | 312 |
| zh-Hant | 11 | 96 | 64 | 1540 | 317 |
| en-GB | 28 | 100 | 158 | 3256 | 773 |
| en-AU | 28 | 98 | 158 | 3256 | 773 |
| en-CA | 28 | 99 | 158 | 3256 | 773 |
| es-MX | 25 | 100 | 165 | 3645 | 873 |
| fr-CA | 27 | 100 | 168 | 3939 | 939 |
| pt-PT | 29 | 99 | 161 | 3730 | 873 |

Mac:

| Locale | Keywords | Promotional text | Description | What's New |
|---|---|---|---|---|
| en-US | 95 | 156 | 2802 | 899 |
| de-DE | 100 | 162 | 3179 | 994 |
| fr-FR | 95 | 165 | 3432 | 1096 |
| es-ES | 100 | 169 | 3117 | 1019 |
| it | 100 | 159 | 3058 | 1021 |
| pt-BR | 91 | 161 | 3076 | 1016 |
| ru | 94 | 156 | 3068 | 1001 |
| uk | 93 | 155 | 3072 | 1009 |
| el | 92 | 159 | 3357 | 1116 |
| ja | 94 | 81 | 1560 | 460 |
| ko | 89 | 100 | 1635 | 455 |
| zh-Hans | 94 | 63 | 1230 | 350 |
| zh-Hant | 97 | 63 | 1277 | 357 |
| en-GB | 96 | 156 | 2802 | 899 |
| en-AU | 98 | 156 | 2802 | 899 |
| en-CA | 99 | 156 | 2802 | 899 |
| es-MX | 96 | 169 | 3139 | 1019 |
| fr-CA | 93 | 165 | 3430 | 1095 |
| pt-PT | 97 | 160 | 3201 | 1027 |

## Keywords, every locale

| Locale | iPhone and iPad | Mac |
|---|---|---|
| en-US | local,llm,chatbot,voice,translator,recorder,transcribe,summarize,pdf,ocr,meeting,notes,vision,qwen | local,llm,mlx,chatbot,voice,translator,recorder,transcribe,summarize,pdf,ocr,meeting,notes,qwen |
| de-DE | lokal,Chatbot,Sprache,Übersetzer,Diktiergerät,Transkription,Zusammenfassung,PDF,OCR,Meeting,Qwen | lokal,Chatbot,mlx,Sprache,Übersetzer,Diktiergerät,Transkription,Zusammenfassung,PDF,OCR,Meeting,Qwen |
| fr-FR | local,chatbot,vocal,traducteur,enregistreur,transcription,résumé,PDF,OCR,réunion,notes,vision,Qwen | local,chatbot,mlx,vocal,traducteur,enregistreur,transcription,résumé,PDF,OCR,réunion,notes,Qwen |
| es-ES | local,chatbot,voz,traductor,grabadora,transcripción,resumen,PDF,OCR,reuniones,notas,dictado,Qwen | local,chatbot,mlx,voz,traductor,grabadora,transcripción,resumen,PDF,OCR,reuniones,notas,dictado,Qwen |
| it | locale,chatbot,voce,traduttore,registratore,trascrizione,riassunto,PDF,OCR,riunioni,note,visione | locale,chatbot,mlx,voce,traduttore,registratore,trascrizione,riassunto,PDF,OCR,riunioni,note,visione |
| pt-BR | local,chatbot,voz,tradutor,gravador,transcrição,resumo,PDF,OCR,reunião,notas,visão,inteligência,Qwen | local,chatbot,mlx,voz,tradutor,gravador,transcrição,resumo,PDF,OCR,reunião,notas,visão,Qwen |
| ru | локальный,чатбот,нейросеть,голос,переводчик,диктофон,транскрипция,конспект,PDF,OCR,встречи,заметки | локальный,чатбот,mlx,нейросеть,голос,переводчик,диктофон,транскрипция,конспект,PDF,OCR,встречи |
| uk | локальний,чатбот,нейромережа,голос,перекладач,диктофон,транскрипція,конспект,PDF,OCR,зустрічі,Qwen | локальний,чатбот,mlx,нейромережа,голос,перекладач,диктофон,транскрипція,конспект,PDF,OCR,Qwen |
| el | τοπικό,chatbot,φωνή,μετάφραση,εγγραφή,απομαγνητοφώνηση,σύνοψη,PDF,OCR,σύσκεψη,σημειώσεις,Qwen,Gemma | τοπικό,chatbot,mlx,φωνή,μετάφραση,εγγραφή,απομαγνητοφώνηση,σύνοψη,PDF,OCR,σύσκεψη,Qwen,Gemma |
| ja | 音声,翻訳,録音,文字起こし,要約,議事録,PDF,文字認識,OCR,ローカル,人工知能,生成AI,LLM,チャットボット,メモ,通訳,音声入力,スキャン,プライバシー,Qwen,Gemma | 音声,翻訳,mlx,録音,文字起こし,要約,議事録,PDF,文字認識,OCR,ローカル,人工知能,生成AI,LLM,チャットボット,メモ,通訳,音声入力,プライバシー,Qwen,Gemma |
| ko | 로컬,챗봇,인공지능,음성,번역기,녹음기,받아쓰기,요약,PDF,OCR,회의록,메모,통역,음성인식,문서,스캔,생성형AI,LLM,프라이버시,회의,Qwen,Gemma | 로컬,챗봇,mlx,인공지능,음성,번역기,녹음기,받아쓰기,요약,PDF,OCR,회의록,메모,통역,음성인식,문서,생성형AI,LLM,프라이버시,회의,Qwen,Gemma |
| zh-Hans | 本地,聊天机器人,人工智能,语音助手,翻译,录音,转写,会议纪要,总结,PDF,OCR,笔记,视觉,大模型,语音转文字,文字识别,扫描,口译,隐私,AI助手,LLM,Qwen,Gemma | 本地,聊天机器人,mlx,人工智能,语音助手,翻译,录音,转写,会议纪要,总结,PDF,OCR,笔记,视觉,大模型,语音转文字,文字识别,口译,隐私,AI助手,LLM,Qwen,Gemma |
| zh-Hant | 本機,聊天機器人,人工智慧,語音助理,翻譯,錄音,轉錄,會議記錄,摘要,PDF,OCR,筆記,視覺,大型語言模型,語音轉文字,文字辨識,掃描,口譯,隱私,AI助理,LLM,Qwen,Gemma | 本機,聊天機器人,mlx,人工智慧,語音助理,翻譯,錄音,轉錄,會議記錄,摘要,PDF,OCR,筆記,視覺,大型語言模型,語音轉文字,文字辨識,口譯,隱私,AI助理,LLM,Qwen,Gemma |
| en-GB | translator,transcription,recorder,summarise,dictation,meeting,notes,voice,text,pdf,llm,local,scanner | translator,transcription,mlx,recorder,summarise,dictation,meeting,notes,voice,text,pdf,llm,local |
| en-AU | interpreter,transcribe,recorder,speech,summary,minutes,privacy,vision,gemma,chatbot,photo,ocr,qwen | interpreter,transcribe,mlx,recorder,speech,summary,minutes,privacy,vision,gemma,chatbot,photo,qwen |
| en-CA | translate,transcribe,recorder,summarize,dictation,speech,voice,text,meeting,notes,pdf,ocr,llm,gemma | translate,transcribe,mlx,recorder,summarize,dictation,speech,voice,text,meeting,notes,pdf,llm,gemma |
| es-MX | traductor,grabadora,resumen,reuniones,juntas,dictado,notas,voz,texto,escáner,audio,transcribir,fotos | traductor,grabadora,mlx,resumen,reuniones,juntas,dictado,notas,voz,texto,audio,transcribir,fotos |
| fr-CA | traducteur,transcription,dictée,vocal,enregistreur,résumé,réunion,voix,texte,numériseur,local,photos | traducteur,transcription,mlx,dictée,vocal,enregistreur,résumé,réunion,voix,texte,local,photos |
| pt-PT | tradutor,gravador,transcrição,resumo,reunião,ata,ditado,notas,voz,texto,PDF,OCR,chatbot,local,visão | tradutor,gravador,mlx,transcrição,resumo,reunião,ata,ditado,notas,voz,texto,PDF,OCR,chatbot,local |

Changed against 3.6: "dictaphone" (a registered trademark) became the plain word in fr-FR and en-AU; the name of Apple's Voice Memos app left the Japanese and Korean lists. The Mac lists drop the words for scanning paper, which the Mac app does not do, and add "mlx".

## What changed in the descriptions against 3.6.17

- First line: "One-time purchase, with no cloud, no accounts and no ads" is now "Free, with no accounts, no subscriptions and no ads". The block "ONE-TIME PURCHASE" is gone; free is said once.
- "Nothing you type, say or show it ever leaves your device" is now true only by default, so it reads "stays on your device, unless you turn on one of the optional features named below", and those three are named at the end of the privacy block with what each sends.
- New block CHAT (projects, memory, sources, edit and branch, several attachments, private chats).
- Recordings: asking them and the exports.
- "Private memory ... stays on this device" left the MAKE IT YOURS block (with iCloud sync on, memory is also in the user's iCloud); Spotlight, the Mac app with the link to it, and backups came in.
- The Mac description opens with what is the Mac's, has its own model list and requirements, and leaves out what the Mac app does not have: widgets, Control Center, the share sheet, document scanning, the live camera modes and recording with the screen locked.
