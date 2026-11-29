import SwiftUI

@main
struct ParoleApp: App {
    @StateObject private var controleur = Controleur.shared
    @Environment(\.scenePhase) private var phase

    var body: some Scene {
        WindowGroup {
            Accueil()
                .environmentObject(controleur)
                .onOpenURL { controleur.ouvrir($0) }
                .task { await controleur.preparerModele() }
        }
    }
}
