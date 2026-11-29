import UIKit

struct Suggestion: Identifiable, Equatable {
    let id = UUID()
    let texte: String
    /// Le mot tel que tapé (affiché entre guillemets).
    var estOriginal = false
    /// Sera appliquée à l'espace.
    var estAuto = false
}

/// Suggestions et correction automatique : dictionnaire français pondéré par la fréquence
/// (`Autocorrection`), remplacements de texte de l'utilisateur, vocabulaire de Parole,
/// et le correcteur d'iOS en garde-fou pour les mots rares mais justes.
final class Correcteur {
    private let verificateur = UITextChecker()
    private let langue: String
    let moteur = Autocorrection()
    var vocabulaire: [String] = [] { didSet { moteur.ajouterMots(vocabulaire) } }
    var lexique: [(saisie: String, texte: String)] = []
    var gardes: Set<String> = [] { didSet { moteur.ajouterMots(Array(gardes)) } }

    init() {
        let dispo = UITextChecker.availableLanguages
        langue = dispo.first(where: { $0 == "fr_FR" }) ?? dispo.first(where: { $0.hasPrefix("fr") }) ?? "fr_FR"
        if let url = Bundle.main.url(forResource: "fr", withExtension: "txt") {
            let moteur = self.moteur
            DispatchQueue.global(qos: .userInitiated).async { moteur.charger(url) }
        }
    }

    static func plier(_ s: String) -> String { Autocorrection.plier(s) }

    /// Le mot en cours de frappe, juste avant le curseur.
    static func motCourant(_ avant: String) -> String {
        var mot = ""
        for c in avant.reversed() {
            if c.isLetter || c.isNumber || c == "-" { mot.insert(c, at: mot.startIndex) } else { break }
        }
        return mot
    }

    private func casse(_ proposition: String, comme mot: String) -> String {
        guard let premier = mot.first else { return proposition }
        if mot.count > 1, mot == mot.uppercased(), mot != mot.lowercased() { return proposition.uppercased() }
        if premier.isUppercase { return proposition.prefix(1).uppercased() + proposition.dropFirst() }
        return proposition
    }

    private func valideSelonIOS(_ mot: String) -> Bool {
        let ns = mot as NSString
        let faute = verificateur.rangeOfMisspelledWord(in: mot, range: NSRange(location: 0, length: ns.length), startingAt: 0, wrap: false, language: langue)
        return faute.location == NSNotFound
    }

    func suggestions(pour mot: String) -> [Suggestion] {
        guard !mot.isEmpty else { return [] }
        let bas = mot.lowercased()
        let plie = Self.plier(mot)
        var auto: String?

        // 1. Remplacements de texte de l'utilisateur (Réglages › Clavier › Remplacement)
        if let r = lexique.first(where: { $0.saisie.caseInsensitiveCompare(mot) == .orderedSame }), r.texte != mot {
            auto = r.texte
        }
        // 2. Vocabulaire Parole : même mot sans accents ni majuscules → graphie exacte
        if auto == nil, let v = vocabulaire.first(where: { Self.plier($0) == plie && $0 != mot && !$0.contains(" ") }) {
            auto = v
        }
        // 3. Dictionnaire pondéré
        let protege = gardes.contains(bas) || UITextChecker.hasLearnedWord(mot)
        let sigle = mot.count > 1 && mot == mot.uppercased()
        if auto == nil, !protege, !sigle, let c = moteur.correction(bas) {
            // Un mot rare mais juste (absent de la liste, connu d'iOS) n'est corrigé que pour un accent.
            let accentSeul = Self.plier(c) == plie
            if accentSeul || !valideSelonIOS(mot) { auto = casse(c, comme: mot) }
        }

        var autres: [String] = []
        if moteur.pret {
            autres += moteur.candidats(bas, nombre: 3)
                .filter { $0.cout <= Autocorrection.seuil(bas.count) * 1.4 && $0.mot != bas }
                .map { casse($0.mot, comme: mot) }
            autres += moteur.completions(bas, nombre: 3).map { casse($0, comme: mot) }
        } else {
            let ns = mot as NSString
            autres += (verificateur.completions(forPartialWordRange: NSRange(location: 0, length: ns.length), in: mot, language: langue) ?? [])
                .prefix(3).map { casse($0, comme: mot) }
        }
        autres += vocabulaire.filter { Self.plier($0).hasPrefix(plie) && Self.plier($0) != plie }.prefix(2)

        var vus: Set<String> = [mot]
        var liste = [Suggestion(texte: mot, estOriginal: true)]
        if let auto { liste.append(Suggestion(texte: auto, estAuto: true)); vus.insert(auto) }
        for a in autres where !vus.contains(a) && liste.count < 3 {
            liste.append(Suggestion(texte: a)); vus.insert(a)
        }
        return liste
    }
}
