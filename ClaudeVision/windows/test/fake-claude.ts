/**
 * Stand-in for Claude Code in the script tests; it never contacts Anthropic. It shows the
 * development-channel prompt, waits for Enter, starts the server from .mcp.json as Claude Code
 * does, and answers every channel message through the reply tool.
 */
import { appendFileSync, readFileSync } from 'fs'
import { Client } from '../../channel/node_modules/@modelcontextprotocol/sdk/dist/esm/client/index.js'
import { StdioClientTransport } from '../../channel/node_modules/@modelcontextprotocol/sdk/dist/esm/client/stdio.js'

if (process.argv.includes('--version')) { console.log('0.0.0 (fake Claude Code)'); process.exit(0) }
appendFileSync('fake-claude.log', JSON.stringify(process.argv.slice(2)) + '\n')
if (!process.stdin.isTTY) { appendFileSync('fake-claude.log', 'no terminal\n'); process.exit(3) }

console.log('\x1b[2J\x1b[H WARNING: Loading development channels\n\n > 1. I am using this for local development\n   2. Exit\n')
process.stdin.setRawMode(true)
for await (const chunk of process.stdin) if (chunk.toString().includes('\r')) break

const { command, args, env } = JSON.parse(readFileSync('.mcp.json', 'utf8')).mcpServers.visionclaude
const client = new Client({ name: 'fake-claude', version: '0' }, { capabilities: {} })
client.fallbackNotificationHandler = async (n: any) => {
  if (n.method !== 'notifications/claude/channel') return
  const { content, meta } = n.params
  if (content === 'crash') process.exit(7)
  await client.callTool({ name: 'reply', arguments: { text: `heard ${content}${meta.file_path ? ` with image ${readFileSync(meta.file_path).length}` : ''}` } })
}
await client.connect(new StdioClientTransport({ command, args, env: { ...process.env, ...env } as Record<string, string>, stderr: 'ignore' }))
setInterval(() => {}, 1000)
