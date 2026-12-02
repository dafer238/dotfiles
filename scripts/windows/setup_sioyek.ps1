# Installs the sioyek config from configs\sioyek on Windows. Called by setup.bat.
#
#  - sioyek-inverse-search.ps1 -> %USERPROFILE%\.local\bin
#  - keys_user.config, prefs_user.config -> the folder sioyek reads them from:
#    scoop\apps\sioyek\current (plus its copy in scoop\persist\sioyek, which scoop
#    re-links on every update), else %APPDATA%\sioyek. Same lookup as library.ps1.
#  - prefs_user.config is a template: the inverse-search placeholder is filled in,
#    and the machine's own shared_database_path line (managed by library.ps1) is kept.
#
# Files are overwritten in place, never replaced, so scoop's hard links survive.
param([Parameter(Mandatory = $true)][string]$SioyekDir)

$ErrorActionPreference = 'Stop'
$Utf8 = New-Object System.Text.UTF8Encoding($false)
$Placeholder = '@INVERSE_SEARCH_COMMAND@'

function Get-SioyekConfigDirs {
    $scoop = if ($env:SCOOP) { $env:SCOOP } else { Join-Path $env:USERPROFILE 'scoop' }
    $app = Join-Path $scoop 'apps\sioyek\current'
    if (Test-Path -LiteralPath (Join-Path $app 'sioyek.exe')) {
        return @{ Main = $app; Persist = (Join-Path $scoop 'persist\sioyek') }
    }
    $exe = Get-Command sioyek.exe -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($exe) {
        $d = Split-Path -Parent $exe.Source
        if (Test-Path -LiteralPath (Join-Path $d 'prefs.config')) { return @{ Main = $d; Persist = $null } }
    }
    return @{ Main = (Join-Path $env:APPDATA 'sioyek'); Persist = $null }
}

# Writes NAME into the main config folder, and into scoop's persist copy when that file exists.
function Write-SioyekFile([hashtable]$dirs, [string]$name, [string]$text) {
    $targets = @(Join-Path $dirs.Main $name)
    if ($dirs.Persist) {
        $p = Join-Path $dirs.Persist $name
        if (Test-Path -LiteralPath $p) { $targets += $p }
    }
    foreach ($t in $targets) {
        [IO.File]::WriteAllText($t, $text, $Utf8)
        Write-Host "Wrote $t"
    }
}

foreach ($f in 'prefs_user.config', 'keys_user.config', 'sioyek-inverse-search.ps1') {
    if (-not (Test-Path -LiteralPath (Join-Path $SioyekDir $f))) {
        Write-Host "ERROR: $(Join-Path $SioyekDir $f) does not exist, skipping sioyek."
        exit 1
    }
}

$dirs = Get-SioyekConfigDirs
New-Item -ItemType Directory -Force -Path $dirs.Main | Out-Null
$prefsPath = Join-Path $dirs.Main 'prefs_user.config'

if (Test-Path -LiteralPath $prefsPath) {
    $answer = Read-Host "Destination `"$($dirs.Main)`" already has a sioyek config. Overwrite? (Y/n)"
    if ($answer -match '^[nN]') { Write-Host 'Skipped sioyek config'; exit 0 }
}

# Inverse search script
$binDir = Join-Path $env:USERPROFILE '.local\bin'
New-Item -ItemType Directory -Force -Path $binDir | Out-Null
$script = Join-Path $binDir 'sioyek-inverse-search.ps1'
Copy-Item -LiteralPath (Join-Path $SioyekDir 'sioyek-inverse-search.ps1') -Destination $script -Force
Write-Host "Copied $script"

# keys_user.config: copied as is
$keys = [IO.File]::ReadAllText((Join-Path $SioyekDir 'keys_user.config'))
Write-SioyekFile $dirs 'keys_user.config' $keys

# prefs_user.config: template + this machine's shared_database_path
$command = "powershell.exe -NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File `"$script`" `"%1`" `"%2`""
$lines = @([IO.File]::ReadAllLines((Join-Path $SioyekDir 'prefs_user.config')) |
    ForEach-Object { $_.Replace($Placeholder, $command) })
if (Test-Path -LiteralPath $prefsPath) {
    $db = Get-Content -LiteralPath $prefsPath | Where-Object { $_ -match '^\s*shared_database_path\s' } | Select-Object -Last 1
    if ($db) { $lines += $db }
}
Write-SioyekFile $dirs 'prefs_user.config' (($lines -join "`n") + "`n")

Write-Host "sioyek config installed in $($dirs.Main)"
