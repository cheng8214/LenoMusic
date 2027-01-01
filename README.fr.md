# LenoMusic — téléchargeur de musique

[中文](README.md) | Français

Outil multi-sources de recherche musicale, d'**écoute pendant le téléchargement** et de téléchargement. Windows et Linux sont en **fichier unique** : double-clic et ça marche, aucun runtime à installer.

![Capture LenoMusic](docs/screenshot.png)

## Fonctionnalités

- **Recherche multi-sources** : Kuwo / NetEase Cloud Music / Kugou / QQ Music / bibliothèque musicale en une seule recherche ; filtrage par titre, artiste ou album
- **Téléchargement** : découpage par plages (Range), reprise après interruption, pause / reprise / annulation, plusieurs titres en parallèle ; paroles seules possibles
- **Lecture** : barre de lecture intégrée et paroles en surimpression (mot à mot / traduction / texte brut) ; double-clic sur une ligne pour écouter à partir de là, même sans avoir téléchargé
- **Gestion des téléchargements** : fenêtre en trois onglets « Tâches / Historique / Téléchargés », clic droit pour localiser le fichier, copier le nom, supprimer, organiser les paroles
- **Paroles** : bilingues, original seul ou traduction seule ; `.lrc` sans balises mot à mot (les temps mot à mot pour le karaoké sont dans `.lrcx`)
- **Nom de fichier** : « Titre - Artiste » ou « Artiste - Titre », renommage en lot des fichiers déjà téléchargés
- **Import de playlists** : coller un lien de playlist publique NetEase / QQ Music / Kugou, ou importer une liste CSV / M3U / M3U8 / TXT ; recherche en lot, notation par paliers, confirmation manuelle, file de téléchargement
- **Bibliothèque musicale** : analyse de dossier, dédoublonnage (déplacement vers `.recycle`), amélioration de qualité, rangement par modèles de dossiers et de noms
- **Modèles de dossiers et de noms** : plat / par artiste / par artiste+album / par plateforme / par playlist, aperçu en temps réel
- **Interface** : trois tailles de police ; réglages, à-propos et confirmations en fenêtres intégrées

## Téléchargement

Voir les [Releases](../../releases) :

| Plateforme | Fichier | Usage |
| --- | --- | --- |
| Windows x64 | `LenoMusic.exe` | double-clic |
| Linux x64 | `LenoMusic-linux-x64` | `chmod +x LenoMusic-linux-x64` puis lancer |
| macOS (Intel / Apple Silicon) | voir le client natif communautaire | [skywong-55/LenoMusic-for-Mac](https://github.com/skywong-55/LenoMusic-for-Mac) |

Le fichier unique embarque icônes, bibliothèques natives et ressources ; au premier lancement, il se décompresse dans le cache utilisateur.

## Lancer depuis les sources

Sur Mac Intel et Apple Silicon (macOS 15 et plus), double-cliquer `macos/build.command` pour construire le `LenoMusic.app` de son architecture. Le client macOS natif communautaire (Intel + Apple Silicon) est maintenu séparément.

Le runtime LenoLang et `leno_module/` sont requis.

## Soutenir l'auteur

Si LenoMusic vous aide, un don via Afdian finance les serveurs et le développement.

## Notes

- Cet outil récupère des liens directs à votre demande et les enregistre localement ; il ne distribue aucun contenu et le dépôt ne contient aucun fichier audio.
- Les droits des contenus téléchargés appartiennent aux plateformes et aux ayants droit. Usage personnel, écoute et sauvegarde de contenus déjà achetés uniquement, dans le respect des conditions des plateformes.
- Licence : Apache-2.0.
