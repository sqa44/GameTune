<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="logo/logo-complet-fond-sombre.png">
    <img src="logo/logo-complet-fond-clair.png" alt="GameTune" width="360">
  </picture>
</p>

<p align="center">
  <b>Optimisation gaming pour Windows 10 et 11 : 100 % hors ligne, gratuite et réversible.</b><br>
  <sub>by @eyxes</sub>
</p>

<p align="center">
  <a href="https://github.com/sqa44/GameTune/actions/workflows/tests.yml"><img src="https://github.com/sqa44/GameTune/actions/workflows/tests.yml/badge.svg" alt="Tests"></a>
  <a href="https://github.com/sqa44/GameTune/releases/latest"><img src="https://img.shields.io/github/v/release/sqa44/GameTune?label=version" alt="Version"></a>
  <a href="LICENSE"><img src="https://img.shields.io/badge/licence-MIT-blue" alt="Licence MIT"></a>
</p>

<p align="center">
  <img src="docs/accueil.png" alt="Accueil de GameTune" width="820">
</p>

GameTune règle Windows pour le jeu, nettoie le PC, surveille sa santé et montre ce qui prend de la place.
Pas de compte, pas d'abonnement, pas de télémétrie, pas de publicité : rien ne quitte ton PC.
**Chaque réglage garde en mémoire la valeur d'origine et s'annule en un clic.**

## Installation

1. Télécharge `GameTune.exe` dans les [Releases](../../releases/latest).
2. Lance-le et accepte la demande administrateur (nécessaire pour modifier les réglages de Windows).

C'est tout : il n'y a rien à installer. Un seul fichier contient toute l'application.

> Windows SmartScreen peut afficher « Windows a protégé votre ordinateur », car l'exe n'est pas signé.
> Clique sur **Informations complémentaires** puis **Exécuter quand même**. Le code source complet est dans ce dépôt.

Sur un vieux Windows 10 sans WebView2 (le moteur d'affichage de Microsoft), GameTune l'installe tout seul au premier lancement
(internet nécessaire une seule fois). Sans internet, GameTune s'ouvre via Edge, Chrome, Brave ou Vivaldi.

## Fonctions

| Page | Ce que ça fait |
|---|---|
| **Accueil** | Niveau d'optimisation, activité du processeur, de la carte graphique et de la mémoire en direct, résumé du PC |
| **Optimisations** | 51 réglages (dont 29 recommandés) : performance, jeu, réseau, confidentialité, Windows. Plan d'alimentation, MMCSS, MSI, HAGS, TCP/IP, BBR2, carte réseau, télémétrie, Explorateur, Edge, fonctionnalités obsolètes... |
| **Check-up** | Fichiers temporaires, caches des navigateurs, des launchers et des cartes graphiques, Windows Update, rapports d'erreurs, corbeille, DNS, optimisation des disques, réparation SFC |
| **Santé du PC** | Lecture seule : usure et température des disques, espace libre, batterie, mémoire, plantages et écrans bleus des 30 derniers jours, pilotes en erreur, redémarrage en attente |
| **Jeux** | Détection Steam, Epic, GOG, Ubisoft, Riot, Battle.net, EA... Lancement, profils par jeu (priorité CPU, GPU haute performance, priorité réseau) et Boost en jeu |
| **Applications** | Désinstallation des programmes et des applis Windows, avec des suggestions. Les composants système et les pilotes sont masqués |
| **Stockage** | Taille des dossiers, plus gros fichiers, poids de chaque jeu. Ne supprime rien |
| **Matériel** | Processeur, carte graphique, barrettes de mémoire, disques, carte mère et BIOS, écran, réseau, batterie |
| **Démarrage** | Activer ou désactiver les programmes lancés avec Windows |
| **Restauration** | Points de restauration Windows et annulation de toutes les optimisations |

<p align="center">
  <img src="docs/optimisations.png" alt="Page Optimisations" width="820">
</p>

## Sécurité

- **Tout est réversible.** Avant chaque modification, la valeur d'origine est enregistrée dans `%LOCALAPPDATA%\GameTuneLocal\state.json`
  (écriture sûre, avec une copie de secours). Si Windows refuse une annulation, les valeurs d'origine sont gardées pour réessayer.
- Un point de restauration Windows est créé avant la première optimisation.
- L'interface est servie uniquement sur `localhost`, protégée par un jeton aléatoire, et refuse toute requête venant d'ailleurs.
- La page Applications n'exécute que les commandes de désinstallation lues dans Windows, jamais une commande envoyée par la page.
- Journal de toutes les actions : `%LOCALAPPDATA%\GameTuneLocal\journal.log`.

## Volontairement absent

- Les réglages des panneaux NVIDIA, AMD et Intel (faible latence, Anti-Lag...), l'overclocking, les ventilateurs et les capteurs de température :
  ils demandent les outils du constructeur ou un pilote noyau.
- Toute fonction en ligne : compte, mises à jour automatiques, statistiques.

## Compiler depuis les sources

Aucun outil à installer : le compilateur C# fourni avec Windows suffit.

```powershell
powershell -ExecutionPolicy Bypass -File build\build.ps1
```

`GameTune.exe` est créé à la racine du dépôt. Options : `-Out chemin\GameTune.exe`, et `-AsInvoker` pour une variante d'essai
qui ne demande pas les droits administrateur et garde ses données à part.

Pour tester sans compiler : `Lancer GameTune.bat` (s'ouvre dans Edge ou Chrome en mode application).
`Interface classique.bat` (ou `GameTune.exe /classique`) ouvre l'ancienne interface simple en WPF.

## Tests

```powershell
powershell -ExecutionPolicy Bypass -File tests\lancer-tests.ps1
```

Aucun test ne modifie le PC. Ils vérifient :

- **Réglages** : chaque réglage du registre est appliqué, détecté puis annulé dans un registre de test isolé
  (`HKCU\Software\GameTuneTests`, supprimé à la fin), en partant de l'état du PC puis d'un PC vierge.
  On contrôle que tout revient exactement à l'identique, même quand plusieurs réglages partagent une clé,
  quand Windows refuse une annulation ou quand le fichier de sauvegarde est abîmé.
- **Serveur** : refus des requêtes sans jeton, avec un mauvais jeton, un autre hôte ou un chemin qui sort de l'interface ;
  analyses longues faites en arrière-plan sans bloquer l'interface.
- **Syntaxe** : tous les scripts et l'interface se chargent sous Windows PowerShell 5.1.
- **Compilation** : `GameTune.exe` se construit et embarque exactement les fichiers du dépôt.

Les tests tournent automatiquement sur GitHub à chaque modification, et l'exe compilé y est joint.
Les réglages qui ne passent pas par le registre (carte réseau, fonctionnalités Windows, tâches planifiées, plan d'alimentation)
sont seulement lus par les tests : les essayer pour de vrai modifierait la machine.

### Organisation

```
src/
  core.ps1                 moteur : registre, réglages, sauvegarde des valeurs d'origine, check-up, jeux, profils
  extras.ps1               santé du PC, applications, stockage, activité en direct
  server.ps1               serveur local (localhost + jeton) et API de l'interface
  interface-classique.ps1  interface WPF de secours
  ui/                      interface (HTML, CSS, JavaScript, sans bibliothèque)
build/
  Launcher.cs              exe autonome : extrait les fichiers, lance le moteur, ouvre la fenêtre
  Window.cs                fenêtre sans bordure (WebView2) et barre de titre personnalisée
  Setup.cs                 installation de WebView2 sur les PC qui ne l'ont pas
  build.ps1                compilation
tests/                     tests automatiques (lancer-tests.ps1)
lib/                       composants WebView2 de Microsoft (SDK 1.0.4402.50 et installateur), voir lib/WebView2-LICENSE.txt
logo/                      logos et icône
```

Fonctionnement : `GameTune.exe` extrait ses fichiers dans `%LOCALAPPDATA%\GameTune\app`, démarre `server.ps1` en PowerShell 5.1
(présent sur tout Windows 10 et 11), puis affiche l'interface dans une fenêtre WebView2. Fermer la fenêtre arrête tout.

## Licence

[MIT](LICENSE) © 2026 @eyxes. Les composants WebView2 de `lib/` appartiennent à Microsoft et sont redistribués selon leur propre licence.

GameTune modifie des réglages de Windows : il est fourni tel quel, sans garantie. Les valeurs d'origine sont toujours sauvegardées
avant chaque changement, mais garde l'habitude des points de restauration.
