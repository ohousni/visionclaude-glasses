/**
 * Backends: what answers a message from the phone.
 *
 * server.ts owns everything the iPhone app sees (WebSocket, HTTP, token, images,
 * TTS, logs). A backend only gets the message to an assistant. To add one, write a
 * factory, list it in `backends`, and select it with VISIONCLAUDE_BACKEND. The
 * iPhone app doesn't change.
 */

export type InboundMessage = {
  id: string
  text: string
  source: 'iphone' | 'rayban'
  image?: { path: string; name: string }
}

export type BackendContext = {
  /** Send an MCP notification to the client that started this server. */
  notify(notification: { method: string; params: Record<string, unknown> }): Promise<void>
  /** Send an answer to the phone (spoken, logged). For backends that get the answer back themselves. */
  reply(text: string): Promise<string>
  log(msg: string): void
}

export type Backend = { name: string; deliver(message: InboundMessage): Promise<void> }
export type BackendFactory = (ctx: BackendContext) => Backend

export const DEFAULT_BACKEND = 'claude-code'

/** Claude Code (default): push a channel event. Claude answers with the `reply` tool. */
const claudeCode: BackendFactory = ctx => ({
  name: 'claude-code',
  deliver: ({ id, text, source, image }) => ctx.notify({
    method: 'notifications/claude/channel',
    params: {
      content: text || (image ? `(image from ${source})` : '(empty)'),
      meta: {
        chat_id: source,
        message_id: id,
        user: 'phone',
        source,
        ts: new Date().toISOString(),
        ...(image ? { file_path: image.path } : {}),
      },
    },
  }),
})

export const backends: Record<string, BackendFactory> = {
  'claude-code': claudeCode,
}

/** Names people may reasonably try, and why they can't work. */
const unavailable: Record<string, string> = {
  'claude-desktop': 'Claude Desktop has no supported way to receive prompts from another program (see ClaudeVision/docs/CLAUDE_DESKTOP.md)',
}

/** Unknown or unavailable names fall back to Claude Code, so the glasses keep working. */
export function createBackend(
  requested: string | undefined,
  ctx: BackendContext,
  available: Record<string, BackendFactory> = backends,
): Backend {
  const name = requested?.trim().toLowerCase() || DEFAULT_BACKEND
  if (Object.hasOwn(available, name)) return available[name](ctx)
  const why = Object.hasOwn(unavailable, name) ? unavailable[name] : `known backends: ${Object.keys(available).join(', ')}`
  ctx.log(`⚠️ backend "${name}" is not available: ${why}. Using ${DEFAULT_BACKEND}.`)
  return backends[DEFAULT_BACKEND](ctx)
}
