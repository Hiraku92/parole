import SwiftUI

// MARK: - Couleurs proches du clavier d'iOS

struct Palette {
    let sombre: Bool
    var touche: Color { sombre ? Color(white: 0.42) : .white }
    var toucheSpeciale: Color { sombre ? Color(white: 0.27) : Color(red: 0.67, green: 0.69, blue: 0.73) }
    var toucheAppuyee: Color { sombre ? Color(white: 0.27) : Color(red: 0.67, green: 0.69, blue: 0.73) }
    var specialeAppuyee: Color { sombre ? Color(white: 0.42) : .white }
    var texte: Color { sombre ? .white : .black }
    var ombre: Color { sombre ? .black.opacity(0.5) : Color(red: 0.53, green: 0.54, blue: 0.56) }
    var bulle: Color { sombre ? Color(white: 0.42) : .white }
    var separateur: Color { sombre ? .white.opacity(0.2) : .black.opacity(0.15) }
    var bleu: Color { Color(red: 0, green: 0.48, blue: 1) }
}

struct CadresTouches: PreferenceKey {
    static let defaultValue: [String: CGRect] = [:]
    static func reduce(value: inout [String: CGRect], nextValue: () -> [String: CGRect]) {
        value.merge(nextValue()) { $1 }
    }
}

struct ClavierRacine: View {
    @ObservedObject var etat: EtatClavier

    var body: some View {
        let palette = Palette(sombre: etat.sombre)
        VStack(spacing: 0) {
            BarreVue(etat: etat, palette: palette)
                .frame(height: 44)
            TouchesVue(etat: etat, palette: palette)
        }
        .coordinateSpace(name: "clavier")
        .onPreferenceChange(CadresTouches.self) { etat.cadres = $0 }
        .overlay(alignment: .topLeading) { BullesVue(etat: etat, palette: palette) }
        .environment(\.colorScheme, etat.sombre ? .dark : .light)
    }
}

// MARK: - Touches

struct TouchesVue: View {
    @ObservedObject var etat: EtatClavier
    let palette: Palette

    var body: some View {
        GeometryReader { geo in
            let marge: CGFloat = 3
            let ecart: CGFloat = etat.paysage ? 7 : 6
            let unite = (geo.size.width - 2 * marge - 9 * ecart) / 10
            let hauteur: CGFloat = etat.paysage ? 33 : 45
            let ecartV: CGFloat = etat.paysage ? 6 : 11
            VStack(spacing: ecartV) {
                ForEach(Array(etat.rangees.enumerated()), id: \.offset) { _, rangee in
                    HStack(spacing: ecart) {
                        ForEach(rangee) { t in
                            ToucheVue(touche: t, etat: etat, palette: palette)
                                .frame(width: largeur(t, rangee: rangee, unite: unite, total: geo.size.width - 2 * marge, ecart: ecart), height: hauteur)
                        }
                    }
                }
            }
            .padding(.horizontal, marge)
            .padding(.top, etat.paysage ? 4 : 8)
            .frame(width: geo.size.width, alignment: .top)
        }
    }

    private func largeur(_ t: Touche, rangee: [Touche], unite: CGFloat, total: CGFloat, ecart: CGFloat) -> CGFloat {
        switch t.largeur {
        case .unites(let n): return unite * n
        case .flexible(let poids):
            var fixe: CGFloat = ecart * CGFloat(rangee.count - 1)
            var poidsTotal: CGFloat = 0
            for autre in rangee {
                switch autre.largeur {
                case .unites(let n): fixe += unite * n
                case .flexible(let p): poidsTotal += p
                }
            }
            return max(unite, (total - fixe) * poids / max(poidsTotal, 1))
        }
    }
}

struct ToucheVue: View {
    let touche: Touche
    @ObservedObject var etat: EtatClavier
    let palette: Palette

    var body: some View {
        let appuyee = etat.pressees.contains(touche.id)
        let speciale = estSpeciale
        let fond: Color = {
            if case .retour = touche.action, etat.retour.bleu { return appuyee ? palette.toucheSpeciale : palette.bleu }
            if case .maj = touche.action, etat.maj != .non { return palette.touche }
            if speciale { return appuyee ? palette.specialeAppuyee : palette.toucheSpeciale }
            return appuyee && !aBulle ? palette.toucheAppuyee : palette.touche
        }()
        RoundedRectangle(cornerRadius: 7, style: .continuous)
            .fill(fond)
            .shadow(color: palette.ombre, radius: 0, x: 0, y: 1)
            .overlay { libelle }
            .opacity(etat.pressees.contains("curseur") && !estEspace ? 0.25 : 1)
            .background(GeometryReader { g in
                Color.clear.preference(key: CadresTouches.self, value: [touche.id: g.frame(in: .named("clavier"))])
            })
    }

    private var estEspace: Bool { if case .espace = touche.action { return true }; return false }
    private var aBulle: Bool { if case .caractere = touche.action { return !etat.paysage }; return false }

    private var estSpeciale: Bool {
        switch touche.action {
        case .caractere, .espace: return false
        default: return true
        }
    }

    @ViewBuilder private var libelle: some View {
        switch touche.action {
        case .caractere(let c):
            Text(etat.plan == .lettres && etat.maj != .non ? c.uppercased() : c)
                .font(.system(size: etat.plan == .lettres ? 22.5 : 21, weight: .regular))
                .foregroundStyle(palette.texte)
                .offset(y: etat.plan == .lettres && etat.maj == .non ? -1 : 0)
        case .maj:
            Image(systemName: etat.maj == .verrou ? "capslock.fill" : etat.maj == .oui ? "shift.fill" : "shift")
                .font(.system(size: 16, weight: .regular)).foregroundStyle(palette.texte)
        case .effacer:
            Image(systemName: etat.pressees.contains(touche.id) ? "delete.left.fill" : "delete.left")
                .font(.system(size: 16.5, weight: .regular)).foregroundStyle(palette.texte)
        case .espace:
            Text(etat.pressees.contains("curseur") ? "" : "espace").font(.system(size: 15)).foregroundStyle(palette.texte)
        case .retour:
            if etat.retour.texte == "retour" {
                Image(systemName: "return").font(.system(size: 16)).foregroundStyle(palette.texte)
            } else {
                Text(etat.retour.texte).font(.system(size: 15))
                    .foregroundStyle(etat.retour.bleu ? .white : palette.texte)
            }
        case .plan(let p):
            Text(p == .lettres ? "ABC" : p == .chiffres ? "123" : "#+=").font(.system(size: 15)).foregroundStyle(palette.texte)
        case .globe:
            Image(systemName: "globe").font(.system(size: 16)).foregroundStyle(palette.texte)
        case .micro:
            Image(systemName: etat.etatDictee == .enregistrement ? "stop.fill" : "mic")
                .font(.system(size: 16)).foregroundStyle(etat.etatDictee == .enregistrement ? .red : palette.texte)
        }
    }
}

// MARK: - Bulles d'aperçu et accents

struct BullesVue: View {
    @ObservedObject var etat: EtatClavier
    let palette: Palette

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .topLeading) {
                if let id = etat.apercu, !etat.paysage, let cadre = etat.cadres[id], let t = touche(id), case .caractere(let c) = t.action {
                    let largeur = cadre.width + 22
                    let hauteur = cadre.height * 1.15
                    let x = min(max(cadre.midX - largeur / 2, 1), geo.size.width - largeur - 1)
                    Text(etat.plan == .lettres && etat.maj != .non ? c.uppercased() : c)
                        .font(.system(size: 32))
                        .foregroundStyle(palette.texte)
                        .frame(width: largeur, height: hauteur)
                        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(palette.bulle)
                            .shadow(color: .black.opacity(0.25), radius: 3, y: 1))
                        .offset(x: x, y: cadre.minY - hauteur - 4)
                        .allowsHitTesting(false)
                }
                if let v = etat.variantes, let cadre = etat.cadres[v.touche] {
                    let x = ZoneTactile.origineVariantes(cadre: cadre, nombre: v.options.count, largeurTotale: geo.size.width)
                    HStack(spacing: 0) {
                        ForEach(Array(v.options.enumerated()), id: \.offset) { i, option in
                            Text(option)
                                .font(.system(size: 23))
                                .foregroundStyle(i == v.choix ? .white : palette.texte)
                                .frame(width: cadre.width, height: cadre.height + 4)
                                .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(i == v.choix ? palette.bleu : .clear))
                        }
                    }
                    .padding(4)
                    .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(palette.bulle)
                        .shadow(color: .black.opacity(0.3), radius: 4, y: 1))
                    .offset(x: x - 4, y: max(0, cadre.minY - cadre.height - 16))
                    .allowsHitTesting(false)
                }
            }
        }
    }

    private func touche(_ id: String) -> Touche? {
        etat.rangees.joined().first { $0.id == id }
    }
}

// MARK: - Barre du haut : suggestions, dictée, modes

struct BarreVue: View {
    @ObservedObject var etat: EtatClavier
    let palette: Palette

    var body: some View {
        Group {
            if etat.choixMode {
                modes
            } else if etat.etatDictee == .enregistrement {
                enregistrement
            } else if etat.etatDictee == .transcription {
                HStack(spacing: 10) {
                    ProgressView()
                    Text("Transcription…").font(.system(size: 16)).foregroundStyle(palette.texte)
                }
                .frame(maxWidth: .infinity)
            } else if let d = etat.dicteeEnAttente {
                HStack(spacing: 8) {
                    boutonParole
                    Button { etat.inserer(d) } label: {
                        HStack(spacing: 6) {
                            Image(systemName: "text.insert")
                            Text(d.texte.replacingOccurrences(of: "\n", with: " ")).lineLimit(1)
                        }
                        .font(.system(size: 15))
                        .padding(.horizontal, 12).frame(height: 34)
                        .background(Capsule().fill(Color.purple.opacity(0.25)))
                    }
                    .foregroundStyle(palette.texte)
                    Button { etat.dicteeEnAttente = nil } label: { Image(systemName: "xmark").font(.system(size: 13, weight: .semibold)) }
                        .foregroundStyle(.secondary).frame(width: 30)
                }
                .padding(.horizontal, 6)
            } else if !etat.accesComplet {
                HStack {
                    boutonParole
                    Text("Active « Autoriser l'accès complet » pour la dictée").font(.system(size: 13)).foregroundStyle(.secondary)
                    Spacer()
                }.padding(.horizontal, 6)
            } else {
                suggestions
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var boutonParole: some View {
        Button { etat.choixMode.toggle() } label: {
            Image(systemName: etat.mode.symbole)
                .font(.system(size: 16, weight: .medium))
                .frame(width: 36, height: 36)
                .background(Circle().fill(LinearGradient(colors: [.indigo, .purple, .pink], startPoint: .topLeading, endPoint: .bottomTrailing)).opacity(0.9))
                .foregroundStyle(.white)
        }
        .accessibilityLabel("Mode de dictée : \(etat.mode.nom)")
    }

    private var suggestions: some View {
        HStack(spacing: 0) {
            boutonParole.padding(.leading, 6)
            ForEach(Array(etat.suggestions.enumerated()), id: \.element.id) { i, s in
                if i > 0 { Rectangle().fill(palette.separateur).frame(width: 1, height: 22) }
                Button { etat.choisirSuggestion(s) } label: {
                    Text(s.estOriginal ? "« \(s.texte) »" : s.texte)
                        .font(.system(size: 15.5, weight: s.estAuto ? .medium : .regular))
                        .lineLimit(1).minimumScaleFactor(0.7)
                        .foregroundStyle(palette.texte)
                        .frame(maxWidth: .infinity).frame(height: 34)
                        .background(RoundedRectangle(cornerRadius: 7).fill(s.estAuto ? palette.touche.opacity(etat.sombre ? 0.6 : 0.9) : .clear))
                        .padding(.horizontal, 3)
                }
            }
            if etat.suggestions.isEmpty { Spacer() }
            if etat.etatDictee == .pret {
                Button { etat.couperMicro() } label: {
                    Image(systemName: "mic.slash.fill").font(.system(size: 13)).frame(width: 34, height: 34)
                }
                .foregroundStyle(.orange)
                .accessibilityLabel("Couper le micro")
            }
        }
    }

    private var enregistrement: some View {
        HStack(spacing: 12) {
            Button { etat.annulerDictee() } label: {
                Image(systemName: "xmark").font(.system(size: 15, weight: .semibold)).frame(width: 34, height: 34)
                    .background(Circle().fill(palette.toucheSpeciale))
            }
            .foregroundStyle(palette.texte)
            Onde(niveau: etat.niveau)
                .frame(height: 26)
            Button { etat.arreterDictee() } label: {
                Text("Terminé").font(.system(size: 15, weight: .semibold))
                    .padding(.horizontal, 16).frame(height: 34)
                    .background(Capsule().fill(LinearGradient(colors: [.indigo, .purple], startPoint: .leading, endPoint: .trailing)))
                    .foregroundStyle(.white)
            }
        }
        .padding(.horizontal, 8)
    }

    private var modes: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                ForEach(ModeEcriture.allCases) { m in
                    Button { etat.changerMode(m) } label: {
                        Label(m.nom, systemImage: m.symbole)
                            .font(.system(size: 14, weight: .medium))
                            .padding(.horizontal, 12).frame(height: 32)
                            .background(Capsule().fill(m == etat.mode ? AnyShapeStyle(Color.purple) : AnyShapeStyle(palette.toucheSpeciale)))
                            .foregroundStyle(m == etat.mode ? .white : palette.texte)
                    }
                }
            }
            .padding(.horizontal, 8)
        }
    }
}

/// Petite onde qui suit la voix pendant l'enregistrement.
struct Onde: View {
    var niveau: Float

    var body: some View {
        TimelineView(.animation) { ctx in
            let t = ctx.date.timeIntervalSinceReferenceDate
            HStack(spacing: 3) {
                ForEach(0..<24, id: \.self) { i in
                    let phase = sin(t * 7 + Double(i) * 0.55) * 0.5 + 0.5
                    let h = 4 + CGFloat(niveau) * 22 * CGFloat(0.35 + 0.65 * phase)
                    Capsule()
                        .fill(LinearGradient(colors: [.indigo, .purple, .pink], startPoint: .bottom, endPoint: .top))
                        .frame(width: 3, height: h)
                }
            }
            .frame(maxWidth: .infinity)
        }
    }
}
