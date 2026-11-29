import UIKit

/// Calque transparent posé sur les touches : gère tous les doigts à la fois (frappe rapide
/// à deux pouces), sans zone morte entre les touches, l'appui long (accents, effacement),
/// et le glissé sur la barre d'espace pour déplacer le curseur.
final class ZoneTactile: UIView {
    let etat: EtatClavier
    /// Hauteur de la barre de suggestions, au-dessus : ses boutons restent touchables.
    var hauteurBarre: CGFloat = 44

    private final class Suivi {
        var touche: Touche
        let debut: CGPoint
        var validee = false
        var variantesOuvertes = false
        var curseur = false
        var dernierX: CGFloat
        var appuiLong: DispatchWorkItem?
        init(touche: Touche, debut: CGPoint) { self.touche = touche; self.debut = debut; self.dernierX = debut.x }
    }

    private var suivis: [ObjectIdentifier: Suivi] = [:]

    init(etat: EtatClavier) {
        self.etat = etat
        super.init(frame: .zero)
        isMultipleTouchEnabled = true
        backgroundColor = .clear
    }

    required init?(coder: NSCoder) { fatalError() }

    override func point(inside point: CGPoint, with event: UIEvent?) -> Bool {
        point.y >= hauteurBarre - 4 && !etat.choixMode
    }

    private func touche(en point: CGPoint) -> Touche? {
        var meilleure: (Touche, CGFloat)?
        for rangee in etat.rangees {
            for t in rangee {
                guard let cadre = etat.cadres[t.id] else { continue }
                let dx = max(cadre.minX - point.x, 0, point.x - cadre.maxX)
                let dy = max(cadre.minY - point.y, 0, point.y - cadre.maxY)
                let d = dx * dx + dy * dy * 1.6
                if meilleure == nil || d < meilleure!.1 { meilleure = (t, d) }
            }
        }
        return meilleure?.0
    }

    // MARK: - Doigts

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        // Un nouveau doigt valide les lettres encore appuyées (frappe « en roulement »).
        for (_, s) in suivis where !s.validee && !s.variantesOuvertes && !s.curseur {
            if case .caractere = s.touche.action { valider(s) }
        }
        for touch in touches {
            let p = touch.location(in: self)
            guard let t = touche(en: p) else { continue }
            let s = Suivi(touche: t, debut: p)
            suivis[ObjectIdentifier(touch)] = s
            etat.pressees.insert(t.id)
            etat.retourTactile(t)
            switch t.action {
            case .caractere:
                etat.apercu = t.id
                if t.variantes.count > 1 { programmerVariantes(s) }
            case .effacer:
                etat.effacer()
                s.validee = true
                let travail = DispatchWorkItem { [weak self] in self?.etat.commencerEffacementRepete() }
                s.appuiLong = travail
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.45, execute: travail)
            case .maj:
                etat.executer(t); s.validee = true
            case .espace:
                let travail = DispatchWorkItem { [weak self, weak s] in
                    guard let s, !s.validee else { return }
                    s.curseur = true
                    self?.etat.pressees.insert("curseur")
                    UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                }
                s.appuiLong = travail
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.4, execute: travail)
            default:
                break
            }
        }
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
        for touch in touches {
            guard let s = suivis[ObjectIdentifier(touch)], !s.validee else { continue }
            let p = touch.location(in: self)

            if s.variantesOuvertes, let v = etat.variantes, let cadre = etat.cadres[s.touche.id] {
                let largeur = cadre.width
                let origine = origineVariantes(cadre: cadre, nombre: v.options.count)
                let index = Int(((p.x - origine) / largeur).rounded(.down))
                let choix = min(max(index, 0), v.options.count - 1)
                if choix != v.choix { etat.variantes = (v.touche, v.options, choix); UISelectionFeedbackGenerator().selectionChanged() }
                continue
            }

            if case .espace = s.touche.action {
                if !s.curseur, abs(p.x - s.debut.x) > 14 { s.curseur = true; s.appuiLong?.cancel(); etat.pressees.insert("curseur") }
                if s.curseur {
                    let pas: CGFloat = 9
                    let delta = p.x - s.dernierX
                    if abs(delta) >= pas {
                        let n = Int(delta / pas)
                        etat.deplacerCurseur(n)
                        s.dernierX += CGFloat(n) * pas
                    }
                }
                continue
            }

            // Le doigt glisse vers une autre lettre : c'est elle qui sera tapée au lâcher.
            if case .caractere = s.touche.action, let t = touche(en: p), t.id != s.touche.id, case .caractere = t.action {
                etat.pressees.remove(s.touche.id)
                s.appuiLong?.cancel()
                s.touche = t
                etat.pressees.insert(t.id)
                etat.apercu = t.id
                if t.variantes.count > 1 { programmerVariantes(s) }
            }
        }
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
        for touch in touches {
            guard let s = suivis.removeValue(forKey: ObjectIdentifier(touch)) else { continue }
            s.appuiLong?.cancel()
            if case .effacer = s.touche.action { etat.arreterEffacementRepete() }
            if s.variantesOuvertes, let v = etat.variantes {
                etat.executer(s.touche, variante: v.options[v.choix])
                etat.variantes = nil
            } else if !s.validee && !s.curseur {
                etat.executer(s.touche)
            }
            if s.curseur { etat.pressees.remove("curseur") }
            relacher(s)
        }
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
        for touch in touches {
            guard let s = suivis.removeValue(forKey: ObjectIdentifier(touch)) else { continue }
            s.appuiLong?.cancel()
            etat.arreterEffacementRepete()
            etat.variantes = nil
            etat.pressees.remove("curseur")
            relacher(s)
        }
    }

    // MARK: - Outils

    private func valider(_ s: Suivi) {
        s.appuiLong?.cancel()
        etat.executer(s.touche)
        s.validee = true
        relacher(s, garderAppui: true)
    }

    private func relacher(_ s: Suivi, garderAppui: Bool = false) {
        if !garderAppui || true { etat.pressees.remove(s.touche.id) }
        if etat.apercu == s.touche.id { etat.apercu = nil }
    }

    private func programmerVariantes(_ s: Suivi) {
        s.appuiLong?.cancel()
        let travail = DispatchWorkItem { [weak self, weak s] in
            guard let self, let s, !s.validee else { return }
            s.variantesOuvertes = true
            var options = s.touche.variantes
            if self.etat.plan == .lettres, self.etat.maj != .non { options = options.map { $0.uppercased() } }
            self.etat.apercu = nil
            self.etat.variantes = (s.touche.id, options, min(1, options.count - 1))
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
        }
        s.appuiLong = travail
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.38, execute: travail)
    }

    /// Abscisse de la première variante (même calcul que l'affichage).
    func origineVariantes(cadre: CGRect, nombre: Int) -> CGFloat {
        Self.origineVariantes(cadre: cadre, nombre: nombre, largeurTotale: bounds.width)
    }

    static func origineVariantes(cadre: CGRect, nombre: Int, largeurTotale: CGFloat) -> CGFloat {
        let largeur = cadre.width * CGFloat(nombre)
        var x = cadre.minX
        if x + largeur > largeurTotale - 4 { x = cadre.maxX - largeur }
        return max(4, x)
    }
}
