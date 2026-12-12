<#
.SYNOPSIS
  Sets up everything needed to play this PC's sound on AirPlay speakers
  through OwnTone in WSL. See docs/advanced/windows-pc-audio.md.

  Who runs it: you, once, in PowerShell. You can run it again at any
  time; it skips what is already done.

.DESCRIPTION
  Safe to run again: each step checks what is already done.
    1. Installs the Python packages, and creates the settings file
       %APPDATA%\owntone-windows\owntone-windows.yaml from
       owntone-windows.example.yaml if it doesn't exist yet.
    2. Checks that WSL2 and the distro from the settings (wsl.distro, or
       -Distro) are installed. If not, it installs it, and you restart
       Windows and run this script again.
    3. Turns on mirrored networking in %UserProfile%\.wslconfig. Other
       settings in that file are kept.
    4. Builds and installs OwnTone in WSL from this checkout, plus the
       bridge service (build_owntone_in_wsl.sh).
    5. Writes the settings into WSL and starts everything (apply_settings.ps1).
    6. Checks for VB-CABLE (installing that driver is a manual step), and
       offers to run the optimizer.

.EXAMPLE
  powershell -ExecutionPolicy Bypass -File scripts\windows\setup_windows.ps1
  powershell -ExecutionPolicy Bypass -File scripts\windows\setup_windows.ps1 -DryRun
#>
param(
    [string]$Distro = "",       # overrides wsl.distro from the settings; default Ubuntu
    [switch]$DryRun
)
$ErrorActionPreference = "Stop"
$here = $PSScriptRoot
$packages = "soundcard numpy soxr pycaw pystray pillow pyyaml"

function Step($msg) { Write-Host "`n==> $msg" -ForegroundColor Cyan }

# 1. Python packages and settings file
Step "Installing Python packages and the settings file"
$py = Get-Command python -ErrorAction SilentlyContinue
if (-not $py) {
    Write-Host "Python not found. Install it from https://www.python.org/ (tick 'Add to PATH'), then run this script again." -ForegroundColor Yellow
    return
}
if ($DryRun) { Write-Host "[dry-run] python -m pip install $packages" }
else { python -m pip install --quiet $packages.Split(" ") }
if ($DryRun) { Write-Host "[dry-run] create $(python "$here\helpers\load_settings.py" path) if missing" }
else { Write-Host "Settings: $(python "$here\helpers\load_settings.py" init)" }
$settings = python "$here\helpers\load_settings.py" json | ConvertFrom-Json
if (-not $Distro) { $Distro = if ($settings.wsl.distro) { $settings.wsl.distro } else { "Ubuntu" } }

# 2. WSL and distro
Step "Checking WSL"
$distros = @()
try { $distros = (wsl.exe -l -q) -replace "`0", "" | Where-Object { $_.Trim() } | ForEach-Object { $_.Trim() } } catch {}
if (-not ($distros -contains $Distro)) {
    Write-Host "WSL distro '$Distro' not found."
    if ($DryRun) { Write-Host "[dry-run] wsl --install -d $Distro" }
    else {
        Write-Host "Installing it now. This needs administrator rights and may need a restart."
        wsl.exe --install -d $Distro
        Write-Host "`nWhen the install has finished (and Windows has restarted, if asked), open $Distro once to create your user, then run this script again." -ForegroundColor Yellow
    }
    return
}
if (-not $settings.wsl.distro -and -not $DryRun) { python "$here\helpers\load_settings.py" set wsl.distro $Distro }

# 3. Mirrored networking
Step "Turning on mirrored networking"
$cfg = Join-Path $env:USERPROFILE ".wslconfig"
$text = if (Test-Path $cfg) { Get-Content $cfg -Raw } else { "" }
$reMode = "(?im)^[ \t]*networkingMode[ \t]*=[^\r\n]*"
$reWsl2 = "(?im)^[ \t]*\[wsl2\][ \t]*(?=\r?$)"
if ($text -match "(?im)^[ \t]*networkingMode[ \t]*=[ \t]*mirrored[ \t]*\r?$") {
    Write-Host "Already set."
} else {
    if ($text -match $reMode) {
        $new = [regex]::Replace($text, $reMode, "networkingMode=mirrored")
    } elseif ($text -match $reWsl2) {
        $new = ([regex]$reWsl2).Replace($text, "[wsl2]`r`nnetworkingMode=mirrored", 1)
    } else {
        $new = ($text.TrimEnd() + "`r`n[wsl2]`r`nnetworkingMode=mirrored`r`n").TrimStart()
    }
    if ($DryRun) { Write-Host "[dry-run] would write $cfg :`n$new" }
    else {
        if (Test-Path $cfg) { Copy-Item $cfg "$cfg.bak" -Force }
        Set-Content -Path $cfg -Value $new -Encoding ascii
        Write-Host "Set. WSL must restart for this to take effect."
        $ans = Read-Host "Restart WSL now with 'wsl --shutdown'? This stops anything running in WSL [y/N]"
        if ($ans -match "^[yY]") { wsl.exe --shutdown }
        else { Write-Host "Run 'wsl --shutdown' yourself before using OwnTone." -ForegroundColor Yellow }
    }
}

# 4. OwnTone and the bridge in WSL
Step "Building and installing OwnTone in WSL (this takes a few minutes)"
$script = (wsl.exe -d $Distro -- wslpath -a ($here -replace "\\", "/")).Trim() + "/helpers/build_owntone_in_wsl.sh"
$envs = if ($DryRun) { "DRY_RUN=1 " } else { "" }
wsl.exe -d $Distro -u root -- bash -c "$envs bash '$script'"
if ($LASTEXITCODE -ne 0) { throw "WSL setup failed (exit $LASTEXITCODE)" }

# 5. Settings into WSL
Step "Writing the settings into WSL and starting OwnTone"
& "$here\helpers\apply_settings.ps1" -DryRun:$DryRun

# 6. VB-CABLE and optimizer
Step "Checking for VB-CABLE"
$cable = Get-PnpDevice -Class AudioEndpoint -ErrorAction SilentlyContinue | Where-Object FriendlyName -match "VB-Audio Virtual Cable"
if ($cable) { Write-Host "Found." }
else {
    Write-Host "Not installed. This is optional, but without it the PC's own speakers keep playing too." -ForegroundColor Yellow
    Write-Host "Download it from https://vb-audio.com/Cable/ and run VBCABLE_Setup_x64.exe as administrator."
}
if (-not $DryRun) {
    $ans = Read-Host "`nRun the optimizer now to pick the best quality and lowest safe delay? It plays silence on the speaker for a few minutes [y/N]"
    if ($ans -match "^[yY]") { & "$here\optimize_settings.ps1" }
}

$settingsPath = python "$here\helpers\load_settings.py" path
Write-Host "`nSetup done. Next, in this order:" -ForegroundColor Green
Write-Host "  1. Set Windows sound output to 'CABLE Input' (if you installed VB-CABLE), so the PC itself stays silent."
Write-Host "  2. Optional: run optimize_settings.ps1 for the best quality and lowest safe delay"
Write-Host "     (skip it if you just ran it above; run it again after network or speaker changes)."
Write-Host "  3. Start streaming:  pythonw `"$here\start_tray_icon.py`""
Write-Host "     In the tray menu pick your speaker and tick 'Start with Windows'."
Write-Host "  Settings: $settingsPath  (after editing, use 'Apply settings' in the tray menu)"
