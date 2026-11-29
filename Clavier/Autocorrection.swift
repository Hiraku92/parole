import Foundation

/// Correction automatique du clavier, sans UIKit (essayée à chaque compilation).
/// Dictionnaire de ~49 000 mots français avec leur fréquence, distance d'édition pondérée
/// par la disposition AZERTY (touche voisine, lettre doublée, accent oublié, lettres inversées),
/// apostrophes oubliées (« jai » → « j'ai »).
final class Autocorrection: @unchecked Sendable {
    struct Entree {
        let mot: String
        let lettres: [UInt32]
        let plie: [UInt32]
        let poids: Float
    }

    private var parLongueur: [[Entree]] = Array(repeating: [], count: 48)
    private var frequences: [String: Float] = [:]
    private var ajoutes: [Entree] = []
    private let verrou = NSLock()
    private(set) var pret = false

    init() {}

    convenience init(fichier: URL) {
        self.init()
        charger(fichier)
    }

    func charger(_ fichier: URL) {
        guard let texte = try? String(contentsOf: fichier, encoding: .utf8) else { return }
        var longueurs: [[Entree]] = Array(repeating: [], count: 48)
        var freqs: [String: Float] = [:]
        freqs.reserveCapacity(50_000)
        for ligne in texte.split(separator: "\n") {
            let parties = ligne.split(separator: "\t")
            guard parties.count == 2, let n = Double(parties[1]) else { continue }
            let mot = String(parties[0])
            let poids = Float(log10(max(n, 1)))
            freqs[mot] = poids
            let e = Self.entree(mot, poids: poids)
            if e.lettres.count < longueurs.count { longueurs[e.lettres.count].append(e) }
        }
        verrou.lock()
        parLongueur = longueurs
        frequences = freqs
        pret = true
        verrou.unlock()
    }

    /// Mots personnels (vocabulaire de Parole, mots gardés) : connus et prioritaires.
    func ajouterMots(_ mots: [String]) {
        verrou.lock(); defer { verrou.unlock() }
        for m in mots {
            let bas = m.lowercased()
            guard !bas.isEmpty, !bas.contains(" ") else { continue }
            if let f = frequences[bas] { frequences[bas] = max(f, 6); continue }
            frequences[bas] = 6
            let e = Self.entree(bas, poids: 6)
            ajoutes.append(e)
            if e.lettres.count < parLongueur.count { parLongueur[e.lettres.count].append(e) }
        }
    }

    func connu(_ mot: String) -> Bool {
        verrou.lock(); defer { verrou.unlock() }
        return frequences[mot.lowercased()] != nil
    }

    // MARK: - Lettres

    static func scalaires(_ s: String) -> [UInt32] { s.unicodeScalars.map(\.value) }

    private static let pliage: [UInt32: UInt32] = {
        var t: [UInt32: UInt32] = [:]
        let groupes: [(String, Character)] = [
            ("àâäáãåæ", "a"), ("ç", "c"), ("éèêëē", "e"), ("îïìíī", "i"),
            ("ôöòóõøœ", "o"), ("ùûüúū", "u"), ("ÿ", "y"), ("ñ", "n"),
        ]
        for (accents, base) in groupes {
            for c in accents.unicodeScalars { t[c.value] = base.unicodeScalars.first!.value }
        }
        return t
    }()

    static func plier(_ v: UInt32) -> UInt32 { pliage[v] ?? v }

    static func plier(_ s: String) -> String {
        String(String.UnicodeScalarView(s.lowercased().unicodeScalars.map { Unicode.Scalar(plier($0.value))! }))
    }

    private static func entree(_ mot: String, poids: Float) -> Entree {
        let l = scalaires(mot)
        return Entree(mot: mot, lettres: l, plie: l.map(plier), poids: poids)
    }

    /// Position des touches AZERTY (colonne, rangée) pour repérer les voisines.
    private static let positions: [UInt32: (Float, Float)] = {
        var p: [UInt32: (Float, Float)] = [:]
        let rangees: [(String, Float)] = [("azertyuiop", 0), ("qsdfghjklm", 0.25), ("wxcvbn", 1.5)]
        for (y, (lettres, decalage)) in rangees.enumerated() {
            for (x, c) in lettres.unicodeScalars.enumerated() { p[c.value] = (Float(x) + decalage, Float(y)) }
        }
        return p
    }()

    static func voisines(_ a: UInt32, _ b: UInt32) -> Bool {
        guard let pa = positions[a], let pb = positions[b] else { return false }
        return abs(pa.1 - pb.1) <= 1 && abs(pa.0 - pb.0) <= 1.3
    }

    // MARK: - Distance pondérée

    /// Coût pour passer du mot tapé `a` au mot du dictionnaire `b`.
    static func cout(_ a: [UInt32], _ af: [UInt32], _ b: [UInt32], _ bf: [UInt32], limite: Float) -> Float {
        let n = a.count, m = b.count
        if abs(n - m) > 2 { return .infinity }
        if n == 0 { return Float(m) * 0.9 }
        if m == 0 { return Float(n) * 0.9 }
        var avant2 = [Float](repeating: 0, count: m + 1)
        var avant = [Float](repeating: 0, count: m + 1)
        var ligne = [Float](repeating: 0, count: m + 1)
        for j in 1...m { avant[j] = avant[j - 1] + coutAjout(bf, j - 1) }
        for i in 1...n {
            ligne[0] = avant[0] + coutRetrait(af, i - 1)
            var minLigne = ligne[0]
            for j in 1...m {
                let sub: Float
                if a[i - 1] == b[j - 1] { sub = 0 }
                else if af[i - 1] == bf[j - 1] { sub = 0.08 }
                else if voisines(af[i - 1], bf[j - 1]) { sub = 0.55 }
                else { sub = 1 }
                var v = min(avant[j - 1] + sub, avant[j] + coutRetrait(af, i - 1), ligne[j - 1] + coutAjout(bf, j - 1))
                if i > 1, j > 1, af[i - 1] == bf[j - 2], af[i - 2] == bf[j - 1], af[i - 1] != af[i - 2] {
                    v = min(v, avant2[j - 2] + 0.55)
                }
                ligne[j] = v
                if v < minLigne { minLigne = v }
            }
            if minLigne > limite { return .infinity }
            swap(&avant2, &avant)
            swap(&avant, &ligne)
        }
        return avant[m]
    }

    /// Lettre tapée en trop : moins chère si c'est un doublon ou une touche voisine de la précédente.
    private static func coutRetrait(_ af: [UInt32], _ i: Int) -> Float {
        if i > 0, af[i] == af[i - 1] { return 0.35 }
        if i > 0, voisines(af[i], af[i - 1]) { return 0.6 }
        if i + 1 < af.count, voisines(af[i], af[i + 1]) { return 0.65 }
        return 0.9
    }

    /// Lettre oubliée : moins chère si c'est une lettre doublée (« apeler » → « appeler »).
    private static func coutAjout(_ bf: [UInt32], _ j: Int) -> Float {
        if j > 0, bf[j] == bf[j - 1] { return 0.35 }
        return 0.9
    }

    static func seuil(_ longueur: Int) -> Float {
        switch longueur {
        case ..<3: 0.6
        case ..<5: 1.0
        case ..<8: 1.5
        default: 2.0
        }
    }

    // MARK: - Recherche

    struct Candidat { let mot: String; let cout: Float; let score: Float }

    func candidats(_ tape: String, nombre: Int = 4) -> [Candidat] {
        let a = Self.scalaires(tape.lowercased())
        let af = a.map(Self.plier)
        guard let premiere = af.first, a.count < parLongueur.count - 2 else { return [] }
        let limite = Self.seuil(a.count) * 1.4
        verrou.lock(); defer { verrou.unlock() }
        var meilleurs: [Candidat] = []
        for l in max(1, a.count - 2)...(a.count + 2) where l < parLongueur.count {
            for e in parLongueur[l] {
                let p = e.plie[0]
                guard p == premiere || Self.voisines(p, premiere) || (af.count > 1 && p == af[1]) else { continue }
                let c = Self.cout(a, af, e.lettres, e.plie, limite: limite)
                guard c <= limite else { continue }
                let score = c - 0.16 * e.poids
                if meilleurs.count < nombre || score < meilleurs.last!.score {
                    meilleurs.append(Candidat(mot: e.mot, cout: c, score: score))
                    meilleurs.sort { $0.score < $1.score }
                    if meilleurs.count > nombre { meilleurs.removeLast() }
                }
            }
        }
        return meilleurs
    }

    func completions(_ prefixe: String, nombre: Int = 3) -> [String] {
        let p = Self.scalaires(Self.plier(prefixe))
        guard !p.isEmpty else { return [] }
        verrou.lock(); defer { verrou.unlock() }
        var trouves: [(String, Float)] = []
        for l in (p.count + 1)..<min(p.count + 10, parLongueur.count) {
            for e in parLongueur[l] where e.plie.starts(with: p) {
                trouves.append((e.mot, e.poids))
            }
        }
        return trouves.sorted { $0.1 > $1.1 }.prefix(nombre).map(\.0)
    }

    private static let apostrophes: [String: String] = [
        "aujourdhui": "aujourd'hui", "quelquun": "quelqu'un", "presquile": "presqu'île",
        "jusqua": "jusqu'à", "jusquau": "jusqu'au", "jusquici": "jusqu'ici", "lorsquil": "lorsqu'il",
        "puisquil": "puisqu'il", "parcequ": "parce qu'", "cad": "c'est-à-dire",
    ]

    /// « jai » → « j'ai », « cest » → « c'est », « quil » → « qu'il », « jetais » → « j'étais ».
    func apostropheOubliee(_ tape: String) -> String? {
        let t = tape.lowercased()
        if let fixe = Self.apostrophes[t] { return fixe }
        for prefixe in ["qu", "j", "l", "m", "t", "s", "d", "n", "c"] where t.hasPrefix(prefixe) {
            let reste = String(t.dropFirst(prefixe.count))
            guard reste.count >= 2, let premiere = reste.first, "aeiouyhàâéèêîôû".contains(premiere) else { continue }
            if connu(reste) { return prefixe + "'" + reste }
            if let c = candidats(reste, nombre: 1).first, c.cout <= 0.1 { return prefixe + "'" + c.mot }
        }
        return nil
    }

    /// Correction à appliquer à l'espace, ou nil si le mot tapé est bon.
    func correction(_ tape: String) -> String? {
        let t = tape.lowercased()
        guard pret, t.count >= 2, !connu(t) else { return nil }
        if let a = apostropheOubliee(t) { return a }
        guard let meilleur = candidats(t, nombre: 1).first, meilleur.cout <= Self.seuil(t.count) else { return nil }
        return meilleur.mot
    }
}
