<#
.SYNOPSIS
  Set up the VisionClaude backend on native Windows (no WSL, Docker or VM). Safe to re-run.
.DESCRIPTION
  Checks Bun and Claude Code, installs the channel server's packages and writes the session\ launch
  folder. Existing MCP servers, permissions and CLAUDE.md in session\ are kept.
.PARAMETER Tailscale
  Listen only on this PC's Tailscale address. Without it the server listens on all interfaces.
.PARAMETER Lan
  Go back to listening on all interfaces.
.PARAMETER Port
  Port for the phone to connect to. The default is 18790.
.PARAMETER InstallBun
  Install Bun with winget, without asking, if it is missing.
#>
[CmdletBinding()]
param([switch]$Tailscale, [switch]$Lan, [ValidateRange(0, 65535)][int]$Port = 0, [switch]$InstallBun)
. "$PSScriptRoot\common.ps1"

Write-Host 'VisionClaude setup (Windows)'
$bun = Find-VcBun
if (-not $bun) {
    if (-not $InstallBun) {
        $answer = Read-Host '  Bun is missing. Install it with winget? [Y/n]'
        if ($answer -match '^[Nn]') { throw 'Bun is required: https://bun.sh/docs/installation' }
    }
    & winget install --id Oven-sh.Bun --exact --source winget --accept-package-agreements --accept-source-agreements | Out-Host
    $bun = Find-VcBun
    if (-not $bun) { throw 'Bun was not found after installing it. Open a new PowerShell window and run setup.ps1 again.' }
}
Write-Ok "Bun $(& $bun --version)"

$claude = Find-VcClaude
if ($claude) { Write-Ok "Claude Code $(& $claude --version)" }
else { Write-Note 'Claude Code was not found. Install it and sign in: https://code.claude.com/docs/en/setup' }

$cli = @("$PSScriptRoot\session-config.ts", 'write', '--session', $VcSession, '--bun', $bun,
    '--server', (Join-Path $VcChannel 'server.ts'), '--template', (Join-Path $VcRepo 'ClaudeVision\session-template\CLAUDE.md'))
if ($Port) { $cli += @('--port', "$Port") }
if ($Lan) { $cli += @('--host', '0.0.0.0') }
if ($Tailscale) {
    $ts = Find-VcTailscale
    if (-not $ts) { throw 'Tailscale was not found. Install it from https://tailscale.com/download/windows' }
    $ip = & $ts ip -4 | Select-Object -First 1
    if (-not $ip) { throw 'Tailscale has no address. Sign in to Tailscale and run setup.ps1 again.' }
    $cli += @('--host', $ip.Trim())
}

Push-Location $VcChannel
try {
    & $bun install --frozen-lockfile | Out-Host
    if ($LASTEXITCODE) { throw 'bun install failed.' }
} finally { Pop-Location }
Write-Ok 'Channel dependencies installed'

& $bun @cli | Out-Host
if ($LASTEXITCODE) { throw 'Could not write the session folder.' }
Write-Ok "Launch folder: $VcSession"
Write-Host "`nNext: $PSScriptRoot\start.ps1   (guide: docs\WINDOWS.md)"
