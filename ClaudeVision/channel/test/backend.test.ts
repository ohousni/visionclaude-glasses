import { describe, expect, test } from 'bun:test'
import { createBackend, type BackendContext, type BackendFactory } from '../backend'

function context() {
  const sent: { method: string; params: Record<string, unknown> }[] = []
  const replies: string[] = []
  const logs: string[] = []
  const ctx: BackendContext = {
    notify: async n => { sent.push(n) },
    reply: async t => { replies.push(t); return 'sent' },
    log: m => { logs.push(m) },
  }
  return { ctx, sent, replies, logs }
}
const message = { id: 'm1', text: 'hello', source: 'rayban' as const }

describe('backend selection', () => {
  test.each([undefined, '', '  ', 'claude-code', 'Claude-Code'])('%p uses Claude Code without a warning', name => {
    const { ctx, logs } = context()
    expect(createBackend(name, ctx).name).toBe('claude-code')
    expect(logs).toEqual([])
  })

  test('claude-desktop explains why and keeps Claude Code running', async () => {
    const { ctx, sent, logs } = context()
    const backend = createBackend('claude-desktop', ctx)
    expect(backend.name).toBe('claude-code')
    expect(logs[0]).toContain('CLAUDE_DESKTOP.md')
    await backend.deliver(message)
    expect(sent).toHaveLength(1)
  })

  test.each(['nope', 'constructor'])('unknown name %p lists the known ones', name => {
    const { ctx, logs } = context()
    expect(createBackend(name, ctx).name).toBe('claude-code')
    expect(logs[0]).toContain('known backends: claude-code')
  })

  test('a new backend can answer the phone itself', async () => {
    const { ctx, sent, replies } = context()
    const echo: BackendFactory = c => ({ name: 'echo', deliver: async m => { await c.reply(`echo ${m.text}`) } })
    await createBackend('echo', ctx, { echo }).deliver(message)
    expect(replies).toEqual(['echo hello'])
    expect(sent).toEqual([])
  })
})

describe('Claude Code backend', () => {
  test('keeps the channel event format', async () => {
    const { ctx, sent } = context()
    await createBackend(undefined, ctx).deliver({ ...message, image: { path: '/tmp/a.jpg', name: 'a.jpg' } })
    const { method, params } = sent[0] as { method: string; params: { content: string; meta: Record<string, string> } }
    expect(method).toBe('notifications/claude/channel')
    expect(params.content).toBe('hello')
    const { ts, ...meta } = params.meta
    expect(Number.isNaN(Date.parse(ts))).toBe(false)
    expect(meta).toEqual({ chat_id: 'rayban', message_id: 'm1', user: 'phone', source: 'rayban', file_path: '/tmp/a.jpg' })
  })

  test('labels image-only and empty messages', async () => {
    const { ctx, sent } = context()
    const backend = createBackend(undefined, ctx)
    await backend.deliver({ ...message, text: '', image: { path: 'a', name: 'a' } })
    await backend.deliver({ ...message, text: '' })
    expect(sent.map(s => s.params.content)).toEqual(['(image from rayban)', '(empty)'])
  })
})
