//
//  TranscriptFollow.swift
//  AIGoodbye
//
//  When the chat's transcript follows an answer being written, and when
//  it leaves its reader alone.
//
//  The transcript is "pinned" while it follows: every piece of a streamed
//  answer scrolls it to its end. A reader who scrolls up to read
//  something again has to be let go at once, and taken back when they
//  return to the end.
//
//  Until 4.0 the letting go was a drag gesture (a finger) and, on a Mac
//  only, the scroll view's phase. An iPad with a trackpad or a mouse has
//  neither: its wheel scrolls without a drag, so every word of the answer
//  pulled the reader back down. And a reader let go within a few lines of
//  the end was never taken back, because the return was noticed only on
//  crossing a line 120 pt above the end, which they had never left.
//
//  So the decision is taken from what every way of scrolling has in
//  common, a finger, a trackpad, a wheel, the keyboard, VoiceOver, a tap
//  on the status bar: the transcript moved, and nothing else about it
//  changed. It is a function of two measurements, so it can be tested
//  without a scroll view.
//

import SwiftUI

enum TranscriptFollow {

    /// What the scroll view says about itself at one moment.
    struct Sample: Equatable {
        /// How far the content is scrolled.
        var offset: CGFloat
        var contentHeight: CGFloat
        var containerHeight: CGFloat
        /// What covers the content's ends: the bars above, the composer
        /// below.
        var topInset: CGFloat
        var bottomInset: CGFloat

        /// How far the last line is below the end of what shows: zero at
        /// the end, larger the further up the reader is. Negative while
        /// the transcript is pulled past its end.
        var distanceFromEnd: CGFloat {
            distanceFromEnd(endInset: bottomInset)
        }

        /// The same, with the room under the last line as it was measured
        /// (`endInset(atTheEnd:)`) instead of as the scroll view reports
        /// it.
        func distanceFromEnd(endInset: CGFloat) -> CGFloat {
            contentHeight + endInset - containerHeight - offset
        }

        /// The room under the last line, taken from a transcript that is
        /// known to stand at its end (it has just been scrolled there).
        /// The inset the scroll view reports is not always the one it
        /// scrolls by: with the composer floating over the transcript's
        /// end the two differed, the end seemed a composer's height away
        /// from itself, and a reader who scrolled back down to it was
        /// never followed again.
        var endInsetAtTheEnd: CGFloat {
            offset + containerHeight - contentHeight
        }

        /// Whether there is anywhere to scroll to. A pull on a chat
        /// shorter than the screen is a rubber band, not a wish to stop
        /// following.
        var isScrollable: Bool {
            contentHeight + topInset + bottomInset > containerHeight + 1
        }
    }

    /// Further than this from the end after moving up, and the reader has
    /// left. More than the rounding of a layout pass and less than a line
    /// of text.
    static let leaveDistance: CGFloat = 16
    /// As near as this to the end after moving down, and the reader is
    /// back.
    static let returnDistance: CGFloat = 24

    /// Whether the transcript follows the answer after it went from `old`
    /// to `new`; nil when the change says nothing about what the reader
    /// wants.
    ///
    /// Only a move with everything else unchanged is the reader's: when
    /// the content shrank (an answer finished and lost its typing dots),
    /// the keyboard came or went, or the composer grew by a line, the
    /// scroll view corrects its own offset, and nobody asked to stop
    /// following. A large piece of content arriving (a table, a code
    /// block) moves nothing by itself, so it never lets go either.
    ///
    /// - Parameter endInset: the room under the last line as measured at
    ///   the end (`Sample.endInsetAtTheEnd`); nil until there is one, and
    ///   the scroll view's own figure is used.
    static func pinned(isPinned: Bool, from old: Sample, to new: Sample, endInset: CGFloat? = nil) -> Bool? {
        let distance = new.distanceFromEnd(endInset: endInset ?? new.bottomInset)
        guard abs(new.containerHeight - old.containerHeight) < 0.5,
              abs(new.topInset - old.topInset) < 0.5,
              abs(new.bottomInset - old.bottomInset) < 0.5 else { return nil }
        if isPinned {
            // Up, with the content as tall as it was or taller.
            guard new.offset < old.offset - 0.5,
                  new.contentHeight > old.contentHeight - 0.5,
                  new.isScrollable,
                  distance > leaveDistance else { return nil }
            return false
        }
        // Down, and at the end.
        guard new.offset > old.offset + 0.5, distance <= returnDistance else { return nil }
        return true
    }
}

extension TranscriptFollow.Sample {
    init(_ geometry: ScrollGeometry) {
        self.init(
            offset: geometry.contentOffset.y,
            contentHeight: geometry.contentSize.height,
            containerHeight: geometry.containerSize.height,
            topInset: geometry.contentInsets.top,
            bottomInset: geometry.contentInsets.bottom
        )
    }
}
