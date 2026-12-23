//
//  TranscriptFollowTests.swift
//  AIGoodbyeTests
//
//  When the chat's transcript lets go of a reader who scrolls up while an
//  answer is written, and when it takes them back: the cases that came
//  from real use (an iPad's trackpad could not get away from the answer,
//  a table arriving must not stop the following) as measurements of a
//  scroll view, without one.
//

import Testing
import CoreGraphics
@testable import AIGoodbye

struct TranscriptFollowTests {

    /// A transcript of 3000 pt in a view of 700 pt with a composer of
    /// 100 pt over its end, scrolled `fromEnd` points up from the end.
    private func sample(
        fromEnd: CGFloat, content: CGFloat = 3000, container: CGFloat = 700, composer: CGFloat = 100
    ) -> TranscriptFollow.Sample {
        TranscriptFollow.Sample(
            offset: content + composer - container - fromEnd,
            contentHeight: content, containerHeight: container, topInset: 60, bottomInset: composer)
    }

    @Test func theEndIsWhereNothingIsBelow() {
        #expect(sample(fromEnd: 0).distanceFromEnd == 0)
        #expect(sample(fromEnd: 240).distanceFromEnd == 240)
        #expect(sample(fromEnd: 0).isScrollable)
    }

    // MARK: Letting go

    @Test func scrollingUpByAnyMeansLetsGo() {
        // A wheel's step, a finger, a key: the transcript moved up and
        // nothing else changed.
        #expect(TranscriptFollow.pinned(isPinned: true, from: sample(fromEnd: 0), to: sample(fromEnd: 40)) == false)
        #expect(TranscriptFollow.pinned(isPinned: true, from: sample(fromEnd: 10), to: sample(fromEnd: 17)) == false)
    }

    @Test func aFewPointsAreNotLeaving() {
        // The return from a pull past the end, a layout pass's rounding.
        #expect(TranscriptFollow.pinned(isPinned: true, from: sample(fromEnd: -30), to: sample(fromEnd: 0)) == nil)
        #expect(TranscriptFollow.pinned(isPinned: true, from: sample(fromEnd: 0), to: sample(fromEnd: 6)) == nil)
    }

    @Test func anAnswerGrowingDoesNotLetGo() {
        // A table arrives: 400 pt more content, the offset where it was.
        let before = sample(fromEnd: 0)
        var after = before
        after.contentHeight += 400
        #expect(after.distanceFromEnd == 400)
        #expect(TranscriptFollow.pinned(isPinned: true, from: before, to: after) == nil)
        // And the scroll that follows it goes down, not up.
        #expect(TranscriptFollow.pinned(isPinned: true, from: after, to: sample(fromEnd: 0, content: 3400)) == nil)
    }

    @Test func theScrollViewCorrectingItselfDoesNotLetGo() {
        let before = sample(fromEnd: 0)
        // The finished answer is shorter than the streamed one with its
        // typing dots: the content shrinks and the offset with it.
        #expect(TranscriptFollow.pinned(isPinned: true, from: before, to: sample(fromEnd: 0, content: 2900)) == nil)
        var mid = sample(fromEnd: 0, content: 2900)
        mid.offset = before.offset
        #expect(TranscriptFollow.pinned(isPinned: true, from: mid, to: sample(fromEnd: 0, content: 2900)) == nil)
        // The keyboard goes away: more room, and the offset drops by it.
        #expect(TranscriptFollow.pinned(isPinned: true, from: sample(fromEnd: 0, container: 400), to: sample(fromEnd: 0)) == nil)
        // The composer loses its second line.
        #expect(TranscriptFollow.pinned(isPinned: true, from: sample(fromEnd: 0, composer: 140), to: sample(fromEnd: 0)) == nil)
        // Even when the correction lands far from the end.
        #expect(TranscriptFollow.pinned(isPinned: true, from: sample(fromEnd: 0, composer: 140), to: sample(fromEnd: 80)) == nil)
    }

    @Test func aChatShorterThanTheScreenIsNeverLetGo() {
        // A pull on it is a rubber band.
        let short = TranscriptFollow.Sample(offset: -60, contentHeight: 300, containerHeight: 700, topInset: 60, bottomInset: 100)
        var pulled = short
        pulled.offset = -120
        #expect(!short.isScrollable)
        #expect(TranscriptFollow.pinned(isPinned: true, from: short, to: pulled) == nil)
    }

    // MARK: Taking back

    @Test func comingBackToTheEndFollowsAgain() {
        #expect(TranscriptFollow.pinned(isPinned: false, from: sample(fromEnd: 300), to: sample(fromEnd: 20)) == true)
        // Also for a reader who never went further than a few lines: the
        // old rule only noticed a return across a line 120 pt up.
        #expect(TranscriptFollow.pinned(isPinned: false, from: sample(fromEnd: 40), to: sample(fromEnd: 0)) == true)
    }

    @Test func movingDownWithoutArrivingDoesNotFollowYet() {
        #expect(TranscriptFollow.pinned(isPinned: false, from: sample(fromEnd: 900), to: sample(fromEnd: 500)) == nil)
    }

    @Test func aReaderWhoStaysPutIsLeftAlone() {
        // The answer grows under a reader who has let go: nothing moved.
        let reading = sample(fromEnd: 20)
        var grown = reading
        grown.contentHeight += 200
        #expect(TranscriptFollow.pinned(isPinned: false, from: reading, to: grown) == nil)
        // Scrolling further up changes nothing either.
        #expect(TranscriptFollow.pinned(isPinned: false, from: sample(fromEnd: 20), to: sample(fromEnd: 200)) == nil)
    }

    @Test func theEndIsWhereItWasMeasuredNotWhereItIsReported() {
        // The scroll view reports 100 pt under the last line and scrolls
        // by none of them: at its end the last line is at the lower edge.
        let end = TranscriptFollow.Sample(offset: 2300, contentHeight: 3000, containerHeight: 700, topInset: 60, bottomInset: 100)
        #expect(end.endInsetAtTheEnd == 0)
        #expect(end.distanceFromEnd == 100, "by the reported inset the end is a composer's height away from itself")
        var above = end
        above.offset = 2000
        // Scrolling back down to it: followed again with the measured
        // end, never with the reported one.
        #expect(TranscriptFollow.pinned(isPinned: false, from: above, to: end) == nil)
        #expect(TranscriptFollow.pinned(isPinned: false, from: above, to: end, endInset: 0) == true)
        // And the return from a pull past the end lets nobody go.
        var pulled = end
        pulled.offset = 2340
        #expect(TranscriptFollow.pinned(isPinned: true, from: pulled, to: end, endInset: 0) == nil)
        #expect(TranscriptFollow.pinned(isPinned: true, from: end, to: above, endInset: 0) == false)
    }

    @Test func leavingAndReturningDoNotOverlap() {
        // One movement cannot both let go and take back.
        #expect(TranscriptFollow.leaveDistance < TranscriptFollow.returnDistance)
        let up = TranscriptFollow.pinned(isPinned: true, from: sample(fromEnd: 0), to: sample(fromEnd: 20))
        #expect(up == false)
        #expect(TranscriptFollow.pinned(isPinned: false, from: sample(fromEnd: 0), to: sample(fromEnd: 20)) == nil)
    }
}
