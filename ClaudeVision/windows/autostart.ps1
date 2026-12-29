<#
.SYNOPSIS
  Start the backend in background mode when you sign in to Windows, or stop doing so.
.DESCRIPTION
  Adds or removes one shortcut in your Startup folder. No administrator rights or service needed.
#>
[CmdletBinding()]
param([Parameter(Mandatory)][ValidateSet('On', 'Off')][string]$State, [string]$Model)
. "$PSScriptRoot\common.ps1"

$link = Join-Path ([Environment]::GetFolderPath('Startup')) 'VisionClaude backend.lnk'
if ($State -eq 'Off') {
    Remove-Item $link -ErrorAction SilentlyContinue
    Write-Ok 'Autostart is off.'
    exit 0
}
if ($Model -match '["\s]') { throw 'A model name has no spaces or quotes.' }
$shortcut = (New-Object -ComObject WScript.Shell).CreateShortcut($link)
$shortcut.TargetPath = "$PSHOME\powershell.exe"
$shortcut.Arguments = "-NoProfile -ExecutionPolicy Bypass -File `"$PSScriptRoot\start.ps1`" -Background" + $(if ($Model) { " -Model $Model" })
$shortcut.WorkingDirectory = $VcRepo
$shortcut.WindowStyle = 7
$shortcut.Save()
Write-Ok "Autostart is on: $link"
