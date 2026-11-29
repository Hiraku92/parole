import ActivityKit
import Foundation

/// Activité en direct (Dynamic Island, écran verrouillé) pendant une dictée.
struct DicteeActivite: ActivityAttributes {
    struct ContentState: Codable, Hashable {
        /// "ecoute", "transcription" ou "fini"
        var etat: String
        var debut: Date
        var apercu: String
    }

    var mode: String
}
