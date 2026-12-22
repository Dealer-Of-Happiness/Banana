//
//  MacSupportTests.swift
//  AIGoodbyeTests
//
//  The Mac app's rules that are plain functions: the window's sizes and
//  which dropped files the chat and a project take. They are compiled on every platform, so these run on the
//  iOS Simulator as well as on the Mac.
//

import Foundation
import SwiftUI
import UniformTypeIdentifiers
import Testing
@testable import AIGoodbye

@MainActor
struct MacSupportTests {

    // MARK: - Window

    @Test func aWindowSizeSurvivesBeingStored() {
        let size = CGSize(width: 1234.4, height: 801.6)
        #expect(MacWindow.encode(size) == "1234x802")
        #expect(MacWindow.decode(MacWindow.encode(size)) == CGSize(width: 1234, height: 802))
    }

    @Test func aFirstLaunchOpensAtTheDefaultSize() {
        #expect(MacWindow.openingSize(stored: nil) == MacWindow.defaultSize)
        #expect(MacWindow.openingSize(stored: "900x640") == CGSize(width: 900, height: 640))
    }

    @Test func aDamagedOrImpossibleStoredSizeIsIgnored() {
        for stored in ["", "wide", "900", "900x", "x640", "900x640x2", "-900x640", "0x0", "nanxnan"] {
            #expect(MacWindow.decode(stored) == nil, "\(stored)")
            #expect(MacWindow.openingSize(stored: stored) == MacWindow.defaultSize, "\(stored)")
        }
        // Below the smallest window, and beyond any display.
        #expect(MacWindow.decode("300x400") == nil)
        #expect(MacWindow.decode("479x560") == nil)
        #expect(MacWindow.decode("480x560") == MacWindow.minimumSize)
        #expect(MacWindow.decode("90000x640") == nil)
    }

    @Test func theDefaultWindowShowsTheSidebarAndTheMinimumDoesNot() {
        // The default is wide enough for the list beside the chat; the
        // minimum is the chat alone with the list as a drawer.
        #expect(MainView.usesSidebar(sizeClass: .regular, width: MacWindow.defaultSize.width))
        #expect(!MainView.usesSidebar(sizeClass: .regular, width: MacWindow.minimumSize.width))
        #expect(MacWindow.minimumSize.width < MacWindow.defaultSize.width)
        #expect(MacWindow.minimumSize.height < MacWindow.defaultSize.height)
    }

    // MARK: - Dropped files

    @Test func picturesAndDocumentsAreTakenAndTheRestIsNot() {
        #expect(MacDrop.kind(forTypeIdentifiers: [UTType.png.identifier]) == .image)
        #expect(MacDrop.kind(forTypeIdentifiers: [UTType.heic.identifier]) == .image)
        #expect(MacDrop.kind(forTypeIdentifiers: [UTType.pdf.identifier]) == .document)
        #expect(MacDrop.kind(forTypeIdentifiers: [UTType.plainText.identifier]) == .document)
        #expect(MacDrop.kind(forTypeIdentifiers: [UTType.html.identifier]) == .document)
        #expect(MacDrop.kind(forTypeIdentifiers: [UTType.json.identifier]) == .document)
        #expect(MacDrop.kind(forTypeIdentifiers: [UTType.swiftSource.identifier]) == .document)
        #expect(MacDrop.kind(forTypeIdentifiers: [UTType.rtf.identifier]) == .document)

        #expect(MacDrop.kind(forTypeIdentifiers: [UTType.mpeg4Movie.identifier]) == nil)
        #expect(MacDrop.kind(forTypeIdentifiers: [UTType.zip.identifier]) == nil)
        #expect(MacDrop.kind(forTypeIdentifiers: [UTType.application.identifier]) == nil)
        #expect(MacDrop.kind(forTypeIdentifiers: []) == nil)
        #expect(MacDrop.kind(forTypeIdentifiers: ["not a type identifier"]) == nil)
    }

    @Test func aPictureDraggedOutOfABrowserIsAPictureNotItsAddress() {
        // A browser offers the picture, its address and a title together.
        let offered = [UTType.url.identifier, UTType.utf8PlainText.identifier, UTType.jpeg.identifier]
        #expect(MacDrop.kind(forTypeIdentifiers: offered) == .image)
        #expect(MacDrop.loadIdentifier(forTypeIdentifiers: offered, kind: .image) == UTType.jpeg.identifier)
    }

    @Test func theBytesAreLoadedAsTheFirstTypeOfTheWantedKind() {
        let pdf = [UTType.fileURL.identifier, UTType.pdf.identifier]
        #expect(MacDrop.loadIdentifier(forTypeIdentifiers: pdf, kind: .document) == UTType.pdf.identifier)
        #expect(MacDrop.loadIdentifier(forTypeIdentifiers: pdf, kind: .image) == nil)
        // A bare file reference with no content type says nothing about
        // what the file is: not taken.
        #expect(MacDrop.kind(forTypeIdentifiers: [UTType.fileURL.identifier]) == nil)
    }

    @Test func aFileOnlyPointedAtIsJudgedByItsName() {
        #expect(MacDrop.kind(forFileNamed: "Rental agreement Bregenz.pdf") == .document)
        #expect(MacDrop.kind(forFileNamed: "notes.MD") == .document)
        #expect(MacDrop.kind(forFileNamed: "page.html") == .document)
        #expect(MacDrop.kind(forFileNamed: "holiday.HEIC") == .image)
        #expect(MacDrop.kind(forFileNamed: "clip.mov") == nil)
        #expect(MacDrop.kind(forFileNamed: "archive.zip") == nil)
        #expect(MacDrop.kind(forFileNamed: "no extension") == nil)
    }

    @Test func aDroppedFileKeepsItsNameAndGetsAnExtensionWhenItHasNone() {
        #expect(MacDrop.fileName(suggested: "Offer Lindau.pdf", typeIdentifier: UTType.pdf.identifier) == "Offer Lindau.pdf")
        #expect(MacDrop.fileName(suggested: "Notes", typeIdentifier: UTType.plainText.identifier) == "Notes.txt")
        #expect(MacDrop.fileName(suggested: nil, typeIdentifier: UTType.png.identifier) == "Dropped file.png")
        #expect(MacDrop.fileName(suggested: "   ", typeIdentifier: UTType.pdf.identifier) == "Dropped file.pdf")
        // Never a path: only the last component is kept.
        #expect(MacDrop.fileName(suggested: "../../Library/Preferences/x.txt", typeIdentifier: UTType.plainText.identifier) == "x.txt")
        #expect(MacDrop.fileName(suggested: "..", typeIdentifier: UTType.plainText.identifier) == "Dropped file.txt")
    }

    // MARK: - Device

    @Test func theMacAppCountsAsAMacForModelsAndWording() {
        // The Mac app (Mac Catalyst) is a Mac to everything that asks:
        // the memory budget for models, "this Mac" in messages, Return
        // sending a message. The iPhone and iPad app is not.
        #if targetEnvironment(macCatalyst)
        #expect(DeviceCapability.isMac)
        #expect(DeviceCapability.kind == .mac)
        #else
        #expect(DeviceCapability.isMac == ProcessInfo.processInfo.isiOSAppOnMac)
        #endif
    }
}
