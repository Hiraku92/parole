import Foundation

/// Identifiant du groupe d'apps partagé entre Parole et son clavier.
let groupeApp = "group.io.github.hiraku92.parole"

/// Façon de mettre en forme le texte dicté.
enum ModeEcriture: String, Codable, CaseIterable, Identifiable, Sendable {
    case naturel, formel, mail, chill, brut

    var id: String { rawValue }

    var nom: String {
        switch self {
        case .naturel: "Naturel"
        case .formel: "Formel"
        case .mail: "Mail"
        case .chill: "Chill"
        case .brut: "Brut"
        }
    }

    var description: String {
        switch self {
        case .naturel: "Ponctuation propre, hésitations retirées"
        case .formel: "Phrases soignées, ton professionnel"
        case .mail: "Formule d'appel, paragraphes, formule de politesse"
        case .chill: "Messages privés : pas de point final, ton détendu"
        case .brut: "Exactement ce qui a été reconnu"
        }
    }

    var symbole: String {
        switch self {
        case .naturel: "text.bubble"
        case .formel: "briefcase"
        case .mail: "envelope"
        case .chill: "face.smiling"
        case .brut: "waveform"
        }
    }
}

/// Moteur de reconnaissance vocale.
enum Moteur: String, Codable, CaseIterable, Identifiable, Sendable {
    // Seules les versions compressées de large-v3 tiennent dans la mémoire d'un iPhone
    // (liste des modèles pris en charge par Argmax pour les iPhone 15 à 17).
    case parakeet = "parakeet-ultra"
    case whisperLarge = "openai_whisper-large-v3_947MB"
    case whisperTurbo = "openai_whisper-large-v3-v20240930_626MB"
    case apple = "apple"

    var id: String { rawValue }

    var nom: String {
        switch self {
        case .parakeet: "Parakeet Ultra (quasi instantané, recommandé)"
        case .whisperLarge: "Whisper large-v3 (précis mais lent, 947 Mo)"
        case .whisperTurbo: "Whisper large-v3 turbo (plus rapide, 626 Mo)"
        case .apple: "Apple (intégré à iOS)"
        }
    }
}

struct Reglages: Codable, Equatable, Sendable {
    var moteur: Moteur = .parakeet
    var mode: ModeEcriture = .naturel
    /// Repère « Bonjour … Cordialement » et met en page comme un mail, quel que soit le mode.
    var mailAuto: Bool = true
    var vocabulaire: [String] = []
    var retirerHesitations: Bool = true
    var relectureIA: Bool = true
    var chillSansPointFinal: Bool = true
    var chillAucunPoint: Bool = false
    var chillMinuscule: Bool = false
    var insertionAuto: Bool = true
    var correctionAuto: Bool = true
    var sonsTouches: Bool = true
    var vibrationsTouches: Bool = true
    /// Minutes pendant lesquelles le micro reste prêt après une dictée (dictée sans changer d'app).
    var sessionMinutes: Int = 30

    init() {}

    /// Lecture tolérante : un réglage inconnu (ancienne version) reprend sa valeur par défaut
    /// sans faire perdre les autres, en particulier le vocabulaire.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = Reglages()
        moteur = (try? c.decode(Moteur.self, forKey: .moteur)) ?? d.moteur
        mode = (try? c.decode(ModeEcriture.self, forKey: .mode)) ?? d.mode
        mailAuto = (try? c.decode(Bool.self, forKey: .mailAuto)) ?? d.mailAuto
        vocabulaire = (try? c.decode([String].self, forKey: .vocabulaire)) ?? d.vocabulaire
        retirerHesitations = (try? c.decode(Bool.self, forKey: .retirerHesitations)) ?? d.retirerHesitations
        relectureIA = (try? c.decode(Bool.self, forKey: .relectureIA)) ?? d.relectureIA
        chillSansPointFinal = (try? c.decode(Bool.self, forKey: .chillSansPointFinal)) ?? d.chillSansPointFinal
        chillAucunPoint = (try? c.decode(Bool.self, forKey: .chillAucunPoint)) ?? d.chillAucunPoint
        chillMinuscule = (try? c.decode(Bool.self, forKey: .chillMinuscule)) ?? d.chillMinuscule
        insertionAuto = (try? c.decode(Bool.self, forKey: .insertionAuto)) ?? d.insertionAuto
        correctionAuto = (try? c.decode(Bool.self, forKey: .correctionAuto)) ?? d.correctionAuto
        sonsTouches = (try? c.decode(Bool.self, forKey: .sonsTouches)) ?? d.sonsTouches
        vibrationsTouches = (try? c.decode(Bool.self, forKey: .vibrationsTouches)) ?? d.vibrationsTouches
        sessionMinutes = (try? c.decode(Int.self, forKey: .sessionMinutes)) ?? d.sessionMinutes
    }
}

struct Dictee: Codable, Equatable, Sendable {
    var id: UUID = UUID()
    var texte: String
    var brut: String
    var date: Date = .now
    var inseree: Bool = false
}

enum EtatDictee: String, Codable, Sendable {
    case inactif, pret, enregistrement, transcription
}

/// Stockage partagé entre l'app et le clavier.
final class Partage: @unchecked Sendable {
    static let shared = Partage()

    let defaults: UserDefaults
    /// Faux si le groupe d'apps n'a pas été accordé à la signature (sideload) : le clavier passe alors par le presse-papiers.
    let groupeDisponible: Bool

    /// Identifiant réel du groupe : SideStore / AltStore le renomment à la signature
    /// (suffixe avec l'équipe du compte), on le retrouve donc à l'exécution.
    let groupeUtilise: String?

    private init() {
        if let groupe = Self.trouverGroupe(), let d = UserDefaults(suiteName: groupe) {
            defaults = d
            groupeDisponible = true
            groupeUtilise = groupe
        } else {
            defaults = .standard
            groupeDisponible = false
            groupeUtilise = nil
        }
    }

    static func trouverGroupe() -> String? {
        var candidats: [String] = []
        let ici = Bundle.main.bundleURL
        var paquets = [ici]
        if ici.pathExtension == "appex" { paquets.append(ici.deletingLastPathComponent().deletingLastPathComponent()) }
        for paquet in paquets {
            if let info = NSDictionary(contentsOf: paquet.appendingPathComponent("Info.plist")),
               let groupes = info["ALTAppGroups"] as? [String] {
                candidats += groupes
            }
            candidats += groupesDuProfil(paquet)
        }
        candidats.append(groupeApp)
        let fm = FileManager.default
        let utilisables = candidats.filter { fm.containerURL(forSecurityApplicationGroupIdentifier: $0) != nil }
        return utilisables.first(where: { $0.localizedCaseInsensitiveContains("parole") }) ?? utilisables.first
    }

    /// Groupes déclarés dans le profil de signature embarqué (embedded.mobileprovision).
    static func groupesDuProfil(_ paquet: URL) -> [String] {
        guard let data = try? Data(contentsOf: paquet.appendingPathComponent("embedded.mobileprovision")),
              let texte = String(data: data, encoding: .isoLatin1),
              let debut = texte.range(of: "<?xml"),
              let fin = texte.range(of: "</plist>", range: debut.upperBound..<texte.endIndex),
              let xml = String(texte[debut.lowerBound..<fin.upperBound]).data(using: .isoLatin1),
              let plist = try? PropertyListSerialization.propertyList(from: xml, format: nil) as? [String: Any],
              let droits = plist["Entitlements"] as? [String: Any],
              let groupes = droits["com.apple.security.application-groups"] as? [String] else { return [] }
        return groupes
    }

    var reglages: Reglages {
        get { lire("reglages") ?? Reglages() }
        set { ecrire(newValue, "reglages") }
    }

    var derniereDictee: Dictee? {
        get { lire("derniereDictee") }
        set { ecrire(newValue, "derniereDictee") }
    }

    var historique: [Dictee] {
        get { lire("historique") ?? [] }
        set { ecrire(Array(newValue.prefix(50)), "historique") }
    }

    var etat: EtatDictee {
        get { EtatDictee(rawValue: defaults.string(forKey: "etat") ?? "") ?? .inactif }
        set { defaults.set(newValue.rawValue, forKey: "etat") }
    }

    /// Date jusqu'à laquelle l'app garde le micro prêt en arrière-plan.
    var sessionJusqua: Date? {
        get { defaults.object(forKey: "sessionJusqua") as? Date }
        set { defaults.set(newValue, forKey: "sessionJusqua") }
    }

    /// Dernier signe de vie de l'app (mis à jour toutes les 2 s quand le micro est prêt).
    var pouls: Date? {
        get { defaults.object(forKey: "pouls") as? Date }
        set { defaults.set(newValue, forKey: "pouls") }
    }

    /// Vrai si l'app tourne en arrière-plan avec le micro prêt : le clavier peut lancer une dictée sans changer d'app.
    var micPret: Bool {
        guard let pouls, Date().timeIntervalSince(pouls) < 6 else { return false }
        return etat == .pret || etat == .enregistrement || etat == .transcription
    }

    /// Mots que l'utilisateur a gardés tels quels dans le clavier (jamais corrigés ensuite).
    var motsGardes: [String] {
        get { defaults.stringArray(forKey: "motsGardes") ?? [] }
        set { defaults.set(Array(newValue.suffix(2000)), forKey: "motsGardes") }
    }

    /// Niveau sonore (0…1) pour animer l'onde dans le clavier.
    var niveau: Float {
        get { defaults.float(forKey: "niveau") }
        set { defaults.set(newValue, forKey: "niveau") }
    }

    /// Journal de diagnostic (étapes de la dictée, erreurs), lisible dans Réglages.
    var journal: [String] {
        get { defaults.stringArray(forKey: "journal") ?? [] }
        set { defaults.set(Array(newValue.suffix(150)), forKey: "journal") }
    }

    func noter(_ message: String) {
        let heure = Date().formatted(.dateTime.hour().minute().second())
        journal = journal + ["\(heure) \(message)"]
        defaults.synchronize()
    }

    func ajouterAuVocabulaire(_ mot: String) {
        let propre = mot.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !propre.isEmpty else { return }
        var r = reglages
        if !r.vocabulaire.contains(where: { $0.compare(propre, options: [.caseInsensitive, .diacriticInsensitive]) == .orderedSame }) {
            r.vocabulaire.append(propre)
            r.vocabulaire.sort { $0.localizedCaseInsensitiveCompare($1) == .orderedAscending }
            reglages = r
        }
    }

    private func lire<T: Decodable>(_ cle: String) -> T? {
        guard let data = defaults.data(forKey: cle) else { return nil }
        return try? JSONDecoder().decode(T.self, from: data)
    }

    private func ecrire<T: Encodable>(_ valeur: T?, _ cle: String) {
        if let valeur, let data = try? JSONEncoder().encode(valeur) {
            defaults.set(data, forKey: cle)
        } else {
            defaults.removeObject(forKey: cle)
        }
    }
}

/// Signaux entre processus (app ⇄ clavier), sans données : les données passent par `Partage`.
enum Signal: String {
    case demarrer = "io.github.hiraku92.parole.demarrer"
    case arreter = "io.github.hiraku92.parole.arreter"
    case annuler = "io.github.hiraku92.parole.annuler"
    case etatChange = "io.github.hiraku92.parole.etat"
    case resultat = "io.github.hiraku92.parole.resultat"
    case couperMicro = "io.github.hiraku92.parole.couper"

    func envoyer() {
        CFNotificationCenterPostNotification(
            CFNotificationCenterGetDarwinNotifyCenter(),
            CFNotificationName(rawValue as CFString), nil, nil, true)
    }
}

/// Écoute des signaux Darwin. Garder l'objet en vie tant qu'on veut écouter.
final class EcouteSignaux {
    private var actions: [String: () -> Void] = [:]

    func ecouter(_ signal: Signal, _ action: @escaping () -> Void) {
        actions[signal.rawValue] = action
        let observateur = Unmanaged.passUnretained(self).toOpaque()
        CFNotificationCenterAddObserver(
            CFNotificationCenterGetDarwinNotifyCenter(), observateur,
            { _, observateur, nom, _, _ in
                guard let observateur, let nom else { return }
                let moi = Unmanaged<EcouteSignaux>.fromOpaque(observateur).takeUnretainedValue()
                let cle = nom.rawValue as String
                DispatchQueue.main.async { moi.actions[cle]?() }
            },
            signal.rawValue as CFString, nil, .deliverImmediately)
    }

    deinit {
        CFNotificationCenterRemoveEveryObserver(
            CFNotificationCenterGetDarwinNotifyCenter(), Unmanaged.passUnretained(self).toOpaque())
    }
}
