<# :
@echo off
title Installer Menyoo by Atlas
set "MAJ_FICHIER=%~f0"
powershell -NoProfile -ExecutionPolicy Bypass -Command "& ([scriptblock]::Create([IO.File]::ReadAllText($env:MAJ_FICHIER, [Text.Encoding]::UTF8)))"
echo.
pause
exit /b
#>
# Installe Menyoo by Atlas dans le dossier du lanceur : le mod, les textes français,
# les listes et l'outil de mise à jour. Il n'installe ni le jeu ni le lanceur.
# Des réglages déjà présents ne sont jamais remplacés.
$installer = $true

$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
try { [Console]::OutputEncoding = [Text.Encoding]::UTF8 } catch { }
try { [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12 } catch { }

$adresse = 'https://raw.githubusercontent.com/marbrerieprats/Menyoo-coop/main'
# Pour les essais seulement : une adresse sur ce PC.
if ($env:MAJ_ESSAI -match '^http://127\.0\.0\.1:\d+$') { $adresse = $env:MAJ_ESSAI }

function Dire($texte, $couleur = 'Gray') { Write-Host "  $texte" -ForegroundColor $couleur }
function Empreinte($fichier) { (Get-FileHash -LiteralPath $fichier -Algorithm SHA256).Hash.ToLower() }

# Un appel Internet qui rend du texte UTF-8, sans vieille copie.
function Lire-Page($chemin) {
    $page = Invoke-WebRequest -UseBasicParsing -TimeoutSec 20 -Uri "$adresse/$($chemin)?t=$([DateTime]::UtcNow.Ticks)"
    $octets = if ($page.Content -is [byte[]]) { $page.Content } else { $page.RawContentStream.ToArray() }
    [Text.Encoding]::UTF8.GetString($octets).TrimStart([char]0xFEFF)
}

# Télécharge un fichier et vérifie qu'il est exactement le bon.
function Recevoir($chemin, $sha, $vers) {
    try {
        $uri = if ($chemin -match '^https?://') { $chemin } else { "$adresse/$($chemin -replace ' ', '%20')" }
        Invoke-WebRequest -UseBasicParsing -TimeoutSec 1200 -Uri $uri -OutFile $vers
    } catch {
        throw "Le téléchargement a échoué. Rien n'a été changé. Recommence dans quelques minutes."
    }
    if ((Empreinte $vers) -ne $sha) {
        throw "Le fichier reçu n'est pas le bon. Rien n'a été changé. Recommence dans quelques minutes."
    }
}

$lanceurs = 'vodka.exe', 'vodka-continued.exe', 'larp-launcher.exe', 'larp.exe'
function Est-Lanceur($d) {
    if (-not $d) { return $false }
    foreach ($l in $lanceurs) { if ([IO.File]::Exists([IO.Path]::Combine($d, $l))) { return $true } }
    return $false
}

# Installation : le dossier où se trouve le lanceur du jeu.
function Choisir-Dossier {
    $ici = Split-Path -Parent $env:MAJ_FICHIER
    $essais = @($ici, (Split-Path -Parent $ici))
    foreach ($base in @([Environment]::GetFolderPath('Desktop'), $env:LOCALAPPDATA, 'C:\Games', 'C:\')) {
        if (-not $base) { continue }
        foreach ($n in 'vodk', 'VODKA', 'vodka-continued', 'larp-more-better', 'LMB') { $essais += [IO.Path]::Combine($base, $n) }
    }
    foreach ($d in $essais) {
        if (Est-Lanceur $d) {
            Dire "Lanceur trouvé : $d" 'Green'
            $r = Read-Host "  Entrée pour installer ici, ou N pour choisir un autre dossier"
            if ("$r".Trim() -ne 'N') { return $d }
            break
        }
    }
    while ($true) {
        Dire "Choisis le dossier où se trouve le lanceur (vodka.exe ou larp-launcher.exe)." 'Yellow'
        $choix = $null
        try {
            Add-Type -AssemblyName System.Windows.Forms
            $f = New-Object System.Windows.Forms.FolderBrowserDialog
            $f.Description = "Dossier où se trouve vodka.exe ou larp-launcher.exe"
            if ($f.ShowDialog() -eq 'OK') { $choix = $f.SelectedPath }
        } catch {
            $choix = "$(Read-Host '  Colle le chemin du dossier')".Trim().Trim('"')
        }
        if (-not $choix) { throw "Installation arrêtée. Rien n'a été changé." }
        if (Est-Lanceur $choix) { return $choix }
        Dire "Pas de lanceur dans ce dossier : $choix" 'Red'
    }
}

# Les fichiers de Menyoo : textes, listes, réglages de départ.
function Installer-Fichiers($dossier, $infos) {
    $stuff = Join-Path $dossier 'menyooStuff'
    $neuf = -not (Test-Path -LiteralPath $stuff)
    $zip = Join-Path $dossier 'menyoo-pack.tmp'
    $tri = Join-Path $dossier 'menyoo-pack-tmp'
    try {
        Recevoir $infos.pack.fichier $infos.pack.sha256 $zip
        if (Test-Path -LiteralPath $tri) { Remove-Item -LiteralPath $tri -Recurse -Force }
        Add-Type -AssemblyName System.IO.Compression.FileSystem
        [IO.Compression.ZipFile]::ExtractToDirectory($zip, $tri)
        foreach ($f in Get-ChildItem -LiteralPath $tri -Recurse -File) {
            $cible = Join-Path $dossier $f.FullName.Substring($tri.Length).TrimStart('\', '/')
            [void](New-Item -ItemType Directory -Force -Path (Split-Path -Parent $cible))
            Copy-Item -LiteralPath $f.FullName -Destination $cible -Force
        }
        $outil = Join-Path $dossier 'menyoo-outil.tmp'
        Recevoir $infos.outil.fichier $infos.outil.sha256 $outil
        Move-Item -LiteralPath $outil -Destination (Join-Path $dossier 'Mise a jour.cmd') -Force
    } finally {
        Remove-Item -LiteralPath $zip -Force -ErrorAction SilentlyContinue
        Remove-Item -LiteralPath $tri -Recurse -Force -ErrorAction SilentlyContinue
    }
    # Des réglages existants ne sont jamais remplacés.
    $ini = Join-Path $stuff 'menyooConfig.ini'
    if (-not (Test-Path -LiteralPath $ini)) {
        $nom = "$(Read-Host '  Ton nom dans le jeu (Entrée = Joueur)')" -replace '[^\p{L}\p{N} _-]', ''
        $nom = $nom.Trim()
        if ($nom.Length -gt 16) { $nom = $nom.Substring(0, 16).Trim() }
        if (-not $nom) { $nom = 'Joueur' }
        $texte = "[ui]`r`nlanguage = fr-FR`r`n`r`n[coop]`r`nplayer_name = $nom`r`nsave_sync = true`r`n"
        [IO.File]::WriteAllText($ini, $texte, (New-Object Text.UTF8Encoding $false))
    }
    return $neuf
}

# Les photos des véhicules et des armes. Elles viennent directement de chez l'auteur de Menyoo.
function Installer-Photos($dossier, $infos) {
    $im = $infos.images
    if (-not $im) { return }
    $stuff = Join-Path $dossier 'menyooStuff'
    $refus = Join-Path $stuff 'sans-photos.txt'
    if ((Test-Path -LiteralPath (Join-Path $stuff $im.temoin)) -or (Test-Path -LiteralPath $refus)) { return }
    $source = "$($im.url)"
    $permis = $source.StartsWith('https://github.com/joeplenty/menyoo-dx12/releases/download/') -or ($env:MAJ_ESSAI -and $source.StartsWith($adresse))
    if (-not $permis -or "$($im.sha256)" -notmatch '^[0-9a-f]{64}$') { return }
    Write-Host ''
    $r = Read-Host "  Ajouter les photos des véhicules et des armes ($($im.taille)) ? Entrée = oui, N = non"
    if ("$r".Trim() -eq 'N') {
        [IO.File]::WriteAllText($refus, "Supprime ce fichier pour que l'outil propose de nouveau les photos.`r`n")
        return
    }
    $zip = Join-Path $dossier 'menyoo-photos.tmp'
    try {
        Dire 'Téléchargement des photos. Ça peut prendre quelques minutes...'
        Recevoir $source $im.sha256 $zip
        Add-Type -AssemblyName System.IO.Compression.FileSystem
        $archive = [IO.Compression.ZipFile]::OpenRead($zip)
        try {
            $n = 0
            # La liste en dernier : sans elle, l'outil sait qu'il faut recommencer.
            foreach ($e in @($archive.Entries | Sort-Object { $_.FullName -like '*index.txt' })) {
                if ($e.FullName -notmatch '^menyooStuff/Cards/([A-Za-z]+/)?[A-Za-z0-9_.-]+\.(png|txt|json)$' -or $e.FullName -match '\.\.') { continue }
                $cible = Join-Path $dossier $e.FullName
                [void](New-Item -ItemType Directory -Force -Path (Split-Path -Parent $cible))
                [IO.Compression.ZipFileExtensions]::ExtractToFile($e, $cible, $true)
                if ($e.FullName -like '*.png') { $n++ }
            }
        } finally { $archive.Dispose() }
        Dire "C'est fait : $n photos ajoutées." 'Green'
    } catch {
        Dire "Les photos n'ont pas pu être ajoutées. Le mod marche quand même. Relance cet outil plus tard." 'Yellow'
    } finally {
        Remove-Item -LiteralPath $zip -Force -ErrorAction SilentlyContinue
    }
}

# L'outil se met à jour lui-même, à la fin.
function Renouveler-Outil($infos) {
    if ($installer -or "$($infos.outil.sha256)" -notmatch '^[0-9a-f]{64}$') { return }
    if ((Split-Path -Leaf $env:MAJ_FICHIER) -ne 'Mise a jour.cmd' -or (Empreinte $env:MAJ_FICHIER) -eq $infos.outil.sha256) { return }
    $neuf = "$env:MAJ_FICHIER.tmp"
    try {
        Recevoir $infos.outil.fichier $infos.outil.sha256 $neuf
        Move-Item -LiteralPath $neuf -Destination $env:MAJ_FICHIER -Force
    } catch { Remove-Item -LiteralPath $neuf -Force -ErrorAction SilentlyContinue }
}

function Trouver-Dossier {
    if ($installer) { return Choisir-Dossier }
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
        $ouverts = @(Get-Process -Name 'vodka', 'vodka-launcher', 'vodka-continued', 'vodka-native', 'larp', 'larp-launcher', 'game_scarlett_master' -ErrorAction SilentlyContinue)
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
Write-Host '  INSTALLER MENYOO BY ATLAS' -ForegroundColor Magenta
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

    try { $infos = Lire-Page 'version.json' | ConvertFrom-Json }
    catch { throw "Impossible de lire la dernière version. Vérifie Internet, puis recommence." }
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

    if ($installer) {
        if ("$($infos.pack.sha256)$($infos.outil.sha256)" -notmatch '^[0-9a-f]{128}$') { throw "La page d'installation est abîmée. Rien n'a été changé." }
        Attendre-Fermeture
        Dire 'Fichiers de Menyoo...'
        [void](Installer-Fichiers $dossier $infos)
    }

    if ($empreinte -eq $infos.sha256 -and $installer) {
        Dire "C'est fait : version $($infos.version) déjà en place." 'Green'
        Installer-Photos $dossier $infos
        return
    }
    if ($empreinte -eq $infos.sha256) {
        Installer-Photos $dossier $infos
        Renouveler-Outil $infos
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
    Recevoir $infos.fichier $infos.sha256 $temporaire
    if (Test-Path -LiteralPath $dll) { Copy-Item -LiteralPath $dll -Destination $avant -Force }
    Remplacer $temporaire $dll
    if ((Empreinte $dll) -ne $infos.sha256) { throw "L'installation ne s'est pas bien passée. Recommence." }

    Dire "C'est fait : version $($infos.version) installée." 'Green'
    foreach ($n in @($infos.nouveautes)) { if ($n) { Dire "- $n" } }
    Installer-Photos $dossier $infos
    Renouveler-Outil $infos
    Write-Host ''
    if ($installer) {
        Dire "Lance le jeu, puis appuie sur F7 pour ouvrir le menu." 'Yellow'
        Dire "Pour les prochaines versions : double-clique sur « Mise a jour.cmd », dans ce dossier." 'Yellow'
    } else {
        Dire "Fais pareil sur l'autre PC : il faut la même version partout." 'Yellow'
    }
} catch {
    Dire $_.Exception.Message 'Red'
} finally {
    if ($temporaire -and (Test-Path -LiteralPath $temporaire)) { Remove-Item -LiteralPath $temporaire -Force -ErrorAction SilentlyContinue }
}
