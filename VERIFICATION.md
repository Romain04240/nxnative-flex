# Vérification de l’aperçu macOS

Lot du 29 novembre 2026, Apple silicon, macOS 27.2.1 et Xcode 27.2.

| Contrôle | Résultat |
| --- | --- |
| `Scripts/build-app.sh` | Compilation Release, bundle macOS, icône Flex et signature ad hoc locale vérifiés |
| Tests Swift | Six tests passés, dont un test en ligne sur le dépôt officiel |
| Moteur | Installation de `e03edbd7706a`, activation de `9647b57bcdfb` puis retour à `e03edbd7706a` dans un dossier de test isolé |
| Outils détectés | Xcode, Metal, SDK iOS, XcodeGen, zstd et glslangValidator |
| Jeu et appareil | Essai complet réussi sur iPad Pro M5, détaillé ci-dessous |

Pour reproduire les tests locaux, exécuter `swift test`. Pour inclure le moteur réel et le changement de révision, exécuter :

```sh
FLEX_SMOKE_ENGINE_DIR="$PWD/.build/EngineSmoke" FLEX_SMOKE_UPDATE=1 swift test
```

Le test en ligne télécharge NxNative et prépare ses dépendances Python dans le dossier indiqué. Il n’utilise aucun jeu, aucune clé et aucun appareil.

[Documentation technique de NxNative](https://github.com/seedds/nxnative/blob/main/docs/frontends.md).

## Essai signé sur iPad Pro M5

Sur le même environnement, le test hors interface a préparé un jeu avec la révision `e03edbd7706a`, compilé avec Xcode pour l’iPad choisi et vérifié la signature, le profil et le contenu de l’IPA publiée. CoreDevice a confirmé le succès de l’installation. Une requête séparée a retrouvé l’identifiant exact de l’application dans la liste des apps installées. Aucune partie n’a été lancée pendant le test.

Huit tests locaux sont passés. Ils couvrent notamment la récupération d’un export, l’absence d’écrasement et le rejet des liens dans les dossiers extraits. Les deux essais avec dépendances externes sont facultatifs dans la suite locale. L’essai moteur et l’installation iPad ont été exécutés séparément.

L’aperçu Mac contient une fenêtre unique avec le logo dans l’en-tête et les pages Préparer, File d’attente et Réglages. Le moteur est accessible depuis Réglages. La compilation Release et la signature locale du bundle Mac ont été vérifiées.

## Import IPA, destinations et langues

Le nouveau parcours a analysé puis extrait et vérifié l’IPA physique déjà publiée lors de l’essai iPad. La re-signature et les vérifications de certificat, de profil et de droits ont été exercées sur le bundle de travail local. L’IPA source a conservé son SHA-256. Les essais de bout en bout sur appareil sont détaillés dans le dernier lot ci-dessous.

La détection d’équipe a été vérifiée avec une identité Apple Development locale. Les tests vérifient aussi la séparation matériel et simulateur, le refus des collisions de noms dans une IPA et les nouveaux libellés dans les six langues.

L’aperçu Mac regroupe trois menus déroulants pour le moteur, les clés et la langue. Les réglages avancés se déplient dans Préparer. Le bouton de la barre du bas ouvre un panneau de file distinct, avec les actions par tâche. La barre d’action reste fixe et le défilement est désactivé quand le contenu tient dans la fenêtre.


## Panneau de file et import vérifié sur iPad Pro M5

| Contrôle | Résultat |
| --- | --- |
| Suite Swift | 14 tests locaux réussis. 5 essais facultatifs ignorés pendant la suite standard. |
| Application Mac | Compilation Release et signature locale réussies. Vérification sur le Mac du panneau ancré, de l’état vide et de la fermeture par Échap avec retour du focus au bouton. |
| Import d’une archive Xcode | Une archive d’application témoin a été exportée, signée puis installée sur l’iPad Pro M5 par le parcours de Flex. CoreDevice a retrouvé l’application après installation. |
| Import d’une IPA déjà signée | L’IPA témoin issue de cet export a été importée dans Flex puis réinstallée sur le même iPad. Le résultat affiche une installation réussie. L’empreinte de l’IPA exportée est identique à celle lue pendant l’aperçu. |
| Import d’une IPA complète de jeu | L’IPA de Pokémon Légendes Z-A 2.0.2 a été analysée, contrôlée et exportée avec la même empreinte. La connexion CoreDevice a été interrompue pendant le transfert. La présence d’une installation antérieure ne confirme pas cette réinstallation. |
| Conservation des données | L’application témoin et les copies de vérification ont été retirées à la fin. L’IPA source du jeu est restée disponible. |

Le test de remplacement d’archive confirme qu’un changement de ressources modifie son empreinte, même avec le même identifiant d’application. Le test de récupération confirme qu’un redémarrage conserve l’export et récupère les dossiers de travail lors d’une interruption. L’essai sur iPad couvre une application témoin sans extension. L’authentification locale du profil a été exercée avec la chaîne Apple iPhone présente dans les profils testés.


## Release preparation checks

The Mac build opened in English with a fresh language preference. After choosing French and switching to Import an IPA, closing and reopening Flex restored both choices. The app was returned to English after the check.

The standard Swift suite passed 19 tests. Five opt-in checks were skipped during that run. Additional regressions cover an unavailable log, a second app instance, a moved export directory, a changed export with the same file identity, and older iOS device binaries.

A separate local check extracted and verified the existing signed Pokémon IPA, including its provisioning profile and device architecture. This check stopped before installation and removed its temporary files. The device installations recorded above used the earlier build.


## Queue recovery and ZIP checks

| Check | Result |
| --- | --- |
| Remove a blocked job | A file changed in place at the same size failed the integrity check. Removing the task kept the changed file and cleared the blocked queue entry. |
| Recover after reconnecting | The test made the destination unavailable, removed the original task, then restored the directory. Recovery verified the saved IPA and published it under a new name without overwriting an existing file. |
| ZIP limits | The parser rejected a catalog with an inconsistent entry count and an archive with excessive path depth during inspection. Ordinary archives still passed, and the existing signed Pokémon IPA passed the separate local extraction and signature check. |

The standard suite passed 21 tests, with five opt-in checks skipped in that run. The separate signed IPA check passed on the Mac. The reconnect test simulated an unavailable volume by moving and restoring the export directory. The Release app was rebuilt and its local signature was verified.


## Recovery at a new path and long ZIP comments

| Check | Result |
| --- | --- |
| Forget a blocked recovery | A truncated IPA could no longer be recovered. Forgetting its recovery entry removed the saved reference and preserved the file. |
| Locate a remounted volume | The test moved the original export folder to a new path and created a lookalike at the old path. Flex rejected the lookalike, rejected a changed IPA at the correct path, then recovered the verified original under a distinct name. Both files already present were preserved. |
| Long ZIP comments | Ordinary ZIP and ZIP64 archives with long comments passed inspection. The tests that reject an inconsistent entry count and excessive nesting still pass. |

The standard suite passed 24 tests. Five opt-in checks were skipped in that run. A separate local check extracted the existing signed Pokémon IPA and verified its provisioning profile and device architecture. The remount scenario was simulated by moving the directory on the Mac. The Release build was rebuilt and its local signature verified.
