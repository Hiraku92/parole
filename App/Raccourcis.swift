import AppIntents

/// « Dicter » sur le bouton Action : l'enregistrement démarre SANS ouvrir l'app (Dynamic Island),
/// un second appui l'arrête ; le texte part dans le clavier Parole et dans le presse-papiers.
struct DicterIntent: AudioRecordingIntent {
    static let title: LocalizedStringResource = "Dicter avec Parole"
    static let description = IntentDescription("Lance une dictée sans quitter l'app en cours, ou l'arrête si elle est en cours.")
    @MainActor
    func perform() async throws -> some IntentResult {
        Partage.shared.noter("Bouton Action : début")
        await Controleur.shared.basculerAsync()
        Partage.shared.noter("Bouton Action : fin, état \(Controleur.shared.etat.rawValue)")
        return .result()
    }
}

/// Variante qui ouvre Parole (pour voir le texte, changer de mode…).
struct OuvrirEtDicterIntent: AppIntent {
    static let title: LocalizedStringResource = "Ouvrir Parole et dicter"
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
        AppShortcut(
            intent: OuvrirEtDicterIntent(),
            phrases: ["Ouvrir \(.applicationName) et dicter"],
            shortTitle: "Ouvrir et dicter",
            systemImageName: "waveform")
    }
}
