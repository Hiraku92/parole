import AudioToolbox
import SwiftUI
import UIKit

/// Toute la logique du clavier ; les vues ne font qu'afficher cet état.
final class EtatClavier: ObservableObject {
    weak var controleur: KeyboardViewController?

    @Published var plan: Plan = .lettres { didSet { if plan != oldValue { recalculerRangees() } } }
    @Published var maj: Majuscule = .oui
    @Published private(set) var rangees: [[Touche]] = []
    @Published var pressees: Set<String> = []
    /// Touche dont on montre la bulle d'aperçu.
    @Published var apercu: String?
    @Published var variantes: (touche: String, options: [String], choix: Int)?
    @Published var suggestions: [Suggestion] = []
    @Published var sombre = false
    @Published var paysage = false
    @Published var retour: (texte: String, bleu: Bool) = ("retour", false)
    @Published var choixMode = false
    @Published var mode: ModeEcriture = Partage.shared.reglages.mode
    @Published var accesComplet = true

    // Dictée
    @Published var etatDictee: EtatDictee = .inactif
    @Published var niveau: Float = 0
    @Published var dicteeEnAttente: Dictee?

    var cadres: [String: CGRect] = [:]
    let correcteur = Correcteur()
    private var reglages = Partage.shared.reglages
    private var derniereCorrection: (original: String, remplacement: String)?
    private var dernierEspace = Date.distantPast
    private var derniereMaj = Date.distantPast
    private var minuteurEffacer: Timer?
    private var effacementsRepetes = 0
    private var minuteurDictee: Timer?
    private var demandeDictee = Date.distantPast
    private let vibreur = UIImpactFeedbackGenerator(style: .light)

    private var proxy: UITextDocumentProxy? { controleur?.textDocumentProxy }

    // MARK: - Cycle de vie

    func apparition() {
        reglages = Partage.shared.reglages
        mode = reglages.mode
        correcteur.vocabulaire = reglages.vocabulaire
        correcteur.gardes = Set(Partage.shared.motsGardes.map { $0.lowercased() })
        accesComplet = controleur?.hasFullAccess ?? true
        vibreur.prepare()
        contexteChange()
        rafraichirDictee()
        insererSiNouvelle()
    }

    func contexteChange() {
        guard let proxy else { return }
        retour = Disposition.libelleRetour(proxy.returnKeyType)
        recalculerRangees()
        majAuto()
        calculerSuggestions()
    }

    func recalculerRangees() {
        rangees = Disposition.rangees(plan: plan, typeClavier: proxy?.keyboardType ?? .default,
                                      retour: retour.texte, globe: controleur?.needsInputModeSwitchKey ?? false)
    }

    // MARK: - Retours (son, vibration)

    func retourTactile(_ touche: Touche) {
        if reglages.vibrationsTouches && accesComplet { vibreur.impactOccurred(intensity: 0.6) }
        guard reglages.sonsTouches else { return }
        switch touche.action {
        case .effacer: AudioServicesPlaySystemSound(1155)
        case .caractere, .espace: AudioServicesPlaySystemSound(1104)
        default: AudioServicesPlaySystemSound(1156)
        }
    }

    // MARK: - Actions des touches

    func executer(_ touche: Touche, variante: String? = nil) {
        switch touche.action {
        case .caractere(let c): taper(variante ?? c)
        case .maj: basculerMaj()
        case .effacer: effacer()
        case .espace: espace()
        case .retour: proxy?.insertText("\n"); derniereCorrection = nil; apresSaisie()
        case .plan(let p): plan = p; majAuto()
        case .globe: controleur?.advanceToNextInputMode()
        case .micro: micro()
        }
    }

    func taper(_ caractere: String) {
        guard let proxy else { return }
        var c = caractere
        if plan == .lettres, maj != .non { c = c.uppercased() }
        // « mot . » → « mot. » quand l'espace a été mis par une suggestion
        if [".", ",", "?", "!", ";", ":", ")"].contains(c), let avant = proxy.documentContextBeforeInput,
           avant.hasSuffix(" "), espaceAutomatique {
            proxy.deleteBackward()
        } else if [".", ",", "?", "!", ";", ":"].contains(c), reglages.correctionAuto,
                  let auto = suggestions.first(where: \.estAuto) {
            // La ponctuation valide aussi la correction, comme l'espace.
            let original = Correcteur.motCourant(proxy.documentContextBeforeInput ?? "")
            if !original.isEmpty, original != auto.texte { remplacerMotCourant(original, par: auto.texte) }
        }
        espaceAutomatique = false
        proxy.insertText(c)
        derniereCorrection = nil
        if maj == .oui { maj = .non }
        // Après « ' » dans les chiffres, revenir aux lettres comme iOS
        if plan != .lettres, c == "'" { plan = .lettres }
        apresSaisie()
    }

    private var espaceAutomatique = false

    func espace() {
        guard let proxy else { return }
        let avant = proxy.documentContextBeforeInput ?? ""
        // Double espace → point
        if Date().timeIntervalSince(dernierEspace) < 0.55, avant.hasSuffix(" "),
           let precedent = avant.dropLast().last, precedent.isLetter || precedent.isNumber {
            proxy.deleteBackward()
            proxy.insertText(". ")
            dernierEspace = .distantPast
            derniereCorrection = nil
            apresSaisie()
            return
        }
        if reglages.correctionAuto, let auto = suggestions.first(where: \.estAuto) {
            let original = Correcteur.motCourant(avant)
            if !original.isEmpty, original != auto.texte {
                remplacerMotCourant(original, par: auto.texte)
                derniereCorrection = (original, auto.texte)
            }
        } else {
            derniereCorrection = nil
        }
        proxy.insertText(" ")
        dernierEspace = Date()
        if plan != .lettres { plan = .lettres }
        apresSaisie()
    }

    func effacer() {
        guard let proxy else { return }
        // Effacer juste après une correction automatique : on remet le mot d'origine.
        if let dc = derniereCorrection, let avant = proxy.documentContextBeforeInput, avant.hasSuffix(dc.remplacement + " ") {
            for _ in 0...dc.remplacement.count { proxy.deleteBackward() }
            proxy.insertText(dc.original)
            garder(dc.original)
            derniereCorrection = nil
            apresSaisie()
            return
        }
        derniereCorrection = nil
        proxy.deleteBackward()
        apresSaisie()
    }

    /// Appui long sur effacer : caractère par caractère, puis mot par mot.
    func commencerEffacementRepete() {
        effacementsRepetes = 0
        minuteurEffacer?.invalidate()
        minuteurEffacer = Timer.scheduledTimer(withTimeInterval: 0.09, repeats: true) { [weak self] _ in
            guard let self, let proxy = self.proxy else { return }
            self.effacementsRepetes += 1
            if self.effacementsRepetes > 18 {
                let avant = proxy.documentContextBeforeInput ?? ""
                var n = 0
                for c in avant.reversed() { if c.isWhitespace && n > 0 { break }; n += 1 }
                for _ in 0..<max(n, 1) { proxy.deleteBackward() }
            } else {
                proxy.deleteBackward()
            }
            if self.reglages.sonsTouches { AudioServicesPlaySystemSound(1155) }
            self.apresSaisie()
        }
    }

    func arreterEffacementRepete() {
        minuteurEffacer?.invalidate()
        minuteurEffacer = nil
    }

    func deplacerCurseur(_ decalage: Int) {
        proxy?.adjustTextPosition(byCharacterOffset: decalage)
        if reglages.vibrationsTouches && accesComplet { UISelectionFeedbackGenerator().selectionChanged() }
    }

    func basculerMaj() {
        if Date().timeIntervalSince(derniereMaj) < 0.3 {
            maj = .verrou
        } else {
            maj = maj == .non ? .oui : .non
        }
        derniereMaj = Date()
    }

    func choisirSuggestion(_ s: Suggestion) {
        guard let proxy else { return }
        let original = Correcteur.motCourant(proxy.documentContextBeforeInput ?? "")
        if s.estOriginal { garder(s.texte) }
        remplacerMotCourant(original, par: s.texte)
        proxy.insertText(" ")
        espaceAutomatique = true
        derniereCorrection = nil
        apresSaisie()
    }

    private func remplacerMotCourant(_ mot: String, par remplacement: String) {
        guard let proxy else { return }
        for _ in 0..<mot.count { proxy.deleteBackward() }
        proxy.insertText(remplacement)
    }

    private func garder(_ mot: String) {
        UITextChecker.learnWord(mot)
        correcteur.gardes.insert(mot.lowercased())
        Partage.shared.motsGardes = Partage.shared.motsGardes + [mot]
    }

    private func apresSaisie() {
        majAuto()
        calculerSuggestions()
    }

    func majAuto() {
        guard plan == .lettres, maj != .verrou, let proxy else { return }
        let avant = proxy.documentContextBeforeInput ?? ""
        let doit: Bool
        switch proxy.autocapitalizationType ?? .sentences {
        case .none: doit = false
        case .allCharacters: doit = true
        case .words: doit = avant.isEmpty || avant.last?.isWhitespace == true
        default:
            let sansEspaces = avant.trimmingCharacters(in: .whitespaces)
            doit = sansEspaces.isEmpty || avant.last == "\n"
                || (avant.last == " " && [".", "!", "?", "…"].contains(sansEspaces.last.map(String.init) ?? ""))
        }
        maj = doit ? .oui : .non
    }

    func calculerSuggestions() {
        let avant = proxy?.documentContextBeforeInput ?? ""
        let mot = Correcteur.motCourant(avant)
        let types: [UIKeyboardType] = [.emailAddress, .URL, .webSearch, .twitter]
        if proxy?.autocorrectionType == .no || types.contains(proxy?.keyboardType ?? .default) {
            suggestions = mot.isEmpty ? [] : [Suggestion(texte: mot, estOriginal: true)]
            return
        }
        suggestions = correcteur.suggestions(pour: mot)
    }

    // MARK: - Dictée

    func changerMode(_ m: ModeEcriture) {
        mode = m
        var r = Partage.shared.reglages
        r.mode = m
        Partage.shared.reglages = r
        reglages = r
        choixMode = false
    }

    func micro() {
        if !Partage.shared.groupeDisponible || !accesComplet {
            ouvrirParole()
            return
        }
        switch Partage.shared.etat {
        case .enregistrement: Signal.arreter.envoyer()
        case .transcription: break
        default:
            if Partage.shared.micPret {
                Signal.demarrer.envoyer()
            } else {
                ouvrirParole()
            }
        }
        etatDictee = .enregistrement
        demandeDictee = Date()
        suivreDictee()
    }

    /// Ouvre Parole pour allumer le micro, avec l'app d'origine pour y revenir tout seul.
    private func ouvrirParole() {
        var composants = URLComponents(string: "parole://dicter")!
        var parametres = [URLQueryItem(name: "depuis", value: "clavier")]
        let hote = controleur?.identifiantHote
        Partage.shared.noter("Clavier : app d'origine = \(hote ?? "inconnue")")
        if let hote { parametres.append(URLQueryItem(name: "retour", value: hote)) }
        composants.queryItems = parametres
        if let url = composants.url { controleur?.ouvrirApp(url) }
    }

    func arreterDictee() { Signal.arreter.envoyer() }

    /// Éteint le micro gardé prêt par l'app (le point orange disparaît).
    func couperMicro() {
        Signal.couperMicro.envoyer()
        etatDictee = .inactif
    }
    func annulerDictee() { Signal.annuler.envoyer() }

    func rafraichirDictee() {
        etatDictee = Partage.shared.micPret ? Partage.shared.etat : .inactif
        if etatDictee == .enregistrement || etatDictee == .transcription { suivreDictee() }
        if let d = Partage.shared.derniereDictee, !d.inseree, Date().timeIntervalSince(d.date) < 600 {
            dicteeEnAttente = d
        } else {
            dicteeEnAttente = nil
        }
    }

    private func suivreDictee() {
        guard minuteurDictee == nil else { return }
        minuteurDictee = Timer.scheduledTimer(withTimeInterval: 0.07, repeats: true) { [weak self] _ in
            guard let self else { return }
            let etat = Partage.shared.etat
            self.niveau = etat == .enregistrement ? Partage.shared.niveau : 0
            if etat != .enregistrement && etat != .transcription && self.etatDictee != .enregistrement {
                self.minuteurDictee?.invalidate(); self.minuteurDictee = nil
            }
            if Partage.shared.micPret {
                self.etatDictee = etat
            } else if self.etatDictee == .enregistrement || self.etatDictee == .transcription,
                      Date().timeIntervalSince(self.demandeDictee) > 8 {
                // L'app ne répond plus (fermée par iOS) : le clavier se débloque.
                self.etatDictee = .inactif
                self.minuteurDictee?.invalidate(); self.minuteurDictee = nil
            }
        }
    }

    /// Appelé quand l'app signale un nouveau texte.
    func dicteeRecue() {
        // Sans groupe partagé, le texte n'arrive que par le presse-papiers.
        if !Partage.shared.groupeDisponible {
            etatDictee = .inactif
            if reglages.insertionAuto { collerPressePapiers() }
            return
        }
        rafraichirDictee()
        insererSiNouvelle(force: true)
    }

    private func insererSiNouvelle(force: Bool = false) {
        guard reglages.insertionAuto || force, let d = dicteeEnAttente, Date().timeIntervalSince(d.date) < 180 else { return }
        guard reglages.insertionAuto else { return }
        inserer(d)
    }

    func inserer(_ d: Dictee) {
        guard let proxy else { return }
        let avant = proxy.documentContextBeforeInput ?? ""
        var texte = d.texte
        if let dernier = avant.last, !dernier.isWhitespace, !dernier.isNewline { texte = " " + texte }
        proxy.insertText(texte)
        var marquee = d
        marquee.inseree = true
        Partage.shared.derniereDictee = marquee
        dicteeEnAttente = nil
        apresSaisie()
    }

    func collerPressePapiers() {
        guard let texte = UIPasteboard.general.string else { return }
        proxy?.insertText(texte)
        apresSaisie()
    }
}
