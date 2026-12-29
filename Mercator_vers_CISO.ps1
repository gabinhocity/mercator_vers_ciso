<#
.SYNOPSIS
    Copie les applications, les serveurs et les prestataires de Mercator dans CISO Assistant.
.DESCRIPTION
    Sens unique : Mercator est la source, rien n'y est modifié. Rien n'est supprimé dans CISO Assistant :
    une fiche disparue de Mercator est seulement signalée, car elle peut être liée à une analyse de risque.
    Codes de sortie : 0 = succès, 1 = arrêt, 2 = terminé avec des fiches en erreur.
.PARAMETER Configurer
    Demande les identifiants et les enregistre chiffrés pour cette machine. À lancer une fois, en administrateur.
.PARAMETER Simulation
    Affiche ce qui serait fait, sans rien écrire dans CISO Assistant.
#>
#Requires -Version 5.1
[CmdletBinding()]
param([switch]$Configurer, [switch]$Simulation)
Set-StrictMode -Version 2.0
$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
$FichierConfig = Join-Path $PSScriptRoot 'Mercator_vers_CISO.config.psd1'
$FichierSecret = Join-Path $PSScriptRoot 'identifiants.dat'
$FichierEtat   = Join-Path $PSScriptRoot 'etat.json'
$FichierLog    = Join-Path $PSScriptRoot 'Mercator_vers_CISO.log'
$Prefixe       = 'MERCATOR-'
Add-Type -AssemblyName System.Security

function Write-Log {
    param([string]$Message, [string]$Niveau = 'INFO')
    $Ligne = '[{0}] [{1}] {2}' -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'), $Niveau, $Message
    Write-Host $Ligne
    Add-Content -LiteralPath $FichierLog -Value $Ligne -Encoding UTF8
}

if ($Configurer) {
    # Dossier réservé à SYSTEM et aux administrateurs : le fichier chiffré est lisible par tout compte de la machine.
    & icacls.exe $PSScriptRoot /inheritance:r /grant:r '*S-1-5-18:(OI)(CI)F' '*S-1-5-32-544:(OI)(CI)F' /Q | Out-Null
    if ($LASTEXITCODE -ne 0) { throw 'Droits du dossier non modifiés : lancer PowerShell en administrateur.' }
    $Compte = Get-Credential -Message 'Compte Mercator en lecture seule'
    $Jeton  = Read-Host 'Jeton CISO Assistant (Personal Access Token)' -AsSecureString
    $Secret = @{ login = $Compte.UserName; password = $Compte.GetNetworkCredential().Password
                 jeton = (New-Object Net.NetworkCredential('', $Jeton)).Password } | ConvertTo-Json -Compress
    $Octets = [Security.Cryptography.ProtectedData]::Protect([Text.Encoding]::UTF8.GetBytes($Secret), $null, 'LocalMachine')
    [IO.File]::WriteAllText($FichierSecret, [Convert]::ToBase64String($Octets))
    Write-Host 'Identifiants enregistrés.'
    exit 0
}

function Invoke-Api {
    <# Appel JSON en UTF-8, avec reprise si le serveur limite les requêtes ou répond mal. #>
    param([string]$Methode, [string]$Url, [hashtable]$Entetes, $Corps)
    $Options = @{ Method = $Methode; Uri = $Url; Headers = $Entetes; UseBasicParsing = $true; TimeoutSec = 120 }
    if ($null -ne $Corps) {
        $Options.Body = [Text.Encoding]::UTF8.GetBytes((ConvertTo-Json -InputObject $Corps -Depth 10 -Compress))
        $Options.ContentType = 'application/json; charset=utf-8'
    }
    for ($Essai = 1; ; $Essai++) {
        try {
            $Reponse = Invoke-WebRequest @Options
            $Texte = [Text.Encoding]::UTF8.GetString($Reponse.RawContentStream.ToArray())
            return $(if ($Texte) { ConvertFrom-Json -InputObject $Texte } else { $null })
        } catch {
            $Code = 0; $Detail = ''
            try { $Code = [int]$_.Exception.Response.StatusCode } catch {}
            if ($null -ne $_.ErrorDetails) { $Detail = $_.ErrorDetails.Message }
            # Un POST n'est repris que sur 429, pour ne jamais créer deux fois la même fiche.
            $Reprise = ($Code -eq 429) -or ($Methode -ne 'POST' -and ($Code -eq 0 -or $Code -ge 500))
            if (-not $Reprise -or $Essai -ge 5) { throw "$Methode $Url : HTTP $Code $($_.Exception.Message) $Detail" }
            $Attente = 10 * $Essai
            try { $Attente = [Math]::Max($Attente, [int]$_.Exception.Response.Headers['Retry-After'] + 1) } catch {}
            Write-Log "HTTP $Code, reprise dans $Attente s" 'WARNING'
            Start-Sleep -Seconds $Attente
        }
    }
}
function Get-Mercator {
    param([string]$Ressource)
    $R = Invoke-Api 'GET' "$MercatorApi/$Ressource" $EnteteMercator
    if ($null -ne $R -and $R -isnot [array] -and $null -ne $R.PSObject.Properties['data']) { $R = $R.data }
    $R | Where-Object { $null -ne $_ }
}
function Get-Ciso {
    param([string]$Ressource)
    $Debut = 0
    do {
        $Page = Invoke-Api 'GET' "$CisoApi/$Ressource/?limit=100&offset=$Debut" $EnteteCiso
        $Page.results
        $Debut += 100
    } while ($Debut -lt $Page.count)
}
function Get-Texte {
    <# Les champs mis en forme de Mercator contiennent du HTML. #>
    param($Valeur)
    $T = [regex]::Replace([string]$Valeur, '(?i)<br\s*/?>|</(p|div|li)>', "`n")
    $T = [Net.WebUtility]::HtmlDecode([regex]::Replace($T, '<[^>]+>', ''))
    # Lignes techniques ajoutées par mercator-glpi, par exemple "uuid" : "..."
    (@($T -split '\r?\n' | Where-Object { $_ -notmatch '^\s*"[^"]+" : ' }) -join "`n").Trim()
}
function Get-Valeur { param($Fiche, [string]$Nom) if ($null -ne $Fiche.PSObject.Properties[$Nom]) { $Fiche.$Nom } }

try {
    # Configuration et connexion
    $Config = Import-PowerShellDataFile -LiteralPath $FichierConfig
    $MercatorApi = $Config.MercatorApi.TrimEnd('/'); $CisoApi = $Config.CisoApi.TrimEnd('/')
    if ("$MercatorApi$CisoApi$($Config.Domaine)" -match 'A_COMPLETER') { throw 'Compléter Mercator_vers_CISO.config.psd1.' }
    if (-not (Test-Path -LiteralPath $FichierSecret)) { throw 'Identifiants absents : lancer le script avec -Configurer.' }
    Write-Log ('=== Début{0} ===' -f $(if ($Simulation) { ' (simulation)' }))
    if ([int][Net.ServicePointManager]::SecurityProtocol -ne 0) { [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12 }
    $Secret = [Text.Encoding]::UTF8.GetString([Security.Cryptography.ProtectedData]::Unprotect([Convert]::FromBase64String([IO.File]::ReadAllText($FichierSecret)), $null, 'LocalMachine')) | ConvertFrom-Json
    $Acces = Invoke-Api 'POST' "$MercatorApi/login" @{ Accept = 'application/json' } @{ login = $Secret.login; password = $Secret.password }
    $EnteteMercator = @{ Accept = 'application/json'; Authorization = "Bearer $($Acces.access_token)" }
    $EnteteCiso     = @{ Accept = 'application/json'; Authorization = "Token $($Secret.jeton)" }
    $Secret = $null; $Acces = $null

    $Domaines = @(Get-Ciso 'folders' | Where-Object { $_.name -eq $Config.Domaine })
    if ($Domaines.Count -ne 1) { throw "Domaine CISO Assistant '$($Config.Domaine)' : $($Domaines.Count) trouvé(s), il en faut un seul." }
    $Domaine = $Domaines[0].id

    # L'API attend un rang (0 à 4) et non le chiffre affiché : 3 s'écrit 2 sur l'échelle 1-4, et 3 sur l'échelle 0-4.
    $Echelle = '1-4'
    if ($Config.EnvoyerBesoins) {
        try { $Echelle = [string](Invoke-Api 'GET' "$CisoApi/settings/general/object/" $EnteteCiso).security_objective_scale }
        catch { Write-Log "Échelle des besoins de sécurité illisible, 1-4 utilisée : $($_.Exception.Message)" 'WARNING' }
    }
    $Decalage = [int]($Echelle -like '1-*')

    # Lecture de Mercator. Les liens ne sont donnés que fiche par fiche.
    $Fiches = New-Object Collections.Generic.List[object]
    $Applis = @(Get-Mercator 'applications'); $Hotes = @(Get-Mercator 'physical-servers'); $VMs = @(Get-Mercator 'logical-servers')
    $AppsParVM = @{}; $VMsParHote = @{}
    foreach ($V in $VMs) {
        $Detail = Get-Mercator "logical-servers/$($V.id)"
        $AppsParVM["$($V.id)"] = @($Detail.applications | ForEach-Object { "${Prefixe}APP-$_" })
        foreach ($H in @($Detail.physical_servers)) { $VMsParHote["$H"] = @($VMsParHote["$H"]) + "${Prefixe}VM-$($V.id)" | Where-Object { $_ } }
    }
    foreach ($A in $Applis) {
        $Corps = @{ name = $A.name; description = Get-Texte (Get-Valeur $A 'description'); type = 'PR' }
        if ($Config.EnvoyerBesoins) {
            $Besoins = @{}
            foreach ($P in @(('confidentiality', 'c'), ('integrity', 'i'), ('availability', 'a'), ('proof', 't'))) {
                $N = Get-Valeur $A "security_need_$($P[1])"
                if ($null -ne $N -and [int]$N -ge 0) { $Besoins[$P[0]] = @{ value = [Math]::Max(0, [int]$N - $Decalage); is_enabled = $true } }
            }
            $Reprise = @{}
            foreach ($P in 'rto', 'rpo') { $N = Get-Valeur $A $P; if ($null -ne $N -and [int]$N -gt 0) { $Reprise[$P] = @{ value = [int]$N * 60 } } }
            if ($Besoins.Count) { $Corps.security_objectives = @{ objectives = $Besoins } }
            if ($Reprise.Count) { $Corps.disaster_recovery_objectives = @{ objectives = $Reprise } }
        }
        $Fiches.Add([pscustomobject]@{ Type = 'assets'; Ref = "${Prefixe}APP-$($A.id)"; Corps = $Corps; Parents = @() })
    }
    foreach ($Lot in @(@{ L = $VMs; C = 'VM'; P = $AppsParVM }, @{ L = $Hotes; C = 'PHY'; P = $VMsParHote })) {
        foreach ($S in $Lot.L) {
            $Lignes = @((Get-Texte (Get-Valeur $S 'description')); (Get-Valeur $S 'operating_system'); (Get-Valeur $S 'address_ip')) | Where-Object { $_ }
            $Fiches.Add([pscustomobject]@{ Type = 'assets'; Ref = "$Prefixe$($Lot.C)-$($S.id)"; Corps = @{ name = $S.name; description = $Lignes -join "`n"; type = 'SP' }; Parents = @($Lot.P["$($S.id)"] | Where-Object { $_ } | Sort-Object) })
        }
    }
    foreach ($E in @(Get-Mercator 'entities' | Where-Object { $Config.TypesPrestataires -contains (Get-Valeur $_ 'type') })) {
        $Lignes = @((Get-Texte (Get-Valeur $E 'description')); (Get-Texte (Get-Valeur $E 'contact_point')); (Get-Texte (Get-Valeur $E 'security_level'))) | Where-Object { $_ }
        $Fiches.Add([pscustomobject]@{ Type = 'entities'; Ref = "${Prefixe}ENT-$($E.id)"; Corps = @{ name = $E.name; description = $Lignes -join "`n" }; Parents = @() })
    }
    Write-Log "Mercator : $($Applis.Count) applications, $($VMs.Count) serveurs logiques, $($Hotes.Count) serveurs physiques, $(@($Fiches | Where-Object { $_.Type -eq 'entities' }).Count) prestataires"

    # État du dernier passage : seules les fiches modifiées dans Mercator sont renvoyées.
    $Etat = @{}
    if (Test-Path -LiteralPath $FichierEtat) { (ConvertFrom-Json ([IO.File]::ReadAllText($FichierEtat))).PSObject.Properties | ForEach-Object { $Etat[$_.Name] = $_.Value } }
    $Sha = [Security.Cryptography.SHA256]::Create()
    $Ids = @{}; $Bilan = @{ cree = 0; modifie = 0; identique = 0; signale = 0; erreur = 0 }

    foreach ($Type in 'assets', 'entities') {
        $Existants = @(Get-Ciso $Type | Where-Object { $null -ne $_.folder -and $_.folder.id -eq $Domaine })
        $ParRef = @{}; $Geres = @{}
        foreach ($X in $Existants) { if ($X.ref_id) { $ParRef[$X.ref_id] = $X; $Ids[$X.ref_id] = $X.id; if ($X.ref_id -like "$Prefixe*") { $Geres[$X.id] = $true } } }
        foreach ($F in @($Fiches | Where-Object { $_.Type -eq $Type })) {
            try {
                $Corps = $F.Corps; $Corps.ref_id = $F.Ref; $Corps.folder = $Domaine
                # Une description vide dans Mercator n'efface pas celle de CISO Assistant.
                if (-not $Corps.description) { $Corps.Remove('description') }
                $Cible = $ParRef[$F.Ref]
                if ($null -eq $Cible) {
                    # Même nom, saisi à la main : la fiche est reprise au lieu d'être créée en double.
                    $Homonyme = @($Existants | Where-Object { $_.name -eq $Corps.name })
                    if ($Homonyme.Count -eq 1 -and -not $Homonyme[0].ref_id) { $Cible = $Homonyme[0] }
                    elseif ($Homonyme.Count) { Write-Log "$($Corps.name) existe déjà avec une autre référence : à traiter à la main" 'WARNING'; $Bilan.signale++; continue }
                }
                if ($Type -eq 'assets') {
                    $Parents = @($F.Parents | Where-Object { $Ids.ContainsKey($_) } | ForEach-Object { $Ids[$_] })
                    # Les liens ajoutés à la main dans CISO Assistant sont gardés.
                    if ($null -ne $Cible) { $Parents += @($Cible.parent_assets | Where-Object { $null -ne $_ -and -not $Geres.ContainsKey($_.id) } | ForEach-Object { $_.id }) }
                    $Corps.parent_assets = @($Parents | Select-Object -Unique)
                }
                $Empreinte = [BitConverter]::ToString($Sha.ComputeHash([Text.Encoding]::UTF8.GetBytes((($Corps.Keys | Sort-Object | ForEach-Object { "$_=" + (ConvertTo-Json -InputObject $Corps[$_] -Depth 10 -Compress) }) -join '|')))).Replace('-', '')
                if ($null -eq $Cible) {
                    Write-Log "Créer    $($F.Ref)  $($Corps.name)"
                    if ($Simulation) { $Ids[$F.Ref] = $F.Ref } else { $Ids[$F.Ref] = (Invoke-Api 'POST' "$CisoApi/$Type/" $EnteteCiso $Corps).id; $Etat[$F.Ref] = $Empreinte }
                    $Bilan.cree++
                } elseif ($Etat[$F.Ref] -ne $Empreinte) {
                    Write-Log "$(if ($Cible.ref_id) { 'Modifier' } else { 'Reprendre' }) $($F.Ref)  $($Corps.name)"
                    if (-not $Simulation) { $null = Invoke-Api 'PATCH' "$CisoApi/$Type/$($Cible.id)/" $EnteteCiso $Corps; $Etat[$F.Ref] = $Empreinte }
                    $Ids[$F.Ref] = $Cible.id; $Bilan.modifie++
                } else { $Bilan.identique++ }
            } catch { Write-Log "$($F.Ref) $($F.Corps.name) : $($_.Exception.Message)" 'ERROR'; $Bilan.erreur++ }
        }
        $Refs = @($Fiches | ForEach-Object { $_.Ref })
        foreach ($X in $Existants) { if ($X.ref_id -like "$Prefixe*" -and $Refs -notcontains $X.ref_id) { Write-Log "$($X.name) ($($X.ref_id)) n'est plus dans Mercator : à vérifier, rien n'est supprimé" 'WARNING'; $Bilan.signale++ } }
    }
    if (-not $Simulation) { [IO.File]::WriteAllText($FichierEtat, (ConvertTo-Json $Etat)) }
    Write-Log ('=== Fin : {0} créée(s), {1} modifiée(s), {2} identique(s), {3} à vérifier, {4} erreur(s) ===' -f $Bilan.cree, $Bilan.modifie, $Bilan.identique, $Bilan.signale, $Bilan.erreur)
    exit $(if ($Bilan.erreur) { 2 } else { 0 })
} catch { Write-Log "Arrêt, ligne $($_.InvocationInfo.ScriptLineNumber) : $($_.Exception.Message)" 'ERROR'; exit 1 }
