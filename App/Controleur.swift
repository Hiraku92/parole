import ActivityKit
import AVFoundation
import SwiftUI
import UIKit

/// Chef d'orchestre de l'app : micro, transcription, mise en forme, échanges avec le clavier.
@MainActor
final class Controleur: ObservableObject {
    static let shared = Controleur()

    @Published private(set) var etat: EtatDictee = .inactif
    @Published private(set) var niveau: Float = 0
    @Published var texte: String = ""
    @Published private(set) var brut: String = ""
    /// Temps entre « stop » et le texte reconnu, puis durée de la relecture IA.
    @Published private(set) var dureeReconnaissance: TimeInterval = 0
    @Published private(set) var dureeRelecture: TimeInterval = 0
    @Published private(set) var progressionModele: Double = 1
    @Published private(set) var messageModele: String = ""
    @Published var erreur: String?
    /// Vrai quand la dictée a été lancée depuis le clavier : on invite à revenir dans l'app d'origine.
    @Published private(set) var depuisClavier = false
    @Published var reglages: Reglages = Partage.shared.reglages {
        didSet { if reglages != oldValue { Partage.shared.reglages = reglages } }
    }

    private(set) var dernierAudio: [Float] = []
    private(set) var dernierFichier: URL?

    private let enregistreur = Enregistreur()
    private let signaux = EcouteSignaux()
    private var minuteurSession: Timer?
    private var minuteurPouls: Timer?
    private var minuteurPauses: Timer?
    private var derniereEcritureNiveau = Date.distantPast
    private var activite: Activity<DicteeActivite>?

    // Transcription au fil de l'eau : chaque pause envoie le morceau précédent au modèle
    // pendant que l'on continue de parler ; au « stop », il ne reste que la fin à traiter.
    private var debutMorceau = 0
    private var morceaux: [Task<String, Never>] = []

    private init() {
        enregistreur.surNiveau = { [weak self] n in
            Task { @MainActor in self?.recevoirNiveau(n) }
        }
        signaux.ecouter(.demarrer) { [weak self] in self?.demarrer(depuisClavier: true) }
        signaux.ecouter(.arreter) { [weak self] in self?.arreter() }
        signaux.ecouter(.annuler) { [weak self] in self?.annuler() }
        signaux.ecouter(.couperMicro) { [weak self] in self?.finirSession() }
        Partage.shared.noter("Lancement de l'app (\(UIApplication.shared.applicationState == .background ? "arrière-plan" : "premier plan"))")
        Partage.shared.etat = .inactif
        // Passage unique à Parakeet (bien plus rapide que Whisper large) pour les installations existantes.
        if !UserDefaults.standard.bool(forKey: "migrationParakeet") {
            UserDefaults.standard.set(true, forKey: "migrationParakeet")
            reglages.moteur = .parakeet
        }
    }

    // MARK: - Modèle

    func preparerModele() async {
        // Si le chargement précédent a fait fermer l'app, on passe au modèle plus léger.
        let defauts = UserDefaults.standard
        if let plante = defauts.string(forKey: "chargementEnCours"), plante == reglages.moteur.rawValue,
           reglages.moteur == .whisperLarge {
            reglages.moteur = .whisperTurbo
            erreur = "Le modèle large-v3 n'a pas pu se charger : je suis passé au modèle turbo. Tu peux réessayer le large dans Réglages."
        }
        let moteur = reglages.moteur
        if await Transcripteur.shared.estPret(moteur) { return }
        defauts.set(moteur.rawValue, forKey: "chargementEnCours")
        defer { defauts.removeObject(forKey: "chargementEnCours") }
        progressionModele = 0
        do {
            try await Transcripteur.shared.preparer(moteur) { p, message in
                Task { @MainActor in
                    self.progressionModele = p
                    self.messageModele = message
                }
            }
            progressionModele = 1
        } catch {
            progressionModele = 1
            self.erreur = "Impossible de préparer le modèle : \(error.localizedDescription)"
        }
    }

    // MARK: - Dictée

    func basculer() {
        etat == .enregistrement ? arreter() : demarrer(depuisClavier: false)
    }

    /// Pour le bouton Action : attend que le micro soit vraiment parti avant de rendre la main.
    func basculerAsync() async {
        if etat == .enregistrement { arreter() } else { await demarrerAsync(depuisClavier: false) }
    }

    func demarrer(depuisClavier: Bool) {
        Task { await demarrerAsync(depuisClavier: depuisClavier) }
    }

    func demarrerAsync(depuisClavier: Bool) async {
        guard etat != .enregistrement, etat != .transcription else { return }
        self.depuisClavier = depuisClavier
        erreur = nil
        Partage.shared.noter("Démarrage demandé (clavier : \(depuisClavier))")
        guard await AVAudioApplication.requestRecordPermission() else {
            erreur = "Parole n'a pas accès au micro. Autorise-le dans Réglages › Parole."
            return
        }
        do {
            try enregistreur.allumer()
            Partage.shared.noter("Micro allumé")
        } catch {
            erreur = "Le micro n'a pas pu démarrer : \(error.localizedDescription)"
            Partage.shared.noter("Échec du micro : \(error.localizedDescription)")
            return
        }
        minuteurSession?.invalidate()
        enregistreur.commencer()
        debutMorceau = 0
        morceaux = []
        changerEtat(.enregistrement)
        demarrerPouls()
        if !depuisClavier { demarrerActivite(); Partage.shared.noter("Activité en direct : \(activite == nil ? "non" : "oui")") }
        surveillerPauses()
        if reglages.relectureIA { Relecture.prechauffer(mode: reglages.mode, vocabulaire: reglages.vocabulaire) }
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
    }

    func annuler() {
        guard etat == .enregistrement else { return }
        minuteurPauses?.invalidate()
        _ = enregistreur.terminer()
        morceaux.forEach { $0.cancel() }
        morceaux = []
        changerEtat(.pret)
        Task { await finirActivite(apercu: "Annulé") }
        programmerFinSession()
    }

    func arreter() {
        guard etat == .enregistrement else { return }
        minuteurPauses?.invalidate()
        let fin = Date()
        let total = enregistreur.nombreEchantillons
        let reste = enregistreur.extrait(debutMorceau..<total)
        let audio = enregistreur.terminer()
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        guard audio.count > 8_000 else { // moins d'une demi-seconde
            changerEtat(.pret)
            Task { await finirActivite(apercu: "Rien entendu") }
            programmerFinSession()
            return
        }
        changerEtat(.transcription)
        Task { await mettreAJourActivite("transcription") }
        let tache = UIApplication.shared.beginBackgroundTask(withName: "transcription")
        Task {
            defer { UIApplication.shared.endBackgroundTask(tache) }
            await transcrire(audio: audio, reste: reste, fin: fin)
            changerEtat(.pret)
            programmerFinSession()
        }
    }

    private var utiliseMorceaux: Bool { reglages.moteur == .whisperLarge || reglages.moteur == .whisperTurbo }

    /// Toutes les 0,3 s : si l'on vient de marquer une pause après au moins 4 s de parole,
    /// le morceau part en transcription sans attendre la fin.
    private func surveillerPauses() {
        minuteurPauses?.invalidate()
        guard utiliseMorceaux else { return }
        minuteurPauses = Timer.scheduledTimer(withTimeInterval: 0.3, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.verifierPause() }
        }
    }

    private func verifierPause() {
        guard etat == .enregistrement else { return }
        let total = enregistreur.nombreEchantillons
        guard total - debutMorceau >= 16_000 * 4 else { return }
        guard enregistreur.volumeRecent(secondes: 0.6) < 0.012 else { return }
        let coupe = total - 4_800 // au milieu du silence
        let morceau = enregistreur.extrait(debutMorceau..<coupe)
        debutMorceau = coupe
        envoyerMorceau(morceau)
    }

    private func envoyerMorceau(_ audio: [Float]) {
        let precedent = morceaux.last
        let moteur = reglages.moteur
        let vocabulaire = reglages.vocabulaire
        morceaux.append(Task {
            let contexte = await precedent?.value ?? ""
            guard !audio.isEmpty else { return "" }
            return (try? await Transcripteur.shared.transcrire(audio, fichier: nil, moteur: moteur,
                                                               vocabulaire: vocabulaire, contexte: contexte)) ?? ""
        })
    }

    private func transcrire(audio: [Float], reste: [Float], fin: Date) async {
        dernierAudio = audio
        let r = reglages
        dernierFichier = try? enregistreur.ecrireFichier(audio)
        do {
            let reconnu: String
            if utiliseMorceaux {
                if reste.count > 4_000 || morceaux.isEmpty { envoyerMorceau(reste) }
                var textes: [String] = []
                for m in morceaux { textes.append(await m.value) }
                reconnu = textes.filter { !$0.isEmpty }.joined(separator: " ")
            } else {
                reconnu = try await Transcripteur.shared.transcrire(audio, fichier: dernierFichier, moteur: r.moteur, vocabulaire: r.vocabulaire)
            }
            morceaux = []
            brut = reconnu
            dureeReconnaissance = Date().timeIntervalSince(fin)
            let debutRelecture = Date()
            texte = await Self.mettreEnForme(reconnu, reglages: r)
            dureeRelecture = Date().timeIntervalSince(debutRelecture)
            guard !texte.isEmpty else {
                await finirActivite(apercu: "Rien reconnu")
                return
            }
            let dictee = Dictee(texte: texte, brut: reconnu)
            Partage.shared.derniereDictee = dictee
            Partage.shared.historique = [dictee] + Partage.shared.historique
            UIPasteboard.general.string = texte
            Signal.resultat.envoyer()
            await finirActivite(apercu: texte)
        } catch {
            erreur = error.localizedDescription
            await finirActivite(apercu: "Erreur")
        }
    }

    /// Hésitations → vocabulaire → relecture IA → règles fixes (vocabulaire encore, mail, chill).
    static func mettreEnForme(_ reconnu: String, reglages r: Reglages, mode modeForce: ModeEcriture? = nil) async -> String {
        let mode = modeForce ?? r.mode
        guard mode != .brut else { return reconnu }
        var t = r.retirerHesitations ? MiseEnForme.retirerHesitations(reconnu) : reconnu
        t = MiseEnForme.appliquerVocabulaire(t, vocabulaire: r.vocabulaire)
        var modeEffectif = mode
        if mode != .chill, r.mailAuto, MiseEnForme.ressembleAUnMail(t) { modeEffectif = .mail }
        if r.relectureIA, let relu = await Relecture.reecrire(t, mode: modeEffectif, vocabulaire: r.vocabulaire) {
            t = relu
        }
        return MiseEnForme.finaliser(t, reglages: r, mode: modeEffectif)
    }

    /// Refait la mise en forme du dernier texte reconnu avec un autre mode.
    func appliquerMode(_ mode: ModeEcriture) {
        reglages.mode = mode
        guard !brut.isEmpty else { return }
        Task {
            texte = await Self.mettreEnForme(brut, reglages: reglages)
            if var d = Partage.shared.derniereDictee { d.texte = texte; Partage.shared.derniereDictee = d }
            UIPasteboard.general.string = texte
        }
    }

    // MARK: - Activité en direct (Dynamic Island)

    private func demarrerActivite() {
        guard activite == nil else { return }
        let autorise = ActivityAuthorizationInfo().areActivitiesEnabled
        if !autorise { Partage.shared.noter("Activités en direct désactivées pour Parole (Réglages › Parole)") }
        let etat = DicteeActivite.ContentState(etat: "ecoute", debut: .now, apercu: "")
        do {
            activite = try Activity.request(attributes: DicteeActivite(mode: reglages.mode.nom),
                                            content: .init(state: etat, staleDate: nil), pushType: nil)
        } catch {
            Partage.shared.noter("Activité refusée : \(error)")
        }
    }

    private func mettreAJourActivite(_ etat: String) async {
        guard let a = activite else { return }
        let s = DicteeActivite.ContentState(etat: etat, debut: a.content.state.debut, apercu: "")
        await a.update(.init(state: s, staleDate: nil))
    }

    private func finirActivite(apercu: String) async {
        guard let a = activite else { return }
        activite = nil
        let s = DicteeActivite.ContentState(etat: "fini", debut: a.content.state.debut, apercu: String(apercu.prefix(120)))
        await a.end(.init(state: s, staleDate: nil), dismissalPolicy: .after(.now + 4))
    }

    // MARK: - Session micro (dictée depuis le clavier sans changer d'app)

    private func programmerFinSession() {
        minuteurSession?.invalidate()
        let minutes = max(0, reglages.sessionMinutes)
        Partage.shared.sessionJusqua = Date().addingTimeInterval(TimeInterval(minutes * 60))
        minuteurSession = Timer.scheduledTimer(withTimeInterval: TimeInterval(minutes * 60 + 1), repeats: false) { [weak self] _ in
            Task { @MainActor in self?.finirSession() }
        }
    }

    func finirSession() {
        guard etat == .pret || etat == .inactif else { return }
        enregistreur.eteindre()
        minuteurPouls?.invalidate()
        changerEtat(.inactif)
    }

    private func demarrerPouls() {
        minuteurPouls?.invalidate()
        Partage.shared.pouls = .now
        minuteurPouls = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { _ in
            Partage.shared.pouls = .now
        }
    }

    private func changerEtat(_ nouvel: EtatDictee) {
        etat = nouvel
        Partage.shared.etat = nouvel
        Signal.etatChange.envoyer()
    }

    private func recevoirNiveau(_ n: Float) {
        guard etat == .enregistrement else { if niveau != 0 { niveau = 0 }; return }
        niveau = niveau * 0.6 + n * 0.4
        if Date().timeIntervalSince(derniereEcritureNiveau) > 0.08 {
            Partage.shared.niveau = niveau
            derniereEcritureNiveau = .now
        }
    }

    /// Rouvre l'app d'où vient la dictée (API privée de SpringBoard, permise hors App Store).
    static func revenirA(_ identifiant: String) {
        guard let classe = NSClassFromString("LSApplicationWorkspace") as? NSObject.Type,
              classe.responds(to: NSSelectorFromString("defaultWorkspace")),
              let espace = classe.perform(NSSelectorFromString("defaultWorkspace"))?.takeUnretainedValue() as? NSObject else {
            Partage.shared.noter("Retour auto : espace de travail introuvable")
            return
        }
        let ouvrir = NSSelectorFromString("openApplicationWithBundleID:")
        guard espace.responds(to: ouvrir) else {
            Partage.shared.noter("Retour auto : fonction indisponible")
            return
        }
        let ok = espace.perform(ouvrir, with: identifiant) != nil
        Partage.shared.noter("Retour auto vers \(identifiant) : \(ok ? "demandé" : "refusé")")
    }

    // MARK: - Ouverture par lien (depuis le clavier)

    func ouvrir(_ url: URL) {
        guard url.scheme == "parole" else { return }
        let parametres = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        let retour = parametres.first(where: { $0.name == "retour" })?.value
        switch url.host {
        case "dicter":
            Task {
                await demarrerAsync(depuisClavier: url.query?.contains("clavier") == true)
                if etat == .enregistrement, let retour, !retour.isEmpty {
                    try? await Task.sleep(for: .milliseconds(250))
                    Self.revenirA(retour)
                }
            }
            return
        case "arreter": arreter()
        default: break
        }
    }
}
