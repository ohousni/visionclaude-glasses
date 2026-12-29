<#
.SYNOPSIS
  Copy MCP servers from Claude Desktop into the VisionClaude session. Never replaces an existing one.
.DESCRIPTION
  Claude Desktop's own file is only read. Copied entries can hold keys, so they go to session\.mcp.json,
  which git ignores. Claude Code asks you to approve each new server the next time it starts.
.PARAMETER Path
  Claude Desktop's config file, if it is not in the usual place.
.PARAMETER Only
  Import just these servers, for example -Only email,sql
.PARAMETER DryRun
  Show what would change without writing.
#>
[CmdletBinding()]
param([string]$Path, [string[]]$Only, [switch]$DryRun)
. "$PSScriptRoot\common.ps1"

if (-not $Path) {
    # The normal installer's location, then the Microsoft Store style package's.
    $Path = @("$env:APPDATA\Claude\claude_desktop_config.json",
        "$env:LOCALAPPDATA\Packages\Claude_*\LocalCache\Roaming\Claude\claude_desktop_config.json") |
        ForEach-Object { Get-ChildItem $_ -File -ErrorAction SilentlyContinue } |
        Select-Object -First 1 -ExpandProperty FullName
}
if (-not $Path -or -not (Test-Path $Path)) { throw 'No Claude Desktop config found. Pass its location with -Path.' }
$bun = Find-VcBun
if (-not $bun) { throw 'Bun was not found. Run setup.ps1 first.' }
$cli = @("$PSScriptRoot\session-config.ts", 'import', '--session', $VcSession, '--from', (Resolve-Path $Path).Path)
if ($Only) { $cli += @('--only', ($Only -join ',')) }
if ($DryRun) { $cli += '--dry-run' }
& $bun @cli | Out-Host
exit $LASTEXITCODE
