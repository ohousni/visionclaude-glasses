# End-to-end test of the Windows scripts with a stand-in for Claude Code (fake-claude.ts).
# Uses its own profile folder, session folder and port, so it never touches your real setup.
$ErrorActionPreference = 'Stop'
$win = (Resolve-Path "$PSScriptRoot\..").Path
. "$win\common.ps1"
$bun = Find-VcBun
$work = Join-Path ([IO.Path]::GetTempPath()) "visionclaude test $PID"   # the space is deliberate
New-Item -ItemType Directory "$work\profile", "$work\bin" -Force | Out-Null
$listener = [Net.Sockets.TcpListener]::new([Net.IPAddress]::Loopback, 0); $listener.Start()
$port = $listener.LocalEndpoint.Port; $listener.Stop()
$ps = (Get-Process -Id $PID).Path

function Invoke-Script([string]$Name, [string[]]$Rest) {
    # To a file: a window started by the script would otherwise hold a pipe open.
    & $ps -NoProfile -ExecutionPolicy Bypass -File "$win\$Name" @Rest > "$work\out.txt"
    $script:Code = $LASTEXITCODE
    $script:Out = [IO.File]::ReadAllText("$work\out.txt")
    Write-Host "--- $Name $Rest -> $Code`n$Out"
}
function Assert($Condition, [string]$What) {
    if (-not $Condition) { throw "FAILED: $What" }
    Write-Host "PASS: $What" -ForegroundColor Green
}
function Get-Status { Invoke-Script 'status.ps1' @('-Json'); $Out | ConvertFrom-Json }

$saved = @{}
foreach ($n in 'USERPROFILE', 'VISIONCLAUDE_SESSION_DIR', 'VISIONCLAUDE_CLAUDE_PATH', 'VISIONCLAUDE_NO_BROWSER', 'PATH') { $saved[$n] = [Environment]::GetEnvironmentVariable($n) }
try {
    $env:PATH = "$(Split-Path $bun);$env:PATH"
    Push-Location $VcChannel
    try { & $bun install --frozen-lockfile } finally { Pop-Location }
    & $bun build --compile "$PSScriptRoot\fake-claude.ts" --outfile "$work\bin\claude.exe" | Out-Host
    $env:USERPROFILE = "$work\profile"
    $env:VISIONCLAUDE_SESSION_DIR = "$work\my session"
    $env:VISIONCLAUDE_CLAUDE_PATH = "$work\bin\claude.exe"
    $env:VISIONCLAUDE_NO_BROWSER = '1'

    Invoke-Script 'setup.ps1' @('-Port', "$port")
    Assert ($Code -eq 0) 'setup succeeds'
    [IO.File]::AppendAllText("$work\my session\CLAUDE.md", 'my note')
    [IO.File]::WriteAllText("$work\desktop.json", '{"mcpServers":{"email":{"command":"npx","args":["-y","mail"]},"visionclaude":{"command":"no"}}}')
    Invoke-Script 'import-desktop-mcp.ps1' @('-Path', "$work\desktop.json")
    Invoke-Script 'setup.ps1' @()
    $servers = (Read-VcJson "$work\my session\.mcp.json").mcpServers
    Assert ($servers.email.command -eq 'cmd' -and $servers.visionclaude.command -eq $bun) 'a Claude Desktop server is imported and survives setup'
    Assert ($servers.visionclaude.env.VISIONCLAUDE_PORT -eq "$port") 'the port survives setup'
    Assert ([IO.File]::ReadAllText("$work\my session\CLAUDE.md").EndsWith('my note')) 'an edited CLAUDE.md survives setup'
    Assert (-not (Get-Status).running) 'status reports a stopped backend'

    Invoke-Script 'start.ps1' @('-TimeoutSec', '6')
    $s = Get-Status
    Assert ($Code -eq 1 -and $s.running -and -not $s.answering) 'a normal start leaves the development-channel prompt to you'
    Invoke-Script 'stop.ps1' @()

    Invoke-Script 'start.ps1' @('-Background', '-Model', 'sonnet', '-TimeoutSec', '40')
    Assert ($Code -eq 0) 'background start confirms the development-channel prompt and answers'
    $s = Get-Status
    Assert ($s.running -and $s.answering) 'status reports a running backend'
    Assert ([IO.File]::ReadAllText("$work\my session\fake-claude.log").Contains('["--model","sonnet","--dangerously-load-development-channels","server:visionclaude"]')) 'Claude Code gets the right arguments'

    & $bun "$PSScriptRoot\phone.ts" "http://127.0.0.1:$port" "$work\profile\.claude\channels\visionclaude\.channel-token" | Out-Host
    Assert ($LASTEXITCODE -eq 0) 'a phone can connect with the token, send text and an image, and gets replies'

    $first = $s.processId
    Invoke-Script 'start.ps1' @('-Background')
    Assert ($Code -eq 0 -and (Get-Status).processId -eq $first) 'a second start changes nothing'
    Invoke-Script 'restart.ps1' @('-Continue', '-TimeoutSec', '40')
    $s = Get-Status
    Assert ($Code -eq 0 -and $s.answering -and $s.processId -ne $first) 'restart replaces the process and keeps background mode'
    Assert ([IO.File]::ReadAllText("$work\my session\fake-claude.log").Contains('"--continue"')) 'restart -Continue keeps the conversation'

    & $bun "$PSScriptRoot\phone.ts" "http://127.0.0.1:$port" "$work\profile\.claude\channels\visionclaude\.channel-token" crash | Out-Host
    $deadline = (Get-Date).AddSeconds(40)
    do { Start-Sleep -Seconds 1; $starts = ([regex]::Matches([IO.File]::ReadAllText("$work\my session\visionclaude.log"), 'starting Claude Code')).Count }
    until (($starts -ge 4 -and (Get-VcHealth ([pscustomobject]@{ Url = "http://127.0.0.1:$port" }))) -or (Get-Date) -gt $deadline)
    Assert ((Get-Status).answering) 'background mode restarts Claude Code after a crash'

    Invoke-Script 'stop.ps1' @()
    Assert ($Code -eq 0 -and -not (Get-Status).answering) 'stop ends the backend'
    Assert (-not (Get-Process claude -ErrorAction SilentlyContinue | Where-Object { $_.Path -eq "$work\bin\claude.exe" })) 'stop leaves no process behind'

    $busy = [Net.Sockets.TcpListener]::new([Net.IPAddress]::Any, $port); $busy.Start()
    try { Invoke-Script 'start.ps1' @('-Background') } catch { $Code = 1 } finally { $busy.Stop() }
    Assert ($Code -ne 0) 'start refuses a port that is in use'
    Write-Host 'All script tests passed.'
} finally {
    if (Test-Path "$work\my session\.mcp.json") { & $ps -NoProfile -ExecutionPolicy Bypass -File "$win\stop.ps1" }
    foreach ($n in $saved.Keys) { [Environment]::SetEnvironmentVariable($n, $saved[$n]) }
    Remove-Item $work -Recurse -Force -ErrorAction SilentlyContinue
}
