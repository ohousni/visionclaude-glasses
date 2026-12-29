# VisionClaude on native Windows

Run the VisionClaude backend (the channel server and your Claude Code session) directly on Windows 10 1809+ or Windows 11. No WSL, Docker, VM, Bash, tmux or systemd. The server, its WebSocket protocol and its token are the same ones macOS and Linux use, so the iPhone app needs no change.

This guide covers the backend only. Building the iPhone app still needs Xcode, on a Mac or a macOS CI runner.

## Install

1. **Claude Code**, native Windows version. Then run `claude` once and sign in.

   ```powershell
   irm https://claude.ai/install.ps1 | iex
   ```

2. **This repository**, cloned anywhere. Paths with spaces are fine.
3. **Setup.** It offers to install [Bun](https://bun.sh) with winget if it is missing.

   ```powershell
   powershell -ExecutionPolicy Bypass -File .\ClaudeVision\windows\setup.ps1
   ```

Setup installs the channel server's packages and writes `session\` (ignored by git): `.mcp.json`, `.claude\settings.local.json` and `CLAUDE.md`. Re-running it is safe. It keeps your other MCP servers, your permissions and your `CLAUDE.md`, and saves the previous `.mcp.json` as `.mcp.json.bak` when it changes it.

If PowerShell refuses to run the scripts below, start them the same way as setup, or allow local scripts for your account with `Set-ExecutionPolicy -Scope CurrentUser RemoteSigned`.

## Start and stop

All scripts are in `ClaudeVision\windows\`. `Get-Help .\start.ps1 -Detailed` lists the options.

| Script | What it does |
|---|---|
| `start.ps1` | Opens Claude Code with the channel in its own window. You answer its prompts. |
| `start.ps1 -Background` | Always-on mode: minimized window, confirms the development-channel prompt, restarts Claude Code if it stops. |
| `start.ps1 -Foreground` | Runs in the current terminal, like `start.sh`. |
| `stop.ps1` | Stops Claude Code and the channel server. |
| `restart.ps1` | Restarts in the same mode. |
| `status.ps1` | Shows whether it answers, and the host, port and token location for the app. Exit code 0 means it answers. |
| `autostart.ps1 On` / `Off` | Starts background mode when you sign in to Windows. One shortcut in your Startup folder. |

**The first time, use plain `start.ps1`.** Claude Code asks you to trust the session folder, to approve the `visionclaude` MCP server and to confirm the development channel. Background mode answers only the last of these.

The dashboard opens at <http://localhost:18790>. Enter its address and token in the iPhone app's Settings, as described in the [README](../README.md#4-connect).

Windows does not go to sleep from idling while the backend runs. Closing a laptop's lid still sleeps it unless you change that in Windows' power settings.

### Background mode and permissions

Nobody is at the PC to answer permission prompts in background mode, so Claude would wait forever at the first one. Use the ready-made rules, which refuse anything not listed instead of asking:

```powershell
Copy-Item .\ClaudeVision\windows\settings.local.json.example .\session\.claude\settings.local.json
```

This replaces your current session permissions. Add only the MCP tools you are happy for Claude to use unprompted, for example `"mcp__email__search"`. The file also denies `PowerShell`, a shell tool Claude Code has on Windows in addition to `Bash`. Do not use `bypassPermissions`: anyone with your token, or speaking near your glasses, could then run commands on your PC.

`-Model sonnet` gives faster answers, as in the Linux setup. A fresh start keeps the context small; `-Continue` on `start.ps1` or `restart.ps1` picks up the last conversation.

## Network

The phone must reach TCP port 18790 on the PC. Never forward that port on your router: the connection itself is not encrypted.

**At home.** Windows asks whether to allow `bun` the first time. Allow it on **private** networks only. If you missed the question, run this once in an administrator PowerShell window:

```powershell
New-NetFirewallRule -DisplayName 'VisionClaude' -Direction Inbound -Protocol TCP -LocalPort 18790 -Profile Private -RemoteAddress LocalSubnet -Action Allow
```

**Tailscale.** Install it on the PC and the iPhone and sign in to the same account. Put the PC's `.ts.net` name, shown by `status.ps1`, in the app's **Away Host**. Use the name, not the `100.x` address, which iOS blocks. If the phone cannot connect, repeat the rule above with `-RemoteAddress 100.64.0.0/10` and `-Profile Any`.

To accept connections *only* over Tailscale:

```powershell
.\ClaudeVision\windows\setup.ps1 -Tailscale
```

Then use the `.ts.net` name as the app's Host too. The dashboard cannot show the token in this mode, because it only does so on `localhost`; use `status.ps1 -ShowToken`. Tailscale must be connected before the backend starts. `setup.ps1 -Lan` undoes it.

`setup.ps1 -Port 18791` changes the port.

## MCP servers

The session is a normal Claude Code session started in `session\`, so it has:

- servers in `session\.mcp.json`
- servers you added for all projects with `claude mcp add --scope user …`
- your claude.ai connectors

Servers added with Claude Code's default *local* scope belong to the folder where you added them. Add them again with `--scope user`, or put them in `session\.mcp.json`.

**From Claude Desktop.** Claude Code's own import command does not support native Windows, so there is a script:

```powershell
.\ClaudeVision\windows\import-desktop-mcp.ps1 -DryRun
.\ClaudeVision\windows\import-desktop-mcp.ps1 -Only email,sql
```

It only reads Claude Desktop's file and never replaces a server you already have. `npx`, `npm` and `.cmd` commands are wrapped in `cmd /c`, which Windows needs to start them. Copied entries can contain keys; they stay in `session\.mcp.json`, which git ignores. Claude Code asks you to approve each new server at the next `start.ps1`, so do that once before using background mode. Extensions installed inside Claude Desktop (`.mcpb` or `.dxt`) are not in that file and are not imported.

## Skills, instructions and memory

- **Skills:** `%USERPROFILE%\.claude\skills\` for all projects, or `session\.claude\skills\` for the glasses only.
- **Instructions:** `session\CLAUDE.md`, plus your own `%USERPROFILE%\.claude\CLAUDE.md`.
- **Memory:** Claude Code's memory for the `session\` folder. With the background rules above Claude can read but not write files, so it does not save new memories.
- **ElevenLabs voice and other channel settings:** `%USERPROFILE%\.claude\channels\visionclaude\.env`. Optional folders such as `VISIONCLAUDE_CAPTURE_INBOX_DIR` go in the `env` of `visionclaude` in `session\.mcp.json`; double the backslashes (`C:\\Users\\you\\Notes`).

## Troubleshooting

| Problem | Fix |
|---|---|
| `start.ps1` says there is no answer | Look at the Claude Code window; it is usually waiting for a prompt. Background mode writes to `session\visionclaude.log`. |
| "Port 18790 is already in use" | Another backend runs, perhaps in WSL. Stop it or choose another port. |
| "This PC does not have the address 100.x" | Tailscale is not connected. |
| Works on the PC, not from the phone | Firewall, or the network is set to Public in Windows. Check from the phone's browser: `http://<PC address>:18790/health`. |
| The phone connects but Claude never reacts | Claude Code must show that messages from `server:visionclaude` inject into the session. Team and Enterprise accounts need an owner to enable channels. |
| An imported server fails to start | Run its command by hand in PowerShell. The program must be on your `PATH`. |

## Limitations

- Claude Code only loads a development channel in an interactive session, so it needs a window and a signed-in Windows user. It cannot run as a Windows service or before you sign in.
- `stop.ps1` ends the processes directly; Claude Code has no remote quit command.
- The dashboard's iMessage button works only on a Mac.
- Gateway Mode (`ClaudeVision/server`) is untouched. It looks for Claude Desktop's config in the macOS location, so on Windows set `MCP_CONFIG_PATH`.

## Tests

`.github/workflows/backend.yml` runs on every pull request that touches the backend:

- the channel server on Windows, macOS and Linux: token checks, messages, images and replies
- the Windows scripts from setup to stop, including a crash and restart, with a stand-in for Claude Code

Run them yourself with `bun test` in `ClaudeVision\channel` and `ClaudeVision\windows`, and `ClaudeVision\windows\test\scripts.test.ps1`. No automated test covers a real iPhone, the glasses or the audio.
