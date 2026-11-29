import UIKit

enum Plan: Equatable { case lettres, chiffres, symboles }

enum Majuscule: Equatable { case non, oui, verrou }

enum ActionTouche: Equatable {
    case caractere(String)
    case maj
    case effacer
    case espace
    case retour
    case plan(Plan)
    case globe
    case micro
}

enum Largeur: Equatable {
    /// En nombre de touches « lettre ».
    case unites(CGFloat)
    /// Se partage la place qui reste, au prorata.
    case flexible(CGFloat)
}

struct Touche: Identifiable, Equatable {
    let id: String
    let action: ActionTouche
    let largeur: Largeur
    /// Variantes au doigt appuyé (accents…), la première est la touche elle-même.
    let variantes: [String]

    init(_ id: String, _ action: ActionTouche, _ largeur: Largeur = .unites(1), variantes: [String] = []) {
        self.id = id; self.action = action; self.largeur = largeur; self.variantes = variantes
    }

    var estSpeciale: Bool {
        if case .caractere = action { return false }
        if case .espace = action { return false }
        return true
    }

    static func car(_ c: String, _ largeur: Largeur = .unites(1)) -> Touche {
        Touche("c-" + c, .caractere(c), largeur, variantes: accents[c] ?? [])
    }

    static let accents: [String: [String]] = [
        "e": ["e", "é", "è", "ê", "ë", "ē", "ę"],
        "a": ["a", "à", "â", "æ", "ä", "á", "ã", "å"],
        "c": ["c", "ç", "ć", "č"],
        "i": ["i", "î", "ï", "ì", "í", "ī"],
        "o": ["o", "ô", "œ", "ö", "ò", "ó", "õ", "ø"],
        "u": ["u", "ù", "û", "ü", "ú", "ū"],
        "y": ["y", "ÿ"],
        "n": ["n", "ñ", "ń"],
        "s": ["s", "ß", "ś", "š"],
        "z": ["z", "ž", "ź", "ż"],
        "'": ["'", "’", "‘", "«", "»"],
        "-": ["-", "–", "—", "•"],
        ".": [".", "…"],
        "€": ["€", "$", "£", "¥", "₩"],
        "0": ["0", "°"],
        "?": ["?", "¿"],
        "!": ["!", "¡"],
        "\"": ["\"", "«", "»", "„", "“", "”"],
        "&": ["&", "§"],
        "/": ["/", "\\"],
        "%": ["%", "‰"],
        "=": ["=", "≠", "≈"],
    ]
}

enum Disposition {
    static func rangees(plan: Plan, typeClavier: UIKeyboardType, retour: String, globe: Bool) -> [[Touche]] {
        var r: [[Touche]]
        switch plan {
        case .lettres:
            r = [
                "azertyuiop".map { Touche.car(String($0)) },
                "qsdfghjklm".map { Touche.car(String($0)) },
                [Touche("maj", .maj, .flexible(1))] + "wxcvbn".map { Touche.car(String($0)) } + [Touche.car("'"), Touche("effacer", .effacer, .flexible(1))],
            ]
        case .chiffres:
            r = [
                "1234567890".map { Touche.car(String($0)) },
                ["-", "/", ":", ";", "(", ")", "€", "&", "@", "\""].map { Touche.car($0) },
                [Touche("p-sym", .plan(.symboles), .flexible(1))] + [".", ",", "?", "!", "'"].map { Touche.car($0, .unites(1.42)) } + [Touche("effacer", .effacer, .flexible(1))],
            ]
        case .symboles:
            r = [
                ["[", "]", "{", "}", "#", "%", "^", "*", "+", "="].map { Touche.car($0) },
                ["_", "\\", "|", "~", "<", ">", "$", "£", "¥", "•"].map { Touche.car($0) },
                [Touche("p-chi", .plan(.chiffres), .flexible(1))] + [".", ",", "?", "!", "'"].map { Touche.car($0, .unites(1.42)) } + [Touche("effacer", .effacer, .flexible(1))],
            ]
        }

        var bas: [Touche] = [plan == .lettres ? Touche("p-123", .plan(.chiffres), .unites(1.27)) : Touche("p-abc", .plan(.lettres), .unites(1.27))]
        if globe { bas.append(Touche("globe", .globe, .unites(1.27))) }
        bas.append(Touche("micro", .micro, .unites(1.27)))
        switch typeClavier {
        case .emailAddress:
            bas += [Touche("espace", .espace, .flexible(1)), Touche("b-@", .caractere("@"), .unites(1.1)), Touche("b-.", .caractere("."), .unites(1.1))]
        case .URL, .webSearch:
            bas += [Touche("espace", .espace, .flexible(1)), Touche("b-/", .caractere("/"), .unites(1.1)), Touche("b-.", .caractere("."), .unites(1.1))]
        default:
            bas.append(Touche("espace", .espace, .flexible(1)))
        }
        bas.append(Touche("retour", .retour, .unites(2.55)))
        r.append(bas)
        return r
    }

    static func libelleRetour(_ type: UIReturnKeyType?) -> (texte: String, bleu: Bool) {
        switch type {
        case .go: ("aller", true)
        case .search, .google, .yahoo: ("rechercher", true)
        case .send: ("envoyer", true)
        case .done: ("OK", true)
        case .next: ("suivant", false)
        case .join: ("rejoindre", true)
        case .route: ("itinéraire", true)
        case .continue: ("continuer", false)
        case .emergencyCall: ("urgence", true)
        default: ("retour", false)
        }
    }
}
