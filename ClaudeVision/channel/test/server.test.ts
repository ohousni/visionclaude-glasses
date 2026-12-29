/**
 * Runs the real server as Claude Code would (MCP over stdio) with a simulated phone
 * (HTTP + WebSocket). No Claude, iPhone or glasses involved.
 */
import { afterAll, beforeAll, expect, test } from 'bun:test'
import { Client } from '@modelcontextprotocol/sdk/client/index.js'
import { StdioClientTransport } from '@modelcontextprotocol/sdk/client/stdio.js'
import { existsSync, mkdtempSync, readFileSync, rmSync } from 'fs'
import { tmpdir } from 'os'
import { join } from 'path'

const TOKEN = 'test-token-0123456789'
const auth = { authorization: `Bearer ${TOKEN}` }
const home = mkdtempSync(join(tmpdir(), 'visionclaude-test-'))
type Event = { content: string; meta: Record<string, string> }
const events: Event[] = []
const phone: { type: string; text?: string; id?: string; status?: string }[] = []
let base = ''
let client: Client
let ws: WebSocket

async function until<T>(get: () => T | undefined | false): Promise<T> {
  for (let i = 0; i < 200; i++) {
    const v = get()
    if (v) return v
    await Bun.sleep(25)
  }
  throw new Error('timed out')
}

beforeAll(async () => {
  const probe = Bun.serve({ port: 0, fetch: () => new Response() })
  const port = probe.port
  await probe.stop(true)
  base = `http://127.0.0.1:${port}`
  client = new Client({ name: 'test', version: '1' })
  client.fallbackNotificationHandler = async n => {
    if (n.method === 'notifications/claude/channel') events.push(n.params as unknown as Event)
  }
  await client.connect(new StdioClientTransport({
    command: process.execPath,
    args: ['run', join(import.meta.dir, '..', 'server.ts')],
    stderr: 'ignore',
    env: {
      ...process.env as Record<string, string>,
      HOME: home, USERPROFILE: home,
      VISIONCLAUDE_PORT: String(port), VISIONCLAUDE_HOST: '127.0.0.1', VISIONCLAUDE_TOKEN: TOKEN,
      VISIONCLAUDE_NO_BROWSER: '1', ELEVENLABS_API_KEY: '',
    },
  }))
  for (let i = 0; i < 200; i++) {
    if (await fetch(`${base}/health`).then(r => r.ok, () => false)) break
    await Bun.sleep(25)
  }
  ws = new WebSocket(`${base.replace('http', 'ws')}/ws?token=${TOKEN}`)
  ws.onmessage = e => phone.push(JSON.parse(String(e.data)))
  await until(() => phone.find(m => m.status === 'connected'))
}, 20_000)

afterAll(async () => {
  ws?.close()
  await client?.close()
  rmSync(home, { recursive: true, force: true })
})

test('declares the Claude Code channel and the reply tools', async () => {
  expect(client.getServerCapabilities()?.experimental).toHaveProperty(['claude/channel'])
  expect((await client.listTools()).tools.map(t => t.name)).toEqual(['reply', 'edit_message'])
})

test('requires the token', async () => {
  for (const path of ['/ws', '/message', '/upload', '/activity', '/files/x'])
    expect((await fetch(base + path, { method: path === '/message' || path === '/upload' ? 'POST' : 'GET' })).status).toBe(401)
})

test('text over HTTP and WebSocket reaches the session', async () => {
  const res = await fetch(`${base}/message`, { method: 'POST', headers: auth, body: JSON.stringify({ id: 'h1', text: 'over http' }) })
  expect(await res.json()).toMatchObject({ ok: true, id: 'h1' })
  ws.send(JSON.stringify({ id: 'w1', text: 'over ws', source: 'rayban' }))
  expect((await until(() => events.find(e => e.meta.message_id === 'h1'))).content).toBe('over http')
  expect((await until(() => events.find(e => e.meta.message_id === 'w1'))).meta.source).toBe('rayban')
})

test('an uploaded image is saved and its path passed on', async () => {
  const form = new FormData()
  form.set('id', 'i1'); form.set('text', 'what is this'); form.set('source', 'rayban')
  form.set('image', new File([new Uint8Array([1, 2, 3])], 'frame.jpg'))
  expect((await fetch(`${base}/upload`, { method: 'POST', headers: auth, body: form })).status).toBe(204)
  const { file_path } = (await until(() => events.find(e => e.meta.message_id === 'i1'))).meta
  expect(existsSync(file_path)).toBe(true)
  expect([...readFileSync(file_path)]).toEqual([1, 2, 3])
})

test('reply and edit_message reach the phone', async () => {
  const result = await client.callTool({ name: 'reply', arguments: { text: 'hi there' } })
  const reply = await until(() => phone.find(m => m.text === 'hi there'))
  expect(result.content).toEqual([{ type: 'text', text: `sent ${reply.id}` }])
  await client.callTool({ name: 'edit_message', arguments: { message_id: reply.id, text: 'edited' } })
  expect((await until(() => phone.find(m => m.text === 'edited'))).id).toBe(reply.id)
})
