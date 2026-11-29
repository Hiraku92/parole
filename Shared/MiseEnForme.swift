import Foundation

/// Règles fixes appliquées au texte reconnu : rien ici ne dépend d'une IA,
/// donc le résultat est garanti (vocabulaire, pas de point final en chill, mise en page des mails).
enum MiseEnForme {

    // MARK: - Hésitations

    static func retirerHesitations(_ texte: String) -> String {
        var t = texte
        t = t.replacingOccurrences(
            of: #"(?i)(^|[\s,])(euh+|heu+|hum+|hmm+|mmh+|bah euh)(?=[\s,.!?…]|$)[,]?"#,
            with: "$1", options: .regularExpression)
        return nettoyerEspaces(t)
    }

    static func nettoyerEspaces(_ texte: String) -> String {
        var t = texte.replacingOccurrences(of: #"[ \t]{2,}"#, with: " ", options: .regularExpression)
        t = t.replacingOccurrences(of: #" +([,.…])"#, with: "$1", options: .regularExpression)
        t = t.replacingOccurrences(of: #"([,.!?])(?=[A-Za-zÀ-ÿ])"#, with: "$1 ", options: .regularExpression)
        t = t.replacingOccurrences(of: #"^[\s,]+"#, with: "", options: .regularExpression)
        return t.trimmingCharacters(in: .whitespaces)
    }

    // MARK: - Vocabulaire

    /// Clé phonétique simplifiée du français : deux mots qui se prononcent pareil ont la même clé.
    static func clePhonetique(_ mot: String) -> String {
        var s = mot.lowercased().replacingOccurrences(of: "ç", with: "s")
        s = s.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "fr_FR"))
        s = s.filter { $0.isLetter || $0.isNumber }
        let regles: [(String, String)] = [
            ("eaux", "o"), ("eau", "o"), ("aux", "o"), ("au", "o"),
            ("ph", "f"), ("qu", "k"), ("ck", "k"), ("sh", "ch"), ("sch", "ch"),
            ("gue", "ge"), ("gui", "gi"),
            ("ce", "se"), ("ci", "si"), ("cy", "si"), ("ge", "je"), ("gi", "ji"),
            ("c", "k"), ("x", "ks"), ("y", "i"), ("w", "v"), ("z", "s"),
            ("ain", "in"), ("ein", "in"), ("aim", "in"), ("im", "in"), ("um", "in"), ("un", "in"),
            ("am", "an"), ("em", "an"), ("en", "an"), ("om", "on"),
            ("ai", "e"), ("ei", "e"), ("er", "e"), ("ez", "e"), ("et", "e"),
            ("oi", "oa"),
        ]
        for (a, b) in regles { s = s.replacingOccurrences(of: a, with: b) }
        // h muet (sauf dans « ch »)
        var sansH = ""
        var precedent: Character = " "
        for c in s {
            if c == "h" && precedent != "c" { precedent = c; continue }
            sansH.append(c); precedent = c
        }
        // lettres doublées
        var simple = ""
        for c in sansH where simple.last != c { simple.append(c) }
        // finales muettes
        while simple.count > 2, let dernier = simple.last, "estdxp".contains(dernier) {
            simple.removeLast()
        }
        return simple
    }

    static func distance(_ a: String, _ b: String) -> Int {
        let a = Array(a), b = Array(b)
        if a.isEmpty { return b.count }
        if b.isEmpty { return a.count }
        var ligne = Array(0...b.count)
        for i in 1...a.count {
            var precedent = ligne[0]
            ligne[0] = i
            for j in 1...b.count {
                let temp = ligne[j]
                ligne[j] = min(ligne[j] + 1, ligne[j - 1] + 1, precedent + (a[i - 1] == b[j - 1] ? 0 : 1))
                precedent = temp
            }
        }
        return ligne[b.count]
    }

    private static func ecartAutorise(_ longueur: Int) -> Int {
        switch longueur {
        case ..<5: 0
        case ..<8: 1
        default: max(1, Int((Double(longueur) * 0.25).rounded(.down)))
        }
    }

    private struct Mot { let texte: String; let plage: Range<String.Index> }

    private static func mots(_ texte: String) -> [Mot] {
        var resultat: [Mot] = []
        let regex = try! NSRegularExpression(pattern: #"[\p{L}\p{N}][\p{L}\p{N}'’\-]*"#)
        let ns = texte as NSString
        for m in regex.matches(in: texte, range: NSRange(location: 0, length: ns.length)) {
            if let plage = Range(m.range, in: texte) {
                resultat.append(Mot(texte: String(texte[plage]), plage: plage))
            }
        }
        return resultat
    }

    /// Remplace tout ce qui ressemble à un mot du vocabulaire par sa graphie exacte.
    static func appliquerVocabulaire(_ texte: String, vocabulaire: [String]) -> String {
        guard !vocabulaire.isEmpty else { return texte }
        let liste = mots(texte)
        guard !liste.isEmpty else { return texte }

        struct Candidat { let debut: Int; let fin: Int; let remplacement: String; let score: Double }
        var candidats: [Candidat] = []

        for entree in vocabulaire {
            let cible = entree.trimmingCharacters(in: .whitespaces)
            guard !cible.isEmpty else { continue }
            let nbMots = max(1, mots(cible).count)
            let cleCible = clePhonetique(cible)
            guard cleCible.count >= 2 else { continue }
            let tailles = Set([nbMots, nbMots - 1, nbMots + 1, nbMots + 2]).filter { $0 >= 1 }
            for taille in tailles {
                guard taille <= liste.count else { continue }
                for debut in 0...(liste.count - taille) {
                    let fenetre = liste[debut..<(debut + taille)]
                    let original = String(texte[fenetre.first!.plage.lowerBound..<fenetre.last!.plage.upperBound])
                    if original == cible { continue }
                    let cleFenetre = clePhonetique(fenetre.map(\.texte).joined())
                    let d = distance(cleFenetre, cleCible)
                    let exactSaufCasse = original.compare(cible, options: [.caseInsensitive, .diacriticInsensitive]) == .orderedSame
                    if exactSaufCasse || d <= ecartAutorise(cleCible.count) {
                        let score = exactSaufCasse ? 2 : 1 - Double(d) / Double(max(cleCible.count, 1))
                        candidats.append(Candidat(debut: debut, fin: debut + taille, remplacement: cible, score: score))
                    }
                }
            }
        }
        guard !candidats.isEmpty else { return texte }

        // Garder les meilleurs candidats qui ne se chevauchent pas.
        var pris = Array(repeating: false, count: liste.count)
        var retenus: [Candidat] = []
        for c in candidats.sorted(by: { ($0.score, $0.fin - $0.debut) > ($1.score, $1.fin - $1.debut) }) {
            if (c.debut..<c.fin).allSatisfy({ !pris[$0] }) {
                (c.debut..<c.fin).forEach { pris[$0] = true }
                retenus.append(c)
            }
        }
        var resultat = texte
        for c in retenus.sorted(by: { $0.debut > $1.debut }) {
            let plage = liste[c.debut].plage.lowerBound..<liste[c.fin - 1].plage.upperBound
            resultat.replaceSubrange(plage, with: c.remplacement)
        }
        return resultat
    }

    // MARK: - Mails

    static let motifSalutation = #"^(bonjour|bonsoir|salut|hello|coucou|hey|madame|monsieur|mesdames|messieurs|cher|chère|chers|chères)\b"#
    static let motifPolitesse = #"(?i)\b(bien cordialement|cordialement|bien à (?:toi|vous)|bien amicalement|amicalement|amitiés|bonne (?:journée|soirée|fin de journée|semaine|continuation)|belle (?:journée|soirée)|à (?:bientôt|très vite|plus|demain|lundi|la prochaine)|merci (?:d'avance|par avance|beaucoup|encore|à (?:toi|vous))|sincères salutations|salutations distinguées|je vous prie d'agréer[^.!?]*|bises|bisous|des bises)\b[ ,.!]*"#

    static func ressembleAUnMail(_ texte: String) -> Bool {
        let debut = texte.trimmingCharacters(in: .whitespacesAndNewlines)
        guard debut.range(of: motifSalutation, options: [.regularExpression, .caseInsensitive]) != nil else { return false }
        let fin = String(debut.suffix(160))
        return fin.range(of: motifPolitesse, options: .regularExpression) != nil
    }

    private static let bords = CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: ",.!"))

    private static let transitions = ["Par ailleurs", "D'autre part", "Ensuite", "Enfin", "En revanche", "Concernant", "Pour ce qui est", "Autre chose", "Sinon", "De plus", "Pour finir", "En attendant", "Du coup"]

    /// Met en page : salutation, paragraphes, formule de politesse, signature.
    static func mettreEnPageMail(_ texte: String) -> String {
        var corps = texte.trimmingCharacters(in: .whitespacesAndNewlines)
        // Les paragraphes déjà présents (relecture IA) sont gardés.
        corps = corps.replacingOccurrences(of: #"[ \t]*\n\s*"#, with: "\n\n", options: .regularExpression)

        // Salutation : « Bonjour Paul, » ou « Madame, Monsieur, »
        var salutation = ""
        if let plage = corps.range(of: #"^(?i:bonjour|bonsoir|salut|hello|coucou|hey|madame|monsieur|mesdames|messieurs|cher|chère|chers|chères)(?:[ ,]+(?:(?i:madame|monsieur|à tous|à toutes|tout le monde|l'équipe)|\p{Lu}[\p{L}'\-]*)){0,3}[ ,.!]*"#, options: .regularExpression) {
            salutation = String(corps[plage]).trimmingCharacters(in: bords)
            corps = String(corps[plage.upperBound...])
        }

        // Formule de politesse et signature à la fin
        var politesse = ""
        var signature = ""
        if let regex = try? NSRegularExpression(pattern: motifPolitesse) {
            let ns = corps as NSString
            let matches = regex.matches(in: corps, range: NSRange(location: 0, length: ns.length))
            if let premier = matches.first(where: { $0.range.location >= max(0, ns.length - 200) }),
               let dernier = matches.last {
                let finFormules = dernier.range.location + dernier.range.length
                // La signature : ce qui suit la dernière formule, si c'est court (un nom).
                let apres = ns.substring(from: finFormules).trimmingCharacters(in: bords)
                if apres.split(separator: " ").count <= 4 {
                    politesse = ns.substring(with: NSRange(location: premier.range.location, length: finFormules - premier.range.location))
                        .trimmingCharacters(in: bords)
                    signature = apres
                    corps = ns.substring(to: premier.range.location)
                }
            }
        }

        corps = nettoyerEspaces(corps).trimmingCharacters(in: CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: ",")))
        if let premier = corps.first, premier.isLowercase { corps = premier.uppercased() + corps.dropFirst() }
        if let dernier = corps.last, !".!?…".contains(dernier), !corps.isEmpty { corps += "." }

        // Paragraphes : un saut avant chaque mot de transition.
        for mot in transitions {
            corps = corps.replacingOccurrences(of: "([.!?…]) \(mot)\\b", with: "$1\n\n\(mot)", options: .regularExpression)
        }

        var blocs: [String] = []
        if !salutation.isEmpty { blocs.append(majuscule(salutation) + ",") }
        if !corps.isEmpty { blocs.append(corps) }
        if !politesse.isEmpty {
            let formule = majuscule(politesse)
            blocs.append(signature.isEmpty ? formule + (formule.hasSuffix(".") ? "" : ",") : formule + ",\n" + signature)
        }
        return blocs.joined(separator: "\n\n")
    }

    // MARK: - Chill

    static func chill(_ texte: String, sansPointFinal: Bool = true, aucunPoint: Bool, minuscule: Bool) -> String {
        var t = texte.trimmingCharacters(in: .whitespacesAndNewlines)
        // Point final (jamais « ... », « ? », « ! »)
        while sansPointFinal || aucunPoint, t.hasSuffix("."), !t.hasSuffix("..") { t.removeLast() }
        if aucunPoint {
            t = t.replacingOccurrences(of: #"(?<![.\d])\.(\s+)"#, with: "$1", options: .regularExpression)
        }
        if minuscule {
            // Minuscule en début de message et de ligne, sauf pour un sigle (« OK », « JO »).
            t = t.split(separator: "\n", omittingEmptySubsequences: false).map { ligne -> String in
                guard let premier = ligne.first, premier.isUppercase,
                      ligne.dropFirst().first?.isLowercase == true else { return String(ligne) }
                return premier.lowercased() + ligne.dropFirst()
            }.joined(separator: "\n")
        }
        return t
    }

    // MARK: - Finitions

    static func majuscule(_ t: String) -> String {
        guard let premier = t.first else { return t }
        return premier.uppercased() + t.dropFirst()
    }

    static func terminer(_ t: String) -> String {
        var t = majuscule(t.trimmingCharacters(in: .whitespacesAndNewlines))
        if let dernier = t.last, !".!?…:".contains(dernier) { t += "." }
        return t
    }

    /// Tout ce qui ne dépend pas de l'IA, dans l'ordre. `apresIA` : texte déjà réécrit par l'IA.
    static func finaliser(_ texte: String, reglages: Reglages, mode: ModeEcriture) -> String {
        if mode == .brut { return texte.trimmingCharacters(in: .whitespacesAndNewlines) }
        var t = appliquerVocabulaire(texte, vocabulaire: reglages.vocabulaire)
        let estMail = mode == .mail || (reglages.mailAuto && mode != .chill && ressembleAUnMail(t))
        if estMail {
            t = mettreEnPageMail(t)
        } else if mode == .chill {
            t = chill(nettoyerEspaces(t), sansPointFinal: reglages.chillSansPointFinal, aucunPoint: reglages.chillAucunPoint, minuscule: reglages.chillMinuscule)
        } else {
            t = terminer(nettoyerEspaces(t))
        }
        return t
    }
}
