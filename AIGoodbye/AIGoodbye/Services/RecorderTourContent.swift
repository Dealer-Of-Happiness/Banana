//
//  RecorderTourContent.swift
//  AIGoodbye
//
//  The recordings `RecorderTourUITests` walks through: one with a
//  transcript and a summary to search, export and ask about, one whose
//  transcription failed (audio, no words, "Try Again"), and a third so
//  that "Ask Your Recordings" has more than one transcript to choose
//  from. The Simulator cannot record speech, so until these were seeded
//  the tour skipped itself on every machine but the one whose library
//  somebody had once filled by hand.
//
//  Debug builds only, and only when launched with AIG_TEST_RECORDINGS=1.
//  The people and places are invented.
//

#if DEBUG
import AVFoundation
import Foundation

@MainActor
enum RecorderTourContent {

    static var isEnabled: Bool {
        ProcessInfo.processInfo.environment["AIG_TEST_RECORDINGS"] == "1"
    }

    static let moveId = UUID(uuidString: "D0000000-0000-4000-8000-000000000021")!
    static let interviewId = UUID(uuidString: "D0000000-0000-4000-8000-000000000022")!
    static let meetingId = UUID(uuidString: "D0000000-0000-4000-8000-000000000023")!

    private static let moveTranscript = """
    Also, zum Umzug nach Lindau. Der Mietvertrag ist unterschrieben, die Wohnung in der Fischergasse ist ab dem ersten \
    März frei. Die Kaution beträgt drei Monatsmieten, also 2.850 Euro, und muss bis zum 20. Februar überwiesen sein. \
    Mara Lindqvist kümmert sich um den Transporter, der ist für Samstag reserviert, Abholung um acht Uhr in Bregenz. \
    Jonas von Halden bringt die Kartons am Freitagabend vorbei. Der Schlüssel wird am Samstag um zehn Uhr übergeben, \
    der Hausmeister wartet vor dem Haus. Den Strom melden wir bis Ende der Woche an, das Internet kommt erst zwei \
    Wochen später. Die alte Wohnung in Konstanz muss bis zum 15. März gestrichen und übergeben sein.
    """

    private static let moveSummary = """
    **Umzug nach Lindau**

    - Wohnung in der Fischergasse ab 1. März, Mietvertrag unterschrieben
    - Kaution: 2.850 Euro (drei Monatsmieten), fällig bis 20. Februar
    - Transporter für Samstag reserviert, Abholung 8 Uhr in Bregenz (Mara Lindqvist)
    - Kartons am Freitagabend (Jonas von Halden)
    - Schlüsselübergabe Samstag 10 Uhr
    - Alte Wohnung in Konstanz bis 15. März streichen und übergeben
    """

    private static let meetingTranscript = """
    Willkommen zum Elternabend der Klasse 3b. Der Ausflug nach Bregenz findet am 12. Juni statt, Treffpunkt ist um \
    halb acht am Bahnhof. Die Kosten betragen 18 Euro pro Kind und werden bis zum 5. Juni eingesammelt. Für das \
    Sommerfest suchen wir noch vier Eltern für den Kuchenstand. Die Zeugnisse gibt es am letzten Schultag.
    """

    /// Adds the three recordings once; a second launch finds them there.
    static func seedIfAsked() {
        guard isEnabled else { return }
        let store = RecordingStore.shared
        let day: TimeInterval = 24 * 3600

        if !store.recordings.contains(where: { $0.id == meetingId }) {
            var meeting = Recording(
                id: meetingId, title: "Elternabend Klasse 3b", duration: 9 * 60 + 12,
                transcript: meetingTranscript, summary: nil, audioFileName: nil, languageCode: "de-DE")
            meeting.createdAt = Date().addingTimeInterval(-6 * day)
            store.add(meeting)
        }

        if !store.recordings.contains(where: { $0.id == interviewId }) {
            // Sound and no words, as a recording made in a noisy place
            // ends up: the audio is kept and can be transcribed again.
            let name = "tour-\(interviewId.uuidString).caf"
            if writeSilence(to: RecordingStore.audioURL(named: name), seconds: 2) {
                var interview = Recording(
                    id: interviewId, title: "Interview im Hafen", duration: 4 * 60 + 3,
                    transcript: "", summary: nil, audioFileName: name, languageCode: "de-DE")
                interview.issue = .transcriptionFailed
                interview.createdAt = Date().addingTimeInterval(-3 * day)
                store.add(interview)
            }
        }

        if !store.recordings.contains(where: { $0.id == moveId }) {
            var move = Recording(
                id: moveId, title: "Umzug nach Lindau", duration: 17 * 60 + 48,
                transcript: moveTranscript, summary: moveSummary, audioFileName: nil, languageCode: "de-DE")
            move.createdAt = Date().addingTimeInterval(-1 * day)
            store.add(move)
        }
    }

    /// A short file of silence: something for the player and for "Try
    /// Again" to open.
    private static func writeSilence(to url: URL, seconds: Double) -> Bool {
        guard let format = AVAudioFormat(standardFormatWithSampleRate: 16_000, channels: 1),
              let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(16_000 * seconds))
        else { return false }
        buffer.frameLength = buffer.frameCapacity
        do {
            let file = try AVAudioFile(forWriting: url, settings: format.settings)
            try file.write(from: buffer)
            return true
        } catch {
            return false
        }
    }
}
#endif
