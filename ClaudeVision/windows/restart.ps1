<#
.SYNOPSIS
  Restart the VisionClaude backend. Takes the same options as start.ps1.
.DESCRIPTION
  Without -Background it keeps the mode it was running in. Add -Continue to keep the conversation.
#>
[CmdletBinding()]
param([switch]$Background, [string]$Model, [switch]$Continue, [int]$TimeoutSec = 90)
. "$PSScriptRoot\common.ps1"

if (Get-VcSupervisor) { $Background = $Background -or (Read-VcJson $VcRunFile).background }
& "$PSScriptRoot\stop.ps1"
& "$PSScriptRoot\start.ps1" -Background:$Background -Model $Model -Continue:$Continue -TimeoutSec $TimeoutSec
exit $LASTEXITCODE
