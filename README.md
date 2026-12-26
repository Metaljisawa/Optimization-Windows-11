# Optimization-Windows-11

Réglages de confidentialité, de sécurité et de services pour Windows 11, et désinstallation des applications préinstallées.

- **Rien n'est masqué** : chaque modification est relue ; un réglage que Windows a refusé est signalé en échec.
- **Réversible** : l'état d'origine est enregistré avant chaque modification, puis restauré par `-Undo`.
- **Simulation** : `-WhatIf` montre ce qui changerait, sans droits administrateur.

> Testez d'abord sur une machine non critique et gardez une sauvegarde. Les applications désinstallées ne sont pas
> restaurées par `-Undo` : il faut les réinstaller depuis le Microsoft Store.

## Prérequis

Windows 11 64 bits et Windows PowerShell 5.1 (fourni avec Windows). PowerShell 7 est refusé.

## Utilisation

Gardez `Win11.ps1`, `Win11.psm1` et `Win11.Catalog.psd1` dans le même dossier.

**Menu** : clic droit sur `Win11.ps1`, puis *Exécuter avec PowerShell*. Le script demande lui-même l'élévation, puis
affiche les réglages qui ne sont pas encore en place.

**Ligne de commande**, depuis PowerShell en administrateur (si l'exécution de scripts est bloquée :
`Set-ExecutionPolicy -Scope Process Bypass`) :

| Commande | Effet |
|---|---|
| `.\Win11.ps1 -List` | Affiche tous les réglages et leur état (lecture seule) |
| `.\Win11.ps1 -Recommended -WhatIf` | Simule les réglages conseillés |
| `.\Win11.ps1 -Recommended` | Applique les réglages conseillés (réversibles, risque faible) |
| `.\Win11.ps1 -Apply Widgets,App.Clipchamp` | Applique des réglages précis |
| `.\Win11.ps1 -Undo` | Annule la dernière application ; relancer pour remonter plus loin |

Options : `-Yes` (sans confirmation), `-NoRestorePoint`, `-AllowHighRisk`.
Codes de sortie : `0` succès, `1` erreur préalable, `2` au moins un échec, `3` annulé.

Journaux et sauvegardes : `C:\ProgramData\Optimization-Windows-11`, accessible aux seuls administrateurs.

## Personnaliser

Tout est dans `Win11.Catalog.psd1`, sans code à écrire. Exemple de réglage :

```powershell
@{
    Id = 'MonReglage'; Category = 'Système'; Risk = 'Faible'; Recommended = $false; Restart = 'Session'
    Label = 'Ce que voit l''utilisateur'
    Note  = 'Ce qu''il doit savoir avant'
    Operations = @( @{ Type = 'Registry'; Path = 'HKCU:\Software\...'; Name = 'Valeur'; Value = 1 } )
}
```

Types d'opération : `Registry`, `Service`, `Task`, `Appx`, `Feature`, `FirewallGroup` (désactivés, sauf `Registry` qui écrit
`Value`), et les cas particuliers `NetBios`, `SmbServer1`, `DefenderCfa`, `Hibernation`. Le catalogue est validé au démarrage.

Enregistrez les fichiers en **UTF-8 avec BOM**, sans quoi PowerShell 5.1 corrompt les accents.

## Tests

```powershell
Invoke-Pester .\tests
```

Sous Windows PowerShell 5.1, avec Pester 3.4 (fourni avec Windows), sans droits administrateur.

## Origine et licence

MIT. Adapté d'Optimization-Windows-V3, lui-même inspiré de
[Disassembler0/Win10-Initial-Setup-Script](https://github.com/Disassembler0/Win10-Initial-Setup-Script) (MIT).
Le détail des changements est dans [AUDIT.md](AUDIT.md).
