# Catalogue des optimisations : uniquement des données, aucun code exécutable.
#
# Tweaks
#   Id          identifiant unique (utilisé par -Apply)
#   Risk        Faible | Modéré | Élevé   (Élevé = confirmation spéciale obligatoire)
#   Recommended $true = inclus dans -Recommended (réservé aux tweaks réversibles à risque faible)
#   Restart     Aucun | Session | Système
#   Note        ce que l'utilisateur doit savoir avant de cocher
#   Operations  voir les types gérés dans Win11.psm1 (Get-OperationState)
#
# Apps
#   Chaque ligne devient un tweak « App.<Id> » qui désinstalle le paquet (non réversible automatiquement).
@{
    Tweaks = @(
        # ----------------------------------------------------------------- Confidentialité
        @{
            Id = 'Telemetry'; Category = 'Confidentialité'; Risk = 'Faible'; Recommended = $true; Restart = 'Système'
            Label = "Réduire la télémétrie au minimum permis par l'édition"
            Note  = "Le niveau 0 n'est respecté que par Entreprise/Éducation ; sur Famille/Pro, Windows applique le niveau 1 (données obligatoires)."
            Operations = @(
                @{ Type = 'Registry'; Path = 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\DataCollection'; Name = 'AllowTelemetry'; Value = 0 }
                @{ Type = 'Task'; Path = '\Microsoft\Windows\Application Experience\'; Name = 'Microsoft Compatibility Appraiser' }
                @{ Type = 'Task'; Path = '\Microsoft\Windows\Application Experience\'; Name = 'Microsoft Compatibility Appraiser Exp' }
                @{ Type = 'Task'; Path = '\Microsoft\Windows\Application Experience\'; Name = 'ProgramDataUpdater' }
                @{ Type = 'Task'; Path = '\Microsoft\Windows\Customer Experience Improvement Program\'; Name = 'Consolidator' }
                @{ Type = 'Task'; Path = '\Microsoft\Windows\Customer Experience Improvement Program\'; Name = 'UsbCeip' }
            )
        }
        @{
            Id = 'DiagTrack'; Category = 'Confidentialité'; Risk = 'Faible'; Recommended = $false; Restart = 'Aucun'
            Label = 'Désactiver le service de télémétrie DiagTrack'
            Note  = "Bloque l'envoi des données de diagnostic, y compris celles utiles au support Microsoft."
            Operations = @( @{ Type = 'Service'; Name = 'DiagTrack' } )
        }
        @{
            Id = 'WebSearch'; Category = 'Confidentialité'; Risk = 'Faible'; Recommended = $true; Restart = 'Session'
            Label = 'Retirer les résultats Bing de la recherche Windows'
            Note  = ''
            Operations = @(
                @{ Type = 'Registry'; Path = 'HKCU:\Software\Policies\Microsoft\Windows\Explorer'; Name = 'DisableSearchBoxSuggestions'; Value = 1 }
                @{ Type = 'Registry'; Path = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Search'; Name = 'BingSearchEnabled'; Value = 0 }
            )
        }
        @{
            Id = 'StartRecommendations'; Category = 'Confidentialité'; Risk = 'Faible'; Recommended = $true; Restart = 'Session'
            Label = 'Désactiver les suggestions du menu Démarrer'
            Note  = "Retire les conseils et suggestions d'applications ; la section elle-même reste affichée."
            Operations = @( @{ Type = 'Registry'; Path = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced'; Name = 'Start_IrisRecommendations'; Value = 0 } )
        }
        @{
            Id = 'ActivityHistory'; Category = 'Confidentialité'; Risk = 'Faible'; Recommended = $true; Restart = 'Session'
            Label = "Désactiver l'historique d'activités"
            Note  = ''
            Operations = @(
                @{ Type = 'Registry'; Path = 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\System'; Name = 'EnableActivityFeed'; Value = 0 }
                @{ Type = 'Registry'; Path = 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\System'; Name = 'PublishUserActivities'; Value = 0 }
                @{ Type = 'Registry'; Path = 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\System'; Name = 'UploadUserActivities'; Value = 0 }
            )
        }
        @{
            Id = 'Feedback'; Category = 'Confidentialité'; Risk = 'Faible'; Recommended = $true; Restart = 'Aucun'
            Label = 'Désactiver les demandes de commentaires'
            Note  = ''
            Operations = @(
                @{ Type = 'Registry'; Path = 'HKCU:\Software\Microsoft\Siuf\Rules'; Name = 'NumberOfSIUFInPeriod'; Value = 0 }
                @{ Type = 'Registry'; Path = 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\DataCollection'; Name = 'DoNotShowFeedbackNotifications'; Value = 1 }
            )
        }
        @{
            Id = 'TailoredExperiences'; Category = 'Confidentialité'; Risk = 'Faible'; Recommended = $true; Restart = 'Session'
            Label = 'Désactiver les expériences personnalisées'
            Note  = ''
            Operations = @( @{ Type = 'Registry'; Path = 'HKCU:\Software\Policies\Microsoft\Windows\CloudContent'; Name = 'DisableTailoredExperiencesWithDiagnosticData'; Value = 1 } )
        }
        @{
            Id = 'AdvertisingID'; Category = 'Confidentialité'; Risk = 'Faible'; Recommended = $true; Restart = 'Session'
            Label = "Désactiver l'identifiant publicitaire"
            Note  = ''
            Operations = @( @{ Type = 'Registry'; Path = 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\AdvertisingInfo'; Name = 'DisabledByGroupPolicy'; Value = 1 } )
        }
        @{
            Id = 'Widgets'; Category = 'Confidentialité'; Risk = 'Faible'; Recommended = $true; Restart = 'Session'
            Label = 'Désactiver les Widgets'
            Note  = ''
            Operations = @( @{ Type = 'Registry'; Path = 'HKLM:\SOFTWARE\Policies\Microsoft\Dsh'; Name = 'AllowNewsAndInterests'; Value = 0 } )
        }
        @{
            Id = 'RecentFiles'; Category = 'Confidentialité'; Risk = 'Modéré'; Recommended = $false; Restart = 'Session'
            Label = "Désactiver l'historique des fichiers récents"
            Note  = 'Vide aussi les listes de raccourcis (clic droit sur les icônes de la barre des tâches).'
            Operations = @( @{ Type = 'Registry'; Path = 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\Explorer'; Name = 'NoRecentDocsHistory'; Value = 1 } )
        }
        @{
            Id = 'BackgroundApps'; Category = 'Confidentialité'; Risk = 'Modéré'; Recommended = $false; Restart = 'Session'
            Label = 'Interdire les applications du Store en arrière-plan'
            Note  = 'Peut supprimer des notifications : alarmes, messageries, liaison au téléphone.'
            Operations = @( @{ Type = 'Registry'; Path = 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\AppPrivacy'; Name = 'LetAppsRunInBackground'; Value = 2 } )
        }
        @{
            Id = 'Location'; Category = 'Confidentialité'; Risk = 'Modéré'; Recommended = $false; Restart = 'Session'
            Label = 'Désactiver la localisation'
            Note  = 'Désactive aussi « Localiser mon appareil », le fuseau horaire automatique et la météo locale.'
            Operations = @( @{ Type = 'Registry'; Path = 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\LocationAndSensors'; Name = 'DisableLocation'; Value = 1 } )
        }

        # ----------------------------------------------------------------- Sécurité
        @{
            Id = 'UACMax'; Category = 'Sécurité'; Risk = 'Faible'; Recommended = $false; Restart = 'Aucun'
            Label = "Régler l'UAC au niveau maximum"
            Note  = 'Windows demandera aussi confirmation pour ses propres réglages.'
            Operations = @(
                @{ Type = 'Registry'; Path = 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\System'; Name = 'ConsentPromptBehaviorAdmin'; Value = 2 }
                @{ Type = 'Registry'; Path = 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\System'; Name = 'PromptOnSecureDesktop'; Value = 1 }
            )
        }
        @{
            Id = 'SMB1'; Category = 'Sécurité'; Risk = 'Faible'; Recommended = $true; Restart = 'Système'
            Label = 'Désactiver SMB 1.0'
            Note  = 'Les très vieux NAS, imprimantes ou scanners réseau peuvent en dépendre.'
            Operations = @(
                @{ Type = 'SmbServer1' }
                @{ Type = 'Feature'; Name = 'SMB1Protocol' }
            )
        }
        @{
            Id = 'LLMNR'; Category = 'Sécurité'; Risk = 'Faible'; Recommended = $true; Restart = 'Système'
            Label = 'Désactiver LLMNR'
            Note  = ''
            Operations = @( @{ Type = 'Registry'; Path = 'HKLM:\SOFTWARE\Policies\Microsoft\Windows NT\DNSClient'; Name = 'EnableMulticast'; Value = 0 } )
        }
        @{
            Id = 'NetBIOS'; Category = 'Sécurité'; Risk = 'Modéré'; Recommended = $false; Restart = 'Système'
            Label = 'Désactiver NetBIOS sur TCP/IP'
            Note  = 'Ne concerne que les interfaces réseau présentes ; à relancer après un ajout de carte ou de VPN.'
            Operations = @( @{ Type = 'NetBios' } )
        }
        @{
            Id = 'RemoteAssistance'; Category = 'Sécurité'; Risk = 'Faible'; Recommended = $true; Restart = 'Aucun'
            Label = "Désactiver l'assistance à distance"
            Note  = "N'affecte pas l'application « Assistance rapide »."
            Operations = @( @{ Type = 'Registry'; Path = 'HKLM:\SYSTEM\CurrentControlSet\Control\Remote Assistance'; Name = 'fAllowToGetHelp'; Value = 0 } )
        }
        @{
            Id = 'RemoteDesktop'; Category = 'Sécurité'; Risk = 'Modéré'; Recommended = $false; Restart = 'Aucun'
            Label = 'Désactiver le Bureau à distance'
            Note  = "Coupe tout accès RDP à ce PC. Refusé si le script tourne lui-même dans une session RDP."
            BlockInRemoteSession = $true
            Operations = @(
                @{ Type = 'Registry'; Path = 'HKLM:\SYSTEM\CurrentControlSet\Control\Terminal Server'; Name = 'fDenyTSConnections'; Value = 1 }
                # Identifiant de ressource : indépendant de la langue de Windows.
                @{ Type = 'FirewallGroup'; Name = '@FirewallAPI.dll,-28752' }
            )
        }
        @{
            Id = 'AdminShares'; Category = 'Sécurité'; Risk = 'Modéré'; Recommended = $false; Restart = 'Système'
            Label = 'Désactiver les partages administratifs (C$, ADMIN$)'
            Note  = "Casse les outils d'administration et de sauvegarde à distance qui s'appuient dessus."
            Operations = @( @{ Type = 'Registry'; Path = 'HKLM:\SYSTEM\CurrentControlSet\Services\LanmanServer\Parameters'; Name = 'AutoShareWks'; Value = 0 } )
        }
        @{
            Id = 'ControlledFolderAccess'; Category = 'Sécurité'; Risk = 'Modéré'; Recommended = $false; Restart = 'Aucun'
            Label = "Activer l'accès contrôlé aux dossiers (anti-ransomware)"
            Note  = 'Des jeux et logiciels légitimes seront bloqués en écriture dans Documents/Bureau tant que vous ne les autorisez pas. Nécessite Microsoft Defender.'
            Operations = @( @{ Type = 'DefenderCfa'; Value = 1 } )
        }
        @{
            Id = 'MemoryIntegrity'; Category = 'Sécurité'; Risk = 'Modéré'; Recommended = $false; Restart = 'Système'
            Label = "Activer l'intégrité de la mémoire (isolation du noyau)"
            Note  = "Vérifiez d'abord les pilotes incompatibles dans Sécurité Windows. Peut réduire légèrement les performances en jeu."
            Operations = @(
                @{ Type = 'Registry'; Path = 'HKLM:\SYSTEM\CurrentControlSet\Control\DeviceGuard'; Name = 'EnableVirtualizationBasedSecurity'; Value = 1 }
                @{ Type = 'Registry'; Path = 'HKLM:\SYSTEM\CurrentControlSet\Control\DeviceGuard\Scenarios\HypervisorEnforcedCodeIntegrity'; Name = 'Enabled'; Value = 1 }
            )
        }
        @{
            Id = 'Autoplay'; Category = 'Sécurité'; Risk = 'Faible'; Recommended = $true; Restart = 'Aucun'
            Label = 'Désactiver la lecture automatique des supports'
            Note  = ''
            Operations = @( @{ Type = 'Registry'; Path = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\AutoplayHandlers'; Name = 'DisableAutoplay'; Value = 1 } )
        }
        @{
            Id = 'SmartScreenOff'; Category = 'Sécurité'; Risk = 'Élevé'; Recommended = $false; Restart = 'Session'
            Label = 'DÉSACTIVER SmartScreen (déconseillé)'
            Note  = "Affaiblit la protection : les programmes téléchargés inconnus ou malveillants ne seront plus signalés."
            Operations = @( @{ Type = 'Registry'; Path = 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\System'; Name = 'EnableSmartScreen'; Value = 0 } )
        }

        # ----------------------------------------------------------------- Système
        @{
            Id = 'DeliveryOptimization'; Category = 'Système'; Risk = 'Faible'; Recommended = $true; Restart = 'Aucun'
            Label = 'Limiter le partage des mises à jour au réseau local'
            Note  = ''
            Operations = @( @{ Type = 'Registry'; Path = 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\DeliveryOptimization'; Name = 'DODownloadMode'; Value = 1 } )
        }
        @{
            Id = 'StorageSense'; Category = 'Système'; Risk = 'Modéré'; Recommended = $false; Restart = 'Aucun'
            Label = "Activer l'Assistant Stockage (nettoyage automatique)"
            Note  = 'Supprime automatiquement les fichiers temporaires et les anciens éléments de la Corbeille.'
            Operations = @( @{ Type = 'Registry'; Path = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\StorageSense\Parameters\StoragePolicy'; Name = '01'; Value = 1 } )
        }
        @{
            Id = 'Hibernation'; Category = 'Système'; Risk = 'Modéré'; Recommended = $false; Restart = 'Aucun'
            Label = "Désactiver l'hibernation"
            Note  = "Libère l'espace de hiberfil.sys, mais désactive aussi le démarrage rapide. À éviter sur un portable."
            Operations = @( @{ Type = 'Hibernation' } )
        }
        @{
            Id = 'SysMain'; Category = 'Système'; Risk = 'Modéré'; Recommended = $false; Restart = 'Système'
            Label = 'Désactiver SysMain (ex-Superfetch)'
            Note  = "Gain non démontré sur un PC récent ; peut ralentir le lancement des applications. À réserver au diagnostic d'un disque saturé."
            Operations = @( @{ Type = 'Service'; Name = 'SysMain' } )
        }
        @{
            Id = 'XboxServices'; Category = 'Système'; Risk = 'Modéré'; Recommended = $false; Restart = 'Aucun'
            Label = 'Désactiver les services Xbox'
            Note  = 'Casse le Game Pass, la connexion Xbox, les sauvegardes cloud et certains accessoires. Gain faible : ils ne démarrent qu''à la demande.'
            Operations = @(
                @{ Type = 'Service'; Name = 'XblAuthManager' }
                @{ Type = 'Service'; Name = 'XblGameSave' }
                @{ Type = 'Service'; Name = 'XboxGipSvc' }
                @{ Type = 'Service'; Name = 'XboxNetApiSvc' }
            )
        }
        @{
            Id = 'WAPPush'; Category = 'Système'; Risk = 'Modéré'; Recommended = $false; Restart = 'Aucun'
            Label = 'Désactiver le service WAP Push'
            Note  = "Utilisé par la gestion d'appareils (MDM/Intune). Ne pas désactiver sur un PC d'entreprise."
            Operations = @( @{ Type = 'Service'; Name = 'dmwappushservice' } )
        }
    )

    Apps = @(
        @{ Id = 'Clipchamp';       Package = 'Clipchamp.Clipchamp';                    Label = 'Clipchamp';                         Risk = 'Faible'; Note = '' }
        @{ Id = 'Copilot';         Package = 'Microsoft.Copilot';                      Label = 'Copilot';                           Risk = 'Faible'; Note = '' }
        @{ Id = 'Cortana';         Package = 'Microsoft.549981C3F5F10';                Label = 'Cortana (résidu)';                  Risk = 'Faible'; Note = '' }
        @{ Id = 'News';            Package = 'Microsoft.BingNews';                     Label = 'Actualités';                        Risk = 'Faible'; Note = '' }
        @{ Id = 'Weather';         Package = 'Microsoft.BingWeather';                  Label = 'Météo';                             Risk = 'Faible'; Note = '' }
        @{ Id = 'Tips';            Package = 'Microsoft.Getstarted';                   Label = 'Astuces';                           Risk = 'Faible'; Note = '' }
        @{ Id = 'OfficeHub';       Package = 'Microsoft.MicrosoftOfficeHub';           Label = 'Microsoft 365 (portail)';           Risk = 'Faible'; Note = "Ne désinstalle pas Word, Excel, etc." }
        @{ Id = 'Solitaire';       Package = 'Microsoft.MicrosoftSolitaireCollection'; Label = 'Solitaire Collection';              Risk = 'Faible'; Note = '' }
        @{ Id = 'MixedReality';    Package = 'Microsoft.MixedReality.Portal';          Label = 'Portail réalité mixte';             Risk = 'Faible'; Note = '' }
        @{ Id = 'People';          Package = 'Microsoft.People';                       Label = 'Contacts';                          Risk = 'Faible'; Note = '' }
        @{ Id = 'FeedbackHub';     Package = 'Microsoft.WindowsFeedbackHub';           Label = 'Hub de commentaires';               Risk = 'Faible'; Note = '' }
        @{ Id = 'Maps';            Package = 'Microsoft.WindowsMaps';                  Label = 'Cartes';                            Risk = 'Faible'; Note = '' }
        @{ Id = 'Wallet';          Package = 'Microsoft.Wallet';                       Label = 'Portefeuille';                      Risk = 'Faible'; Note = '' }
        @{ Id = 'MoviesTV';        Package = 'Microsoft.ZuneVideo';                    Label = 'Films et TV';                       Risk = 'Faible'; Note = '' }
        @{ Id = 'DevHome';         Package = 'Microsoft.Windows.DevHome';              Label = 'Dev Home';                          Risk = 'Faible'; Note = '' }
        @{ Id = 'Skype';           Package = 'Microsoft.SkypeApp';                     Label = 'Skype';                             Risk = 'Faible'; Note = '' }
        @{ Id = 'TeamsClassic';    Package = 'MicrosoftTeams';                         Label = 'Teams personnel (ancienne version)'; Risk = 'Faible'; Note = '' }
        @{ Id = 'XboxLegacy';      Package = 'Microsoft.XboxApp';                      Label = 'Compagnon Xbox (ancien)';           Risk = 'Faible'; Note = '' }
        @{ Id = 'XboxGameOverlay'; Package = 'Microsoft.XboxGameOverlay';              Label = 'Overlay de jeu Xbox (ancien)';      Risk = 'Faible'; Note = '' }
        @{ Id = 'Teams';           Package = 'MSTeams';                                Label = 'Microsoft Teams';                   Risk = 'Modéré'; Note = 'Même application pour les comptes personnels et professionnels.' }
        @{ Id = 'Outlook';         Package = 'Microsoft.OutlookForWindows';            Label = 'Nouvel Outlook';                    Risk = 'Modéré'; Note = 'Remplace les applications Courrier et Calendrier.' }
        @{ Id = 'PowerAutomate';   Package = 'Microsoft.PowerAutomateDesktop';         Label = 'Power Automate';                    Risk = 'Modéré'; Note = '' }
        @{ Id = 'ToDo';            Package = 'Microsoft.Todos';                        Label = 'Microsoft To Do';                   Risk = 'Modéré'; Note = '' }
        @{ Id = 'Clock';           Package = 'Microsoft.WindowsAlarms';                Label = 'Horloge';                           Risk = 'Modéré'; Note = 'Supprime alarmes et minuteurs.' }
        @{ Id = 'SoundRecorder';   Package = 'Microsoft.WindowsSoundRecorder';         Label = 'Enregistreur vocal';                Risk = 'Modéré'; Note = 'Sauvegardez vos enregistrements avant.' }
        @{ Id = 'PhoneLink';       Package = 'Microsoft.YourPhone';                    Label = 'Mobile connecté (Phone Link)';      Risk = 'Modéré'; Note = '' }
        @{ Id = 'MediaPlayer';     Package = 'Microsoft.ZuneMusic';                    Label = 'Lecteur multimédia';                Risk = 'Modéré'; Note = "C'est le lecteur audio/vidéo par défaut de Windows 11." }
        @{ Id = 'GetHelp';         Package = 'Microsoft.GetHelp';                      Label = 'Obtenir de l''aide';                Risk = 'Modéré'; Note = 'Héberge les utilitaires de résolution des problèmes de Windows 11.' }
        @{ Id = 'XboxApp';         Package = 'Microsoft.GamingApp';                    Label = 'Application Xbox';                  Risk = 'Modéré'; Note = 'Nécessaire au PC Game Pass.' }
        @{ Id = 'XboxGameBar';     Package = 'Microsoft.XboxGamingOverlay';            Label = 'Xbox Game Bar';                     Risk = 'Modéré'; Note = 'Win+G, captures vidéo. Certains jeux affichent ensuite une erreur « ms-gamingoverlay ».' }
        @{ Id = 'XboxTCUI';        Package = 'Microsoft.Xbox.TCUI';                    Label = 'Interface commune Xbox';            Risk = 'Modéré'; Note = 'Requise par le multijoueur de certains jeux.' }
        @{ Id = 'XboxSpeech';      Package = 'Microsoft.XboxSpeechToTextOverlay';      Label = 'Transcription vocale Xbox';         Risk = 'Modéré'; Note = "Fonction d'accessibilité en jeu." }
        @{ Id = 'XboxIdentity';    Package = 'Microsoft.XboxIdentityProvider';         Label = 'Connexion Xbox';                    Risk = 'Élevé';  Note = 'Empêche la connexion à Minecraft, au Game Pass et aux jeux Xbox Live.' }
    )
}
