# Thief Movement installer for Thief: The Dark Project Remastered (Windows).
# Normally run through INSTALL.bat / UNINSTALL.bat:
#   powershell -NoProfile -ExecutionPolicy Bypass -File install.ps1 install   [GAME_DIR]
#   powershell -NoProfile -ExecutionPolicy Bypass -File install.ps1 uninstall [GAME_DIR]
# Install: mods\movement.kpf -> <game>\mods + kpf:/mods/movement on the mod_path line of cam_mod.ini;
#          game\winmm.dll and game\ThiefMovement.ini -> <game> (the ini is always overwritten; a
#          winmm.dll that isn't ours is never replaced). Uninstall undoes it. Same logic as install.py (Linux).
# Env: CAM_MOD_INI=path overrides where cam_mod.ini is looked for.
param([string]$Mode = 'install', [string]$GameDir = '')

$ErrorActionPreference = 'Stop'
$Mod      = 'movement'
$Name     = 'Thief Movement'
$GameName = 'Thief The Dark Project Remastered'
$Entry    = "kpf:/mods/$Mod"
$Top      = Split-Path -Parent $PSScriptRoot
$Kpf      = Join-Path $Top "mods\$Mod.kpf"
$SrcDll   = Join-Path $Top 'game\winmm.dll'
$SrcIni   = Join-Path $Top 'game\ThiefMovement.ini'
$Utf8     = New-Object System.Text.UTF8Encoding($false)

function Fail([string]$msg) { Write-Host "ERROR: $msg" -ForegroundColor Red; exit 1 }

function Test-Game([string]$d) { return $d -and (Test-Path -LiteralPath (Join-Path $d 'base.kpf')) }

function Get-SteamLibraries {
    $roots = @()
    foreach ($k in 'HKCU:\Software\Valve\Steam', 'HKLM:\SOFTWARE\WOW6432Node\Valve\Steam', 'HKLM:\SOFTWARE\Valve\Steam') {
        try {
            $p = Get-ItemProperty -Path $k -ErrorAction Stop
            if ($p.SteamPath)   { $roots += ($p.SteamPath -replace '/', '\') }
            if ($p.InstallPath) { $roots += $p.InstallPath }
        } catch {}
    }
    $roots += 'C:\Program Files (x86)\Steam', 'C:\Program Files\Steam'
    $all = @()
    foreach ($r in ($roots | Select-Object -Unique)) {
        $vdf = Join-Path $r 'steamapps\libraryfolders.vdf'
        if (Test-Path -LiteralPath $vdf) {
            $all += $r
            foreach ($m in [regex]::Matches((Get-Content -LiteralPath $vdf -Raw), '"path"\s+"([^"]+)"')) {
                $all += ($m.Groups[1].Value -replace '\\\\', '\')
            }
        }
    }
    return $all | Select-Object -Unique
}

function Find-Game([string]$arg) {
    if ($arg) {
        if (Test-Game $arg) { return (Resolve-Path -LiteralPath $arg).Path }
        Fail "no base.kpf in `"$arg`": that is not the game folder."
    }
    foreach ($lib in Get-SteamLibraries) {
        $g = Join-Path $lib "steamapps\common\$GameName"
        if (Test-Game $g) { return $g }
    }
    Fail ("game not found. Drag the game folder onto INSTALL.bat, or run:`n" +
          "  INSTALL.bat `"D:\SteamLibrary\steamapps\common\$GameName`"")
}

function Find-Ini {
    if ($env:CAM_MOD_INI) { return $env:CAM_MOD_INI }   # override (used for testing)
    # Saved Games is a Windows known folder; it can be moved, so ask the registry first.
    $saved = $null
    try {
        $v = (Get-ItemProperty -Path 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\User Shell Folders' -ErrorAction Stop).'{4C5C32FF-BB9D-43b0-B5B4-2D72E54EAAA4}'
        if ($v) { $saved = [Environment]::ExpandEnvironmentVariables($v) }
    } catch {}
    if (-not $saved) { $saved = Join-Path $env:USERPROFILE 'Saved Games' }
    return Join-Path $saved 'Nightdive Studios\Thief Remastered\cam_mod.ini'
}

# Is this winmm.dll ours? (our DLL contains the text "Thief Movement")
function Test-Ours([string]$path) {
    $bytes = [IO.File]::ReadAllBytes($path)
    return ([Text.Encoding]::ASCII.GetString($bytes)).Contains('Thief Movement')
}

# Add (or remove) our entry on the mod_path line. Returns $false if there is no such line.
function Edit-ModPath([string]$ini, [bool]$add) {
    $text = [IO.File]::ReadAllText($ini, $Utf8)
    $rx = [regex]'(?m)^([ \t]*mod_path[ \t]+)([^\r\n]*?)([ \t]*)(?=\r?$)'
    $m = $rx.Match($text)
    if (-not $m.Success) { return $false }
    $parts = @($m.Groups[2].Value.Split('+') | Where-Object { $_ -and ($_.Trim() -ine $Entry) })
    if ($add) { $parts = $parts + @($Entry) }
    if ($parts.Count -gt 0) {
        $line = $m.Groups[1].Value + ($parts -join '+') + $m.Groups[3].Value
    } else {
        $line = ';' + $m.Value    # nothing left on it: comment it out rather than leave it empty
    }
    $new = $text.Substring(0, $m.Index) + $line + $text.Substring($m.Index + $m.Length)
    if ($new -cne $text) {
        $bak = "$ini.bak-$Mod"
        if (-not (Test-Path -LiteralPath $bak)) { Copy-Item -LiteralPath $ini -Destination $bak }
        [IO.File]::WriteAllText($ini, $new, $Utf8)
    }
    Write-Host ("mod_path is now: " + $line.Trim())
    return $true
}

if ($Mode -ne 'install' -and $Mode -ne 'uninstall') { Fail 'usage: install.ps1 install|uninstall [GAME_DIR]' }
$game = Find-Game $GameDir
Write-Host "${Name}: game folder $game"
if (Get-Process -Name 'Thief1Remastered' -ErrorAction SilentlyContinue) {
    Fail 'the game is running. Quit it first, then run this again.'
}
$ini  = Find-Ini
$mods = Join-Path $game 'mods'
$dll  = Join-Path $game 'winmm.dll'
$gini = Join-Path $game 'ThiefMovement.ini'

if ($Mode -eq 'install') {
    foreach ($f in $Kpf, $SrcDll, $SrcIni) {
        if (-not (Test-Path -LiteralPath $f)) { Fail "$f is missing next to this installer (unpack the whole zip)." }
    }
    if ((Test-Path -LiteralPath $dll) -and -not (Test-Ours $dll)) {
        Fail "$dll already exists and is not Thief Movement's (another mod?). Not replacing it."
    }
    if (-not (Test-Path -LiteralPath $ini)) {
        Fail "cam_mod.ini not found (looked for $ini).`nStart the game once, quit it, and run this again."
    }
    if (-not (Test-Path -LiteralPath $mods)) { New-Item -ItemType Directory -Path $mods | Out-Null }
    Copy-Item -LiteralPath $Kpf -Destination (Join-Path $mods "$Mod.kpf") -Force
    Write-Host "copied $Mod.kpf to $mods"
    Copy-Item -LiteralPath $SrcDll -Destination $dll -Force
    Copy-Item -LiteralPath $SrcIni -Destination $gini -Force
    Write-Host "copied winmm.dll and ThiefMovement.ini to $game"
    if (-not (Edit-ModPath $ini $true)) {
        Fail "no mod_path line in $ini.`nStart the game once, open Extras > Mods, quit, and run this again."
    }
    Write-Host "Done. $Name is installed." -ForegroundColor Green
} else {
    if (Test-Path -LiteralPath $ini) { [void](Edit-ModPath $ini $false) }
    foreach ($f in (Join-Path $mods "$Mod.kpf"), $gini) {
        if (Test-Path -LiteralPath $f) { Remove-Item -LiteralPath $f; Write-Host "removed $f" }
    }
    if (Test-Path -LiteralPath $dll) {
        if (Test-Ours $dll) { Remove-Item -LiteralPath $dll; Write-Host "removed $dll" }
        else { Write-Host "left $dll alone: it is not Thief Movement's" }
    }
    Write-Host "Done. $Name is uninstalled." -ForegroundColor Green
}
