# AiGoodbye 4.0.0: App Privacy answers

For the coordinator who fills in App Privacy in App Store Connect. Worked out from the 4.0 sources (release/3.0 at 56742e4), not from earlier answers. The label is one per app: it covers the iPhone, iPad and Mac versions together.

## Conclusion

**"Data Not Collected" remains correct for 4.0.** Answer the first question with "No, we do not collect data from this app". Tracking: no. Privacy policy URL: `https://aigoodbye.ai/privacy-policy.html` (rewritten for 4.0 in this branch; it must be live before the submission). No "privacy choices" URL is needed.

There is one judgment call, the optional online lookup. It is explained under "The one judgment call" below, with the stricter answer in case the owner prefers it.

## Apple's test

Apple's definition: data is *collected* when it is transmitted off the device in a way that lets **you or your third-party partners** access it for longer than is needed to service the request in real time. "Third-party partners" are analytics tools, advertising networks, third-party SDKs and other vendors whose code is in the app. Data processed only on the device is not collected.

So the two questions for every byte that leaves a device are: can the developer read it, and does it go to a partner acting for the developer?

## What the code shows

| Checked | Result | Where |
|---|---|---|
| Developer servers | None. The only addresses in the app are huggingface.co, modelscope.cn, wikipedia.org and aigoodbye.ai (the website, opened in the browser). | grep of every URL in `AIGoodbye/`, `AiGoodbyeShare/`, `AiGoodbyeWidgets/` |
| Analytics, crash reporting, advertising SDKs | None. The packages are `mlx-swift`, `mlx-swift-lm`, `swift-transformers` and their dependencies. No MetricKit, no Firebase, Sentry or similar, no advertising identifier, no `identifierForVendor`. | `project.pbxproj`, grep |
| Tracking | None. `NSPrivacyTracking` is false, no tracking domains. | `PrivacyInfo.xcprivacy` (app, share extension, widgets) |
| Privacy manifests | `NSPrivacyCollectedDataTypes` is empty in all three, which matches the answers here. Required-reason APIs declared: UserDefaults, disk space, file timestamp, system boot time. | the same files |
| Location, contacts, calendar, health | Not used: no such framework and no usage description. | grep, build settings |
| Debug tools | `MacDebugRemote`, `DeviceLinkDebug`, `TranscriptProbe` and the sync test folder are inside `#if DEBUG` and are not in a release build. | the files |

## What leaves a device in 4.0, feature by feature

Everything in this table was read in the code. "Default" is the state after installation.

| Feature | Default | What is sent | To whom | Can the developer read it? | Collected? |
|---|---|---|---|---|---|
| Model download | on demand | The request for the files of the model the user chose (repository name, file names), the IP address | huggingface.co and its file servers; modelscope.cn where Hugging Face cannot be reached | No | No. Nothing of the user's is in it. As since 3.5.3. |
| Adding a custom model | on demand | The repository name the user typed | huggingface.co | No | No |
| **Online lookup: Wikipedia** | **off** | The search words taken from one question (a name or a term, 80 characters at most), the IP address, a User-Agent with the app's name, version and website. No cookies, no account, no identifier. One search and at most two article requests per edition; the question's language edition, then English. | wikipedia.org (Wikimedia Foundation) | No | No, see the judgment call |
| **Online lookup: a link** | **off** | The address of the link the user put in the message (https only), the IP address, the same User-Agent; up to five redirects are followed, each to a public host. The host name is resolved by the system's DNS. | the website of the link | No | No: the user sends the app to a page of the open web |
| **iCloud sync** | **off** | Chats (with their pictures and documents), projects, memory, personas, the library: each item sealed with AES-256-GCM on the device. Not encrypted: the number of files, their sizes and modification times, whether a file is an attachment or a record (file suffix), a key identifier, `keyinfo.json` (key identifier, date) and `reset.json` (random id, date). | The app's container in the user's own iCloud Drive (`iCloud.com.aigoodbye.AIGoodbye`), written by the system. The key is a synchronizable Keychain item (iCloud Keychain). | No. The developer has no access to a user's iCloud container, and the contents are sealed with a key only the user's devices hold. | No |
| **Devices (link)** | **off** | The prompt as the app built it (instructions with persona, project instructions, selected memory notes and document passages, parts of earlier chats; the chat so far; the question; a picture in reduced size) and the answer. The same for a recording's summary or a question to the recordings when the selected model is on the other device: the transcript text the model needs. Bonjour announces the device's name and a tag on the local network. | Another device of the same user, paired with a code, on the local network (cellular is prohibited); sealed with ChaCha20-Poly1305 | No | No. Nothing reaches the internet. |
| Backup (`.aigbackup`) | on demand | Nothing is sent. The app writes a file, sealed with AES-256-GCM under the user's passphrase (PBKDF2-HMAC-SHA256, 600,000 rounds), where the user chooses. | nobody | No | No |
| Spotlight | **on** | Titles and one line of chats, projects, recordings and library documents are given to the system's on-device index (never a private chat; nothing while the app lock is on). | Core Spotlight on the device | No | No: it stays on the device |
| Siri, Shortcuts, widgets, Live Activities, share extension | available | Content is handed to the app on the device. What is said to Siri is Apple's processing. | the system | No | No |
| Speech recognition | on use | Audio is recognized on the device (`requiresOnDeviceRecognition`, SpeechAnalyzer). The system may download a language pack from Apple. | Apple, for the language pack only | No | No |
| Send Feedback | on demand | An email the user sends from their own mail app: app version, device model, system version, memory, model name, app language, last download report, and what the user writes. | the developer's mailbox | Yes | Not declared: see "Feedback email" |
| App Store review prompt | automatic | Nothing from the app (`requestReview`). | Apple | No | No |
| Privacy Center record | always | Nothing. The record of requests is a file on the device, kept 90 days, excluded from device backups. | nobody | No | No |

## Apple's questions, one by one

**Do you or your third-party partners collect data from this app?** No.

If "Yes" were chosen, these are the types Apple lists, and why none applies:

| Data type | Answer | Why |
|---|---|---|
| Contact Info (name, email, phone, address, other) | Not collected | No account, no form. The feedback email is the user's own mail, see below. |
| Health & Fitness | Not collected | Not used. |
| Financial Info | Not collected | No payment in the app. |
| Location (precise, coarse) | Not collected | No location API. The app guesses "mainland China" from the region setting and the time zone, on the device, to pick the download source first; nothing is sent. |
| Sensitive Info | Not collected | Not asked for. Whatever a user writes stays in their chats. |
| Contacts | Not collected | Not used. |
| User Content: emails or text messages, photos or videos, audio data, customer support, other user content | Not collected | Chats, pictures, recordings and documents are processed on the device. With iCloud sync on they are in the user's own iCloud, sealed; with Devices on they travel between the user's own devices. Neither is readable by the developer or a partner. |
| Browsing History | Not collected | The app is not a browser. A link the user sends is fetched once, and nothing is reported to anyone. |
| Search History | Not collected | See the judgment call: search words go to Wikipedia only when the user has switched the lookup on, and not to the developer or a partner. |
| Identifiers (user ID, device ID) | Not collected | None is created or read. The device link's installation id stays between the user's paired devices. |
| Purchases | Not collected | None. |
| Usage Data (product interaction, advertising data, other) | Not collected | No analytics. |
| Diagnostics (crash data, performance data, other) | Not collected | No crash reporter. Crash reports a user shares with developers through Apple's own setting are Apple's collection and are not declared here. |
| Surroundings, Body | Not collected | Camera frames are analysed on the device. |
| Other Data | Not collected | Nothing else leaves the device. |

**Is data used to track users?** No. No data is linked with third-party data for advertising and none is shared with a data broker.

## The one judgment call: online lookup

With the switch on, a few words of a question go to Wikipedia, and Wikimedia keeps ordinary server logs. Under Apple's wording this is not collection by the developer or a partner: the developer never receives the words, there is no contract with Wikimedia and none of its code is in the app. Reading a link the user sent falls under what Apple calls letting the user navigate the open web.

What speaks for it here: the switch is off until the user turns it on, the screen that offers it says what is sent and to whom before it is turned on, every request is shown in the Privacy Center with the words it carried, and the privacy policy says the same.

If the owner wants the strictest reading instead, the only change would be: **Search History: collected, not linked to the user, not used for tracking, purpose App Functionality.** Everything else stays as above. My recommendation is to keep "Data Not Collected": the stricter answer would say that the developer collects search history, which is not what happens.

## Feedback email

Apple allows data to be left out of the label when all of this holds: it is not used for tracking or advertising; it is collected only in an optional, infrequent case that is not part of the app's main function; the user sees what is submitted, with their name or account shown, and chooses to send it each time. Send Feedback opens the user's mail app with the details visible and editable, and nothing is sent unless the user sends the email. It has been in the app since 3.5.2 under the same label.

## Things that are not the label but belong to the same submission

- **Privacy policy.** The live page must be the 4.0 one before review: the reviewer can turn the three switches on.
- **Export compliance.** 4.0 encrypts backups, synced items and the device link. All of it uses Apple's own implementations (CryptoKit: AES-GCM, ChaCha20-Poly1305, X25519, HKDF, HMAC, SHA-2; CommonCrypto: PBKDF2). `ITSAppUsesNonExemptEncryption` is `NO` in the build settings, as before. That key was set when the app encrypted nothing itself, so the coordinator should confirm the answer against Apple's current export questions (encryption limited to what the operating system provides) before submitting.
- **In-app wording.** Several sentences in the app say more than is true once iCloud sync or the device link is on ("stays on this device", "nothing has left this device"). They are listed in the hand-off report for the engineers who own the strings. None changes the label, but a reviewer comparing the app's own words with its behaviour would notice them.

## When this must be looked at again

Any of these would change the answer: a server of the developer's, an analytics or crash-reporting SDK, an account, a lookup through anything but the user's own request to a public site, or sync through a store the developer can read.
