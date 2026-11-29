import SwiftUI
import UIKit

final class KeyboardViewController: UIInputViewController {
    let etat = EtatClavier()
    private var hote: UIHostingController<ClavierRacine>?
    private var zone: ZoneTactile?
    private var contrainteHauteur: NSLayoutConstraint?
    private let signaux = EcouteSignaux()

    override func viewDidLoad() {
        super.viewDidLoad()
        etat.controleur = self

        let hote = UIHostingController(rootView: ClavierRacine(etat: etat))
        hote.view.backgroundColor = .clear
        hote.view.translatesAutoresizingMaskIntoConstraints = false
        addChild(hote)
        view.addSubview(hote.view)
        hote.didMove(toParent: self)
        self.hote = hote

        let zone = ZoneTactile(etat: etat)
        zone.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(zone)
        self.zone = zone

        for v in [hote.view!, zone] {
            NSLayoutConstraint.activate([
                v.leadingAnchor.constraint(equalTo: view.leadingAnchor),
                v.trailingAnchor.constraint(equalTo: view.trailingAnchor),
                v.topAnchor.constraint(equalTo: view.topAnchor),
                v.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            ])
        }

        let h = view.heightAnchor.constraint(equalToConstant: hauteur())
        h.priority = UILayoutPriority(999)
        h.isActive = true
        contrainteHauteur = h

        signaux.ecouter(.resultat) { [weak self] in self?.etat.dicteeRecue() }
        signaux.ecouter(.etatChange) { [weak self] in self?.etat.rafraichirDictee() }

        requestSupplementaryLexicon { [weak self] lexique in
            self?.etat.correcteur.lexique = lexique.entries.map { ($0.userInput, $0.documentText) }
        }
        mettreAJourApparence()
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        mettreAJourApparence()
        etat.apparition()
    }

    override func viewWillLayoutSubviews() {
        super.viewWillLayoutSubviews()
        let paysage = view.bounds.width > 500 && view.bounds.width > view.bounds.height * 1.5
        if paysage != etat.paysage { etat.paysage = paysage }
        contrainteHauteur?.constant = hauteur()
    }

    private func hauteur() -> CGFloat {
        etat.paysage ? 44 + 4 + 4 * 33 + 3 * 6 + 4 : 44 + 8 + 4 * 45 + 3 * 11 + 6
    }

    override func textDidChange(_ textInput: UITextInput?) {
        super.textDidChange(textInput)
        mettreAJourApparence()
        etat.contexteChange()
    }

    override func selectionDidChange(_ textInput: UITextInput?) {
        super.selectionDidChange(textInput)
        etat.calculerSuggestions()
    }

    override func traitCollectionDidChange(_ previousTraitCollection: UITraitCollection?) {
        super.traitCollectionDidChange(previousTraitCollection)
        mettreAJourApparence()
    }

    /// Clair ou sombre comme le système, sauf si l'app hôte demande un clavier sombre.
    private func mettreAJourApparence() {
        let sombre = textDocumentProxy.keyboardAppearance == .dark || traitCollection.userInterfaceStyle == .dark
        if sombre != etat.sombre { etat.sombre = sombre }
    }

    /// Identifiant de l'app où l'on écrit (propriété privée d'iOS ; peut être absente).
    var identifiantHote: String? {
        for nom in ["_hostBundleID", "_hostApplicationBundleIdentifier"] {
            let s = NSSelectorFromString(nom)
            for objet in [self as NSObject, parent as NSObject?].compactMap({ $0 }) where objet.responds(to: s) {
                if let v = objet.perform(s)?.takeUnretainedValue() as? String, !v.isEmpty, v != "<null>" { return v }
            }
        }
        return nil
    }

    /// Ouvre l'app Parole (un clavier n'a pas accès au micro : c'est l'app qui écoute).
    func ouvrirApp(_ url: URL) {
        var repondeur: UIResponder? = self
        while let r = repondeur {
            if let app = r as? UIApplication {
                // open(_:options:) est interdit aux extensions à la compilation : on l'appelle par le runtime Objective-C.
                let selecteur = NSSelectorFromString("openURL:options:completionHandler:")
                if let methode = class_getInstanceMethod(UIApplication.self, selecteur) {
                    typealias Ouvrir = @convention(c) (AnyObject, Selector, NSURL, NSDictionary, AnyObject?) -> Void
                    let ouvrir = unsafeBitCast(method_getImplementation(methode), to: Ouvrir.self)
                    ouvrir(app, selecteur, url as NSURL, NSDictionary(), nil)
                    return
                }
            }
            repondeur = r.next
        }
        extensionContext?.open(url, completionHandler: nil)
    }
}
