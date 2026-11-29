import AVFoundation
import FluidAudio
import Foundation
import Speech
import WhisperKit

enum ErreurTranscription: LocalizedError {
    case modeleIndisponible
    case appleIndisponible

    var errorDescription: String? {
        switch self {
        case .modeleIndisponible: "Le modèle Whisper n'est pas encore chargé."
        case .appleIndisponible: "La reconnaissance d'Apple n'est pas disponible en français sur cet iPhone."
        }
    }
}

/// Les moteurs de reconnaissance, tous sur l'iPhone, sans connexion une fois les modèles téléchargés.
actor Transcripteur {
    static let shared = Transcripteur()

    private var whisper: WhisperKit?
    private var parakeet: AsrManager?
    private var modeleCharge: Moteur?

    /// Télécharge (la première fois seulement) puis charge le modèle choisi.
    func preparer(_ moteur: Moteur, progression: @escaping @Sendable (Double, String) -> Void) async throws {
        if moteur == .apple {
            try await preparerApple(progression: progression)
            return
        }
        if estPret(moteur) { return }
        whisper = nil
        parakeet = nil
        modeleCharge = nil

        if moteur == .parakeet {
            progression(0.05, "Chargement de Parakeet (téléchargé la première fois, environ 600 Mo)")
            let modeles = try await AsrModels.downloadAndLoad(version: .ultra)
            let manager = AsrManager(config: .default)
            try await manager.loadModels(modeles)
            parakeet = manager
            modeleCharge = moteur
            progression(1, "Prêt")
            return
        }

        Self.supprimerAnciensModeles()
        let dossier: URL
        if let local = Self.dossierLocal(moteur) {
            // Déjà téléchargé : on ne repasse pas par le réseau.
            dossier = local
            progression(0.5, "Chargement du modèle")
        } else {
            progression(0, "Téléchargement du modèle")
            dossier = try await WhisperKit.download(variant: moteur.rawValue, progressCallback: { p in
                progression(p.fractionCompleted * 0.9, "Téléchargement du modèle")
            })
            progression(0.92, "Préparation du modèle (la première fois, ça peut prendre une minute)")
        }
        // Pas de GPU : il est interdit en arrière-plan, et la dictée lancée depuis le clavier
        // se transcrit pendant que l'app est en arrière-plan. Le Neural Engine fait le travail.
        let calcul = ModelComputeOptions(melCompute: .cpuOnly, audioEncoderCompute: .cpuAndNeuralEngine, textDecoderCompute: .cpuAndNeuralEngine)
        let config = WhisperKitConfig(model: moteur.rawValue, modelFolder: dossier.path, computeOptions: calcul,
                                      verbose: false, prewarm: true, load: true, download: false)
        whisper = try await WhisperKit(config)
        modeleCharge = moteur
        progression(1, "Prêt")
    }

    private static var dossierModelesWhisper: URL? {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first?
            .appendingPathComponent("huggingface/models/argmaxinc/whisperkit-coreml")
    }

    /// Dossier du modèle Whisper s'il est déjà complet sur l'iPhone.
    static func dossierLocal(_ moteur: Moteur) -> URL? {
        guard let base = dossierModelesWhisper else { return nil }
        let dossier = base.appendingPathComponent(moteur.rawValue)
        let fm = FileManager.default
        let requis = ["AudioEncoder.mlmodelc", "TextDecoder.mlmodelc", "MelSpectrogram.mlmodelc"]
        return requis.allSatisfy { fm.fileExists(atPath: dossier.appendingPathComponent($0).path) } ? dossier : nil
    }

    /// Supprime les modèles téléchargés qui ne servent plus (ancienne version trop lourde…).
    static func supprimerAnciensModeles() {
        let gardes = Set(Moteur.allCases.map(\.rawValue))
        guard let dossier = dossierModelesWhisper,
              let contenu = try? FileManager.default.contentsOfDirectory(atPath: dossier.path) else { return }
        for nom in contenu where nom.hasPrefix("openai_") || nom.hasPrefix("distil") {
            if !gardes.contains(nom) { try? FileManager.default.removeItem(at: dossier.appendingPathComponent(nom)) }
        }
    }

    func estPret(_ moteur: Moteur) -> Bool {
        switch moteur {
        case .apple: true
        case .parakeet: modeleCharge == .parakeet && parakeet != nil
        default: modeleCharge == moteur && whisper != nil
        }
    }

    func transcrire(_ audio: [Float], fichier: URL?, moteur: Moteur, vocabulaire: [String], contexte: String = "") async throws -> String {
        switch moteur {
        case .apple:
            guard let fichier else { throw ErreurTranscription.appleIndisponible }
            return try await transcrireApple(fichier, vocabulaire: vocabulaire)
        case .parakeet:
            if !estPret(.parakeet) { try await preparer(.parakeet) { _, _ in } }
            guard let parakeet else { throw ErreurTranscription.modeleIndisponible }
            var etat = TdtDecoderState.make()
            let resultat = try await parakeet.transcribe(audio, decoderState: &etat, language: .french)
            return resultat.text.trimmingCharacters(in: CharacterSet.whitespacesAndNewlines)
        default:
            if !estPret(moteur) { try await preparer(moteur) { _, _ in } }
            return try await transcrireWhisper(audio, vocabulaire: vocabulaire, contexte: contexte)
        }
    }
    // MARK: Whisper

    private func transcrireWhisper(_ audio: [Float], vocabulaire: [String], contexte: String) async throws -> String {
        guard let whisper else { throw ErreurTranscription.modeleIndisponible }
        var options = DecodingOptions()
        options.task = .transcribe
        options.language = "fr"
        options.temperature = 0
        options.skipSpecialTokens = true
        options.withoutTimestamps = true
        options.chunkingStrategy = .vad

        // L'amorce oriente Whisper : une phrase bien ponctuée + le vocabulaire personnel.
        // + la fin du morceau précédent, pour garder le fil d'une phrase coupée à une pause.
        let amorce = Self.amorce(vocabulaire) + (contexte.isEmpty ? "" : " " + String(contexte.suffix(160)))
        if let tokenizer = whisper.tokenizer {
            let jetons = tokenizer.encode(text: " " + amorce).filter { $0 < tokenizer.specialTokens.specialTokenBegin }
            options.promptTokens = Array(jetons.suffix(200))
            options.usePrefillPrompt = true
        }

        let resultats = try await whisper.transcribe(audioArray: audio, decodeOptions: options)
        var texte = resultats.map(\.text).joined(separator: " ")
        texte = texte.replacingOccurrences(of: #"<\|[^|]*\|>"#, with: "", options: .regularExpression)
        texte = texte.trimmingCharacters(in: .whitespacesAndNewlines)
        // Sur un silence, Whisper recrache parfois l'amorce : on l'ignore.
        if !texte.isEmpty, Self.amorce(vocabulaire).localizedCaseInsensitiveContains(texte) { return "" }
        return texte
    }

    static func amorce(_ vocabulaire: [String]) -> String {
        var t = "Bonjour, voici une dictée en français, avec une ponctuation soignée."
        if !vocabulaire.isEmpty {
            t += " Noms et mots employés : " + vocabulaire.prefix(80).joined(separator: ", ") + "."
        }
        return t
    }

    // MARK: Apple (SpeechAnalyzer, iOS 26)

    private func localeApple() async -> Locale? {
        await SpeechTranscriber.supportedLocale(equivalentTo: Locale(identifier: "fr-FR"))
    }

    private func preparerApple(progression: @escaping @Sendable (Double, String) -> Void) async throws {
        guard let locale = await localeApple() else { throw ErreurTranscription.appleIndisponible }
        let module = SpeechTranscriber(locale: locale, preset: .transcription)
        if let demande = try await AssetInventory.assetInstallationRequest(supporting: [module]) {
            progression(0.1, "Téléchargement du modèle d'Apple")
            try await demande.downloadAndInstall()
        }
        progression(1, "Prêt")
    }

    private func transcrireApple(_ fichier: URL, vocabulaire: [String]) async throws -> String {
        guard let locale = await localeApple() else { throw ErreurTranscription.appleIndisponible }
        let module = SpeechTranscriber(locale: locale, preset: .transcription)
        if let demande = try await AssetInventory.assetInstallationRequest(supporting: [module]) {
            try await demande.downloadAndInstall()
        }
        let analyseur = SpeechAnalyzer(modules: [module])
        if !vocabulaire.isEmpty {
            let contexte = AnalysisContext()
            contexte.contextualStrings[.general] = vocabulaire
            try await analyseur.setContext(contexte)
        }
        let lecture = Task {
            var texte = ""
            for try await resultat in module.results {
                texte += String(resultat.text.characters)
            }
            return texte
        }
        let audio = try AVAudioFile(forReading: fichier)
        if let dernier = try await analyseur.analyzeSequence(from: audio) {
            try await analyseur.finalizeAndFinish(through: dernier)
        } else {
            await analyseur.cancelAndFinishNow()
        }
        return try await lecture.value.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
