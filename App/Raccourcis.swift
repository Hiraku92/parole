import AppIntents

/// Action « Dicter » : à mettre sur le bouton Action (Réglages › Bouton Action › Raccourci › Parole).
/// Premier appui : la dictée démarre. Deuxième appui : elle s'arrête et le texte part dans le clavier.
struct DicterIntent: AppIntent {
    static let title: LocalizedStringResource = "Dicter avec Parole"
    static let description = IntentDescription("Lance une dictée, ou l'arrête si elle est en cours.")
    static let openAppWhenRun: Bool = true

    @MainActor
    func perform() async throws -> some IntentResult {
        Controleur.shared.basculer()
        return .result()
    }
}

struct RaccourcisParole: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: DicterIntent(),
            phrases: ["Dicter avec \(.applicationName)", "Dictée \(.applicationName)"],
            shortTitle: "Dicter",
            systemImageName: "mic.fill")
    }
}
