import { expect, test } from 'bun:test'
import { mkdtempSync, readFileSync, writeFileSync } from 'fs'
import { tmpdir } from 'os'
import { join } from 'path'
import { forWindows, importServers, readJson, withVisionClaude } from '../session-config'

test('setup keeps other servers and env values the user added', () => {
  const before = {
    mcpServers: {
      sql: { command: 'sql.exe' },
      visionclaude: { command: 'old', args: [], env: { VISIONCLAUDE_TZ: 'Europe/Paris', VISIONCLAUDE_PORT: '1' } },
    },
  }
  const { mcpServers } = withVisionClaude(before, 'C:\\b n\\bun.exe', 'C:\\r\\server.ts', { VISIONCLAUDE_PORT: '2' })
  expect(mcpServers!.sql).toEqual({ command: 'sql.exe' })
  expect(mcpServers!.visionclaude).toEqual({
    command: 'C:\\b n\\bun.exe', args: ['run', 'C:\\r\\server.ts'], env: { VISIONCLAUDE_TZ: 'Europe/Paris', VISIONCLAUDE_PORT: '2' },
  })
})

test('import adds new servers and never replaces one', () => {
  const target = { mcpServers: { email: { command: 'mine' } } }
  const source = {
    mcpServers: {
      email: { command: 'theirs' }, files: { command: 'npx', args: ['-y', 'x'], env: { KEY: 'v' } },
      web: { url: 'https://example.com/mcp' }, visionclaude: { command: 'other' }, odd: {},
    },
  }
  const r = importServers(target, source)
  expect(r.config.mcpServers).toEqual({
    email: { command: 'mine' },
    files: { command: 'cmd', args: ['/c', 'npx', '-y', 'x'], env: { KEY: 'v' } },
    web: { type: 'http', url: 'https://example.com/mcp' },
  } as any)
  expect([r.added, r.kept, r.unsupported]).toEqual([['files', 'web'], ['email', 'visionclaude'], ['odd']])
  expect(importServers(target, source, ['web', 'nope'])).toMatchObject({ added: ['web'], missing: ['nope'] })
})

test('only batch-file commands are wrapped', () => {
  expect(forWindows({ command: 'C:\\t\\run.CMD' }).command).toBe('cmd')
  expect(forWindows({ command: 'python', args: ['a'] })).toEqual({ command: 'python', args: ['a'] })
})

test('command line: BOM is accepted, dry run writes nothing, a broken file is left alone', () => {
  const dir = mkdtempSync(join(tmpdir(), 'vc test '))
  const from = join(dir, 'desktop.json')
  const mcp = join(dir, '.mcp.json')
  writeFileSync(from, '\uFEFF{"mcpServers":{"a":{"command":"a"}}}')
  const run = (...extra: string[]) =>
    Bun.spawnSync([process.execPath, join(import.meta.dir, '..', 'session-config.ts'), 'import', '--session', dir, '--from', from, ...extra]).exitCode
  expect(run('--dry-run')).toBe(0)
  expect(readJson(mcp)).toEqual({})
  expect(run()).toBe(0)
  expect(readJson(mcp)).toEqual({ mcpServers: { a: { command: 'a' } } })
  writeFileSync(mcp, '{broken')
  expect(run()).toBe(1)
  expect(readFileSync(mcp, 'utf8')).toBe('{broken')
})
