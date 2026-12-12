<#
.SYNOPSIS
  Helper: copies the settings from owntone-windows.yaml into WSL and
  restarts OwnTone. See docs/advanced/windows-pc-audio.md.

  Who runs it: setup_windows.ps1, optimize_settings.ps1 and the tray
  icon's "Apply settings" menu item. You can also run it yourself after
  editing the settings file.

.DESCRIPTION
  owntone-windows.yaml (%APPDATA%\owntone-windows\owntone-windows.yaml) is the one place to
  edit. The Windows scripts read it directly. This script writes the
  matching values into WSL:

    owntone.conf, which OwnTone keeps in its own format:
      general: start_buffer_ms
      library: port (owntone.web_port), pipe_autostart, pipe_live_max_ms,
               pipe_sample_rate (capture.rate),
               pipe_bits_per_sample (capture.bits)
      airplay "<speaker.name>": sample_rate, bits_per_sample (24 when
               capture.bits is 32), reconnect
    /etc/default/forward_pc_audio, for the bridge service:
      BRIDGE_PORT (bridge.port), BRIDGE_PIPE (bridge.pipe)

  It also creates the pipe if it's missing, then restarts OwnTone and the
  services in wsl.services. It's safe to run any time.

.EXAMPLE
  powershell -ExecutionPolicy Bypass -File scripts\windows\apply_settings.ps1
  powershell -ExecutionPolicy Bypass -File scripts\windows\apply_settings.ps1 -DryRun
#>
param(
    [string]$Config = "",
    [switch]$NoRestart,
    [switch]$DryRun
)
$ErrorActionPreference = "Stop"
$here = $PSScriptRoot
if ($Config) { $env:OWNTONE_WINDOWS_SETTINGS = $Config }

$cfg = python "$here\load_settings.py" json | ConvertFrom-Json
if (-not $cfg) { throw "Could not read the config (is PyYAML installed? pip install pyyaml)" }
$wslArgs = @(); if ($cfg.wsl.distro) { $wslArgs += @("-d", $cfg.wsl.distro) }

function B64($s) { [Convert]::ToBase64String([Text.Encoding]::UTF8.GetBytes($s)) }
$confPy = (& wsl.exe @wslArgs -- wslpath -a ($here -replace "\\", "/")).Trim() + "/update_owntone_conf.py"

$bits = [int]$cfg.capture.bits
$alacBits = if ($bits -eq 32) { 24 } else { 16 }
$rate = [int]$cfg.capture.rate
$sets = @(
    @("general", "start_buffer_ms", $cfg.owntone.start_buffer_ms),
    @("library", "port", $cfg.owntone.web_port),
    @("library", "pipe_autostart", "true"),
    @("library", "pipe_live_max_ms", $cfg.owntone.pipe_live_max_ms),
    @("library", "pipe_sample_rate", $rate),
    @("library", "pipe_bits_per_sample", $bits)
)
$hasOpts = [int](& wsl.exe @wslArgs -u root -- sh -c "grep -c bits_per_sample /usr/sbin/owntone 2>/dev/null || true") -gt 0
if ($cfg.speaker.name) {
    $sec = "airplay `"$($cfg.speaker.name)`""
    $sets += ,@($sec, "reconnect", $(if ($cfg.speaker.reconnect) { "true" } else { "false" }))
    if ($hasOpts) {
        $sets += ,@($sec, "sample_rate", $rate)
        $sets += ,@($sec, "bits_per_sample", $alacBits)
    } elseif ($rate -ne 44100 -or $bits -ne 16) {
        Write-Warning "This OwnTone build has no per-device sample_rate/bits_per_sample options; the speaker stays at 16 bit/44.1 kHz (OwnTone resamples)."
    }
}

# One bash script, sent base64-encoded so no quoting survives the trip into WSL
$lines = @("set -e", "[ -f /etc/owntone.conf.before-apply ] || cp /etc/owntone.conf /etc/owntone.conf.before-apply")
foreach ($s in $sets) { $lines += "python3 '$confPy' --b64 set $(B64 $s[0]) $($s[1]) $($s[2])" }
$pipe = [string]$cfg.bridge.pipe
$lines += "printf 'BRIDGE_PORT=%s\nBRIDGE_PIPE=%s\n' '$($cfg.bridge.port)' `"`$(echo $(B64 $pipe) | base64 -d)`" > /etc/default/forward_pc_audio"
$lines += "P=`"`$(echo $(B64 $pipe) | base64 -d)`"; mkdir -p `"`$(dirname `"`$P`")`"; [ -p `"`$P`" ] || mkfifo `"`$P`"; chown owntone `"`$P`" 2>/dev/null || true"
if (-not $NoRestart) {
    $svc = @($cfg.wsl.services) -join " "
    $lines += "systemctl daemon-reload"
    $lines += "for s in $svc; do systemctl restart `$s 2>/dev/null || true; done"
}
$script = $lines -join "`n"

Write-Host "Config: $(python "$here\load_settings.py" path)"
foreach ($s in $sets) { Write-Host ("  {0,-28} {1} = {2}" -f $s[0], $s[1], $s[2]) }
Write-Host ("  bridge                       port = {0}, pipe = {1}" -f $cfg.bridge.port, $pipe)
if ($DryRun) { Write-Host "[dry-run] nothing changed"; return }
& wsl.exe @wslArgs -u root -- bash -c "echo $(B64 $script) | base64 -d | bash"
if ($LASTEXITCODE -ne 0) { throw "Applying the config in WSL failed (exit $LASTEXITCODE)" }
Write-Host "Applied$(if (-not $NoRestart) { ' and restarted OwnTone' })." -ForegroundColor Green
