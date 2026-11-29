import SwiftUI

// MARK: - Réglages

struct ReglagesVue: View {
    @EnvironmentObject private var c: Controleur
    @Environment(\.dismiss) private var fermer

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("Moteur", selection: $c.reglages.moteur) {
                        ForEach(Moteur.allCases) { Text($0.nom).tag($0) }
                    }
                    Toggle("Relecture par Apple Intelligence", isOn: $c.reglages.relectureIA)
                    if let raison = Relecture.raisonIndisponible {
                        Text(raison).font(.caption).foregroundStyle(.secondary)
                    }
                    Toggle("Retirer les « euh »", isOn: $c.reglages.retirerHesitations)
                } header: { Text("Reconnaissance") } footer: {
                    Text("Le modèle large-v3 est le plus précis. Utilise « Comparer » après une dictée pour essayer les autres sur ta voix.")
                }

                Section("Vocabulaire") {
                    NavigationLink {
                        VocabulaireVue().environmentObject(c)
                    } label: {
                        LabeledContent("Mots personnels", value: "\(c.reglages.vocabulaire.count)")
                    }
                }

                Section {
                    Picker("Mode par défaut", selection: $c.reglages.mode) {
                        ForEach(ModeEcriture.allCases) { Label($0.nom, systemImage: $0.symbole).tag($0) }
                    }
                    Toggle("Mail automatique", isOn: $c.reglages.mailAuto)
                } header: { Text("Mise en forme") } footer: {
                    Text("Mail automatique : si tu commences par « Bonjour… » et finis par « Cordialement », « Bonne journée »…, le texte est mis en page comme un mail (salutation, paragraphes, politesse, signature), quel que soit le mode.")
                }

                Section {
                    Toggle("Pas de point final", isOn: $c.reglages.chillSansPointFinal)
                    Toggle("Aucun point du tout", isOn: $c.reglages.chillAucunPoint)
                    Toggle("Pas de majuscule au début", isOn: $c.reglages.chillMinuscule)
                } header: { Text("Mode chill") }

                Section {
                    Toggle("Insérer la dictée automatiquement", isOn: $c.reglages.insertionAuto)
                    Toggle("Correction automatique", isOn: $c.reglages.correctionAuto)
                    Toggle("Sons des touches", isOn: $c.reglages.sonsTouches)
                    Toggle("Vibrations des touches", isOn: $c.reglages.vibrationsTouches)
                    Stepper("Micro prêt \(c.reglages.sessionMinutes) min après une dictée", value: $c.reglages.sessionMinutes, in: 0...240, step: 5)
                } header: { Text("Clavier") } footer: {
                    Text("Tant que le micro est prêt (point orange en haut de l'écran), le bouton micro du clavier dicte sans repasser par l'app.")
                }

                Section {
                    let lignes = Partage.shared.journal.suffix(40)
                    if lignes.isEmpty { Text("Vide").foregroundStyle(.secondary) }
                    ForEach(Array(lignes.enumerated()), id: \.offset) { _, l in
                        Text(l).font(.caption.monospaced())
                    }
                    Button("Copier le journal") { UIPasteboard.general.string = Partage.shared.journal.joined(separator: "\n") }
                    Button("Effacer le journal", role: .destructive) { Partage.shared.journal = [] }
                } header: { Text("Journal (diagnostic)") }

                Section("Mise en place") {
                    etape(1, "Réglages › Général › Clavier › Claviers › Ajouter un clavier › Parole.")
                    etape(2, "Touche Parole, puis active « Autoriser l'accès complet » : sans lui, le clavier ne peut pas lire tes dictées.")
                    etape(3, "Réglages › Bouton Action › Raccourci › choisis « Dicter » (Parole) : la dictée démarre sans quitter l'app en cours.")
                    LabeledContent("Partage app ⇄ clavier", value: Partage.shared.groupeUtilise ?? "indisponible")
                        .font(.caption)
                    if !Partage.shared.groupeDisponible {
                        Label("Le partage entre l'app et le clavier n'a pas été accordé à l'installation : le clavier passera par le presse-papiers.", systemImage: "exclamationmark.triangle")
                            .font(.caption).foregroundStyle(.orange)
                    }
                }
            }
            .navigationTitle("Réglages")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("OK") { fermer() } } }
        }
    }

    private func etape(_ n: Int, _ texte: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Text("\(n)").font(.caption.bold()).frame(width: 22, height: 22)
                .background(Color.purple.opacity(0.2), in: Circle())
            Text(texte).font(.callout)
        }
    }
}

// MARK: - Vocabulaire

struct VocabulaireVue: View {
    @EnvironmentObject private var c: Controleur
    @State private var nouveau = ""
    @FocusState private var saisie: Bool

    var body: some View {
        List {
            Section {
                HStack {
                    TextField("Ajouter un mot ou un nom", text: $nouveau)
                        .focused($saisie)
                        .autocorrectionDisabled()
                        .onSubmit(ajouter)
                    Button("Ajouter", action: ajouter).disabled(nouveau.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            } footer: {
                Text("Écris le mot comme il doit apparaître (majuscules, accents). Il est donné au modèle avant la dictée, puis tout ce qui sonne pareil est remplacé par ta graphie.")
            }
            Section {
                ForEach(c.reglages.vocabulaire, id: \.self) { Text($0) }
                    .onDelete { c.reglages.vocabulaire.remove(atOffsets: $0) }
            }
        }
        .navigationTitle("Vocabulaire")
    }

    private func ajouter() {
        Partage.shared.ajouterAuVocabulaire(nouveau)
        c.reglages = Partage.shared.reglages
        nouveau = ""
        saisie = true
    }
}

// MARK: - Historique

struct HistoriqueVue: View {
    @Environment(\.dismiss) private var fermer
    @State private var dictees = Partage.shared.historique

    var body: some View {
        NavigationStack {
            List {
                ForEach(dictees, id: \.id) { d in
                    Button { UIPasteboard.general.string = d.texte } label: {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(d.texte).lineLimit(4).foregroundStyle(.primary)
                            Text(d.date.formatted(date: .abbreviated, time: .shortened)).font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
                .onDelete { dictees.remove(atOffsets: $0); Partage.shared.historique = dictees }
            }
            .overlay { if dictees.isEmpty { ContentUnavailableView("Aucune dictée", systemImage: "waveform") } }
            .navigationTitle("Historique")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("OK") { fermer() } } }
        }
    }
}

// MARK: - Comparaison des moteurs

struct ComparaisonVue: View {
    @EnvironmentObject private var c: Controleur
    @Environment(\.dismiss) private var fermer
    @State private var resultats: [Moteur: (texte: String, duree: TimeInterval)] = [:]
    @State private var enCours: Moteur?

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Text("Le même enregistrement passé dans chaque moteur. Le premier essai d'un moteur télécharge son modèle (de 600 Mo à 1,6 Go).")
                        .font(.callout).foregroundStyle(.secondary)
                }
                ForEach(Moteur.allCases) { moteur in
                    Section(moteur.nom) {
                        if let r = resultats[moteur] {
                            Text(r.texte.isEmpty ? "(rien reconnu)" : r.texte).textSelection(.enabled)
                            Text(String(format: "%.1f s", r.duree)).font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                            Button("Utiliser ce moteur") { c.reglages.moteur = moteur; fermer() }
                        } else if enCours == moteur {
                            ProgressView("Transcription…")
                        } else {
                            Button("Essayer") { essayer(moteur) }.disabled(enCours != nil)
                        }
                    }
                }
            }
            .navigationTitle("Comparer")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("OK") { fermer() } } }
        }
    }

    private func essayer(_ moteur: Moteur) {
        enCours = moteur
        let audio = c.dernierAudio, fichier = c.dernierFichier, r = c.reglages
        Task {
            let debut = Date()
            do {
                try await Transcripteur.shared.preparer(moteur) { _, _ in }
                let brut = try await Transcripteur.shared.transcrire(audio, fichier: fichier, moteur: moteur, vocabulaire: r.vocabulaire)
                let texte = await Controleur.mettreEnForme(brut, reglages: r)
                resultats[moteur] = (texte, Date().timeIntervalSince(debut))
            } catch {
                resultats[moteur] = ("Erreur : \(error.localizedDescription)", 0)
            }
            enCours = nil
            // Remettre le moteur choisi en mémoire pour la prochaine dictée.
            try? await Transcripteur.shared.preparer(c.reglages.moteur) { _, _ in }
        }
    }
}
