#Requires -Version 5.1
<#
    Moteur d'Optimization-Windows-11.

    Principe, pour chaque opération :
      lire l'état -> déjà conforme ? -> journaliser l'état d'origine -> modifier -> relire pour vérifier

    Aucune erreur n'est masquée : une opération est « Appliqué » seulement si la relecture le confirme.
    L'annulation remet l'état d'origine enregistré, et non une valeur supposée « par défaut ».
#>

$ErrorActionPreference = 'Stop'

$script:OperationTypes = 'Registry', 'Service', 'Task', 'Appx', 'Feature', 'FirewallGroup',
                         'NetBios', 'SmbServer1', 'DefenderCfa', 'Hibernation'
$script:NetBtPath  = 'SYSTEM\CurrentControlSet\Services\NetBT\Parameters\Interfaces'
$script:AppxCache  = $null

#region Contexte ------------------------------------------------------------------------

function Test-IsAdmin {
    $identity = [Security.Principal.WindowsIdentity]::GetCurrent()
    return ([Security.Principal.WindowsPrincipal]$identity).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
}

function Get-InteractiveUserSid {
    <#
        SID de l'utilisateur dont la session est ouverte. Si un utilisateur standard élève le script avec
        un autre compte administrateur, HKCU désigne l'administrateur : on cible donc la ruche du
        propriétaire de l'Explorateur de la session courante.
    #>
    $session = [Diagnostics.Process]::GetCurrentProcess().SessionId
    $shell = Get-CimInstance Win32_Process -Filter "Name='explorer.exe' AND SessionId=$session" | Select-Object -First 1
    if ($shell) {
        $owner = Invoke-CimMethod -InputObject $shell -MethodName GetOwnerSid
        if ($owner.ReturnValue -eq 0 -and $owner.Sid) { return $owner.Sid }
    }
    return [Security.Principal.WindowsIdentity]::GetCurrent().User.Value
}

function Get-DataFolder { return (Join-Path $env:ProgramData 'Optimization-Windows-11') }

function Initialize-DataFolder {
    <#
        Dossier des journaux. L'annulation s'exécute en administrateur à partir de ces fichiers : un
        utilisateur standard ne doit donc pas pouvoir les écrire (sinon élévation de privilèges).
    #>
    param([Parameter(Mandatory)][string]$Path)

    if (-not (Test-IsAdmin)) {
        [void][IO.Directory]::CreateDirectory($Path)
        return
    }

    $admins = New-Object Security.Principal.SecurityIdentifier 'S-1-5-32-544'
    $system = New-Object Security.Principal.SecurityIdentifier 'S-1-5-18'

    if (Test-Path -LiteralPath $Path) {
        $item  = Get-Item -LiteralPath $Path -Force
        $acl   = Get-Acl -LiteralPath $Path
        $owner = $acl.GetOwner([Security.Principal.SecurityIdentifier])
        $isLink = [bool]($item.Attributes -band [IO.FileAttributes]::ReparsePoint)
        if ($isLink -or -not $acl.AreAccessRulesProtected -or $owner -notin $admins, $system) {
            throw "Le dossier '$Path' n'a pas été créé par cet outil en administrateur. Par sécurité, vérifiez son contenu puis supprimez-le."
        }
        return
    }

    $acl = New-Object Security.AccessControl.DirectorySecurity
    $acl.SetOwner($admins)
    $acl.SetAccessRuleProtection($true, $false)
    foreach ($sid in $admins, $system) {
        $acl.AddAccessRule((New-Object Security.AccessControl.FileSystemAccessRule(
            $sid, 'FullControl', 'ContainerInherit,ObjectInherit', 'None', 'Allow')))
    }
    [void][IO.Directory]::CreateDirectory($Path, $acl)
}

#endregion

#region Catalogue -----------------------------------------------------------------------

function Get-OperationKey {
    param([Parameter(Mandatory)]$Operation)
    return (@($Operation.Type, $Operation.Path, $Operation.Name) | Where-Object { $_ }) -join '|'
}

function Import-Win11Catalog {
    param([string]$Path = (Join-Path $PSScriptRoot 'Win11.Catalog.psd1'))

    $data = Import-PowerShellDataFile -LiteralPath $Path
    $catalog = New-Object Collections.Generic.List[object]

    foreach ($t in $data.Tweaks) {
        $catalog.Add([pscustomobject]@{
            Id = $t.Id; Category = $t.Category; Label = $t.Label; Risk = $t.Risk; Note = $t.Note
            Recommended = [bool]$t.Recommended; Restart = $t.Restart; Reversible = $true
            BlockInRemoteSession = [bool]$t.BlockInRemoteSession
            Operations = @($t.Operations)
        })
    }
    foreach ($a in $data.Apps) {
        $catalog.Add([pscustomobject]@{
            Id = "App.$($a.Id)"; Category = 'Applications'; Label = "Désinstaller : $($a.Label)"; Risk = $a.Risk; Note = $a.Note
            Recommended = $false; Restart = 'Aucun'; Reversible = $false
            BlockInRemoteSession = $false
            Operations = @(@{ Type = 'Appx'; Name = $a.Package })
        })
    }

    # Un catalogue mal modifié doit échouer ici, pas au milieu des changements.
    $ids = @{}
    foreach ($t in $catalog) {
        if (-not $t.Id -or -not $t.Label) { throw "Catalogue : entrée sans Id ou sans Label." }
        if ($ids.ContainsKey($t.Id))      { throw "Catalogue : identifiant en double '$($t.Id)'." }
        $ids[$t.Id] = $true
        if ($t.Risk -notin 'Faible', 'Modéré', 'Élevé')          { throw "Catalogue : risque invalide pour '$($t.Id)'." }
        if ($t.Restart -notin 'Aucun', 'Session', 'Système')     { throw "Catalogue : Restart invalide pour '$($t.Id)'." }
        if ($t.Recommended -and ($t.Risk -ne 'Faible' -or -not $t.Reversible)) {
            throw "Catalogue : '$($t.Id)' ne peut pas être recommandé (risque ou irréversibilité)."
        }
        if ($t.Operations.Count -eq 0) { throw "Catalogue : '$($t.Id)' n'a aucune opération." }
        foreach ($op in $t.Operations) {
            if ($op.Type -notin $script:OperationTypes) { throw "Catalogue : type '$($op.Type)' inconnu dans '$($t.Id)'." }
            if ($op.Type -in 'Registry', 'Service', 'Task', 'Appx', 'Feature', 'FirewallGroup' -and -not $op.Name) {
                throw "Catalogue : opération $($op.Type) sans Name dans '$($t.Id)'."
            }
            if ($op.Type -eq 'Registry' -and ($op.Path -notmatch '^HK(LM|CU):\\.+' -or $null -eq $op.Value)) {
                throw "Catalogue : opération Registry invalide dans '$($t.Id)'."
            }
        }
    }
    return $catalog.ToArray()
}

#endregion

#region Registre ------------------------------------------------------------------------

function Resolve-RegistryPath {
    param([string]$Path, [string]$UserSid)
    if ($Path -match '^HKLM:\\(.+)$') {
        return [pscustomobject]@{ Hive = [Microsoft.Win32.RegistryHive]::LocalMachine; SubKey = $Matches[1] }
    }
    if ($Path -match '^HKCU:\\(.+)$') {
        $sub = $Matches[1]
        if ($UserSid -notmatch '^S-1-[\d-]+$') { throw "SID utilisateur invalide." }
        return [pscustomobject]@{ Hive = [Microsoft.Win32.RegistryHive]::Users; SubKey = "$UserSid\$sub" }
    }
    throw "Chemin de registre non pris en charge : $Path"
}

function Open-RegistryBase {
    param($Location)
    $base = [Microsoft.Win32.RegistryKey]::OpenBaseKey($Location.Hive, [Microsoft.Win32.RegistryView]::Registry64)
    if ($Location.Hive -eq [Microsoft.Win32.RegistryHive]::Users) {
        $root = $base.OpenSubKey($Location.SubKey.Split('\')[0])
        if (-not $root) { $base.Close(); throw "La session de l'utilisateur concerné n'est pas ouverte (ruche non chargée)." }
        $root.Close()
    }
    return $base
}

function Get-RegistryState {
    param([string]$Path, [string]$Name, [string]$UserSid)
    $loc = Resolve-RegistryPath $Path $UserSid
    $base = Open-RegistryBase $loc
    try {
        $key = $base.OpenSubKey($loc.SubKey)
        if (-not $key) { return [pscustomobject]@{ KeyExists = $false; Exists = $false; Kind = $null; Value = $null } }
        try {
            if ($key.GetValueNames() -notcontains $Name) {
                return [pscustomobject]@{ KeyExists = $true; Exists = $false; Kind = $null; Value = $null }
            }
            return [pscustomobject]@{
                KeyExists = $true; Exists = $true
                Kind  = [string]$key.GetValueKind($Name)
                Value = $key.GetValue($Name, $null, [Microsoft.Win32.RegistryValueOptions]::DoNotExpandEnvironmentNames)
            }
        } finally { $key.Close() }
    } finally { $base.Close() }
}

function Set-RegistryState {
    # Écrit une valeur, ou la supprime si State.Exists est faux.
    param([string]$Path, [string]$Name, $State, [string]$UserSid)
    $loc = Resolve-RegistryPath $Path $UserSid
    $base = Open-RegistryBase $loc
    try {
        if ($State.Exists) {
            $value = switch ($State.Kind) {
                'DWord'       { [int]$State.Value }
                'QWord'       { [long]$State.Value }
                'Binary'      { , [byte[]]@($State.Value) }
                'MultiString' { , [string[]]@($State.Value) }
                default       { [string]$State.Value }
            }
            $key = $base.CreateSubKey($loc.SubKey)
            try { $key.SetValue($Name, $value, [Microsoft.Win32.RegistryValueKind]$State.Kind) } finally { $key.Close() }
            return
        }
        $key = $base.OpenSubKey($loc.SubKey, $true)
        if (-not $key) { return }
        try {
            $key.DeleteValue($Name, $false)
            $empty = ($key.ValueCount -eq 0 -and $key.SubKeyCount -eq 0)
        } finally { $key.Close() }
        # La clé n'existait pas avant l'outil : on la retire si elle est redevenue vide.
        if (-not $State.KeyExists -and $empty) { $base.DeleteSubKey($loc.SubKey, $false) }
    } finally { $base.Close() }
}

#endregion

#region Applications --------------------------------------------------------------------

function Get-AppxInventory {
    if ($null -eq $script:AppxCache) {
        if (Test-IsAdmin) {
            # Un paquet seulement « préparé » (Staged) n'est installé pour personne.
            $installed = @(Get-AppxPackage -AllUsers -PackageTypeFilter Main, Bundle | Where-Object {
                $info = @($_.PackageUserInformation)
                $info.Count -eq 0 -or @($info | Where-Object { [string]$_.InstallState -eq 'Installed' }).Count -gt 0
            })
            $provisioned = @(Get-AppxProvisionedPackage -Online)
        } else {
            $installed   = @(Get-AppxPackage -PackageTypeFilter Main, Bundle)
            $provisioned = @()
        }
        $script:AppxCache = [pscustomobject]@{ Installed = $installed; Provisioned = $provisioned }
    }
    return $script:AppxCache
}

function Remove-AppxCompletely {
    param([string]$Name)
    $inventory = Get-AppxInventory
    $packages  = @($inventory.Installed | Where-Object { $_.Name -eq $Name })
    # -AllUsers agit sur le paquet parent : si c'est un bundle, c'est lui qu'il faut viser.
    $bundles   = @($packages | Where-Object { $_.IsBundle })
    if ($bundles.Count -gt 0) { $packages = $bundles }

    try {
        # Déprovisionner d'abord : évite une réinstallation pour les nouveaux comptes.
        foreach ($p in @($inventory.Provisioned | Where-Object { $_.DisplayName -eq $Name })) {
            [void](Remove-AppxProvisionedPackage -Online -PackageName $p.PackageName)
        }
        foreach ($p in $packages) { Remove-AppxPackage -Package $p.PackageFullName -AllUsers }
    } finally { $script:AppxCache = $null }
}

#endregion

#region Opérations ----------------------------------------------------------------------

function Get-OperationState {
    # Renvoie l'état actuel (sérialisable en JSON), ou $null si l'opération est sans objet sur ce PC.
    param([Parameter(Mandatory)]$Operation, [string]$UserSid)

    switch ($Operation.Type) {
        'Registry' { return Get-RegistryState $Operation.Path $Operation.Name $UserSid }
        'Service' {
            $s = Get-CimInstance Win32_Service -Filter "Name='$($Operation.Name)'"
            if (-not $s) { return $null }
            return [pscustomobject]@{ StartMode = $s.StartMode; Delayed = [bool]$s.DelayedAutoStart; Running = ($s.State -eq 'Running') }
        }
        'Task' {
            $task = Get-ScheduledTask -TaskPath $Operation.Path -ErrorAction SilentlyContinue |
                Where-Object { $_.TaskName -eq $Operation.Name }
            if (-not $task) { return $null }
            return [pscustomobject]@{ Enabled = [bool]$task.Settings.Enabled }
        }
        'Appx' {
            $inventory = Get-AppxInventory
            $installed = @($inventory.Installed | Where-Object { $_.Name -eq $Operation.Name } | ForEach-Object { $_.PackageFullName })
            $provisioned = @($inventory.Provisioned | Where-Object { $_.DisplayName -eq $Operation.Name } | ForEach-Object { $_.PackageName })
            if ($installed.Count + $provisioned.Count -eq 0) { return $null }
            return [pscustomobject]@{ Installed = $installed; Provisioned = $provisioned }
        }
        'Feature' {
            $f = Get-WindowsOptionalFeature -Online -FeatureName $Operation.Name
            if (-not $f) { return $null }
            return [pscustomobject]@{ Enabled = ([string]$f.State -like 'Enable*') }
        }
        'FirewallGroup' {
            $rules = @(Get-NetFirewallRule -Group $Operation.Name -ErrorAction SilentlyContinue)
            if ($rules.Count -eq 0) { return $null }
            return [pscustomobject]@{ EnabledRules = @($rules | Where-Object { [string]$_.Enabled -eq 'True' } | ForEach-Object { $_.Name }) }
        }
        'NetBios' {
            $names = @(Get-ChildItem "HKLM:\$script:NetBtPath" | ForEach-Object { $_.PSChildName })
            if ($names.Count -eq 0) { return $null }
            return [pscustomobject]@{ Interfaces = @(foreach ($n in $names) {
                [pscustomobject]@{ Name = $n; State = (Get-RegistryState "HKLM:\$script:NetBtPath\$n" 'NetbiosOptions') }
            }) }
        }
        'SmbServer1'  { return [pscustomobject]@{ Enabled = [bool](Get-SmbServerConfiguration).EnableSMB1Protocol } }
        'DefenderCfa' {
            $value = (Get-MpPreference).EnableControlledFolderAccess
            if ($null -eq $value) { return $null }
            return [pscustomobject]@{ Value = [int]$value }
        }
        'Hibernation' {
            $s = Get-RegistryState 'HKLM:\SYSTEM\CurrentControlSet\Control\Power' 'HibernateEnabled'
            return [pscustomobject]@{ Enabled = ($s.Exists -and $s.Value -ne 0) }
        }
    }
}

function Test-OperationDesired {
    param([Parameter(Mandatory)]$Operation, $State)
    if ($null -eq $State) { return ($Operation.Type -eq 'Appx') }   # paquet absent = objectif atteint
    switch ($Operation.Type) {
        'Registry'      { return ($State.Exists -and [string]$State.Value -eq [string]$Operation.Value) }
        'Service'       { return ($State.StartMode -eq 'Disabled') }
        'Appx'          { return $false }
        'FirewallGroup' { return (@($State.EnabledRules).Count -eq 0) }
        'NetBios'       { return (@($State.Interfaces | Where-Object { -not $_.State.Exists -or $_.State.Value -ne 2 }).Count -eq 0) }
        'DefenderCfa'   { return ($State.Value -eq $Operation.Value) }
        default         { return (-not $State.Enabled) }            # Task, Feature, SmbServer1, Hibernation
    }
}

function Set-Hibernation {
    param([bool]$Enabled)
    $mode = if ($Enabled) { 'on' } else { 'off' }
    & "$env:SystemRoot\System32\powercfg.exe" /hibernate $mode
    if ($LASTEXITCODE -ne 0) { throw "powercfg a échoué (code $LASTEXITCODE)." }
}

function Set-OperationDesired {
    param([Parameter(Mandatory)]$Operation, $State, [string]$UserSid)
    switch ($Operation.Type) {
        'Registry' {
            $kind = if ($Operation.Value -is [string]) { 'String' } else { 'DWord' }
            Set-RegistryState $Operation.Path $Operation.Name ([pscustomobject]@{ Exists = $true; Kind = $kind; Value = $Operation.Value }) $UserSid
        }
        'Service' {
            Set-Service -Name $Operation.Name -StartupType Disabled
            if ($State.Running) { Stop-Service -Name $Operation.Name -Force -WarningAction SilentlyContinue }
        }
        'Task'          { [void](Disable-ScheduledTask -TaskPath $Operation.Path -TaskName $Operation.Name) }
        'Appx'          { Remove-AppxCompletely $Operation.Name }
        'Feature'       { [void](Disable-WindowsOptionalFeature -Online -FeatureName $Operation.Name -NoRestart -WarningAction SilentlyContinue) }
        'FirewallGroup' { Disable-NetFirewallRule -Name $State.EnabledRules }
        'NetBios' {
            foreach ($i in $State.Interfaces) {
                Set-RegistryState "HKLM:\$script:NetBtPath\$($i.Name)" 'NetbiosOptions' ([pscustomobject]@{ Exists = $true; Kind = 'DWord'; Value = 2 })
            }
        }
        'SmbServer1'  { Set-SmbServerConfiguration -EnableSMB1Protocol $false -Force }
        'DefenderCfa' { Set-MpPreference -EnableControlledFolderAccess $Operation.Value }
        'Hibernation' { Set-Hibernation $false }
    }
}

function Restore-OperationState {
    # $State vient du journal ; les cibles (clé, service...) viennent toujours du catalogue.
    param([Parameter(Mandatory)]$Operation, [Parameter(Mandatory)]$State, [string]$UserSid)
    switch ($Operation.Type) {
        'Registry' { Set-RegistryState $Operation.Path $Operation.Name $State $UserSid }
        'Service' {
            if ($State.StartMode -eq 'Auto' -and $State.Delayed) {
                & "$env:SystemRoot\System32\sc.exe" config $Operation.Name start= delayed-auto | Out-Null
                if ($LASTEXITCODE -ne 0) { throw "sc.exe a échoué (code $LASTEXITCODE)." }
            } else {
                $type = switch ($State.StartMode) { 'Auto' { 'Automatic' } 'Manual' { 'Manual' } 'Disabled' { 'Disabled' }
                                                    default { throw "Mode de démarrage inattendu : $_" } }
                Set-Service -Name $Operation.Name -StartupType $type
            }
            if ($State.Running) { Start-Service -Name $Operation.Name -WarningAction SilentlyContinue }
        }
        'Task'    { if ($State.Enabled) { [void](Enable-ScheduledTask -TaskPath $Operation.Path -TaskName $Operation.Name) } }
        'Feature' { if ($State.Enabled) { [void](Enable-WindowsOptionalFeature -Online -FeatureName $Operation.Name -All -NoRestart -WarningAction SilentlyContinue) } }
        'FirewallGroup' {
            $known = @(Get-NetFirewallRule -Group $Operation.Name | ForEach-Object { $_.Name })
            $names = @($State.EnabledRules | Where-Object { $_ -in $known })
            if ($names.Count -gt 0) { Enable-NetFirewallRule -Name $names }
        }
        'NetBios' {
            $present = @(Get-ChildItem "HKLM:\$script:NetBtPath" | ForEach-Object { $_.PSChildName })
            foreach ($i in @($State.Interfaces | Where-Object { $_.Name -in $present })) {
                Set-RegistryState "HKLM:\$script:NetBtPath\$($i.Name)" 'NetbiosOptions' $i.State
            }
        }
        'SmbServer1'  { Set-SmbServerConfiguration -EnableSMB1Protocol ([bool]$State.Enabled) -Force }
        'DefenderCfa' { Set-MpPreference -EnableControlledFolderAccess ([int]$State.Value) }
        'Hibernation' { Set-Hibernation ([bool]$State.Enabled) }
        default       { throw "Restauration non prise en charge pour '$($Operation.Type)'." }
    }
}

#endregion

#region Journal -------------------------------------------------------------------------

function Save-Journal {
    # Écriture puis remplacement : une coupure ne laisse jamais un journal tronqué.
    param($Journal, [string]$Path)
    $temp = "$Path.tmp"
    [IO.File]::WriteAllText($temp, (ConvertTo-Json $Journal -Depth 10), (New-Object Text.UTF8Encoding $true))
    Move-Item -LiteralPath $temp -Destination $Path -Force
}

function Get-Win11Journal {
    # Journaux encore annulables, du plus récent au plus ancien.
    param([string]$DataFolder = (Get-DataFolder))
    if (-not (Test-Path -LiteralPath $DataFolder)) { return }
    Get-ChildItem -LiteralPath $DataFolder -Filter '*.journal.json' -File | Sort-Object Name -Descending
}

#endregion

#region API publique --------------------------------------------------------------------

function Get-Win11TweakStatus {
    <# Lecture seule. Statuts : Actif, Inactif, Partiel, Absent, Inconnu. #>
    param([Parameter(Mandatory)]$Tweak, [string]$UserSid = (Get-InteractiveUserSid))
    $desired = 0; $other = 0
    foreach ($op in $Tweak.Operations) {
        try { $state = Get-OperationState $op $UserSid } catch { return 'Inconnu' }
        if ($null -eq $state) { continue }
        if (Test-OperationDesired $op $state) { $desired++ } else { $other++ }
    }
    if ($desired + $other -eq 0) { return 'Absent' }
    if ($Tweak.Category -eq 'Applications') { return 'Installé' }
    if ($other -eq 0)   { return 'Actif' }
    if ($desired -eq 0) { return 'Inactif' }
    return 'Partiel'
}

function Invoke-Win11Tweak {
    <#
        Applique des tweaks. Renvoie un objet par tweak.
        Statuts : Appliqué, Déjà en place, Non applicable, Partiel, Échec ; avec -Preview : Simulation, Inconnu.
    #>
    param(
        [Parameter(Mandatory)][object[]]$Tweak,
        [string]$DataFolder = (Get-DataFolder),
        [string]$UserSid = (Get-InteractiveUserSid),
        [switch]$Preview
    )

    $journal = [pscustomobject]@{ Version = 1; Created = (Get-Date).ToString('s'); UserSid = $UserSid; Entries = @() }
    $journalPath = Join-Path $DataFolder ('{0:yyyyMMdd-HHmmss-fff}.journal.json' -f (Get-Date))
    if (-not $Preview) { Initialize-DataFolder $DataFolder }

    foreach ($t in $Tweak) {
        $changed = 0; $already = 0; $errors = @()

        if ($t.BlockInRemoteSession -and $env:SESSIONNAME -like 'RDP-*') {
            [pscustomobject]@{ Id = $t.Id; Label = $t.Label; Status = 'Échec'; Restart = 'Aucun'
                               Detail = 'Refusé : cette session est elle-même une session Bureau à distance.' }
            continue
        }

        foreach ($op in $t.Operations) {
            $key = Get-OperationKey $op
            try {
                $before = Get-OperationState $op $UserSid
                if ($null -eq $before) { continue }
                if (Test-OperationDesired $op $before) { $already++; continue }
                if ($Preview) { $changed++; continue }

                $journal.Entries += [pscustomobject]@{ TweakId = $t.Id; Operation = $key; State = $before }
                Save-Journal $journal $journalPath

                Set-OperationDesired $op $before $UserSid | Out-Null
                if (-not (Test-OperationDesired $op (Get-OperationState $op $UserSid))) {
                    throw "modification non prise en compte (réglage protégé ou géré par une stratégie)"
                }
                $changed++
            } catch {
                $errors += "$key : $($_.Exception.Message.Trim())"
            }
        }

        $status = if ($errors.Count -gt 0 -and $Preview) { 'Inconnu' }
                  elseif ($errors.Count -gt 0) { if ($changed -gt 0) { 'Partiel' } else { 'Échec' } }
                  elseif ($changed -gt 0)  { if ($Preview) { 'Simulation' } else { 'Appliqué' } }
                  elseif ($already -gt 0)  { 'Déjà en place' }
                  else                     { 'Non applicable' }

        [pscustomobject]@{
            Id = $t.Id; Label = $t.Label; Status = $status
            Restart = $(if ($changed -gt 0) { $t.Restart } else { 'Aucun' })
            Detail  = $(if ($errors.Count -gt 0) { $errors -join ' ; ' } elseif ($Preview -and $changed) { "$changed modification(s) à faire" } else { '' })
        }
    }
}

function Undo-Win11Tweak {
    <#
        Restaure l'état enregistré dans un journal. Un réglage modifié entre-temps par l'utilisateur est laissé
        tel quel. Statuts : Restauré, Ignoré, Manuel, Échec.
    #>
    param(
        [Parameter(Mandatory)][string]$JournalPath,
        [Parameter(Mandatory)][object[]]$Catalog
    )

    $folder = Split-Path $JournalPath -Parent
    Initialize-DataFolder $folder      # refuse un dossier accessible en écriture à d'autres
    $journal = Get-Content -LiteralPath $JournalPath -Raw -Encoding UTF8 | ConvertFrom-Json
    if ($journal.Version -ne 1) { throw "Format de journal non pris en charge." }

    $entries = @($journal.Entries)
    [array]::Reverse($entries)
    $failed = $false

    foreach ($e in $entries) {
        $status = 'Restauré'; $detail = ''
        try {
            $tweak = $Catalog | Where-Object { $_.Id -eq $e.TweakId } | Select-Object -First 1
            $op = $tweak.Operations | Where-Object { (Get-OperationKey $_) -eq $e.Operation } | Select-Object -First 1
            if (-not $op) { throw "opération absente du catalogue actuel" }

            if ($op.Type -eq 'Appx') {
                $status = 'Manuel'; $detail = "Réinstaller depuis le Microsoft Store : $($op.Name)"
            } else {
                $current = Get-OperationState $op $journal.UserSid
                # Groupes (pare-feu, NetBIOS) : toujours restaurer, une application partielle a pu avoir lieu.
                if ($op.Type -notin 'FirewallGroup', 'NetBios' -and -not (Test-OperationDesired $op $current)) {
                    $status = 'Ignoré'; $detail = 'Réglage modifié depuis, ou jamais appliqué.'
                } else {
                    Restore-OperationState $op $e.State $journal.UserSid | Out-Null
                    if ($op.Type -notin 'FirewallGroup', 'NetBios' -and
                        (Test-OperationDesired $op (Get-OperationState $op $journal.UserSid)) -and
                        -not (Test-OperationDesired $op $e.State)) {
                        throw "restauration non prise en compte"
                    }
                }
            }
        } catch {
            $status = 'Échec'; $detail = $_.Exception.Message; $failed = $true
        }
        [pscustomobject]@{ Id = $e.TweakId; Operation = $e.Operation; Status = $status; Detail = $detail }
    }

    # Tout est traité : ce journal ne sera plus proposé. En cas d'échec, il reste disponible.
    if (-not $failed) { Move-Item -LiteralPath $JournalPath -Destination ($JournalPath -replace '\.journal\.json$', '.undone.json') -Force }
}

function New-Win11RestorePoint {
    <#
        Windows limite la création à un point par 24 h et Checkpoint-Computer se contente alors d'un
        avertissement : on vérifie donc qu'un point a réellement été créé, ou qu'un point récent existe.
    #>
    $last = { Get-ComputerRestorePoint | Sort-Object SequenceNumber | Select-Object -Last 1 }
    $before = & $last
    Checkpoint-Computer -Description 'Avant Optimization-Windows-11' -RestorePointType MODIFY_SETTINGS -WarningAction SilentlyContinue
    $after = & $last
    if ($after -and (-not $before -or $after.SequenceNumber -ne $before.SequenceNumber)) { return 'Point de restauration créé.' }
    if ($after) {
        $date = [Management.ManagementDateTimeConverter]::ToDateTime($after.CreationTime)
        if ($date -gt (Get-Date).AddHours(-24)) {
            return "Aucun nouveau point (limite Windows : un par 24 h). Le dernier date du $($date.ToString('dd/MM/yyyy HH:mm'))."
        }
    }
    throw "Aucun point de restauration n'a été créé."
}

#endregion

Export-ModuleMember -Function Test-IsAdmin, Get-DataFolder, Initialize-DataFolder, Import-Win11Catalog, Get-Win11Journal,
    Get-Win11TweakStatus, Invoke-Win11Tweak, Undo-Win11Tweak, New-Win11RestorePoint
