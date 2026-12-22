//
//  PersonaStoreTests.swift
//  AIGoodbyeTests
//
//  Personas: the built-in ones, the user's own, which one is selected, and
//  what of that survives a relaunch. On UserDefaults of its own.
//

import Foundation
import Testing
@testable import AIGoodbye

@MainActor
struct PersonaStoreTests {

    /// A store on fresh defaults, and the defaults to relaunch it on.
    private static func setup() -> (store: PersonaStore, defaults: UserDefaults) {
        let defaults = MemoryTestSupport.defaults()
        return (PersonaStore(defaults: defaults), defaults)
    }

    private static let planner = Persona(name: "Reiseplaner", instructions: "Plane kurze Wege und nenne Fahrzeiten.", symbol: "map")

    @Test func theBuiltInPersonasAreAlwaysThereUnderTheSameIds() {
        let builtIns = Persona.builtIns
        #expect(builtIns.count == 6)
        #expect(builtIns.allSatisfy { $0.isBuiltIn })
        #expect(Set(builtIns.map(\.id)).count == 6)
        // The ids are what a project's persona and the selection are stored
        // by: they must not change between launches or versions.
        #expect(builtIns.map(\.id.uuidString) == (1...6).map { "00000000-0000-0000-0000-0000000000A\($0)" })
        #expect(Persona.builtIns.map(\.id) == builtIns.map(\.id))
        // The first is the plain assistant: no instructions of its own.
        #expect(builtIns[0].instructions.isEmpty)
        #expect(builtIns[0].name == L10n.text("General Assistant"))
        #expect(builtIns.dropFirst().allSatisfy { !$0.instructions.isEmpty })
        #expect(builtIns.allSatisfy { !$0.name.isEmpty && !$0.symbol.isEmpty })
    }

    @Test func aNewStoreHasNoPersonasOfItsOwnAndNothingSelected() {
        let (store, _) = Self.setup()
        #expect(store.custom.isEmpty)
        #expect(store.all.map(\.id) == Persona.builtIns.map(\.id))
        #expect(store.selectedId == nil)
        #expect(store.selected == nil)
        #expect(store.activeInstructions.isEmpty)
    }

    @Test func aPersonaOfTheUsersIsKeptAcrossARelaunch() {
        let (store, defaults) = Self.setup()
        store.add(Self.planner)
        #expect(store.custom == [Self.planner])
        #expect(store.all.count == 7)
        #expect(store.all.last == Self.planner)
        #expect(!Self.planner.isBuiltIn)

        let relaunched = PersonaStore(defaults: defaults)
        #expect(relaunched.custom == [Self.planner])
        // Another device's store knows nothing of it.
        #expect(Self.setup().store.custom.isEmpty)
    }

    @Test func selectingAPersonaGivesItsInstructionsAndIsRemembered() {
        let (store, defaults) = Self.setup()
        store.add(Self.planner)
        store.selectedId = Self.planner.id
        #expect(store.selected == Self.planner)
        #expect(store.activeInstructions == "Plane kurze Wege und nenne Fahrzeiten.")

        let relaunched = PersonaStore(defaults: defaults)
        #expect(relaunched.selectedId == Self.planner.id)
        #expect(relaunched.activeInstructions == "Plane kurze Wege und nenne Fahrzeiten.")

        // A built-in one.
        let editor = Persona.builtIns[1]
        relaunched.selectedId = editor.id
        #expect(relaunched.selected?.id == editor.id)
        #expect(relaunched.activeInstructions == editor.instructions)
        #expect(!relaunched.activeInstructions.isEmpty)
        // The plain assistant: selected, and adds nothing to the prompt.
        relaunched.selectedId = Persona.builtIns[0].id
        #expect(relaunched.selected?.id == Persona.builtIns[0].id)
        #expect(relaunched.activeInstructions.isEmpty)
        // Back to none.
        relaunched.selectedId = nil
        #expect(PersonaStore(defaults: defaults).selectedId == nil)
    }

    @Test func aSelectionThatPointsNowhereBehavesAsNone() {
        let (store, defaults) = Self.setup()
        store.selectedId = UUID()
        #expect(store.selected == nil)
        #expect(store.activeInstructions.isEmpty)
        // Stored text that is not an id at all.
        defaults.set("kein Bezeichner", forKey: "persona_selected")
        let relaunched = PersonaStore(defaults: defaults)
        #expect(relaunched.selectedId == nil)
        #expect(relaunched.selected == nil)
    }

    @Test func editingChangesThePersonaInPlace() {
        let (store, defaults) = Self.setup()
        let other = Persona(name: "Lektorin", instructions: "Kürze jeden Satz.", symbol: "pencil")
        store.add(Self.planner)
        store.add(other)
        store.selectedId = Self.planner.id

        var edited = Self.planner
        edited.name = "Reiseplanerin"
        edited.instructions = "Plane kurze Wege."
        store.update(edited)
        #expect(store.custom.map(\.name) == ["Reiseplanerin", "Lektorin"])
        #expect(store.activeInstructions == "Plane kurze Wege.")
        #expect(PersonaStore(defaults: defaults).custom == [edited, other])

        // A persona the store does not have is not added by an update, and
        // a built-in one cannot be edited this way.
        store.update(Persona(name: "Fremd", instructions: "x", symbol: "star"))
        var builtIn = Persona.builtIns[1]
        builtIn.instructions = "Etwas anderes."
        store.update(builtIn)
        #expect(store.custom.count == 2)
        #expect(store.all.first { $0.id == builtIn.id }?.instructions == Persona.builtIns[1].instructions)
    }

    @Test func deletingTheSelectedPersonaSelectsNone() {
        let (store, defaults) = Self.setup()
        let other = Persona(name: "Lektorin", instructions: "Kürze jeden Satz.", symbol: "pencil")
        store.add(Self.planner)
        store.add(other)

        // Deleting another one leaves the selection alone.
        store.selectedId = Self.planner.id
        store.delete(other)
        #expect(store.custom == [Self.planner])
        #expect(store.selectedId == Self.planner.id)

        store.delete(Self.planner)
        #expect(store.custom.isEmpty)
        #expect(store.selectedId == nil)
        #expect(store.activeInstructions.isEmpty)
        let relaunched = PersonaStore(defaults: defaults)
        #expect(relaunched.custom.isEmpty)
        #expect(relaunched.selectedId == nil)

        // Deleting what is not there, or a built-in one, does nothing.
        relaunched.delete(other)
        relaunched.delete(Persona.builtIns[2])
        #expect(relaunched.all.count == 6)
    }

    @Test func storedPersonasThatDoNotReadLeaveTheStoreUsable() {
        let defaults = MemoryTestSupport.defaults()
        defaults.set(Data("kaputt".utf8), forKey: "personas_custom")
        let store = PersonaStore(defaults: defaults)
        #expect(store.custom.isEmpty)
        #expect(store.all.count == 6)
        store.add(Self.planner)
        #expect(PersonaStore(defaults: defaults).custom == [Self.planner])
    }
}
