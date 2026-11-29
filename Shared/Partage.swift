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
    case whisperLarge = "openai_whisper-large-v3-v20240930"
    case whisperTurbo = "openai_whisper-large-v3-v20240930_turbo"
    case whisperCompact = "openai_whisper-large-v3-v20240930_626MB"
    case apple = "apple"

    var id: String { rawValue }

    var nom: String {
        switch self {
        case .whisperLarge: "Whisper large-v3 (le plus précis)"
        case .whisperTurbo: "Whisper large-v3 turbo (rapide)"
        case .whisperCompact: "Whisper large-v3 compact (626 Mo)"
        case .apple: "Apple (intégré à iOS)"
        }
    }
}

struct Reglages: Codable, Equatable, Sendable {
    var moteur: Moteur = .whisperLarge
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
    var sessionMinutes: Int = 5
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

    private init() {
        if let d = UserDefaults(suiteName: groupeApp),
           FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: groupeApp) != nil {
            defaults = d
            groupeDisponible = true
        } else {
            defaults = .standard
            groupeDisponible = false
        }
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
