# The app's three Chinese versions, and what to do about Hong Kong

Written for the owner with 4.0.1 (December 2026), after a user in Taiwan
wrote that the Traditional Chinese interface had gaps and wrong wording.
It had neither: they were reading Hong Kong's written Cantonese.

## What each version is now

| | zh-Hans | zh-Hant (new in 4.0.1) | zh-HK |
|---|---|---|---|
| Written in | Simplified characters, standard Mandarin, the mainland's words | Traditional characters, standard written Mandarin, Taiwan's words and the terms iOS uses in 繁體中文（台灣） | Traditional characters, colloquial written Cantonese throughout (喺, 嘅, 唔, 冇, 咗), Hong Kong's words |
| "On this device" | 在这台设备上 | 在這部裝置上 | 喺呢部裝置上 |
| "Couldn't load the model" | 无法载入模型 | 無法載入模型 | 載入唔到模型 |
| A device set to | zh-Hans-CN, zh-CN, zh-SG, zh | zh-Hant-TW, zh-TW, Traditional Chinese anywhere else, and Macau | zh-Hant-HK, zh-HK, every Cantonese setting (yue) |
| In the app's language list | 简体中文 · Mandarin | 繁體中文（台灣） | 廣東話（香港） |
| The app's answers | Mandarin, Simplified | Mandarin as written in Taiwan | Cantonese |

Which device gets which is the system's own matching, tested in
`TraditionalChineseTests`. The one case the app decides itself is Macau:
the system sends zh-Hant-MO to zh-HK, and `L10n.localization` sends it to
zh-Hant instead, because somebody who chose Traditional Chinese and not
Cantonese should not get Cantonese. That covers everything the app draws.
What the system draws for the app in Macau (a permission question, the
widgets, the share sheet) still comes out of zh-HK.

With the language on Automatic, a message in Traditional characters is
answered in Cantonese when it contains Cantonese words or the device is set
to Hong Kong, and in Taiwan's Mandarin otherwise. Until 4.0.1 it was
always Cantonese, so 4.0.0 answered a Taipei user's questions about a
document in Cantonese. Choosing 廣東話（香港）still gives Cantonese
answers, spoken and written, exactly as before.

## How zh-HK came to be colloquial

Not by a Hong Kong reader's decision. Before 4.0 the zh-HK strings were a
mixture of standard Chinese and Cantonese. The 4.0 translation pass made
them one register by rule ("written Cantonese throughout, also in error
messages") because mixed was clearly wrong, and Cantonese was what the
language's name in the app said. Nobody from Hong Kong has complained, and
nobody from Hong Kong was asked.

## What Apple and Hong Kong's own apps do

Apple's 繁體中文（香港）interface is standard written Chinese with Hong
Kong vocabulary: 設定, 取消, 儲存, 私隱, 網絡, 相片. It never says 喺, 嘅 or
唔. As far as I know the same holds for the apps people in Hong Kong use
every day (the banks, MTR Mobile, Octopus, the government's apps, the
中文（香港）of WhatsApp, Instagram and Google); I did not open them for
this note, so take that as common knowledge and not as a survey. Written
Cantonese is what Hong Kong uses in chats, social media, advertising and
comics: it is warm and local, and in an interface it reads as a brand
voice, a deliberate informality. Cantonese is spoken and heard everywhere,
which is why Siri speaks it while the screen stays in written Chinese.

So the app's zh-HK is not wrong the way it was wrong in Taiwan. It is
unusual: closer to a chat with a friend than to a tool that handles
documents, recordings and backups, and harder to read for the many people
in Hong Kong who read written Chinese all day and write Cantonese only to
friends.

## Recommendation for 4.0.2

Make the zh-HK interface standard written Chinese with Hong Kong's
vocabulary, as the system is, and keep Cantonese where it is a feature: the
answers. One entry in the language list would then give what iOS itself
gives in Hong Kong, a written-Chinese screen and a Cantonese voice.

Before doing it, show three screens in both styles to two or three people
from Hong Kong. That is an hour, and it is the only evidence there would
be; today there is one letter from Taiwan and a rule.

If the answer is to keep the colloquial interface, nothing has to change:
4.0.1 already takes Taiwan and Macau out of it.

## The cost

- The six catalogs, about 1,620 strings, written again for zh-HK. Most
  can start from the new zh-Hant text with Hong Kong's words put in by a
  reader (網路 to 網絡, 隱私權 to 私隱, 照片 to 相片, 專案 to 項目, 品質 to
  質素, 上傳 to 上載, and some thirty more), then read string by string:
  about a day of work and a native reader's hour.
- The check: the Cantonese-word rule that now guards zh-Hant would guard
  zh-HK too, with Hong Kong's term list in place of Taiwan's; `GLOSSARY.md`
  gets its zh-HK section rewritten. Half a day.
- No Swift changes: `AppLanguage.cantonese`, its phrase tables, its voice
  and the routing patterns stay. The Macau exception in `L10n.localization`
  can then be deleted, because the system's choice of zh-HK for Macau would
  be right again.
- The store page needs nothing: its Traditional Chinese text and
  screenshots are standard written Chinese from 4.0.1 on.
- The risk is small and reversible: a few users may miss the colloquial
  voice. If that matters, it can live on in the answers, which is where a
  voice belongs.
