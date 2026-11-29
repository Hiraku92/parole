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
    @Published private(set) var dureeTranscription: TimeInterval = 0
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
    private var derniereEcritureNiveau = Date.distantPast

    private init() {
        enregistreur.surNiveau = { [weak self] n in
            Task { @MainActor in self?.recevoirNiveau(n) }
        }
        signaux.ecouter(.demarrer) { [weak self] in self?.demarrer(depuisClavier: true) }
        signaux.ecouter(.arreter) { [weak self] in self?.arreter() }
        signaux.ecouter(.annuler) { [weak self] in self?.annuler() }
        Partage.shared.etat = .inactif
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

    func demarrer(depuisClavier: Bool) {
        guard etat != .enregistrement, etat != .transcription else { return }
        self.depuisClavier = depuisClavier
        erreur = nil
        Task {
            guard await AVAudioApplication.requestRecordPermission() else {
                erreur = "Parole n'a pas accès au micro. Autorise-le dans Réglages › Parole."
                return
            }
            do {
                try enregistreur.allumer()
            } catch {
                erreur = "Le micro n'a pas pu démarrer : \(error.localizedDescription)"
                return
            }
            minuteurSession?.invalidate()
            enregistreur.commencer()
            changerEtat(.enregistrement)
            demarrerPouls()
            UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        }
    }

    func annuler() {
        guard etat == .enregistrement else { return }
        _ = enregistreur.terminer()
        changerEtat(.pret)
        programmerFinSession()
    }

    func arreter() {
        guard etat == .enregistrement else { return }
        let audio = enregistreur.terminer()
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        guard audio.count > 8_000 else { // moins d'une demi-seconde
            changerEtat(.pret)
            programmerFinSession()
            return
        }
        changerEtat(.transcription)
        let tache = UIApplication.shared.beginBackgroundTask(withName: "transcription")
        Task {
            defer { UIApplication.shared.endBackgroundTask(tache) }
            await transcrire(audio)
            changerEtat(.pret)
            programmerFinSession()
        }
    }

    private func transcrire(_ audio: [Float]) async {
        dernierAudio = audio
        let r = reglages
        let debut = Date()
        do {
            let fichier = try? enregistreur.ecrireFichier(audio)
            dernierFichier = fichier
            let reconnu = try await Transcripteur.shared.transcrire(audio, fichier: fichier, moteur: r.moteur, vocabulaire: r.vocabulaire)
            brut = reconnu
            texte = await Self.mettreEnForme(reconnu, reglages: r)
            dureeTranscription = Date().timeIntervalSince(debut)
            guard !texte.isEmpty else { return }
            let dictee = Dictee(texte: texte, brut: reconnu)
            Partage.shared.derniereDictee = dictee
            Partage.shared.historique = [dictee] + Partage.shared.historique
            UIPasteboard.general.string = texte
            Signal.resultat.envoyer()
        } catch {
            erreur = error.localizedDescription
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

    // MARK: - Session micro (dictée depuis le clavier sans changer d'app)

    private func programmerFinSession() {
        minuteurSession?.invalidate()
        let minutes = max(0, reglages.sessionMinutes)
        Partage.shared.sessionJusqua = Date().addingTimeInterval(TimeInterval(minutes * 60))
        minuteurSession = Timer.scheduledTimer(withTimeInterval: TimeInterval(max(minutes, 0) * 60 + 1), repeats: false) { [weak self] _ in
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

    // MARK: - Ouverture par lien (depuis le clavier)

    func ouvrir(_ url: URL) {
        guard url.scheme == "parole" else { return }
        switch url.host {
        case "dicter": demarrer(depuisClavier: url.query?.contains("clavier") == true)
        case "arreter": arreter()
        default: break
        }
    }
}
