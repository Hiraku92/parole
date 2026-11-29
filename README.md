# Parole

Dictée vocale pour iPhone, entièrement sur l'appareil : Whisper large-v3 (WhisperKit) ou la reconnaissance d'Apple, vocabulaire personnel, modes d'écriture (naturel, formel, mail, chill), et un clavier AZERTY qui insère la dictée dans n'importe quelle app.

## Fonctionnement

- **Bouton Action** : un appui lance la dictée (avec l'animation), un second l'arrête.
- **Clavier Parole** : bouton micro dans la rangée du bas. La première fois, l'app s'ouvre pour écouter ; reviens dans ton app, l'enregistrement continue, puis touche « Terminé ». Pendant quelques minutes ensuite, le micro reste prêt et la dictée se lance sans changer d'app.
- **Vocabulaire** : chaque mot est donné à Whisper avant la dictée, puis tout ce qui se prononce pareil est remplacé par ta graphie.
- **Mail automatique** : « Bonjour … Cordialement, Benjamin » devient un mail mis en page.

## Compilation

Aucun Mac nécessaire : chaque `push` sur `main` compile l'app sur GitHub Actions et publie `Parole.ipa` dans la version [« derniere »](../../releases/tag/derniere). Installation avec Sideloadly (Windows) ou SideStore.
