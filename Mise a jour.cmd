<# :
@echo off
title Mise a jour - coop GTA
set "MAJ_FICHIER=%~f0"
powershell -NoProfile -ExecutionPolicy Bypass -Command "& ([scriptblock]::Create([IO.File]::ReadAllText($env:MAJ_FICHIER, [Text.Encoding]::UTF8)))"
echo.
pause
exit /b
#>
# Met a jour la version coop de Menyoo (dxgi.dll) dans le dossier du lanceur.
# Il ne touche a aucun autre fichier. Il garde toujours la version d'avant.

$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
try { [Console]::OutputEncoding = [Text.Encoding]::UTF8 } catch { }
try { [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12 } catch { }

$adresse = 'https://raw.githubusercontent.com/marbrerieprats/Menyoo-coop/main'
# Pour les essais seulement : une adresse sur ce PC.
if ($env:MAJ_ESSAI -match '^http://127\.0\.0\.1:\d+$') { $adresse = $env:MAJ_ESSAI }

function Dire($texte, $couleur = 'Gray') { Write-Host "  $texte" -ForegroundColor $couleur }
function Empreinte($fichier) { (Get-FileHash -LiteralPath $fichier -Algorithm SHA256).Hash.ToLower() }

function Trouver-Dossier {
    $ici = Split-Path -Parent $env:MAJ_FICHIER
    $essais = @($ici, (Split-Path -Parent $ici))
    $bureau = [Environment]::GetFolderPath('Desktop')
    if ($bureau) { $essais += (Join-Path $bureau 'vodk') }
    foreach ($d in $essais) {
        if ($d -and (Test-Path -LiteralPath (Join-Path $d 'menyooStuff') -PathType Container)) { return $d }
    }
    return $null
}

function Attendre-Fermeture {
    while ($true) {
        $ouverts = @(Get-Process -Name 'vodka', 'vodka-launcher', 'game_scarlett_master' -ErrorAction SilentlyContinue)
        if ($ouverts.Count -eq 0) { return }
        Dire 'Le jeu ou le lanceur est ouvert. Ferme-le.' 'Yellow'
        [void](Read-Host '  Puis appuie sur Entrée')
    }
}

function Remplacer($nouveau, $cible) {
    try { Move-Item -LiteralPath $nouveau -Destination $cible -Force }
    catch { throw "Windows refuse de remplacer dxgi.dll. Ferme le jeu et le lanceur, puis recommence." }
}

Write-Host ''
Write-Host '  MISE À JOUR - COOP GTA' -ForegroundColor Cyan
Write-Host ''

$temporaire = $null
try {
    $dossier = Trouver-Dossier
    if (-not $dossier) {
        throw "Je ne trouve pas le dossier du lanceur. Mets ce fichier dans le dossier vodk, à côté de menyooStuff."
    }
    Dire "Dossier : $dossier"
    $dll = Join-Path $dossier 'dxgi.dll'
    $avant = Join-Path $dossier 'dxgi-avant-maj.txt'

    # Le numéro à la fin évite de recevoir une vieille copie.
    try {
        $page = Invoke-WebRequest -UseBasicParsing -TimeoutSec 20 -Uri "$adresse/version.json?t=$([DateTime]::UtcNow.Ticks)"
        $texte = if ($page.Content -is [byte[]]) { [Text.Encoding]::UTF8.GetString($page.Content) } else { [Text.Encoding]::UTF8.GetString($page.RawContentStream.ToArray()) }
        $infos = $texte.TrimStart([char]0xFEFF) | ConvertFrom-Json
    } catch {
        throw "Impossible de lire la dernière version. Vérifie Internet, puis recommence."
    }
    if ($infos.sha256 -notmatch '^[0-9a-f]{64}$' -or $infos.fichier -notmatch '^versions/[A-Za-z0-9._-]+\.dll$') {
        throw "La page de mise à jour est abîmée. Rien n'a été changé."
    }

    $installee = 'aucune'
    $empreinte = ''
    if (Test-Path -LiteralPath $dll) {
        $empreinte = Empreinte $dll
        $connue = $infos.connues.PSObject.Properties[$empreinte]
        $installee = if ($connue) { $connue.Value } else { 'inconnue' }
    }
    Dire "Version sur ce PC : $installee"
    Dire "Dernière version  : $($infos.version)"
    Write-Host ''

    if ($empreinte -eq $infos.sha256) {
        Dire 'Tu as déjà la dernière version.' 'Green'
        if (Test-Path -LiteralPath $avant) {
            $choix = Read-Host "  Entrée pour finir, ou R pour remettre la version d'avant"
            if ("$choix".Trim() -eq 'R') {
                Attendre-Fermeture
                $temporaire = Join-Path $dossier 'dxgi-maj.tmp'
                Copy-Item -LiteralPath $avant -Destination $temporaire -Force
                Remplacer $temporaire $dll
                Dire "La version d'avant est remise. Fais pareil sur l'autre PC." 'Green'
            }
        }
        return
    }

    Attendre-Fermeture
    Dire 'Téléchargement...'
    $temporaire = Join-Path $dossier 'dxgi-maj.tmp'
    try {
        Invoke-WebRequest -UseBasicParsing -TimeoutSec 300 -Uri "$adresse/$($infos.fichier)" -OutFile $temporaire
    } catch {
        throw "Le téléchargement a échoué. Rien n'a été changé. Recommence dans quelques minutes."
    }
    if ((Empreinte $temporaire) -ne $infos.sha256) {
        throw "Le fichier reçu n'est pas le bon. Rien n'a été changé. Recommence dans quelques minutes."
    }
    if (Test-Path -LiteralPath $dll) { Copy-Item -LiteralPath $dll -Destination $avant -Force }
    Remplacer $temporaire $dll
    if ((Empreinte $dll) -ne $infos.sha256) { throw "L'installation ne s'est pas bien passée. Recommence." }

    Dire "C'est fait : version $($infos.version) installée." 'Green'
    foreach ($n in @($infos.nouveautes)) { if ($n) { Dire "- $n" } }
    Write-Host ''
    Dire "Fais pareil sur l'autre PC : il faut la même version sur les deux." 'Yellow'
} catch {
    Dire $_.Exception.Message 'Red'
} finally {
    if ($temporaire -and (Test-Path -LiteralPath $temporaire)) { Remove-Item -LiteralPath $temporaire -Force -ErrorAction SilentlyContinue }
}
