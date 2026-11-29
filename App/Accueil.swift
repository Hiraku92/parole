import SwiftUI

struct Accueil: View {
    @EnvironmentObject private var c: Controleur
    @State private var selection: TextSelection?
    @State private var montrerReglages = false
    @State private var montrerHistorique = false
    @State private var montrerComparaison = false
    @State private var copie = false
    @FocusState private var edition: Bool

    var body: some View {
        NavigationStack {
            ZStack {
                fond
                ScrollView {
                    VStack(spacing: 28) {
                        selecteurMode
                        Button { c.basculer() } label: {
                            Orbe(niveau: c.niveau, etat: c.etat)
                                .frame(width: 210, height: 210)
                                .padding(30)
                        }
                        .buttonStyle(.plain)
                        .disabled(c.etat == .transcription || c.progressionModele < 1)

                        Text(legende)
                            .font(.headline)
                            .foregroundStyle(.secondary)
                            .contentTransition(.opacity)
                            .animation(.easeInOut, value: c.etat)

                        if c.depuisClavier && c.etat == .enregistrement {
                            bandeau("Reviens dans ton app (« ◀ » en haut à gauche) : je continue d'écouter. Touche « Terminé » dans le clavier quand tu as fini. Ensuite, pendant \(c.reglages.sessionMinutes) min, le micro du clavier dictera sans repasser par ici.", symbole: "arrow.uturn.backward.circle.fill")
                        }
                        if let erreur = c.erreur {
                            bandeau(erreur, symbole: "exclamationmark.triangle.fill")
                        }
                        if !c.texte.isEmpty { carteResultat }
                    }
                    .padding(.horizontal)
                    .padding(.bottom, 40)
                }
                .scrollDismissesKeyboard(.interactively)

                if c.progressionModele < 1 { chargement }
            }
            .navigationTitle("Parole")
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button { montrerHistorique = true } label: { Image(systemName: "clock.arrow.circlepath") }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button { montrerReglages = true } label: { Image(systemName: "gearshape") }
                }
            }
            .sheet(isPresented: $montrerReglages) { ReglagesVue().environmentObject(c) }
            .sheet(isPresented: $montrerHistorique) { HistoriqueVue() }
            .sheet(isPresented: $montrerComparaison) { ComparaisonVue().environmentObject(c) }
            .onChange(of: c.reglages.moteur) { Task { await c.preparerModele() } }
        }
    }

    private var legende: String {
        switch c.etat {
        case .enregistrement: "Je t'écoute… touche pour terminer"
        case .transcription: "Transcription…"
        default: c.progressionModele < 1 ? "Préparation…" : "Touche pour parler"
        }
    }

    private var fond: some View {
        LinearGradient(colors: [Color(.systemBackground), Color.purple.opacity(0.12), Color(.systemBackground)],
                       startPoint: .top, endPoint: .bottom)
            .ignoresSafeArea()
    }

    private var selecteurMode: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(ModeEcriture.allCases) { mode in
                    let actif = c.reglages.mode == mode
                    Button { c.appliquerMode(mode) } label: {
                        Label(mode.nom, systemImage: mode.symbole)
                            .font(.subheadline.weight(.medium))
                            .padding(.horizontal, 14).padding(.vertical, 8)
                            .background(actif ? AnyShapeStyle(Color.purple.gradient) : AnyShapeStyle(.thinMaterial), in: Capsule())
                            .foregroundStyle(actif ? .white : .primary)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.vertical, 4)
        }
        .padding(.top, 8)
    }

    private var motSelectionne: String? {
        guard let selection, case .selection(let plage) = selection.indices, !plage.isEmpty,
              plage.upperBound <= c.texte.endIndex else { return nil }
        let mot = String(c.texte[plage]).trimmingCharacters(in: .whitespacesAndNewlines.union(.punctuationCharacters))
        return mot.isEmpty || mot.count > 60 ? nil : mot
    }

    private var carteResultat: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Texte").font(.footnote.weight(.semibold)).foregroundStyle(.secondary)
                Spacer()
                if c.dureeReconnaissance > 0 {
                    Text(String(format: "Reconnaissance %.1f s · Relecture %.1f s", c.dureeReconnaissance, c.dureeRelecture))
                        .font(.footnote.monospacedDigit()).foregroundStyle(.secondary)
                }
            }
            TextEditor(text: $c.texte, selection: $selection)
                .focused($edition)
                .frame(minHeight: 140)
                .scrollContentBackground(.hidden)
                .font(.body)

            if let mot = motSelectionne {
                Button {
                    Partage.shared.ajouterAuVocabulaire(mot)
                    c.reglages = Partage.shared.reglages
                    selection = nil
                } label: {
                    Label("Ajouter « \(mot) » au vocabulaire", systemImage: "text.badge.plus")
                }
                .buttonStyle(.borderedProminent).tint(.purple)
            }

            HStack(spacing: 10) {
                Button {
                    UIPasteboard.general.string = c.texte
                    if var d = Partage.shared.derniereDictee { d.texte = c.texte; Partage.shared.derniereDictee = d }
                    copie = true
                    Task { try? await Task.sleep(for: .seconds(1.5)); copie = false }
                } label: {
                    Label(copie ? "Copié" : "Copier", systemImage: copie ? "checkmark" : "doc.on.doc")
                }
                ShareLink(item: c.texte) { Label("Partager", systemImage: "square.and.arrow.up") }
                Spacer()
                Button { montrerComparaison = true } label: { Label("Comparer", systemImage: "square.split.2x1") }
                    .disabled(c.dernierAudio.isEmpty)
            }
            .buttonStyle(.bordered)
            .font(.subheadline)

            Text("Sélectionne un mot mal reconnu, corrige-le, puis ajoute-le au vocabulaire : il sera reconnu la prochaine fois.")
                .font(.caption).foregroundStyle(.secondary)
        }
        .padding()
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
    }

    private func bandeau(_ texte: String, symbole: String) -> some View {
        Label(texte, systemImage: symbole)
            .font(.callout)
            .padding()
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    private var chargement: some View {
        VStack(spacing: 14) {
            ProgressView(value: c.progressionModele)
                .tint(.purple)
            Text(c.messageModele.isEmpty ? "Préparation du modèle" : c.messageModele)
                .font(.callout).multilineTextAlignment(.center)
            Text("La première fois seulement : le modèle est ensuite gardé sur l'iPhone et tout se fait hors ligne.")
                .font(.caption).foregroundStyle(.secondary).multilineTextAlignment(.center)
        }
        .padding(24)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
        .padding(32)
    }
}
