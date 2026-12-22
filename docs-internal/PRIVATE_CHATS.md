# Private chats: what is kept where, and how it is proven

A private chat must leave no bytes. This file says where each piece of a
private chat lives, what was checked, and how to run the proof again.

## The rule

A private chat is never written to the store on disk. It lives in a second
SwiftData store that exists in memory only
(`Services/ConversationManager+Private.swift`). The store on disk
(`default.store`, its `-wal` and `-shm`) never receives a row, so there is
nothing to delete from it: not while the chat is open, not after it is
left, not after a crash, and not in a device backup made while it is open.

Why not "delete, save, checkpoint": tried first. A truncating checkpoint
through a second SQLite connection leaves the write-ahead log as it is
while SwiftData has the store open (the open store holds on to its place
in the log), and the text stays on disk for as long as the chat is open.

"Keep this chat" writes the chat to the store on disk for the first time,
as new objects with the same ids (`keepPrivateConversation`).

## Where each piece is

| piece | where | when it goes |
| --- | --- | --- |
| conversation, messages, hidden prompts, titles, answer versions, sources, archived branches | the store in memory | with the process, or when the chat is left |
| the summary of a long private chat | `ChatContextStore`, in memory (`persist: false`) | when the chat is left |
| the draft in the composer | the view model, never UserDefaults | when the chat is left |
| "which chat to reopen" (`lastConversationId`) | not written for a private chat | |
| a picture sent in it | a file under `Documents/images` | when the chat is left; at the next launch after a crash |
| a document sent or picked in it (text and name) | files under `Application Support/AiGoodbyeDocs` | when the chat is left; at the next launch after a crash |
| the ids of those files | UserDefaults, `privateChatFileIds` (ids only) | cleared by the launch clean-up |

The two rows with files are the exception: the chat reads attachments as
files (the document index, the picture cache). They hold the user's
document, not the conversation, and they are deleted with the chat. The
ids are noted so that the launch after a crash deletes them at once: the
ordinary sweep of orphaned documents spares files of the last five
minutes.

## Other places, checked

- Memory: nothing is offered from a private chat (`offerMemory`), "Remember
  that ..." in one is answered with a sentence that says it was not saved
  (`MemoryAnswers.privateChat`), and "last used" is not stamped on the
  facts an answer used.
- Earlier chats: a private chat is in no recall index (`ChatRecall`,
  `recalledExchanges`); tests in `ChatTruthLogicTests` and
  `ChatTruthSendPathTests`.
- Search and Spotlight: the search index is built from the store on disk;
  Spotlight entries come from `visibleConversations`.
- Recent Chats intents and widgets: `IntentContent` leaves private chats out.
- Backup and sync: both leave private chats out (`PrivateChatBackupTests`).
- Network log: a lookup made from a private chat is listed with its host
  and "Online lookup from a private chat", without the address after the
  host and without the words (`NetworkAudit.describe(withholdingPath:)`).
- Mac window title and app switcher: "Private Chat", never the chat's title
  (`MacWindowTitle`, `ChatView.chatTitle`). No state restoration data is
  written by the app (no `NSUserActivity`, no scene storage).
- Live Activities: only for recordings and downloads; nothing of a chat.
- Recorder: a recording started while a private chat is open is a
  recording like any other, kept in the recordings list. It is not part of
  the chat and is not deleted with it.
- Logs: no logger call takes a message's text, a prompt or a title
  (searched for in the sources); what is logged are ids and errors.

## The proof

1. Unit tests, `AIGoodbyeTests/PrivateChatNoBytesTests.swift`: a private
   chat with a random marker in a message, a hidden prompt, an answer and
   its sources, the title, an attachment's name, an archived branch and an
   answer version. Every file under the store's folder is read byte by
   byte for the marker (UTF-8 and UTF-16): while the chat is open, after it
   is left, after the next launch, and after a launch that follows a
   "crash" (the manager dropped without leaving the chat). A marker in an
   ordinary chat must be found each time. They pass on the simulator and
   under Mac Catalyst (`ci_scripts/mac-trial.sh test`, `ONLY=PrivateChatNoBytesTests`).
2. The real process, `ci_scripts/private-chat-bytes.sh sim|mac`: the app is
   launched with a marker (`Views/Chat/PrivateChatProbe.swift`, Debug
   only), killed with SIGKILL while the private chat is open, and started
   again. The app's whole container (on iOS also the app group's folder,
   where the store is) is read three times. While open and after the kill
   only the two attached documents have the marker; after the next launch
   no file has it.

## What is not covered

- A private chat that had to be written to disk because the store in
  memory could not be opened (never seen), or that a build before this one
  left in the store: its rows are deleted when it is left or at launch, and
  the store's files are scrubbed (checkpoint, VACUUM) before the store is
  opened at the launch after that. Until then its text is in the log.
- Attached documents and pictures are files while the chat is open (see
  above).
- Blocks freed on the flash are not overwritten by anyone; that is the
  file system's, as for every deleted file.
