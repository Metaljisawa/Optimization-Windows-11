# Tests du moteur, sans droits administrateur et sans toucher aux réglages Windows :
# le registre réel n'est utilisé que sous HKCU\Software\OptimizationWin11Tests, supprimé à la fin ;
# services, tâches et applications sont simulés (Mock).
# Lancer avec Windows PowerShell 5.1 (Pester 3.4 y est fourni) : Invoke-Pester .\tests

$root = Split-Path $PSScriptRoot -Parent
Import-Module (Join-Path $root 'Win11.psm1') -Force

function Assert-Equal {
    param($Actual, $Expected, [string]$Because = '')
    if ([string]$Actual -cne [string]$Expected) { throw "Attendu <$Expected>, obtenu <$Actual>. $Because" }
}
function Assert-Throws {
    param([scriptblock]$Script, [string]$Pattern)
    try { & $Script | Out-Null } catch {
        if ($_.Exception.Message -notmatch $Pattern) { throw "Mauvaise erreur : $($_.Exception.Message)" }
        return
    }
    throw "Une erreur '$Pattern' était attendue."
}
function New-TestTweak {
    param([object[]]$Operations, [string]$Id = 'Test')
    [pscustomobject]@{ Id = $Id; Category = 'Test'; Label = $Id; Risk = 'Faible'; Note = ''; Recommended = $false
                       Restart = 'Session'; Reversible = $true; BlockInRemoteSession = $false; Operations = $Operations }
}

$sid      = [Security.Principal.WindowsIdentity]::GetCurrent().User.Value
$testRoot = 'HKCU:\Software\OptimizationWin11Tests'

Describe 'Fichiers' {
    It 'sont en UTF-8 avec BOM (sinon PowerShell 5.1 corrompt les accents)' {
        foreach ($f in 'Win11.ps1', 'Win11.psm1', 'Win11.Catalog.psd1', 'tests\Win11.Tests.ps1') {
            $b = [IO.File]::ReadAllBytes((Join-Path $root $f))
            Assert-Equal (($b[0..2] | ForEach-Object { $_.ToString('X2') }) -join '') 'EFBBBF' $f
        }
    }
    It 'ne contiennent aucune erreur de syntaxe' {
        foreach ($f in 'Win11.ps1', 'Win11.psm1') {
            $tokens = $null; $errs = $null
            [void][Management.Automation.Language.Parser]::ParseFile((Join-Path $root $f), [ref]$tokens, [ref]$errs)
            Assert-Equal @($errs).Count 0 $f
        }
    }
}

Describe 'Catalogue' {
    $catalog = Import-Win11Catalog
    It 'est valide' { if ($catalog.Count -lt 50) { throw "Seulement $($catalog.Count) entrées" } }
    It 'règle l''UAC sur 2, le vrai maximum (5 est la valeur par défaut)' {
        $op = ($catalog | Where-Object { $_.Id -eq 'UACMax' }).Operations | Where-Object { $_.Name -eq 'ConsentPromptBehaviorAdmin' }
        Assert-Equal $op.Value 2
    }
    It 'ne touche pas à ScheduledDefrag, qui assure le TRIM des SSD' {
        Assert-Equal @($catalog.Operations | Where-Object { $_.Name -eq 'ScheduledDefrag' }).Count 0
    }
    It 'ne recommande rien de risqué ni d''irréversible' {
        Assert-Equal @($catalog | Where-Object { $_.Recommended -and ($_.Risk -ne 'Faible' -or -not $_.Reversible) }).Count 0
    }
    It 'refuse un identifiant en double' {
        $f = Join-Path $TestDrive 'dup.psd1'
        "@{ Tweaks=@(); Apps=@(@{Id='A';Package='x';Label='x';Risk='Faible'},@{Id='A';Package='y';Label='y';Risk='Faible'}) }" | Set-Content $f
        Assert-Throws { Import-Win11Catalog -Path $f } 'double'
    }
    It 'refuse un type d''opération inconnu' {
        $f = Join-Path $TestDrive 'bad.psd1'
        "@{ Apps=@(); Tweaks=@(@{Id='A';Label='x';Risk='Faible';Restart='Aucun';Operations=@(@{Type='Script';Name='x'})}) }" | Set-Content $f
        Assert-Throws { Import-Win11Catalog -Path $f } 'inconnu'
    }
}

Describe 'Registre : application, vérification, annulation' {
    BeforeEach {
        if (Test-Path $testRoot) { Remove-Item $testRoot -Recurse -Force }
        [void](New-Item $testRoot)
        Get-ChildItem $TestDrive | Remove-Item -Recurse -Force
    }
    AfterEach { if (Test-Path $testRoot) { Remove-Item $testRoot -Recurse -Force } }

    It 'crée une clé manquante puis la retire à l''annulation' {
        $t = New-TestTweak @(@{ Type = 'Registry'; Path = "$testRoot\Neuve"; Name = 'V'; Value = 0 })
        $r = Invoke-Win11Tweak -Tweak $t -DataFolder "$TestDrive" -UserSid $sid
        Assert-Equal $r.Status 'Appliqué'
        Assert-Equal (Get-ItemProperty "$testRoot\Neuve").V 0
        $u = Undo-Win11Tweak -JournalPath (Get-Win11Journal "$TestDrive").FullName -Catalog $t
        Assert-Equal $u.Status 'Restauré'
        Assert-Equal (Test-Path "$testRoot\Neuve") $false
        Assert-Equal @(Get-Win11Journal "$TestDrive").Count 0 'journal consommé'
    }
    It 'restaure la valeur ET le type d''origine, pas une valeur par défaut' {
        foreach ($case in @{ K = 'DWord'; V = 7 }, @{ K = 'String'; V = 'été' }, @{ K = 'MultiString'; V = @('a', 'b') }, @{ K = 'Binary'; V = [byte[]](1, 2, 255) }) {
            [void](New-ItemProperty $testRoot -Name V -PropertyType $case.K -Value $case.V -Force)
            $t = New-TestTweak @(@{ Type = 'Registry'; Path = $testRoot; Name = 'V'; Value = 1 })
            [void](Invoke-Win11Tweak -Tweak $t -DataFolder "$TestDrive" -UserSid $sid)
            Assert-Equal (Get-ItemProperty $testRoot).V 1
            [void](Undo-Win11Tweak -JournalPath (Get-Win11Journal "$TestDrive").FullName -Catalog $t)
            Assert-Equal ((Get-ItemProperty $testRoot).V -join '|') ($case.V -join '|') $case.K
            Assert-Equal (Get-Item $testRoot).GetValueKind('V') $case.K
        }
    }
    It 'conserve les autres valeurs de la clé' {
        [void](New-ItemProperty $testRoot -Name Autre -Value 42)
        $t = New-TestTweak @(@{ Type = 'Registry'; Path = $testRoot; Name = 'V'; Value = 1 })
        [void](Invoke-Win11Tweak -Tweak $t -DataFolder "$TestDrive" -UserSid $sid)
        [void](Undo-Win11Tweak -JournalPath (Get-Win11Journal "$TestDrive").FullName -Catalog $t)
        Assert-Equal (Get-ItemProperty $testRoot).Autre 42
    }
    It 'ne fait rien si le réglage est déjà en place' {
        [void](New-ItemProperty $testRoot -Name V -PropertyType DWord -Value 1)
        $t = New-TestTweak @(@{ Type = 'Registry'; Path = $testRoot; Name = 'V'; Value = 1 })
        Assert-Equal (Invoke-Win11Tweak -Tweak $t -DataFolder "$TestDrive" -UserSid $sid).Status 'Déjà en place'
        Assert-Equal @(Get-Win11Journal "$TestDrive").Count 0
    }
    It 'n''écrit rien en simulation' {
        $t = New-TestTweak @(@{ Type = 'Registry'; Path = "$testRoot\Sim"; Name = 'V'; Value = 1 })
        Assert-Equal (Invoke-Win11Tweak -Tweak $t -DataFolder "$TestDrive\x" -UserSid $sid -Preview).Status 'Simulation'
        Assert-Equal (Test-Path "$testRoot\Sim") $false
        Assert-Equal (Test-Path "$TestDrive\x") $false
    }
    It 'laisse un réglage que l''utilisateur a changé entre-temps' {
        $t = New-TestTweak @(@{ Type = 'Registry'; Path = $testRoot; Name = 'V'; Value = 1 })
        [void](Invoke-Win11Tweak -Tweak $t -DataFolder "$TestDrive" -UserSid $sid)
        Set-ItemProperty $testRoot -Name V -Value 5
        Assert-Equal (Undo-Win11Tweak -JournalPath (Get-Win11Journal "$TestDrive").FullName -Catalog $t).Status 'Ignoré'
        Assert-Equal (Get-ItemProperty $testRoot).V 5
    }
    It 'n''agit que sur des cibles du catalogue, même si le journal est falsifié' {
        $t = New-TestTweak @(@{ Type = 'Registry'; Path = $testRoot; Name = 'V'; Value = 1 })
        [void](Invoke-Win11Tweak -Tweak $t -DataFolder "$TestDrive" -UserSid $sid)
        $j = (Get-Win11Journal "$TestDrive").FullName
        (Get-Content $j -Raw -Encoding UTF8).Replace('|V"', '|Pirate"') | Set-Content $j -Encoding UTF8
        Assert-Equal (Undo-Win11Tweak -JournalPath $j -Catalog $t).Status 'Échec'
        Assert-Equal (Test-Path $j) $true 'le journal reste disponible après un échec'
    }
}

InModuleScope Win11 {
    # À part : avec Pester 3.4, un Mock reste actif jusqu'à la fin de son Describe.
    Describe 'Cibles absentes' {
        Mock Test-IsAdmin { $false }
        It 'classe « Non applicable » un service ou une tâche inexistants' {
            $r = Invoke-Win11Tweak -Tweak ([pscustomobject]@{ Id = 'T'; Category = 'Test'; Label = 'T'; Restart = 'Aucun'; BlockInRemoteSession = $false; Operations = @(@{ Type = 'Service'; Name = 'ServiceInexistant0' }, @{ Type = 'Task'; Path = '\Inexistant\'; Name = 'x' }) }) -DataFolder "$TestDrive\c" -UserSid 'S-1-5-18'
            if ($r.Status -ne 'Non applicable') { throw "$($r.Status) $($r.Detail)" }
        }
    }

    Describe 'Opérations simulées' {
        function New-T($Op, $Cat = 'Test') {
            [pscustomobject]@{ Id = 'T'; Category = $Cat; Label = 'T'; Risk = 'Faible'; Restart = 'Aucun'; BlockInRemoteSession = $false; Operations = @($Op) }
        }
        Mock Test-IsAdmin { $false }

        It 'signale un échec quand Windows ignore la modification' {
            Mock Get-OperationState { [pscustomobject]@{ Exists = $false; Value = $null } }
            Mock Set-OperationDesired { }
            $r = Invoke-Win11Tweak -Tweak (New-T @{ Type = 'Registry'; Path = 'HKLM:\x'; Name = 'V'; Value = 1 }) -DataFolder "$TestDrive\a" -UserSid 'S-1-5-18'
            if ($r.Status -ne 'Échec' -or $r.Detail -notmatch 'non prise en compte') { throw "$($r.Status) $($r.Detail)" }
        }
        It 'signale « Partiel » si une opération sur deux échoue' {
            $script:done = $false
            Mock Get-OperationState { [pscustomobject]@{ StartMode = $(if ($script:done -and $Operation.Name -eq 'ok') { 'Disabled' } else { 'Auto' }); Running = $false } }
            Mock Set-OperationDesired { if ($Operation.Name -eq 'ko') { throw 'Accès refusé' }; $script:done = $true }
            $r = Invoke-Win11Tweak -Tweak (New-T @(@{ Type = 'Service'; Name = 'ok' }, @{ Type = 'Service'; Name = 'ko' })) -DataFolder "$TestDrive\b" -UserSid 'S-1-5-18'
            if ($r.Status -ne 'Partiel' -or $r.Detail -notmatch 'Accès refusé') { throw "$($r.Status) $($r.Detail)" }
        }
        It 'restaure le démarrage Manuel d''un service (et non Automatique)' {
            Mock Set-Service { }
            Mock Start-Service { }
            Restore-OperationState @{ Type = 'Service'; Name = 'dmwappushservice' } ([pscustomobject]@{ StartMode = 'Manual'; Delayed = $true; Running = $false })
            Assert-MockCalled Set-Service -Times 1 -Exactly -Scope It -ParameterFilter { [string]$StartupType -eq 'Manual' }
            Assert-MockCalled Start-Service -Times 0 -Exactly -Scope It
        }
        It 'ne réactive que les règles de pare-feu qui l''étaient' {
            Mock Get-NetFirewallRule { [pscustomobject]@{ Name = 'A' }, [pscustomobject]@{ Name = 'B' } }
            Mock Enable-NetFirewallRule { }
            Restore-OperationState @{ Type = 'FirewallGroup'; Name = 'G' } ([pscustomobject]@{ EnabledRules = @('B', 'Etrangere') })
            Assert-MockCalled Enable-NetFirewallRule -Times 1 -Exactly -Scope It -ParameterFilter { ($Name -join ',') -eq 'B' }
        }
        It 'désinstalle le bundle parent et déprovisionne le paquet' {
            $script:AppxCache = [pscustomobject]@{
                Installed   = @([pscustomobject]@{ Name = 'X'; IsBundle = $false; PackageFullName = 'X_main' }, [pscustomobject]@{ Name = 'X'; IsBundle = $true; PackageFullName = 'X_bundle' })
                Provisioned = @([pscustomobject]@{ DisplayName = 'X'; PackageName = 'X_prov' })
            }
            Mock Remove-AppxPackage { }
            Mock Remove-AppxProvisionedPackage { }
            Remove-AppxCompletely 'X'
            Assert-MockCalled Remove-AppxPackage -Times 1 -Exactly -Scope It
            Assert-MockCalled Remove-AppxPackage -Times 1 -Exactly -Scope It -ParameterFilter { $Package -eq 'X_bundle' -and $AllUsers }
            Assert-MockCalled Remove-AppxProvisionedPackage -Times 1 -Exactly -Scope It -ParameterFilter { $PackageName -eq 'X_prov' }
        }
        It 'refuse de couper RDP depuis une session RDP' {
            $old = $env:SESSIONNAME
            try {
                $env:SESSIONNAME = 'RDP-Tcp#1'
                $t = New-T @{ Type = 'Service'; Name = 'x' }; $t.BlockInRemoteSession = $true
                $r = Invoke-Win11Tweak -Tweak $t -DataFolder "$TestDrive\d" -UserSid 'S-1-5-18'
                if ($r.Status -ne 'Échec') { throw $r.Status }
            } finally { $env:SESSIONNAME = $old }
        }
        It 'ne se fie pas à un point de restauration non créé' {
            Mock Checkpoint-Computer { }
            Mock Get-ComputerRestorePoint { }
            $failed = $false
            try { New-Win11RestorePoint } catch { $failed = $true }
            if (-not $failed) { throw 'Un échec était attendu' }
        }
    }
}

Describe 'Ligne de commande' {
    $exe    = "$env:SystemRoot\System32\WindowsPowerShell\v1.0\powershell.exe"
    $script = Join-Path $root 'Win11.ps1'
    It 'simule sans droits administrateur (code 0)' {
        $out = & $exe -NoProfile -ExecutionPolicy Bypass -File $script -Apply 'Widgets,LLMNR' -WhatIf | Out-String
        Assert-Equal $LASTEXITCODE 0 $out
        if ($out -notmatch "rien n'a été modifié|rien n'a") { throw $out }
    }
    It 'refuse un identifiant inconnu (code 1)' {
        [void](& $exe -NoProfile -ExecutionPolicy Bypass -File $script -Apply 'NExistePas' -WhatIf)
        Assert-Equal $LASTEXITCODE 1
    }
}
