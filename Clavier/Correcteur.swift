import UIKit

struct Suggestion: Identifiable, Equatable {
    let id = UUID()
    let texte: String
    /// Le mot tel que tapé (affiché entre guillemets).
    var estOriginal = false
    /// Sera appliquée à l'espace.
    var estAuto = false
}

/// Suggestions et correction automatique, avec le dictionnaire français d'iOS,
/// les remplacements de texte de l'utilisateur et le vocabulaire de Parole.
final class Correcteur {
    private let verificateur = UITextChecker()
    private let langue: String
    var vocabulaire: [String] = []
    var lexique: [(saisie: String, texte: String)] = []
    var gardes: Set<String> = []

    init() {
        let dispo = UITextChecker.availableLanguages
        langue = dispo.first(where: { $0 == "fr_FR" }) ?? dispo.first(where: { $0.hasPrefix("fr") }) ?? "fr_FR"
    }

    static func plier(_ s: String) -> String {
        s.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "fr_FR"))
    }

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

    func estConnu(_ mot: String) -> Bool {
        let ns = mot as NSString
        let faute = verificateur.rangeOfMisspelledWord(in: mot, range: NSRange(location: 0, length: ns.length), startingAt: 0, wrap: false, language: langue)
        return faute.location == NSNotFound || UITextChecker.hasLearnedWord(mot) || gardes.contains(mot.lowercased())
    }

    func suggestions(pour mot: String) -> [Suggestion] {
        guard !mot.isEmpty else { return [] }
        let plie = Self.plier(mot)
        var auto: String?
        var autres: [String] = []

        // 1. Remplacements de texte de l'utilisateur (Réglages › Clavier › Remplacement)
        if let r = lexique.first(where: { $0.saisie.caseInsensitiveCompare(mot) == .orderedSame }), r.texte != mot {
            auto = r.texte
        }
        // 2. Vocabulaire Parole : même mot sans accents ni majuscules → graphie exacte
        if auto == nil, let v = vocabulaire.first(where: { Self.plier($0) == plie && $0 != mot && !$0.contains(" ") }) {
            auto = v
        }
        autres += vocabulaire.filter { Self.plier($0).hasPrefix(plie) && Self.plier($0) != plie }.prefix(2)

        // 3. Dictionnaire
        let ns = mot as NSString
        let plage = NSRange(location: 0, length: ns.length)
        if !estConnu(mot) {
            let devinettes = verificateur.guesses(forWordRange: plage, in: mot, language: langue) ?? []
            if auto == nil, mot.count >= 2, let g = devinettes.first {
                let ecart = MiseEnForme.distance(Self.plier(g), plie)
                if ecart <= (mot.count <= 3 ? 1 : 2) { auto = casse(g, comme: mot) }
            }
            autres += devinettes.prefix(3).map { casse($0, comme: mot) }
        }
        autres += (verificateur.completions(forPartialWordRange: plage, in: mot, language: langue) ?? [])
            .prefix(4).map { casse($0, comme: mot) }

        var vus: Set<String> = [mot]
        var liste = [Suggestion(texte: mot, estOriginal: true)]
        if let auto { liste.append(Suggestion(texte: auto, estAuto: true)); vus.insert(auto) }
        for a in autres where !vus.contains(a) && liste.count < 3 {
            liste.append(Suggestion(texte: a)); vus.insert(a)
        }
        return liste
    }
}
