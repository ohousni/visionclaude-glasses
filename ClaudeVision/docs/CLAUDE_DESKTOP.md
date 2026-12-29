# Claude Desktop compatibility

**Claude Desktop can't be the glasses' backend today.** The glasses need something that accepts a prompt from another program, runs it without a click, and hands the answer back. Claude Desktop has no supported way to do that, in Chat or in the Code tab. Claude Code in a terminal does (channels), so it stays the backend.

Desktop is still useful next to it: see [Use Desktop alongside the glasses](#use-desktop-alongside-the-glasses).

Checked on December 29, 2026 with Claude Desktop 20.3155.2 (which bundles Claude Code 2.1.358) and the Claude Code CLI 2.1.345 on Windows 11.

## What's missing

An MCP server gives Claude tools to *call*. It doesn't let the server *start* a turn. VisionClaude depends on the second part.

| Interface | Why it isn't enough |
|---|---|
| MCP servers and connectors in Desktop | Claude calls them during a turn someone else started. |
| [`claude://` links](https://support.claude.com/en/articles/14729294-open-claude-desktop-with-a-link) | They open Desktop with the prompt *filled in*; you still press Send. Nothing comes back to the caller. For Code links, `file` is accepted but not supported yet, so no images. |
| [Channels](https://code.claude.com/docs/en/channels-reference) (what VisionClaude uses) | Custom channels need `--dangerously-load-development-channels` in an interactive terminal session. Claude Code ignores that flag in the non-interactive mode. |
| [MCP events](https://code.claude.com/docs/en/mcp#subscribe-to-events-from-an-mcp-server) (beta) | Needs a local, interactive terminal session, and stops after 20 responses without a message from you. |
| `--print` and the Agent SDK | They script Claude Code, not Desktop. Anthropic's [comparison](https://code.claude.com/docs/en/desktop#coming-from-the-cli) lists scripting and automation as "Not available" in Desktop. |
| [Scheduled tasks](https://code.claude.com/docs/en/desktop-scheduled-tasks) | Run on a clock, each in a new session. |

Two workarounds were considered and not built:

- **A "wait for the next message" tool that Claude calls in a loop.** It uses only supported tool calls, but you have to start it by hand, one turn has to stay open forever, and tool-call timeouts or a finished turn silently make the glasses go deaf.
- **Clicking and typing in Desktop's window, or its private APIs, cookies or session files.** Unsupported and fragile.

## Proof of concept

**Chat** is judged from Anthropic's documentation; the app itself wasn't driven. **Code tab** was tested with the Claude Code CLI in the mode Desktop uses: on the test PC, every Claude Code process that Desktop had started was running with `--input-format stream-json --output-format stream-json` and no channel flag. "Typed" means the prompt went in through that input, as when you press Send.

| | Capability | Chat | Code tab |
|---|---|---|---|
| 1 | Prompt from another program | No, only prefilled | **No** (tested) |
| 2 | Runs without interaction | No | **No** (tested) |
| 3 | Answer sent back | Only if Claude calls a tool in a turn you started | Same: typed prompt → `reply` tool → phone socket works (tested) |
| 4 | Images | When you attach them | Typed: yes (tested) |
| 5 | MCP tools | Yes, in turns you start | Typed: yes (tested) |
| 6 | Skills | Yes, in turns you start | Typed: yes (tested) |
| 7 | Conversation continuity | Within a chat | Yes, by resuming the session (tested) |
| 8 | Memory | Claude's own chat memory | `CLAUDE.md` (tested); auto memory is shared with the CLI per Anthropic's docs |
| 9 | Through the VisionClaude backend | No | **Half**: replies reach the phone, phone messages never reach Claude (tested) |

So items 4–8 are fine. Items 1, 2 and the inbound half of 9 are the blocker.

Repeat the key test after a Desktop or Claude Code update. It takes about a minute and uses a little of your Claude plan:

```bash
cd ClaudeVision/channel
bun install --frozen-lockfile
bun poc/desktop-probe.ts            # or: bun poc/desktop-probe.ts /path/to/claude
```

```
prompt sent by the app's own input → reply on the phone: yes
message from the phone → Claude answers:                no (waited 25 s, turns: 2)
```

If the second line ever says `YES`, a Desktop backend is worth another look.

## Use Desktop alongside the glasses

These use documented Claude Code features. They weren't tested with glasses.

**Continue a glasses conversation in Desktop.** Stop the glasses session first (one conversation can't be open in both), then:

```bash
cd session
claude --desktop --continue
```

It's the same conversation, with its history. To go back to the glasses, close it in Desktop and run `./start.sh --continue`. While it's open in Desktop, the glasses can't reach it.

**Watch or type into the live glasses session.** Start it with [Remote Control](https://code.claude.com/docs/en/remote-control):

```bash
./start.sh --remote-control "Glasses"
```

Claude Code keeps running in the terminal and keeps answering the glasses; the session also shows up at [claude.ai/code](https://claude.ai/code) and in the Claude app. Needs a Claude subscription sign-in.

**Shared setup.** The Code tab and the CLI read the same `CLAUDE.md`, skills, `.mcp.json` and `~/.claude.json`. Servers in `claude_desktop_config.json` load only in Desktop. To use them from the glasses, on macOS or WSL run `claude mcp add-from-claude-desktop`; elsewhere add them with `claude mcp add`.

Don't add the VisionClaude server to `claude_desktop_config.json`. Desktop can start several copies of a server, and this one uses a fixed port.

## Backends

`ClaudeVision/channel/backend.ts` is the one place that decides what answers the phone. Everything the iPhone app sees (WebSocket, HTTP, token, images, speech) stays in `server.ts`.

| `VISIONCLAUDE_BACKEND` | |
|---|---|
| unset or `claude-code` | Claude Code channel (default) |
| `claude-desktop` | Not available. Logs why and uses Claude Code. |
| anything else | Logs the known names and uses Claude Code. |

Set it in the `env` block of the `visionclaude` server in `session/.mcp.json`. `/health` reports the backend in use.

To add one, write a factory and list it in `backends`:

```ts
const myBackend: BackendFactory = ctx => ({
  name: 'my-backend',
  deliver: async ({ text, image }) => { await ctx.reply(await answer(text, image?.path)) },
})
```

`deliver` gets each phone message. `ctx.reply` speaks an answer on the phone; `ctx.notify` sends an MCP notification to the program that started the server.

Tests, which need no Claude account or hardware: `cd ClaudeVision/channel && bun install && bun test`.
