<#
.SYNOPSIS
  Show whether the backend runs and what to enter in the iPhone app. Exits with 0 when it answers.
.PARAMETER ShowToken
  Also print the channel token. Anyone with it can talk to your Claude session.
.PARAMETER Json
  Print the status as JSON, for scripts.
#>
[CmdletBinding()]
param([switch]$ShowToken, [switch]$Json)
. "$PSScriptRoot\common.ps1"

$endpoint = Get-VcEndpoint
$supervisor = Get-VcSupervisor
$health = Get-VcHealth $endpoint
$status = [ordered]@{
    running = [bool]$supervisor; answering = [bool]$health; url = $endpoint.Url; bind = $endpoint.Bind
    port = $endpoint.Port; phones = if ($health) { $health.clients } else { 0 }
    processId = if ($supervisor) { $supervisor.Id } else { $null }
}
if ($Json) { $status | ConvertTo-Json; exit [int](-not $health) }

if ($health) { Write-Ok "Answering at $($endpoint.Url), phones connected: $($health.clients)" }
elseif ($supervisor) { Write-Note 'Claude Code runs, but the channel server does not answer. Check its window for a prompt.' }
else { Write-Note 'Not running. Start it with start.ps1.' }

if ($endpoint.Bind -eq '0.0.0.0') {
    $lan = Get-NetIPConfiguration | Where-Object { $_.IPv4DefaultGateway -and $_.NetAdapter.Status -eq 'Up' } |
        ForEach-Object { $_.IPv4Address.IPAddress }
    Write-Host "  App > Host:      $($lan -join ' or ')"
}
$ts = Find-VcTailscale
if ($ts) {
    try {
        $name = (& $ts status --json | Out-String | ConvertFrom-Json).Self.DNSName.TrimEnd('.')
        if ($name) { Write-Host "  App > Away Host: $name" }
    } catch { Write-Note 'Tailscale is installed but not connected.' }
}
Write-Host "  App > Port:      $($endpoint.Port)"
$tokenFile = Join-Path $env:USERPROFILE '.claude\channels\visionclaude\.channel-token'
if ($ShowToken -and (Test-Path $tokenFile)) { Write-Host "  App > Token:     $([IO.File]::ReadAllText($tokenFile).Trim())" }
else { Write-Host "  App > Token:     in $tokenFile (or status.ps1 -ShowToken)" }
exit [int](-not $health)
