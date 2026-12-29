#!/usr/bin/env bun
/**
 * Writes the session/ launch folder and imports MCP servers from Claude Desktop.
 * Used by setup.ps1 and import-desktop-mcp.ps1, which stay free of JSON editing.
 */
import { copyFileSync, existsSync, mkdirSync, readFileSync, writeFileSync } from 'fs'
import { join } from 'path'
import { parseArgs } from 'util'

type McpServer = { command?: string; args?: string[]; env?: Record<string, string>; type?: string; url?: string; [key: string]: unknown }
export type McpConfig = { mcpServers?: Record<string, McpServer>; [key: string]: unknown }

/** Set the visionclaude entry; every other server, and env values you added to this one, stay. */
export function withVisionClaude(config: McpConfig, bun: string, server: string, env: Record<string, string>): McpConfig {
  const old = config.mcpServers?.visionclaude
  const merged = { ...old?.env, ...env }
  const entry: McpServer = { ...old, command: bun, args: ['run', server] }
  if (Object.keys(merged).length) entry.env = merged
  return { ...config, mcpServers: { ...config.mcpServers, visionclaude: entry } }
}

/** Claude Code starts programs directly, so npx and other batch files need cmd on Windows. */
export function forWindows(server: McpServer): McpServer {
  if (!server.command || !/^(npx|npm|pnpm|yarn)$|\.(cmd|bat)$/i.test(server.command)) return server
  return { ...server, command: 'cmd', args: ['/c', server.command, ...(server.args ?? [])] }
}

export function importServers(target: McpConfig, source: McpConfig, only?: string[]) {
  const existing = target.mcpServers ?? {}
  const added: Record<string, McpServer> = {}
  const kept: string[] = []
  const unsupported: string[] = []
  for (const [name, server] of Object.entries(source.mcpServers ?? {})) {
    if (only && !only.includes(name)) continue
    if (Object.hasOwn(existing, name) || name === 'visionclaude') kept.push(name)
    else if (server?.command) added[name] = forWindows(server)
    else if (server?.url) added[name] = { type: 'http', ...server }
    else unsupported.push(name)
  }
  const missing = (only ?? []).filter(name => !Object.hasOwn(source.mcpServers ?? {}, name))
  return { config: { ...target, mcpServers: { ...existing, ...added } }, added: Object.keys(added), kept, unsupported, missing }
}

/** Reads JSON with or without a BOM. A broken file is an error, so it is never overwritten. */
export function readJson(path: string): McpConfig {
  if (!existsSync(path)) return {}
  try {
    const value = JSON.parse(readFileSync(path, 'utf8').replace(/^\uFEFF/, ''))
    if (value && typeof value === 'object' && !Array.isArray(value)) return value
  } catch {}
  throw new Error(`${path} is not a valid JSON object. Fix it or move it away, then try again.`)
}

function save(path: string, config: McpConfig) {
  const text = JSON.stringify(config, null, 2) + '\n'
  if (existsSync(path)) {
    if (readFileSync(path, 'utf8') === text) return
    copyFileSync(path, `${path}.bak`)
  }
  writeFileSync(path, text)
}

function main() {
  const { positionals, values } = parseArgs({
    allowPositionals: true,
    options: {
      session: { type: 'string' }, bun: { type: 'string' }, server: { type: 'string' }, template: { type: 'string' },
      port: { type: 'string' }, host: { type: 'string' }, from: { type: 'string' }, only: { type: 'string' },
      'dry-run': { type: 'boolean' },
    },
  })
  const need = (key: 'session' | 'bun' | 'server' | 'template' | 'from') => values[key] ?? (() => { throw new Error(`--${key} is required`) })()
  const session = need('session')
  const mcpFile = join(session, '.mcp.json')

  if (positionals[0] === 'write') {
    const env: Record<string, string> = {}
    if (values.port) env.VISIONCLAUDE_PORT = values.port
    if (values.host) env.VISIONCLAUDE_HOST = values.host
    const config = withVisionClaude(readJson(mcpFile), need('bun'), need('server'), env)
    mkdirSync(join(session, '.claude'), { recursive: true })
    save(mcpFile, config)
    // Same defaults as setup.sh: only VisionClaude's reply tools are pre-approved.
    const settings = join(session, '.claude', 'settings.local.json')
    if (!existsSync(settings)) {
      save(settings, {
        enabledMcpjsonServers: ['visionclaude'],
        permissions: { allow: ['mcp__visionclaude__reply', 'mcp__visionclaude__edit_message', 'Read(~/.claude/channels/visionclaude/**)'] },
      })
    }
    const instructions = join(session, 'CLAUDE.md')
    if (!existsSync(instructions)) copyFileSync(need('template'), instructions)
  } else if (positionals[0] === 'import') {
    const result = importServers(readJson(mcpFile), readJson(need('from')), values.only?.split(',').map(name => name.trim()))
    const report = (label: string, names: string[]) => { if (names.length) console.log(`  ${label}: ${names.join(', ')}`) }
    report(values['dry-run'] ? 'Would import' : 'Imported', result.added)
    report('Kept yours, not replaced', result.kept)
    report('Skipped, no command or url', result.unsupported)
    report('Not in Claude Desktop', result.missing)
    if (!result.added.length) console.log('  Nothing to import.')
    else if (!values['dry-run']) {
      mkdirSync(session, { recursive: true })
      save(mcpFile, result.config)
    }
  } else throw new Error('Use: session-config.ts write|import')
}

if (import.meta.main) {
  try { main() } catch (e) {
    console.error(`  ${e instanceof Error ? e.message : e}`)
    process.exit(1)
  }
}
