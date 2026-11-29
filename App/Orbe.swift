import SwiftUI

/// La sphère animée : elle respire au repos, gonfle avec la voix, tourbillonne pendant la transcription.
struct Orbe: View {
    var niveau: Float
    var etat: EtatDictee

    private let couleurs: [Color] = [
        .indigo, .purple, .pink,
        .blue, Color(red: 0.55, green: 0.35, blue: 1), .pink,
        .cyan, .indigo, .orange,
    ]

    var body: some View {
        TimelineView(.animation) { contexte in
            let t = contexte.date.timeIntervalSinceReferenceDate
            let n = CGFloat(niveau)
            let ecoute = etat == .enregistrement
            let reflechit = etat == .transcription
            let amplitude = Float(ecoute ? 0.12 + Double(n) * 0.25 : reflechit ? 0.22 : 0.08)
            let vitesse = ecoute ? 2.2 : reflechit ? 3.5 : 0.9

            ZStack {
                MeshGradient(width: 3, height: 3, points: points(t * vitesse, amplitude), colors: couleurs)
                    .hueRotation(.degrees(reflechit ? (t * 120).truncatingRemainder(dividingBy: 360) : 0))
                    .clipShape(Circle())
                    .overlay(
                        Circle().fill(
                            RadialGradient(colors: [.white.opacity(0.45), .clear], center: UnitPoint(x: 0.32, y: 0.28), startRadius: 2, endRadius: 120)))
                    .overlay(Circle().stroke(.white.opacity(0.35), lineWidth: 1))
                    .scaleEffect(ecoute ? 1 + n * 0.22 : 1 + 0.025 * sin(t * 1.6))

                if ecoute {
                    ForEach(0..<3, id: \.self) { i in
                        let phase = (t * 0.8 + Double(i) / 3).truncatingRemainder(dividingBy: 1)
                        Circle()
                            .stroke(Color.purple.opacity(0.5 * (1 - phase)), lineWidth: 2)
                            .scaleEffect(1 + phase * (0.5 + n))
                    }
                }
            }
            .shadow(color: Color.purple.opacity(ecoute ? 0.7 : 0.4), radius: 25 + 45 * n)
        }
        .accessibilityLabel(etat == .enregistrement ? "Arrêter la dictée" : "Commencer la dictée")
    }

    private func points(_ t: Double, _ a: Float) -> [SIMD2<Float>] {
        func o(_ f: Double, _ p: Double) -> Float { Float(sin(t * f + p)) * a }
        return [
            [0, 0], [0.5 + o(1.1, 0), 0], [1, 0],
            [0, 0.5 + o(0.9, 1)], [0.5 + o(1.3, 2), 0.5 + o(1.7, 3)], [1, 0.5 + o(1.2, 4)],
            [0, 1], [0.5 + o(1.0, 5), 1], [1, 1],
        ]
    }
}
