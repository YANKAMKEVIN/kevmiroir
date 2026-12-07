# KevMiroir

**Tes jeux Android, sur le grand écran du Mac.** Branche ton téléphone, clique sur *Jouer* : l'écran s'affiche en
basse latence, le son passe sur le Mac, et tu joues au clavier et à la souris grâce à des profils de touches que tu
places toi‑même sur l'image du jeu.

## Ce que ça fait

- **Recopie basse latence** : H.264/H.265 décodé en matériel (VideoToolbox), chaque image affichée immédiatement,
  jusqu'à 120 i/s (préréglage *Compétition*).
- **Son du téléphone** sur le Mac (PCM brut, file de 80 ms max pour rester synchro avec l'image).
- **Mode tactile** : la souris est ton doigt, clic droit = Retour, molette = défilement, le clavier écrit
  (accents et AZERTY respectés).
- **Mode jeu** : profils de touches — touches tenues, joystick ZQSD/WASD, glissements, visée à la souris façon FPS,
  multi‑touch réel (plusieurs doigts virtuels en même temps).
- **Éditeur visuel** (⌘E) : glisse les pastilles sur les boutons du jeu, appuie sur une touche pour l'assigner.
- **Plein écran** (⌘F), rotation, Accueil / Retour / Applis récentes, presse‑papiers synchronisé.
- **Sauvegarde robuste** : fichier versionné, écriture atomique, copie de secours, restauration automatique.

## Architecture

| Module | Rôle | Plateforme |
| --- | --- | --- |
| `MiroirCore` | Protocole (messages de contrôle, démultiplexeur de flux), NAL H.264/H.265, géométrie, moteur de mapping, profils + sauvegarde | Swift pur : macOS **et Linux** |
| `MiroirMac` | `adb`, sockets TCP, rendu vidéo VideoToolbox, audio AVAudioEngine, orchestration de session | macOS |
| `KevMiroir` | App SwiftUI/AppKit : accueil, fenêtre de jeu, superposition et éditeur de touches | macOS |

Côté téléphone, KevMiroir embarque le module de capture open source
[scrcpy-server](https://github.com/Genymobile/scrcpy) **v5.0.1** (Apache 2.0, empreinte SHA‑256 vérifiée par un test).
Tout le logiciel côté Mac est propre à KevMiroir.

## Développer

```bash
swift test                    # tous les tests (le cœur passe aussi sous Linux)
swift run KevMiroir           # lancer l'app en debug
scripts/package-app.sh        # construire dist/KevMiroir.app (release, signée ad hoc)
```

Prérequis : macOS 13+, Xcode 16+ et `adb` (`brew install --cask android-platform-tools`).

## Préparer le téléphone (une seule fois)

1. Paramètres › À propos du téléphone › Informations sur le logiciel : touche 7 fois *Numéro de version*.
2. Paramètres › Options de développement : active *Débogage USB*.
3. Branche le câble et touche *Autoriser* sur le téléphone.

## Licences

Code KevMiroir © Kevin Yankam. `scrcpy-server` © Genymobile / Romain Vimont, licence Apache 2.0
(voir `Sources/MiroirMac/Resources/SCRCPY-LICENSE.txt`).
