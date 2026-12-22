// Stand-ins for what the app's document sources reach into, where the
// harness has no use for the real thing. Copied into the harness by
// evals/harness/setup.sh, next to AppStubs.swift of the harness folder.
import Foundation

// DocumentIndex marks its folder for the device's backup.
enum ConversationManager {
    nonisolated static func includeInBackup(_ url: URL) {}
}

// DocumentFacts.entryMarks, a check on finished answers that no scenario
// runs, asks this of the document lookups.
enum DocumentLookup {
    nonisolated static func isPlaceAndDate(_ line: String,
                                           _ found: [(range: Range<String.Index>, key: DocumentFacts.DateKey)]) -> Bool {
        false
    }
}
