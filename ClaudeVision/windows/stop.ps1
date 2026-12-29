<#
.SYNOPSIS
  Stop the VisionClaude backend started by start.ps1. The conversation is kept (start.ps1 -Continue).
#>
[CmdletBinding()]
param()
. "$PSScriptRoot\common.ps1"

$supervisor = Get-VcSupervisor
if (-not $supervisor) {
    Remove-Item $VcRunFile -ErrorAction SilentlyContinue
    Write-Ok 'Not running.'
    exit 0
}
# The whole tree: the supervisor, Claude Code and the channel server it started.
& taskkill.exe /PID $supervisor.Id /T /F | Out-Null
if (-not $supervisor.WaitForExit(10000)) { throw "Could not stop process $($supervisor.Id)." }
$endpoint = Get-VcEndpoint
for ($i = 0; $i -lt 20 -and (Get-VcHealth $endpoint); $i++) { Start-Sleep -Milliseconds 250 }
Remove-Item $VcRunFile -ErrorAction SilentlyContinue
if (Get-VcHealth $endpoint) { throw "A channel server still answers at $($endpoint.Url). It was not started by start.ps1." }
Write-Ok 'Stopped.'
