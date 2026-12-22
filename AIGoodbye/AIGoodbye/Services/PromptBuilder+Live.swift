//
//  PromptBuilder+Live.swift
//  AIGoodbye
//
//  `PromptBuilder` fed from the app's stores. Apart from the builder
//  itself, which is pure and also compiled into the Mac evaluation harness
//  (`evals/README.md`), where there is no `AIModel` and no store.
//

import Foundation

extension PromptBuilder.Tier {

    /// The tier of a model in the app's catalog; Apple Intelligence (and
    /// no model at all) is `standard`.
    @MainActor
    static func tier(for model: AIModel?) -> PromptBuilder.Tier {
        guard let model else { return .standard }
        return tier(sizeBytes: model.sizeBytes, huggingFaceId: model.huggingFaceId, isMacClass: model.isMacClass)
    }
}

extension PromptBuilder {

    /// The input for a message in the running app: the persona (the
    /// project's own when it has one, else the selected one), the project's
    /// instructions and document names, and the facts the chat may use.
    ///
    /// - Parameter folder: the conversation's folder, when it is in one.
    @MainActor
    static func liveInput(
        question: String,
        appLanguage: AppLanguage,
        model: AIModel?,
        windowTokens: Int,
        folder: (id: UUID, name: String)?,
        summary: String? = nil,
        recalled: [ChatRecall.Exchange] = [],
        memory: MemoryStore? = nil,
        projects: ProjectStore? = nil,
        personas: PersonaStore? = nil
    ) -> Input {
        // Nil is the app's own store. Not a default value: this type is
        // not on the main actor, and a default is evaluated outside it.
        let memory = memory ?? .shared
        let projects = projects ?? .shared
        let personas = personas ?? .shared
        var project: Project?
        var persona = personas.activeInstructions
        if let folder {
            let settings = projects.settings(for: folder.id)
            project = Project(id: folder.id, name: folder.name, instructions: settings.instructions,
                              documentNames: settings.documents.map(\.name))
            if let own = projects.persona(for: folder.id, among: personas.all) {
                persona = own.instructions
            }
        }
        return Input(
            question: question, appLanguage: appLanguage, tier: Tier.tier(for: model), windowTokens: windowTokens,
            persona: persona, project: project, facts: memory.factsVisible(inProject: folder?.id),
            summary: summary, recalled: recalled)
    }
}
