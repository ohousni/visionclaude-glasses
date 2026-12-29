/** Settings file, saved token and Windows-style paths, against the real channel server. */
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
let token = ''

beforeAll(async () => {
  mkdirSync(state, { recursive: true })
  // Saved by a Windows editor: CRLF line ends.
  writeFileSync(join(state, '.env'), 'OTHER=1\r\nELEVENLABS_API_KEY=test\r\n')
  const env = { ...process.env, HOME: home, USERPROFILE: home, VISIONCLAUDE_PORT: String(port), VISIONCLAUDE_NO_BROWSER: '1' } as Record<string, string>
  delete env.ELEVENLABS_API_KEY
  await client.connect(new StdioClientTransport({
    command: process.execPath, args: ['run', join(import.meta.dir, '..', 'server.ts')], stderr: 'ignore', env,
  }))
  for (let i = 0; i < 50; i++) { try { await fetch(`${base}/health`); break } catch { await Bun.sleep(100) } }
  token = (await (await fetch(`${base}/token`)).json()).token
}, 20_000)
afterAll(() => client.close())

test('.env is read with Windows line ends', async () => {
  expect(await (await fetch(`${base}/health`)).json()).toMatchObject({ status: 'ok', mode: 'channel', tts: true, auth: 'required' })
})

test('the generated token is saved, and backslash paths cannot reach it', async () => {
  expect(token).toBe(readFileSync(join(state, '.channel-token'), 'utf8'))
  for (const path of ['/files/..%5C.channel-token', '/files/%2e%2e%5C.channel-token']) {
    expect((await fetch(base + path)).status).toBe(401)
    expect([400, 404]).toContain((await fetch(base + path, { headers: { Authorization: `Bearer ${token}` } })).status)
  }
})
