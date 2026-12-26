# Audit d'Optimization-Windows-11

Version auditée : branche `main`, dernier envoi du 30/08/2026 (`Win11.ps1`, `Win11.psm1`). Audit du 26/12/2026.

**Conclusion.** Aucun code malveillant : pas de téléchargement, pas de code dissimulé, pas d'envoi de données. Mais l'outil
annonce « OK » même quand rien n'a changé, n'offre pas l'annulation promise, et contient quelques réglages faux ou
contre-productifs. La refonte corrige tous les points ci-dessous.

Preuves : **[T]** testé sur un Windows 11 Pro 26H2 (build 26300, français), **[A]** modèles de stratégie (ADMX) de ce même
Windows, **[D]** documentation, **[C]** lecture du code. Les numéros de ligne renvoient aux fichiers d'origine.

## Critique

| # | Constat | Preuve | Refonte |
|---|---|---|---|
| 1 | **Les échecs sont invisibles.** `-ErrorAction SilentlyContinue` est posé presque partout : le `catch` de `Win11.ps1:190` ne voit rien et le résumé affiche « OK ». | [T] écrire dans une clé inexistante donne « OK » sans rien écrire | Relecture après chaque modification ; statuts réels et code de sortie |
| 2 | **« UAC au niveau maximum » ne l'est pas** (`psm1:270`). La valeur écrite, 5, est celle par défaut ; le maximum est 2. Sur un PC déjà réglé au maximum, le script **abaisse** la sécurité. | [D] [T] valeur 5 déjà présente ici | Valeur 2 |
| 3 | **L'annulation n'existe pas pour l'utilisateur.** Les fonctions inverses ne sont proposées nulle part, et elles remettent une valeur supposée, pas l'état d'origine. | [T] 37 des 73 fonctions exportées ne sont jamais appelées par le script ; `dmwappushservice` est en Manuel mais serait remis en Automatique (`psm1:477`) | Journal de l'état d'origine et `-Undo` |

## Élevé

| # | Constat | Preuve | Refonte |
|---|---|---|---|
| 4 | **Défragmentation « inutile sur SSD »** (`psm1:430`). Cette tâche lance `defrag -o`, qui choisit l'optimisation adaptée au support : sur SSD, c'est elle qui envoie le TRIM. | [T] arguments de la tâche, [D] | Réglage supprimé |
| 5 | **Fichiers sans BOM.** PowerShell 5.1 les lit en ANSI : accents illisibles. Conséquence fonctionnelle : le groupe « Bureau à distance » (`psm1:325`) n'est jamais trouvé et ses règles de pare-feu restent actives sur un Windows français. | [T] | UTF-8 avec BOM, vérifié par un test ; groupe désigné par un identifiant indépendant de la langue |
| 6 | **SmartScreen désactivé, rangé dans « Confidentialité »**, au même niveau qu'un réglage anodin. | [C] | Classé « Élevé », jamais conseillé, confirmation spéciale |
| 7 | **Faux point de restauration.** Windows en limite la création à un par jour. `Checkpoint-Computer` émet alors un simple avertissement : le script affiche « créé ». S'il échoue, le script continue sans demander. | [D] non testé (droits administrateur) | Vérification du numéro de séquence ; arrêt ou question en cas d'échec |
| 8 | **Mauvais utilisateur ciblé.** Si un compte standard élève le script avec un autre compte, `HKCU` désigne l'administrateur : les réglages personnels vont au mauvais profil. | [C] | Ruche de l'utilisateur dont la session est ouverte |

## Moyen : réglages sans effet ou mal ciblés

| # | Constat | Preuve | Refonte |
|---|---|---|---|
| 9 | **Copilot** : `TurnOffWindowsCopilot` est obsolète, vise l'ancien Copilot, et c'est une stratégie *utilisateur* écrite ici dans HKLM. Le paquet `Microsoft.549981C3F5F10_Copilot` ne correspond pas au nom officiel. | [A] [D] nom réel : `Microsoft.Copilot` | Désinstallation du bon paquet |
| 10 | **Teams** : `MicrosoftTeams` est l'ancien nom, l'application actuelle est `MSTeams`. | [A] | Les deux noms |
| 11 | **Télémétrie** : la tâche s'appelle désormais `Microsoft Compatibility Appraiser Exp` sur 26H2, l'ancienne n'est pas trouvée. Le niveau 0 n'est respecté que par Entreprise, Éducation et Server ; ailleurs, il équivaut à 1. | [T] [D] | Les deux noms ; libellé honnête |
| 12 | **Recherche Bing** : `DisableWebSearch` n'est plus rattaché à une version de Windows prise en charge (`RedistOnly`). | [A] | `DisableSearchBoxSuggestions` |
| 13 | **Widgets** : `TaskbarDa` est protégé par le pilote UCPD, l'écriture peut être refusée (erreur masquée). | [T] pilote actif, [D] sources communautaires | Stratégie `AllowNewsAndInterests` seule |
| 14 | **Désinstallation** : avec `-AllUsers`, Microsoft demande de viser le *bundle* parent. Le code ne le fait pas. | [D] | Bundle visé, puis vérification |
| 15 | **SysMain** « recommandé sur SSD » : gain non démontré. Les sources se contredisent sur l'arrêt de la compression mémoire qui en résulterait. | [D] | Conservé, non conseillé, avec avertissement |
| 16 | **Cortana, icône Chat** : fonctions disparues de Windows 11. | [C] signalé dans le code pour Chat | Supprimés |
| 17 | **Effets secondaires non annoncés** : hibernation (démarrage rapide), localisation (« Localiser mon appareil »), services et paquets Xbox (Game Pass, Minecraft), « Obtenir de l'aide » (dépannage Windows). | [C] | Niveau de risque et note affichés avant validation |

## Faible

- Un seul réglage sélectionné : le récapitulatif affiche « ( tweak(s)…) », car `.Count` est vide sur un objet isolé en PowerShell 5.1. **[T]**
- Clic droit « Exécuter avec PowerShell » n'élève pas : le script s'arrête et la fenêtre se ferme avant lecture. La refonte demande l'élévation.
- Le code de sortie est toujours 0 après exécution, même en cas d'échec.
- `Disable-StorageSense` supprime tous les réglages de l'Assistant Stockage, pas seulement celui qui a été ajouté.
- `Clear-BloatwareRegistryLeftovers` n'est jamais appelée et tronquerait des données du menu Démarrer.
- `$input`, variable automatique, est réutilisée (`ps1:149`).
- Aucun test, aucune simulation possible.
- Licence : la notice de Disassembler (MIT, 2017) manquait ; elle est ajoutée par prudence, le code en dérivant.

## Architecture de la refonte

| Fichier | Rôle |
|---|---|
| `Win11.Catalog.psd1` | Réglages : des données, aucun code |
| `Win11.psm1` | Moteur : lire, journaliser, modifier, vérifier, restaurer |
| `Win11.ps1` | Menu, ligne de commande, confirmations |
| `tests/` | Tests automatisés |

Point de sécurité : l'annulation s'exécute en administrateur à partir d'un fichier. Le dossier des journaux est donc réservé
aux administrateurs, un dossier préexistant douteux est refusé, et les cibles viennent toujours du catalogue, jamais du journal.

## Ce qui n'a pas été vérifié

Les tests ont tourné **sans droits administrateur** et sans modifier les réglages de la machine. Restent à valider dans une
machine virtuelle, avec un compte administrateur :

- l'application et l'annulation réelles : HKLM, services, tâches, pare-feu, SMB1, Defender, hibernation, désinstallation ;
- la création du dossier protégé dans `ProgramData` et celle du point de restauration ;
- le menu graphique et la demande d'élévation ;
- l'élévation par un second compte.

Limites connues : une application désinstallée n'est pas restaurée ; NetBIOS ne couvre que les interfaces présentes.

## Sources

- [UAC : paramètres et valeurs](https://learn.microsoft.com/en-us/windows/security/application-security/application-control/user-account-control/settings-and-configuration) et [ConsentPromptBehaviorAdmin](https://learn.microsoft.com/en-us/openspecs/windows_protocols/ms-gpsb/341747f5-6b5d-4d30-85fc-fa1cc04038d4)
- [defrag](https://learn.microsoft.com/en-us/windows-server/administration/windows-commands/defrag) et [Optimize-Volume](https://learn.microsoft.com/en-us/powershell/module/storage/optimize-volume?view=windowsserver2025-ps)
- [Checkpoint-Computer](https://learn.microsoft.com/en-us/powershell/module/microsoft.powershell.management/checkpoint-computer?view=powershell-5.1)
- [AllowTelemetry (System Policy CSP)](https://learn.microsoft.com/en-us/windows/client-management/mdm/policy-csp-system)
- [WindowsAI Policy CSP (Copilot)](https://learn.microsoft.com/en-gb/windows/client-management/mdm/policy-csp-windowsai)
- [Remove-AppxPackage](https://learn.microsoft.com/en-us/powershell/module/appx/remove-appxpackage?view=windowsserver2025-ps)
- [Clés protégées et TaskbarDa (Q&A)](https://learn.microsoft.com/en-us/answers/questions/5638954/protected-registry-keys) et [présentation d'UCPD](https://oofhours.com/2025/05/02/what-is-windows-11s-new-ucpd-feature/)
- SysMain et compression mémoire : [pour](https://woshub.com/memory-compression-process-high-usage-windows-10/), [contre](https://www.ninjaone.com/blog/enable-or-disable-memory-compression-in-windows-11/)
