import AVFoundation

/// Capture du micro, convertie à la volée en 16 kHz mono (format attendu par Whisper).
/// Le moteur audio peut rester allumé entre deux dictées : c'est ce qui permet au clavier
/// de relancer une dictée sans repasser par l'app.
final class Enregistreur: @unchecked Sendable {
    private let moteur = AVAudioEngine()
    private let verrou = NSLock()
    private var echantillons: [Float] = []
    private var capture = false
    private var convertisseur: AVAudioConverter?
    let format16k = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: 16_000, channels: 1, interleaved: false)!

    /// Appelé ~20 fois par seconde avec un niveau entre 0 et 1.
    var surNiveau: (@Sendable (Float) -> Void)?

    var estAllume: Bool { moteur.isRunning }

    func allumer() throws {
        guard !moteur.isRunning else { return }
        let session = AVAudioSession.sharedInstance()
        try session.setCategory(.playAndRecord, mode: .default, options: [.mixWithOthers, .defaultToSpeaker, .allowBluetoothHFP])
        try session.setActive(true)

        let entree = moteur.inputNode
        let formatEntree = entree.outputFormat(forBus: 0)
        convertisseur = AVAudioConverter(from: formatEntree, to: format16k)
        entree.removeTap(onBus: 0)
        entree.installTap(onBus: 0, bufferSize: 1024, format: formatEntree) { [weak self] tampon, _ in
            self?.recevoir(tampon)
        }
        moteur.prepare()
        try moteur.start()
    }

    func eteindre() {
        moteur.inputNode.removeTap(onBus: 0)
        moteur.stop()
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    func commencer() {
        verrou.lock(); echantillons.removeAll(keepingCapacity: true); capture = true; verrou.unlock()
    }

    /// Arrête la capture et renvoie l'audio enregistré (16 kHz mono).
    func terminer() -> [Float] {
        verrou.lock(); capture = false; let audio = echantillons; echantillons.removeAll(); verrou.unlock()
        return audio
    }

    private func recevoir(_ tampon: AVAudioPCMBuffer) {
        // Niveau sonore pour l'animation
        if let canal = tampon.floatChannelData?[0] {
            let n = Int(tampon.frameLength)
            var somme: Float = 0
            for i in 0..<n { somme += canal[i] * canal[i] }
            let rms = sqrt(somme / Float(max(n, 1)))
            let db = 20 * log10(max(rms, 0.000_01))
            surNiveau?(max(0, min(1, (db + 50) / 45)))
        }

        verrou.lock(); let enCapture = capture; verrou.unlock()
        guard enCapture, let convertisseur else { return }

        let ratio = format16k.sampleRate / tampon.format.sampleRate
        let capacite = AVAudioFrameCount(Double(tampon.frameLength) * ratio) + 32
        guard let sortie = AVAudioPCMBuffer(pcmFormat: format16k, frameCapacity: capacite) else { return }
        var fourni = false
        var erreur: NSError?
        convertisseur.convert(to: sortie, error: &erreur) { _, statut in
            if fourni { statut.pointee = .noDataNow; return nil }
            fourni = true
            statut.pointee = .haveData
            return tampon
        }
        guard erreur == nil, let donnees = sortie.floatChannelData?[0] else { return }
        let morceau = Array(UnsafeBufferPointer(start: donnees, count: Int(sortie.frameLength)))
        verrou.lock(); if capture { echantillons.append(contentsOf: morceau) }; verrou.unlock()
    }

    /// Écrit l'audio dans un fichier WAV (pour le moteur d'Apple et la comparaison).
    func ecrireFichier(_ audio: [Float], nom: String = "derniere-dictee.wav") throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(nom)
        try? FileManager.default.removeItem(at: url)
        let fichier = try AVAudioFile(forWriting: url, settings: format16k.settings, commonFormat: .pcmFormatFloat32, interleaved: false)
        guard let tampon = AVAudioPCMBuffer(pcmFormat: format16k, frameCapacity: AVAudioFrameCount(audio.count)) else { return url }
        tampon.frameLength = AVAudioFrameCount(audio.count)
        audio.withUnsafeBufferPointer { source in
            tampon.floatChannelData![0].update(from: source.baseAddress!, count: audio.count)
        }
        try fichier.write(from: tampon)
        return url
    }
}
