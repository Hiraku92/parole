import Foundation

// Essais des règles de mise en forme, lancés à chaque compilation sur GitHub.
var echecs = 0
func verifier(_ nom: String, _ obtenu: String, _ attendu: String) {
    if obtenu == attendu {
        print("OK   \(nom)")
    } else {
        echecs += 1
        print("ÉCHEC \(nom)\n  attendu : \(attendu.debugDescription)\n  obtenu  : \(obtenu.debugDescription)")
    }
}

var r = Reglages()
r.vocabulaire = ["FuransuJapon", "Eiffage", "Discover", "Keycloak", "Benjamin"]

verifier("vocabulaire, mot collé",
         MiseEnForme.appliquerVocabulaire("j'ai écrit sur furansu japon hier", vocabulaire: r.vocabulaire),
         "j'ai écrit sur FuransuJapon hier")
verifier("vocabulaire, casse",
         MiseEnForme.appliquerVocabulaire("le projet eiffage avance", vocabulaire: r.vocabulaire),
         "le projet Eiffage avance")
verifier("vocabulaire, à l'oreille",
         MiseEnForme.appliquerVocabulaire("va sur dis cover", vocabulaire: r.vocabulaire),
         "va sur Discover")
verifier("vocabulaire, pas de faux positif",
         MiseEnForme.appliquerVocabulaire("les enfants sont partis", vocabulaire: r.vocabulaire),
         "les enfants sont partis")
verifier("hésitations",
         MiseEnForme.retirerHesitations("Euh, je pense euh que c'est bon"),
         "je pense que c'est bon")
verifier("chill, point final",
         MiseEnForme.chill("Ça marche, à demain.", aucunPoint: false, minuscule: false),
         "Ça marche, à demain")
verifier("chill, garde les ...",
         MiseEnForme.chill("Bon...", aucunPoint: false, minuscule: false),
         "Bon...")
verifier("mail auto, détection",
         MiseEnForme.ressembleAUnMail("Bonjour Paul, je t'envoie le fichier. Cordialement, Benjamin") ? "oui" : "non", "oui")
verifier("mail auto, pas un mail",
         MiseEnForme.ressembleAUnMail("Bonjour à toi aussi") ? "oui" : "non", "non")
verifier("mail auto, mise en page",
         MiseEnForme.mettreEnPageMail("Bonjour Paul, je t'envoie le fichier demandé. Par ailleurs, la réunion est décalée à jeudi. Cordialement, Benjamin"),
         "Bonjour Paul,\n\nJe t'envoie le fichier demandé.\n\nPar ailleurs, la réunion est décalée à jeudi.\n\nCordialement,\nBenjamin")
verifier("naturel, majuscule et point",
         MiseEnForme.finaliser("ok on se voit demain", reglages: r, mode: .naturel),
         "Ok on se voit demain.")
verifier("chill complet",
         MiseEnForme.finaliser("Grave, je passe vers 20 h.", reglages: r, mode: .chill),
         "Grave, je passe vers 20 h")

// Correction automatique du clavier
let dico = Autocorrection(fichier: URL(fileURLWithPath: "Clavier/Ressources/fr.txt"))
let cas: [(String, String?)] = [
    ("bonjoir", "bonjour"), ("etait", "était"), ("jai", "j'ai"), ("cest", "c'est"), ("ca", "ça"),
    ("aujourdhui", "aujourd'hui"), ("apeller", "appeler"), ("pourqoui", "pourquoi"), ("tres", "très"),
    ("commetn", "comment"), ("mzrci", "merci"), ("quil", "qu'il"), ("deja", "déjà"), ("vraimznt", "vraiment"),
    ("maison", nil), ("pourquoi", nil), ("demain", nil), ("ou", nil), ("la", nil),
]
let debut = Date()
for (tape, attendu) in cas {
    verifier("correction « \(tape) »", dico.correction(tape) ?? "(aucune)", attendu ?? "(aucune)")
}
print(String(format: "Temps moyen par mot : %.1f ms", Date().timeIntervalSince(debut) * 1000 / Double(cas.count)))

print(echecs == 0 ? "\nTout est bon." : "\n\(echecs) échec(s).")
exit(echecs == 0 ? 0 : 1)
