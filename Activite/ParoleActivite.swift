import ActivityKit
import SwiftUI
import WidgetKit

@main
struct ParoleWidgets: WidgetBundle {
    var body: some Widget {
        DicteeEnDirect()
    }
}

private let degrade = LinearGradient(colors: [.indigo, .purple, .pink], startPoint: .leading, endPoint: .trailing)

struct DicteeEnDirect: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: DicteeActivite.self) { contexte in
            // Écran verrouillé et bannière
            HStack(spacing: 14) {
                Icone(etat: contexte.state.etat)
                VStack(alignment: .leading, spacing: 2) {
                    Text(titre(contexte.state)).font(.headline)
                    Text(sousTitre(contexte.state)).font(.subheadline).foregroundStyle(.secondary).lineLimit(2)
                }
                Spacer()
                if contexte.state.etat == "ecoute" {
                    Text(timerInterval: contexte.state.debut...Date.distantFuture, countsDown: false)
                        .font(.title3.monospacedDigit()).frame(width: 64)
                }
            }
            .padding()
            .activityBackgroundTint(Color.black.opacity(0.6))
        } dynamicIsland: { contexte in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    Icone(etat: contexte.state.etat).padding(.leading, 6)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    if contexte.state.etat == "ecoute" {
                        Text(timerInterval: contexte.state.debut...Date.distantFuture, countsDown: false)
                            .font(.title3.monospacedDigit()).frame(width: 64).padding(.trailing, 6)
                    }
                }
                DynamicIslandExpandedRegion(.bottom) {
                    VStack(spacing: 4) {
                        Text(titre(contexte.state)).font(.headline)
                        Text(sousTitre(contexte.state)).font(.caption).foregroundStyle(.secondary).lineLimit(2)
                    }
                }
            } compactLeading: {
                Image(systemName: contexte.state.etat == "fini" ? "checkmark" : "waveform")
                    .symbolEffect(.variableColor.iterative.reversing, isActive: contexte.state.etat == "ecoute")
                    .foregroundStyle(degrade)
            } compactTrailing: {
                if contexte.state.etat == "ecoute" {
                    Text(timerInterval: contexte.state.debut...Date.distantFuture, countsDown: false)
                        .monospacedDigit().frame(width: 40)
                } else {
                    Image(systemName: contexte.state.etat == "fini" ? "doc.on.clipboard" : "hourglass")
                }
            } minimal: {
                Image(systemName: "waveform").foregroundStyle(degrade)
            }
        }
    }

    private func titre(_ e: DicteeActivite.ContentState) -> String {
        switch e.etat {
        case "ecoute": "Je t'écoute…"
        case "transcription": "Transcription…"
        default: "C'est écrit"
        }
    }

    private func sousTitre(_ e: DicteeActivite.ContentState) -> String {
        switch e.etat {
        case "ecoute": "Rappuie sur le bouton Action pour terminer"
        case "transcription": "Un instant"
        default: e.apercu.isEmpty ? "Texte copié" : e.apercu
        }
    }
}

private struct Icone: View {
    let etat: String
    var body: some View {
        Image(systemName: etat == "fini" ? "checkmark" : "mic.fill")
            .font(.title2)
            .foregroundStyle(.white)
            .frame(width: 44, height: 44)
            .background(Circle().fill(degrade))
            .symbolEffect(.pulse, isActive: etat == "ecoute")
    }
}
