#Requires -Version 5.1
<#
.SYNOPSIS
    Optimise Windows 11 : confidentialité, sécurité, services, applications préinstallées.
.DESCRIPTION
    Sans paramètre, ouvre le menu de sélection (et demande l'élévation si nécessaire).
    Chaque état d'origine est journalisé avant modification ; -Undo le restaure.
    Codes de sortie : 0 = succès, 1 = erreur préalable, 2 = au moins un échec, 3 = annulé.
.PARAMETER List
    Affiche le catalogue et l'état de chaque réglage. Lecture seule, sans droits administrateur.
.PARAMETER Apply
    Identifiants à appliquer, séparés par des virgules (voir -List).
.PARAMETER Recommended
    Applique les réglages recommandés : réversibles et à risque faible uniquement.
.PARAMETER Undo
    Annule la dernière application. À relancer pour remonter plus loin.
.PARAMETER AllowHighRisk
    Autorise les réglages à risque élevé avec -Apply.
.PARAMETER NoRestorePoint
    Ne crée pas de point de restauration.
.PARAMETER Yes
    Ne demande pas de confirmation (usage automatisé).
.EXAMPLE
    .\Win11.ps1 -List
.EXAMPLE
    .\Win11.ps1 -Recommended -WhatIf
.EXAMPLE
    .\Win11.ps1 -Apply Widgets,WebSearch,App.Clipchamp
.EXAMPLE
    .\Win11.ps1 -Undo
#>
[CmdletBinding(DefaultParameterSetName = 'Menu', SupportsShouldProcess)]
param(
    [Parameter(Mandatory, ParameterSetName = 'List')][switch]$List,
    [Parameter(Mandatory, ParameterSetName = 'Apply')][string[]]$Apply,
    [Parameter(Mandatory, ParameterSetName = 'Recommended')][switch]$Recommended,
    [Parameter(Mandatory, ParameterSetName = 'Undo')][switch]$Undo,
    [Parameter(ParameterSetName = 'Apply')][switch]$AllowHighRisk,
    [Parameter(ParameterSetName = 'Menu')][Parameter(ParameterSetName = 'Apply')][Parameter(ParameterSetName = 'Recommended')]
    [switch]$NoRestorePoint,
    [Parameter(ParameterSetName = 'Apply')][Parameter(ParameterSetName = 'Recommended')][Parameter(ParameterSetName = 'Undo')]
    [switch]$Yes
)

$ErrorActionPreference = 'Stop'
$isMenu  = $PSCmdlet.ParameterSetName -eq 'Menu'
$preview = [bool]$WhatIfPreference
$WhatIfPreference = $false      # la simulation est gérée par le moteur (-Preview)

function Confirm-Choice {
    param([string]$Question)
    return ((Read-Host "$Question (o/n)").Trim() -match '^(o|oui)$')
}

function ConvertTo-IndexList {
    # « 1,3,5-8 » -> 1 3 5 6 7 8. Refuse toute saisie invalide au lieu de l'ignorer.
    param([string]$Text, [int]$Max)
    $result = New-Object Collections.Generic.SortedSet[int]
    foreach ($part in ($Text -split ',' | ForEach-Object { $_.Trim() } | Where-Object { $_ })) {
        if ($part -notmatch '^(\d{1,4})(?:\s*-\s*(\d{1,4}))?$') { throw "Saisie invalide : '$part'" }
        $from = [int]$Matches[1]
        $to   = if ($Matches[2]) { [int]$Matches[2] } else { $from }
        if ($from -lt 1 -or $to -gt $Max -or $from -gt $to) { throw "Numéro hors limites : '$part'" }
        foreach ($n in $from..$to) { [void]$result.Add($n) }
    }
    return @($result)
}

function Get-StatusRows {
    param($Catalog)
    Write-Host 'Lecture de la configuration actuelle...' -ForegroundColor DarkGray
    foreach ($t in $Catalog) {
        [pscustomobject]@{
            'Catégorie' = $t.Category; 'Réglage' = $t.Label; 'État' = (Get-Win11TweakStatus $t)
            'Risque' = $t.Risk; 'Conseillé' = $(if ($t.Recommended) { 'Oui' } else { '' }); 'À savoir' = $t.Note; 'Id' = $t.Id
        }
    }
}

function Select-FromMenu {
    param($Catalog)
    # Inutile de proposer ce qui est déjà fait ou absent de ce PC.
    $rows = @(Get-StatusRows $Catalog | Where-Object { $_.'État' -notin 'Actif', 'Absent' })
    if ($rows.Count -eq 0) { Write-Host 'Tout est déjà en place.' -ForegroundColor Green; return }

    try {
        $picked = @($rows | Out-GridView -Title 'Ctrl+clic pour sélectionner plusieurs réglages, puis OK' -OutputMode Multiple)
    } catch {
        # Out-GridView absent (installation minimale) : menu console.
        for ($i = 0; $i -lt $rows.Count; $i++) {
            Write-Host ('[{0,3}] {1,-16} {2,-7} {3}' -f ($i + 1), $rows[$i].'Catégorie', $rows[$i].Risque, $rows[$i].'Réglage')
        }
        $answer = Read-Host "`nNuméros à appliquer (ex. 1,3,5-8), vide pour quitter"
        $picked = @(ConvertTo-IndexList $answer $rows.Count | ForEach-Object { $rows[$_ - 1] })
    }
    $ids = @($picked | ForEach-Object { $_.Id })
    return @($Catalog | Where-Object { $_.Id -in $ids })
}

function Show-Results {
    param($Results)
    foreach ($r in $Results) {
        $color = switch ($r.Status) {
            { $_ -in 'Appliqué', 'Restauré' } { 'Green' }
            { $_ -in 'Échec', 'Partiel' }     { 'Red' }
            { $_ -in 'Manuel', 'Simulation', 'Inconnu' } { 'Yellow' }
            default                           { 'DarkGray' }
        }
        $name = if ($r.Label) { $r.Label } else { "$($r.Id) ($($r.Operation))" }
        Write-Host ('{0,-15} {1}' -f $r.Status, $name) -ForegroundColor $color
        if ($r.Detail) { Write-Host (' ' * 16 + $r.Detail) -ForegroundColor DarkGray }
    }
}

function Invoke-Main {
    # Renvoie le code de sortie ; tout l'affichage passe par Write-Host.
    if ($PSVersionTable.PSEdition -ne 'Desktop') {
        throw 'Utilisez Windows PowerShell 5.1 (powershell.exe) : les modules Appx et DISM ne sont pas fiables sous PowerShell 7.'
    }
    if (-not [Environment]::Is64BitProcess) { throw 'Utilisez la version 64 bits de Windows PowerShell.' }
    if ([Environment]::OSVersion.Version.Build -lt 22000) { throw 'Cet outil est réservé à Windows 11.' }

    Import-Module (Join-Path $PSScriptRoot 'Win11.psm1') -Force
    $catalog = Import-Win11Catalog
    $isAdmin = Test-IsAdmin

    if ($List) {
        Get-StatusRows $catalog | Format-Table 'Id', 'État', 'Risque', 'Conseillé', 'Réglage' -GroupBy 'Catégorie' -AutoSize |
            Out-String -Width 160 | Write-Host
        if (-not $isAdmin) { Write-Host '« Inconnu » : lecture réservée aux administrateurs.' -ForegroundColor DarkGray }
        return 0
    }

    if (-not $isAdmin -and -not $preview) {
        if (-not $isMenu) { throw "Droits administrateur requis. Ouvrez PowerShell en tant qu'administrateur, ou ajoutez -WhatIf pour simuler." }
        $arguments = '-NoProfile -ExecutionPolicy Bypass -File "{0}"' -f $PSCommandPath
        if ($NoRestorePoint) { $arguments += ' -NoRestorePoint' }
        Start-Process powershell.exe -Verb RunAs -ArgumentList $arguments
        $script:relaunched = $true
        return 0
    }

    # ------------------------------------------------------------------ Annulation
    if ($Undo) {
        $journal = Get-Win11Journal | Select-Object -First 1
        if (-not $journal) { Write-Host 'Aucune modification à annuler.' -ForegroundColor Yellow; return 0 }
        Write-Host "Journal à annuler : $($journal.Name)"
        if ($preview) {
            (Get-Content -LiteralPath $journal.FullName -Raw -Encoding UTF8 | ConvertFrom-Json).Entries |
                ForEach-Object { Write-Host "  - $($_.TweakId) ($($_.Operation))" }
            return 0
        }
        if (-not $Yes -and -not (Confirm-Choice "Restaurer l'état d'origine ?")) { return 3 }
        $results = @(Undo-Win11Tweak -JournalPath $journal.FullName -Catalog $catalog)
        Show-Results $results
        Write-Host "`nRedémarrez pour que tout soit pris en compte." -ForegroundColor Cyan
        if (@($results | Where-Object { $_.Status -eq 'Échec' }).Count -gt 0) { return 2 }
        return 0
    }

    # ------------------------------------------------------------------ Sélection
    if ($Recommended) {
        $selected = @($catalog | Where-Object { $_.Recommended })
    } elseif ($Apply) {
        # « -File » transmet « a,b » comme une seule chaîne.
        $ids = @($Apply -split ',' | ForEach-Object { $_.Trim() } | Where-Object { $_ })
        $unknown = @($ids | Where-Object { $_ -notin $catalog.Id })
        if ($unknown.Count -gt 0) { throw "Identifiant inconnu : $($unknown -join ', '). Voir -List." }
        $selected = @($catalog | Where-Object { $_.Id -in $ids })
    } else {
        $selected = @(Select-FromMenu $catalog)
    }
    if ($selected.Count -eq 0) { Write-Host 'Aucune sélection.' -ForegroundColor Yellow; return 3 }

    $high = @($selected | Where-Object { $_.Risk -eq 'Élevé' })
    if ($high.Count -gt 0 -and -not $preview -and -not $AllowHighRisk) {
        if (-not $isMenu) { throw "Risque élevé : $($high.Id -join ', '). Ajoutez -AllowHighRisk pour confirmer." }
        Write-Host "`nATTENTION, risque élevé :" -ForegroundColor Red
        $high | ForEach-Object { Write-Host "  - $($_.Label)`n    $($_.Note)" -ForegroundColor Red }
        if ((Read-Host 'Tapez RISQUE pour les conserver (autre saisie : les retirer)') -cne 'RISQUE') {
            $selected = @($selected | Where-Object { $_.Risk -ne 'Élevé' })
            if ($selected.Count -eq 0) { Write-Host 'Aucune sélection.' -ForegroundColor Yellow; return 3 }
        }
    }

    Write-Host "`n$($selected.Count) réglage(s) :" -ForegroundColor Cyan
    foreach ($t in $selected) {
        $flag = if ($t.Reversible) { '' } else { ' [non réversible automatiquement]' }
        Write-Host "  - $($t.Label)$flag"
        if ($t.Note) { Write-Host "    $($t.Note)" -ForegroundColor DarkGray }
    }
    Write-Host ''

    if ($preview) {
        $results = @(Invoke-Win11Tweak -Tweak $selected -Preview)
        Show-Results $results
        Write-Host "`nSimulation : rien n'a été modifié." -ForegroundColor Cyan
        return 0
    }

    # ------------------------------------------------------------------ Application
    if (-not $Yes -and -not (Confirm-Choice 'Appliquer ces réglages ?')) { Write-Host 'Annulé.' -ForegroundColor Yellow; return 3 }

    $folder = Get-DataFolder
    Initialize-DataFolder $folder
    [void](Start-Transcript -Path (Join-Path $folder ('{0:yyyyMMdd-HHmmss}.log' -f (Get-Date))))
    try {
        if (-not $NoRestorePoint) {
            Write-Host 'Création du point de restauration...'
            try { Write-Host (New-Win11RestorePoint) -ForegroundColor Green }
            catch {
                Write-Warning "$($_.Exception.Message) La protection du système est peut-être désactivée (Enable-ComputerRestore -Drive '$env:SystemDrive\')."
                if ($Yes) { throw 'Arrêt : pas de point de restauration. Ajoutez -NoRestorePoint pour vous en passer.' }
                if (-not (Confirm-Choice 'Continuer sans point de restauration ?')) { return 3 }
            }
        }

        $results = @(Invoke-Win11Tweak -Tweak $selected)
        Write-Host ''
        Show-Results $results

        if ($results.Restart -contains 'Système')     { Write-Host "`nRedémarrez Windows pour terminer." -ForegroundColor Cyan }
        elseif ($results.Restart -contains 'Session') { Write-Host "`nFermez puis rouvrez votre session pour terminer." -ForegroundColor Cyan }
        Write-Host "Pour revenir en arrière : .\Win11.ps1 -Undo`nJournaux : $folder" -ForegroundColor DarkGray

        if (@($results | Where-Object { $_.Status -in 'Échec', 'Partiel' }).Count -gt 0) { return 2 }
        return 0
    } finally { [void](Stop-Transcript) }
}

$relaunched = $false
try { $code = Invoke-Main }
catch {
    Write-Host "Erreur : $($_.Exception.Message)" -ForegroundColor Red
    $code = 1
}
# Lancé par clic droit, la fenêtre se fermerait avant que l'on puisse lire le résultat.
if ($isMenu -and -not $relaunched -and [Environment]::UserInteractive) { [void](Read-Host "`nEntrée pour fermer") }
exit $code
