<#
.SYNOPSIS
  Start Claude Code with the VisionClaude channel, in its own window.
.DESCRIPTION
  By default you answer Claude Code's prompts yourself in the new window. Run it this way first, to sign
  in and to trust the session folder.
.PARAMETER Background
  Always-on mode, like always-on/run.sh on Linux: the window starts minimized, the development-channel
  prompt is confirmed for you, and Claude Code is restarted if it stops. No other prompt is answered.
.PARAMETER Foreground
  Run in this terminal instead, like start.sh. End it with Claude Code's own exit.
.PARAMETER Model
  Model for the session, for example sonnet.
.PARAMETER Continue
  Continue the last conversation of the session folder instead of starting fresh.
.PARAMETER TimeoutSec
  How long to wait for the channel server.
#>
[CmdletBinding()]
param([switch]$Background, [switch]$Foreground, [string]$Model, [switch]$Continue, [int]$TimeoutSec = 90)
. "$PSScriptRoot\common.ps1"
if ($Background -and $Foreground) { throw 'Use either -Background or -Foreground.' }

$endpoint = Get-VcEndpoint
if (Get-VcSupervisor) { Write-Ok 'Already running. Use restart.ps1 to restart it.'; exit 0 }
if (Get-NetTCPConnection -State Listen -LocalPort $endpoint.Port -ErrorAction SilentlyContinue) {
    throw "Port $($endpoint.Port) is already in use by another program. Close it, or run setup.ps1 -Port <other port>."
}
if ($endpoint.Bind -notin '0.0.0.0', '127.0.0.1' -and
    -not (Get-NetIPAddress -IPAddress $endpoint.Bind -ErrorAction SilentlyContinue)) {
    throw "This PC does not have the address $($endpoint.Bind) right now. Is Tailscale connected?"
}
$claude = Find-VcClaude
if (-not $claude) { throw 'Claude Code was not found: https://code.claude.com/docs/en/setup' }

$claudeArgs = @()
if ($Model) { $claudeArgs += @('--model', $Model) }
if ($Continue) { $claudeArgs += '--continue' }
$claudeArgs += @('--dangerously-load-development-channels', 'server:visionclaude')
# A file, not a command line, so paths with spaces and quotes survive.
Write-VcFile $VcLaunch (ConvertTo-Json @{ claude = $claude; args = $claudeArgs; background = [bool]$Background })

if ($Foreground) { & "$PSScriptRoot\supervisor.ps1"; exit $LASTEXITCODE }

$style = if ($Background) { 'Minimized' } else { 'Normal' }
$window = Start-Process powershell.exe -WindowStyle $style -WorkingDirectory $VcSession -PassThru -ArgumentList @(
    '-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', "`"$PSScriptRoot\supervisor.ps1`"")
if (-not $Background) { Write-Host '  Answer the prompts in the new Claude Code window.' }

$deadline = (Get-Date).AddSeconds($TimeoutSec)
while ((Get-Date) -lt $deadline) {
    if (Get-VcHealth $endpoint) {
        Write-Ok "Running at $($endpoint.Url)"
        exit 0
    }
    if ($window.HasExited) { Write-Note "It stopped while starting. See $VcLog"; exit 1 }
    Start-Sleep -Milliseconds 500
}
Write-Note "No answer from the channel server after $TimeoutSec s. Look at the Claude Code window: it may be waiting for you (sign-in, folder trust or MCP server approval)."
exit 1
