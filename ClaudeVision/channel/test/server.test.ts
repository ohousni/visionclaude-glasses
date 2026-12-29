/** Black-box test of the channel server over MCP stdio, HTTP and WebSocket. Runs on macOS, Linux and Windows. */
import { afterAll, beforeAll, expect, test } from 'bun:test'
import { mkdirSync, mkdtempSync, readFileSync, writeFileSync } from 'fs'
import { tmpdir } from 'os'
import { join } from 'path'
import { Client } from '@modelcontextprotocol/sdk/client/index.js'
import { StdioClientTransport } from '@modelcontextprotocol/sdk/client/stdio.js'

const home = mkdtempSync(join(tmpdir(), 'visionclaude-'))
const state = join(home, '.claude', 'channels', 'visionclaude')
const probe = Bun.serve({ port: 0, fetch: () => new Response() })
const port = probe.port
probe.stop(true)
const base = `http://127.0.0.1:${port}`
const client = new Client({ name: 'test', version: '0' }, { capabilities: {} })
const heard: any[] = []
let token = ''

beforeAll(async () => {
  mkdirSync(state, { recursive: true })
  // Saved by a Windows editor: CRLF line ends.
  writeFileSync(join(state, '.env'), 'OTHER=1\r\nELEVENLABS_API_KEY=test\r\n')
  client.fallbackNotificationHandler = async n => { heard.push(n) }
  await client.connect(new StdioClientTransport({
    command: process.execPath, args: ['run', join(import.meta.dir, '..', 'server.ts')], stderr: 'ignore',
    env: { ...process.env, HOME: home, USERPROFILE: home, VISIONCLAUDE_PORT: String(port), VISIONCLAUDE_NO_BROWSER: '1' } as Record<string, string>,
  }))
  for (let i = 0; i < 50; i++) { try { await fetch(`${base}/health`); break } catch { await Bun.sleep(100) } }
  token = (await (await fetch(`${base}/token`)).json()).token
})
afterAll(() => client.close())

const auth = () => ({ Authorization: `Bearer ${token}` })
const until = async (done: () => unknown) => { for (let i = 0; i < 50 && !done(); i++) await Bun.sleep(100); expect(done()).toBeTruthy() }

test('health needs no token and .env is read with Windows line ends', async () => {
  expect(await (await fetch(`${base}/health`)).json()).toMatchObject({ status: 'ok', mode: 'channel', tts: true, auth: 'required' })
})

test('the token is saved and required', async () => {
  expect(token).toBe(readFileSync(join(state, '.channel-token'), 'utf8'))
  for (const path of ['/ws', '/activity', '/files/x', '/files/..%5C.channel-token']) expect((await fetch(base + path)).status).toBe(401)
  expect((await fetch(`${base}/message`, { method: 'POST', body: '{}' })).status).toBe(401)
  for (const path of ['/files/..%5C.channel-token', '/files/%2e%2e%5C.channel-token']) {
    expect([400, 404]).toContain((await fetch(base + path, { headers: auth() })).status)
  }
})

test('phone message reaches Claude and an edit reaches the phone', async () => {
  const ws = new WebSocket(`ws://127.0.0.1:${port}/ws?token=${token}`)
  const got: any[] = []
  ws.onmessage = e => { got.push(JSON.parse(String(e.data))) }
  await until(() => got.some(m => m.status === 'connected'))
  ws.send(JSON.stringify({ text: 'what is this', source: 'rayban', image: Buffer.from('jpeg').toString('base64') }))
  await until(() => heard.length)
  expect(heard[0].method).toBe('notifications/claude/channel')
  expect(heard[0].params.content).toBe('what is this')
  expect(readFileSync(heard[0].params.meta.file_path, 'utf8')).toBe('jpeg')
  await client.callTool({ name: 'edit_message', arguments: { message_id: 'm1', text: 'a lamp' } })
  await until(() => got.some(m => m.type === 'reply' && m.id === 'm1' && m.text === 'a lamp'))
  ws.close()
})
