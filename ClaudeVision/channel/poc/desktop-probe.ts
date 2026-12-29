#!/usr/bin/env bun
/**
 * Can a message from the phone start a turn in the kind of session Claude Desktop runs?
 *
 * Desktop's Code tab runs Claude Code with `--input-format stream-json --output-format
 * stream-json`. This starts the CLI the same way, with the real channel server, then:
 *   1. sends a prompt on stdin (what Desktop does when you press Send)  → expect a reply on the phone
 *   2. sends a message from the phone                                  → does Claude answer?
 * It approximates Desktop; it doesn't drive the app. Uses a little of your Claude plan.
 *
 *   bun poc/desktop-probe.ts [path to claude]
 */
import { mkdtempSync, rmSync, writeFileSync } from 'fs'
import { tmpdir } from 'os'
import { join } from 'path'

const WAIT_MS = 25_000
const PORT = 18795
const TOKEN = crypto.randomUUID()
const dir = mkdtempSync(join(tmpdir(), 'visionclaude-probe-'))
const config = join(dir, 'mcp.json')
writeFileSync(config, JSON.stringify({ mcpServers: { visionclaude: {
  command: process.execPath,
  args: ['run', join(import.meta.dir, '..', 'server.ts')],
  env: { HOME: dir, USERPROFILE: dir, VISIONCLAUDE_PORT: String(PORT), VISIONCLAUDE_HOST: '127.0.0.1', VISIONCLAUDE_TOKEN: TOKEN, VISIONCLAUDE_NO_BROWSER: '1' },
} } }))

const claude = Bun.spawn([
  process.argv[2] ?? 'claude', '-p', '--input-format', 'stream-json', '--output-format', 'stream-json', '--verbose',
  '--model', 'haiku', '--mcp-config', config, '--strict-mcp-config', '--allowedTools', 'mcp__visionclaude__reply',
  '--dangerously-load-development-channels', 'server:visionclaude',
], { cwd: dir, stdin: 'pipe', stdout: 'pipe', stderr: 'inherit' })

let turns = 0
void (async () => {
  let buffer = ''
  const decoder = new TextDecoder()
  for await (const chunk of claude.stdout) {
    buffer += decoder.decode(chunk, { stream: true })
    const lines = buffer.split('\n')
    buffer = lines.pop() ?? ''
    for (const line of lines) if (line.includes('"type":"result"')) turns++
  }
})()

const heard: string[] = []
async function until(ok: () => boolean, ms: number) {
  for (const end = Date.now() + ms; Date.now() < end; await Bun.sleep(100)) if (ok()) return true
  return ok()
}
const ask = (word: string) => `Call the visionclaude reply tool with exactly this text: ${word}`

let failed = false
try {
  claude.stdin.write(JSON.stringify({ type: 'user', message: { role: 'user', content: 'Say ok.' } }) + '\n')
  claude.stdin.flush()
  if (!await until(() => turns >= 1, 60_000)) throw new Error('Claude Code did not answer')
  const ws = new WebSocket(`ws://127.0.0.1:${PORT}/ws?token=${TOKEN}`)
  ws.onmessage = e => { const m = JSON.parse(String(e.data)); if (m.type === 'reply') heard.push(m.text) }
  if (!await until(() => ws.readyState === WebSocket.OPEN, 5_000)) throw new Error('channel server not reachable')

  claude.stdin.write(JSON.stringify({ type: 'user', message: { role: 'user', content: ask('TYPED') } }) + '\n')
  claude.stdin.flush()
  const typed = await until(() => heard.includes('TYPED'), 60_000)
  await until(() => turns >= 2, 30_000)

  await fetch(`http://127.0.0.1:${PORT}/message`, {
    method: 'POST', headers: { authorization: `Bearer ${TOKEN}` }, body: JSON.stringify({ text: ask('SPOKEN') }),
  })
  const spoken = await until(() => heard.includes('SPOKEN'), WAIT_MS)
  console.log(`prompt sent by the app's own input → reply on the phone: ${typed ? 'yes' : 'NO'}`)
  console.log(`message from the phone → Claude answers:                ${spoken ? 'YES' : `no (waited ${WAIT_MS / 1000} s, turns: ${turns})`}`)
  failed = !typed
} finally {
  claude.stdin.end()
  claude.kill()
  await claude.exited
  try { rmSync(dir, { recursive: true, force: true }) } catch {}
}
process.exit(failed ? 1 : 0)
