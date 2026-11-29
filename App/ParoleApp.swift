import SwiftUI

@main
struct ParoleApp: App {
    @StateObject private var controleur = Controleur.shared
    @Environment(\.scenePhase) private var phase

    init() {
        // Une exception Objective-C (micro, audio…) est notée avant le plantage, pour le diagnostic.
        NSSetUncaughtExceptionHandler { exception in
            Partage.shared.noter("PLANTAGE \(exception.name.rawValue) : \(exception.reason ?? "?")")
        }
    }

    var body: some Scene {
        WindowGroup {
            Accueil()
                .environmentObject(controleur)
                .onOpenURL { controleur.ouvrir($0) }
                .task { await controleur.preparerModele() }
        }
    }
}
