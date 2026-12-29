# Shared helpers for the VisionClaude Windows scripts (dot-sourced, Windows PowerShell 5.1+).
$ErrorActionPreference = 'Stop'

$VcRepo    = (Resolve-Path (Join-Path $PSScriptRoot '..\..')).Path
$VcChannel = Join-Path $VcRepo 'ClaudeVision\channel'
# VISIONCLAUDE_SESSION_DIR moves the launch folder, like SESSION_DIR in always-on/run.sh.
$VcSession = if ($env:VISIONCLAUDE_SESSION_DIR) { $env:VISIONCLAUDE_SESSION_DIR } else { Join-Path $VcRepo 'session' }
$VcRunFile = Join-Path $VcSession '.visionclaude-run.json'
$VcLaunch  = Join-Path $VcSession '.visionclaude-launch.json'
$VcLog     = Join-Path $VcSession 'visionclaude.log'

function Write-Ok($m)   { Write-Host "  [ok] $m" -ForegroundColor Green }
function Write-Note($m) { Write-Host "  [!]  $m" -ForegroundColor Yellow }

function Write-VcFile([string]$Path, [string]$Text) {
    # Windows PowerShell's own cmdlets add a BOM, which breaks JSON readers.
    [IO.File]::WriteAllText($Path, $Text, (New-Object Text.UTF8Encoding $false))
}

function Read-VcJson([string]$Path) {
    [IO.File]::ReadAllText($Path) | ConvertFrom-Json
}

function Find-VcExe([string]$Name, [string[]]$Fallback) {
    $found = Get-Command $Name -CommandType Application -ErrorAction SilentlyContinue |
        Where-Object { $_.Source -like '*.exe' } | Select-Object -First 1
    if ($found) { return $found.Source }
    foreach ($pattern in $Fallback) {
        $hit = Get-ChildItem $pattern -File -ErrorAction SilentlyContinue | Select-Object -First 1
        if ($hit) { return $hit.FullName }
    }
}

function Find-VcBun {
    Find-VcExe 'bun' @(
        "$env:USERPROFILE\.bun\bin\bun.exe",
        "$env:LOCALAPPDATA\Microsoft\WinGet\Links\bun.exe",
        "$env:LOCALAPPDATA\Microsoft\WinGet\Packages\Oven-sh.Bun*\*\bun.exe")
}

function Find-VcClaude {
    if ($env:VISIONCLAUDE_CLAUDE_PATH) { return $env:VISIONCLAUDE_CLAUDE_PATH }
    Find-VcExe 'claude' @("$env:USERPROFILE\.local\bin\claude.exe", "$env:LOCALAPPDATA\Microsoft\WinGet\Links\claude.exe")
}

function Find-VcTailscale { Find-VcExe 'tailscale' @("$env:ProgramFiles\Tailscale\tailscale.exe") }

# Where the channel server listens, as configured in session\.mcp.json.
function Get-VcEndpoint {
    $file = Join-Path $VcSession '.mcp.json'
    if (-not (Test-Path $file)) { throw "Run ClaudeVision\windows\setup.ps1 first ($file is missing)." }
    $server = (Read-VcJson $file).mcpServers.visionclaude
    if (-not $server) { throw "$file has no visionclaude server. Run setup.ps1 again." }
    $port = if ($server.env.VISIONCLAUDE_PORT) { $server.env.VISIONCLAUDE_PORT } elseif ($env:VISIONCLAUDE_PORT) { $env:VISIONCLAUDE_PORT } else { 18790 }
    $bind = if ($server.env.VISIONCLAUDE_HOST) { $server.env.VISIONCLAUDE_HOST } elseif ($env:VISIONCLAUDE_HOST) { $env:VISIONCLAUDE_HOST } else { '0.0.0.0' }
    $probe = if ($bind -eq '0.0.0.0') { '127.0.0.1' } else { $bind }
    [pscustomobject]@{ Port = [int]$port; Bind = $bind; Url = "http://${probe}:$port" }
}

function Get-VcHealth($Endpoint) {
    try {
        $h = Invoke-RestMethod "$($Endpoint.Url)/health" -TimeoutSec 3
        if ($h.mode -eq 'channel') { return $h }
    } catch { }
}

# The supervisor started by start.ps1, or nothing. The start time guards against a reused process id.
function Get-VcSupervisor {
    if (-not (Test-Path $VcRunFile)) { return }
    try { $run = Read-VcJson $VcRunFile } catch { return }
    $p = Get-Process -Id $run.pid -ErrorAction SilentlyContinue
    if ($p -and $p.StartTime.ToUniversalTime().Ticks.ToString() -eq $run.started) { $p }
}
