//
//  RecordingAudio.swift
//  AIGoodbye
//
//  The recorder's audio files: how they survive a crash.
//
//  Until 4.0 the recorder wrote an `.m4a` directly. An MPEG-4 file keeps
//  the table that says where its audio is at the very end, written when the
//  file is closed. A recording that ended in a crash, a memory kill or a
//  force-quit never closed its file, so the audio "recovered" afterwards
//  could not be opened by anything: measured on the Mac with the recorder's
//  own settings, an hour of AAC killed without closing was 24 MB that no
//  player would read.
//
//  So the capture is now written as an AAC stream (`.aac`, ADTS): every
//  packet carries its own header and nothing has to be written at the end.
//  The same hour, killed the same way, reads back complete. A stream has no
//  index, though - players guess its length from the bit rate and get it
//  badly wrong (68 seconds shown for 30) - so once a recording is finished
//  or recovered its packets are copied, without re-encoding, into an
//  ordinary `.m4a` (a quarter of a second for an hour). If that copy fails
//  the stream itself is kept; it still plays.
//

import Foundation
import AudioToolbox
import AVFoundation
import os

nonisolated enum RecordingAudio {

    /// The extension of a capture in progress.
    static let captureExtension = "aac"
    /// The extension of finished audio.
    static let finishedExtension = "m4a"

    enum RewrapError: Error, Equatable {
        case cannotOpen(OSStatus)
        case unknownFormat(OSStatus)
        case cannotCreate(OSStatus)
        case readFailed(OSStatus)
        case writeFailed(OSStatus)
        /// The capture holds no complete packet.
        case empty
    }

    /// Turn a capture into finished audio and return the file name to
    /// store: the `.m4a` when the copy worked (the capture is then
    /// deleted), otherwise the name it was given. Never throws and never
    /// deletes the capture unless its copy is complete - this runs on
    /// recordings that have already survived a crash.
    static func finishCapture(named name: String, in directory: URL) -> String {
        guard (name as NSString).pathExtension.lowercased() == captureExtension else { return name }
        let source = directory.appendingPathComponent(name)
        let finishedName = (name as NSString).deletingPathExtension + "." + finishedExtension
        let destination = directory.appendingPathComponent(finishedName)
        do {
            try rewrap(from: source, to: destination)
        } catch {
            RecorderLog.log.error("Could not rewrap \(name, privacy: .public): \(String(describing: error), privacy: .public)")
            try? FileManager.default.removeItem(at: destination)
            return name
        }
        protect(destination)
        do {
            try FileManager.default.removeItem(at: source)
        } catch {
            // Both copies exist; the library refers to the finished one and
            // the next launch's sweep removes the other.
            RecorderLog.log.error("Could not remove the capture \(name, privacy: .public): \(error.localizedDescription, privacy: .public)")
        }
        return finishedName
    }

    /// Encrypted while the device is locked, except for a file being
    /// written: the whole point of the recorder is recording with the
    /// screen locked, and `.complete` invalidates an open file handle
    /// seconds after the device locks.
    static func protect(_ url: URL) {
        do {
            try FileManager.default.setAttributes(
                [.protectionKey: FileProtectionType.completeUnlessOpen], ofItemAtPath: url.path
            )
        } catch {
            RecorderLog.log.error("Could not protect \(url.lastPathComponent, privacy: .public): \(error.localizedDescription, privacy: .public)")
        }
    }

    /// Copy the packets of an AAC stream into an MPEG-4 audio file, as they
    /// are. Returns the number of packets copied.
    @discardableResult
    static func rewrap(from source: URL, to destination: URL) throws -> Int64 {
        var input: AudioFileID?
        var status = AudioFileOpenURL(source as CFURL, .readPermission, kAudioFileAAC_ADTSType, &input)
        guard status == noErr, let input else { throw RewrapError.cannotOpen(status) }
        defer { AudioFileClose(input) }

        var format = AudioStreamBasicDescription()
        var size = UInt32(MemoryLayout<AudioStreamBasicDescription>.size)
        status = AudioFileGetProperty(input, kAudioFilePropertyDataFormat, &size, &format)
        guard status == noErr else { throw RewrapError.unknownFormat(status) }

        var largestPacket: UInt32 = 0
        size = UInt32(MemoryLayout<UInt32>.size)
        status = AudioFileGetProperty(input, kAudioFilePropertyPacketSizeUpperBound, &size, &largestPacket)
        guard status == noErr, largestPacket > 0 else { throw RewrapError.unknownFormat(status) }

        var output: AudioFileID?
        status = AudioFileCreateWithURL(destination as CFURL, kAudioFileM4AType, &format, .eraseFile, &output)
        guard status == noErr, let output else { throw RewrapError.cannotCreate(status) }
        var isClosed = false
        defer { if !isClosed { AudioFileClose(output) } }

        // The decoder's settings travel with the stream; an MPEG-4 file
        // wants them stated once, up front.
        var cookieSize: UInt32 = 0
        var isWritable: UInt32 = 0
        if AudioFileGetPropertyInfo(input, kAudioFilePropertyMagicCookieData, &cookieSize, &isWritable) == noErr,
           cookieSize > 0 {
            var cookie = [UInt8](repeating: 0, count: Int(cookieSize))
            if AudioFileGetProperty(input, kAudioFilePropertyMagicCookieData, &cookieSize, &cookie) == noErr {
                status = AudioFileSetProperty(output, kAudioFilePropertyMagicCookieData, cookieSize, cookie)
                guard status == noErr else { throw RewrapError.cannotCreate(status) }
            }
        }

        let packetsPerRead: UInt32 = 256
        let capacity = Int(largestPacket) * Int(packetsPerRead)
        let buffer = UnsafeMutableRawPointer.allocate(byteCount: capacity, alignment: 16)
        defer { buffer.deallocate() }
        var descriptions = [AudioStreamPacketDescription](
            repeating: AudioStreamPacketDescription(), count: Int(packetsPerRead)
        )
        var position: Int64 = 0
        while true {
            var bytes = UInt32(capacity)
            var packets = packetsPerRead
            status = AudioFileReadPacketData(input, false, &bytes, &descriptions, position, &packets, buffer)
            // The end of the file is reported together with the last
            // packets. A capture cut off by a crash ends in half a packet,
            // which the reader simply does not return.
            guard status == noErr || status == kAudioFileEndOfFileError else { throw RewrapError.readFailed(status) }
            guard packets > 0 else { break }
            status = AudioFileWritePackets(output, false, bytes, descriptions, position, &packets, buffer)
            guard status == noErr else { throw RewrapError.writeFailed(status) }
            position += Int64(packets)
        }
        guard position > 0 else { throw RewrapError.empty }

        // The encoder's lead-in (2112 samples for AAC) is not sound. Said
        // here so that the file's length and its subtitle times are those of
        // the audio. Best effort: without it the file is 44 ms longer.
        let priming: Int32 = 2112
        var table = AudioFilePacketTableInfo(
            mNumberValidFrames: max(position * Int64(format.mFramesPerPacket) - Int64(priming), 0),
            mPrimingFrames: priming,
            mRemainderFrames: 0
        )
        _ = AudioFileSetProperty(output, kAudioFilePropertyPacketTableInfo,
                                 UInt32(MemoryLayout<AudioFilePacketTableInfo>.size), &table)

        isClosed = true
        status = AudioFileClose(output)
        guard status == noErr else { throw RewrapError.writeFailed(status) }
        return position
    }

    /// The length of an audio file in seconds, read from its packets (never
    /// a player's estimate). Nil when it cannot be opened.
    static func duration(of url: URL) -> TimeInterval? {
        guard let file = try? AVAudioFile(forReading: url) else { return nil }
        let rate = file.fileFormat.sampleRate
        guard rate > 0 else { return nil }
        return Double(file.length) / rate
    }
}
