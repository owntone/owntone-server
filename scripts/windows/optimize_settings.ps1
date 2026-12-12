<#
.SYNOPSIS
  Finds and applies the best quality and lowest safe delay for streaming
  Windows PC audio to an AirPlay speaker with OwnTone in WSL.
  See docs/advanced/windows-pc-audio.md.

  Who runs it: you, optionally, after setup_windows.ps1 (which offers to
  run it), and again whenever your network changes (e.g. Wi-Fi to
  Ethernet).

.DESCRIPTION
  You can run it again at any time, for example after moving the PC
  from Wi-Fi to Ethernet.
    1. Checks the Windows output device: its mix rate, and whether sound
       enhancements are on. It only reports enhancements and doesn't
       change Windows.
    2. Format: picks the best format the speaker accepts. It tries
       24-bit/48 kHz, then 16-bit/48 kHz, then 16-bit/44.1 kHz. The rate
       follows the Windows mix rate, so no resampling is needed. This
       needs an OwnTone build with the per-device sample_rate and
       bits_per_sample options.
    3. Delay: plays the live stream (silence is fine) for -TestSeconds
       at a few start_buffer_ms values, from lowest to highest. It picks
       the lowest one with no dropouts, suspends or session failures.
    4. Saves the results to owntone-windows.yaml (speaker, capture.rate,
       capture.bits, capture.headroom_db, owntone.start_buffer_ms) and runs
       apply_settings.ps1, which writes them into owntone.conf and restarts
       OwnTone.

  During the tests the speaker is taken over by the PC, so stop playing
  from other devices first. The tests only stream the PC's own sound
  (usually silence) to your local OwnTone with stream_pc_audio.py. Nothing
  is recorded or sent anywhere else. A backup of owntone.conf is kept as
  owntone.conf.before-optimize.

.EXAMPLE
  powershell -ExecutionPolicy Bypass -File scripts\windows\optimize_settings.ps1
  powershell -ExecutionPolicy Bypass -File scripts\windows\optimize_settings.ps1 -Speaker "Kitchen" -DryRun
#>
# Defaults come from owntone-windows.yaml (speaker.name, wsl.distro, owntone.*, optimizer.*);
# these flags override it for one run.
param(
    [string]$Speaker = "",            # AirPlay speaker name; default: speaker.name, else the selected/only one
    [string]$Distro = "",
    [string]$OwnTone = "",
    [int[]]$Buffers = @(),
    [int]$TestSeconds = 0,
    [switch]$SkipFormat,
    [switch]$SkipBuffer,
    [switch]$Yes,                     # don't ask before stopping a running capture
    [switch]$DryRun
)
$ErrorActionPreference = "Stop"
$here = $PSScriptRoot
$settings = python "$here\helpers\load_settings.py" json | ConvertFrom-Json
if (-not $settings) { throw "Could not read the settings (pip install pyyaml)" }
if (-not $Speaker) { $Speaker = $settings.speaker.name }
if (-not $Distro) { $Distro = $settings.wsl.distro }
if (-not $OwnTone) { $OwnTone = $settings.owntone.url }
if (-not $Buffers) { $Buffers = @($settings.optimizer.buffers | ForEach-Object { [int]$_ }) }
if (-not $TestSeconds) { $TestSeconds = [int]$settings.optimizer.test_seconds }
function Set-Setting($key, $value) {
    if ($DryRun) { Write-Host "  [dry-run] settings: $key = $value"; return }
    python "$here\helpers\load_settings.py" set $key "$value"
}

function Step($m) { Write-Host "`n==> $m" -ForegroundColor Cyan }
function Wsl([string]$cmd) {
    $a = @(); if ($Distro) { $a += @("-d", $Distro) }
    $out = & wsl.exe @a -u root -- bash -c $cmd
    return $out
}
$wslArgs = @(); if ($Distro) { $wslArgs += @("-d", $Distro) }
$confPy = (& wsl.exe @wslArgs -- wslpath -a ($here -replace "\\", "/")).Trim() + "/helpers/update_owntone_conf.py"
function B64($s) { [Convert]::ToBase64String([Text.Encoding]::UTF8.GetBytes($s)) }
function Conf-Set($section, $opt, $val) {
    if ($DryRun) { Write-Host "  [dry-run] $section : $opt = $val"; return }
    Wsl "python3 '$confPy' --b64 set $(B64 $section) $opt $val" | Out-Null
}
function Api($method, $path) { Invoke-RestMethod -Method $method -Uri ($OwnTone + $path) -TimeoutSec 5 }
function Restart-OwnTone {
    if ($DryRun) { Write-Host "  [dry-run] restart owntone"; return }
    Wsl "systemctl daemon-reload; systemctl restart owntone" | Out-Null
    for ($i = 0; $i -lt 30; $i++) { Start-Sleep 1; try { Api GET "/api/player" | Out-Null; break } catch {} }
    Start-Sleep 4  # let mDNS find the speaker again
}
function Log-Mark { [int](Wsl "wc -l < /var/log/owntone.log") }
function Log-Since([int]$line) { Wsl "tail -n +$($line + 1) /var/log/owntone.log" }

function Play-Test($speakerId) {
    # Select the speaker and make sure the pipe plays; returns the log line before the test
    $mark = Log-Mark
    Invoke-RestMethod -Method Put -Uri "$OwnTone/api/outputs/set" -ContentType "application/json" `
        -Body ('{"outputs":["' + $speakerId + '"]}') | Out-Null
    Start-Sleep 2
    if ((Api GET "/api/player").state -ne "play") {
        $pipe = (Api GET "/api/search?type=tracks&expression=data_kind%20is%20pipe").tracks.items | Select-Object -First 1
        if ($pipe) { Api POST "/api/queue/items/add?uris=$($pipe.uri)&clear=true&playback=start" | Out-Null }
    }
    return $mark
}
function Test-Ok([string[]]$log) {
    $bad = $log | Where-Object { $_ -notmatch "metadata|artwork" } |
        Select-String -Pattern "Bug!|failed to start|Could not|closed RTSP|Send error for|suspending playback|Output delay detected|reconnection"
    return -not $bad
}

# ---------------------------------------------------------------------------
Step "Checking OwnTone and the speaker"
try { $outputs = (Api GET "/api/outputs").outputs } catch { throw "OwnTone is not reachable at $OwnTone. Run setup_windows.ps1 first." }
$airplay = @($outputs | Where-Object { $_.type -like "AirPlay*" })
$spk = if ($Speaker) { $airplay | Where-Object name -eq $Speaker | Select-Object -First 1 }
       elseif (@($airplay | Where-Object selected).Count -eq 1) { $airplay | Where-Object selected }
       elseif ($airplay.Count -eq 1) { $airplay[0] }
if (-not $spk) { throw "Pick a speaker with -Speaker. Found: $(($airplay.name) -join ', ')" }
$section = "airplay `"$($spk.name)`""
Write-Host "Speaker: $($spk.name) ($($spk.type))"

$hasOpts = [int](Wsl "grep -c bits_per_sample /usr/sbin/owntone 2>/dev/null || true") -gt 0
if (-not $hasOpts) { Write-Host "This OwnTone build has no per-device sample_rate/bits_per_sample options; format stays 16-bit/44.1 kHz." -ForegroundColor Yellow }

Step "Checking the Windows output device"
$mixRate = 48000
try {
    $id = python -c "import soundcard as sc; print(sc.default_speaker().id.split('}.')[-1])"
    $props = "HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\MMDevices\Audio\Render\$id"
    $fmt = (Get-ItemProperty "$props\Properties")."{f19f064d-082c-4e27-bc73-6882a1bb8e4c},0"
    $mixRate = [BitConverter]::ToUInt32($fmt, 12)
    $mixBits = [BitConverter]::ToUInt16($fmt, 22)
    Write-Host "Default output mixes at $mixRate Hz / $mixBits-bit"
    $fx = @()
    if (Test-Path "$props\FxProperties") {
        $fx = @((Get-ItemProperty "$props\FxProperties").PSObject.Properties | Where-Object { $_.Name -notmatch "^PS" })
    }
    if ($fx.Count -gt 0) {
        Write-Host "Sound enhancements may be active on this device. For the cleanest sound turn them off: Sound settings > device > Audio enhancements: Off." -ForegroundColor Yellow
    } else { Write-Host "No sound enhancements on this device." }
} catch { Write-Host "Could not read the device format, assuming 48000 Hz." -ForegroundColor Yellow }
$rate = if ($mixRate -in 44100, 48000) { $mixRate } else { 48000 }

# Make sure audio is flowing during the tests: use the running capture, or start one
$sender = Get-CimInstance Win32_Process | Where-Object { $_.CommandLine -match "stream_pc_audio.py" }
$tempSender = $null

function Start-TestSender($bits) {
    if ($script:tempSender) { $script:tempSender | Stop-Process -Force -ErrorAction SilentlyContinue }
    if ($DryRun) { return }
    $script:tempSender = Start-Process python -PassThru -WindowStyle Hidden -ArgumentList @(
        "`"$here\stream_pc_audio.py`"", "--rate", $rate, "--bits", $bits, "--headroom-db", "0", "--no-volume-sync",
        "--port", $settings.bridge.port, "--owntone", $OwnTone)
    Start-Sleep 3
}

if ($sender) {
    Write-Host "A capture is already running (e.g. the tray app). Stop it for the test? It will be restarted with the new settings." -ForegroundColor Yellow
    if (-not $DryRun) {
        if (-not $Yes -and (Read-Host "Stop it now [Y/n]") -match "^[nN]") { throw "Stopped. Quit the tray app or the capture script, then run again." }
        $sender | ForEach-Object { Stop-Process -Id $_.ProcessId -Force }
        Get-CimInstance Win32_Process | Where-Object { $_.CommandLine -match "start_tray_icon.py" } | ForEach-Object { Stop-Process -Id $_.ProcessId -Force }
        $restartTray = $true
    }
}
if (-not $DryRun) { Wsl "[ -f /etc/owntone.conf.before-optimize ] || cp /etc/owntone.conf /etc/owntone.conf.before-optimize" | Out-Null }

# Fixed settings for live use
Conf-Set "library" "pipe_autostart" "true"
Conf-Set "library" "pipe_live_max_ms" $settings.owntone.pipe_live_max_ms
Conf-Set "library" "pipe_sample_rate" $rate
Conf-Set $section "reconnect" $(if ($settings.speaker.reconnect) { "true" } else { "false" })

# ---------------------------------------------------------------------------
# Start from the current setting, so -SkipFormat keeps it
$chosenBits = if ([int]$settings.capture.bits -eq 32) { 24 } else { 16 }
if (-not $SkipFormat -and $hasOpts) {
    Step "Finding the best format the speaker accepts"
    foreach ($bits in 24, 16) {
        $pipeBits = if ($bits -eq 24) { 32 } else { 16 }
        Write-Host "Trying $bits-bit / $rate Hz ..."
        Conf-Set "library" "pipe_bits_per_sample" $pipeBits
        Conf-Set $section "sample_rate" $rate
        Conf-Set $section "bits_per_sample" $bits
        if ($DryRun) { continue }
        Restart-OwnTone
        Start-TestSender $pipeBits
        $mark = Play-Test $spk.id
        Start-Sleep 12
        $log = Log-Since $mark
        $ok = (Test-Ok $log) -and ((Api GET "/api/player").state -eq "play")
        if ($ok) { $chosenBits = $bits; Write-Host "  works" -ForegroundColor Green; break }
        Write-Host "  not accepted" -ForegroundColor Yellow
    }
} elseif (-not $hasOpts) {
    $rate = 44100
    Conf-Set "library" "pipe_sample_rate" 44100
}
$pipeBits = if ($chosenBits -eq 24) { 32 } else { 16 }
Conf-Set "library" "pipe_bits_per_sample" $pipeBits

# ---------------------------------------------------------------------------
$chosenBuffer = $null
if (-not $SkipBuffer) {
    Step "Finding the lowest safe delay ($TestSeconds s per step)"
    $wired = (Get-NetAdapter -Physical | Where-Object { $_.Status -eq "Up" -and $_.MediaType -eq "802.3" }) -ne $null
    Write-Host ("Network: " + $(if ($wired) { "wired" } else { "Wi-Fi (Ethernet would allow a lower delay)" }))
    foreach ($b in ($Buffers | Sort-Object)) {
        Write-Host "Trying start_buffer_ms = $b ..."
        Conf-Set "general" "start_buffer_ms" $b
        if ($DryRun) { continue }
        Restart-OwnTone
        Start-TestSender $pipeBits
        $mark = Play-Test $spk.id
        Start-Sleep $TestSeconds
        $log = Log-Since $mark
        $transient = @($log | Select-String "Transient send error").Count
        if ((Test-Ok $log) -and ((Api GET "/api/player").state -eq "play")) {
            $chosenBuffer = $b
            Write-Host "  stable (transient network errors: $transient)" -ForegroundColor Green
            break
        }
        Write-Host "  dropouts, trying higher" -ForegroundColor Yellow
    }
    if (-not $chosenBuffer) { $chosenBuffer = ($Buffers | Sort-Object)[-1] }
    # A little margin above the lowest value that passed a short test
    $idx = [array]::IndexOf(($Buffers | Sort-Object), $chosenBuffer)
    $final = if (-not $wired -and $settings.optimizer.wifi_margin -and $idx -lt $Buffers.Count - 1) { ($Buffers | Sort-Object)[$idx + 1] } else { $chosenBuffer }
    Conf-Set "general" "start_buffer_ms" $final
    $chosenBuffer = $final
}

# ---------------------------------------------------------------------------
Step "Saving the results to the settings file and applying them"
if ($tempSender) { $tempSender | Stop-Process -Force -ErrorAction SilentlyContinue }
$headroom = if ($mixRate -eq $rate) { 0 } else { 1 }
Set-Setting "speaker.name" $spk.name
Set-Setting "speaker.id" $spk.id
Set-Setting "capture.rate" $rate
Set-Setting "capture.bits" $pipeBits
Set-Setting "capture.headroom_db" $headroom
if ($chosenBuffer) { Set-Setting "owntone.start_buffer_ms" $chosenBuffer }
& "$here\helpers\apply_settings.ps1" -DryRun:$DryRun
if ($restartTray -and -not $DryRun) {
    $pyw = Join-Path (Split-Path (Get-Command python).Source) "pythonw.exe"
    Start-Process $pyw -ArgumentList "`"$here\start_tray_icon.py`""
}

Write-Host "`nSummary" -ForegroundColor Green
Write-Host "  Speaker:      $($spk.name)"
Write-Host "  Format:       ALAC $chosenBits-bit / $rate Hz (Windows mixes at $mixRate Hz$(if ($mixRate -eq $rate) {', no resampling'}))"
if ($chosenBuffer) { Write-Host "  Buffer:       start_buffer_ms = $chosenBuffer" }
Write-Host "  Capture:      $rate Hz, $pipeBits bit, headroom $headroom dB"
Write-Host "  Saved to:     $(python "$here\helpers\load_settings.py" path)"
Write-Host "  Backup:       /etc/owntone.conf.before-optimize"
