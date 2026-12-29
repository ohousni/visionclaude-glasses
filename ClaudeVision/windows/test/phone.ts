/** Plays the iPhone app in the script tests: phone.ts <url> <token file> [crash] */
import { readFileSync } from 'fs'

const [url, tokenFile, crash] = process.argv.slice(2)
const headers = { Authorization: `Bearer ${readFileSync(tokenFile, 'utf8').trim()}` }
const check = (ok: unknown, what: string) => { if (!ok) { console.error(`phone: ${what}`); process.exit(1) } }

if (crash) {
  await fetch(`${url}/message`, { method: 'POST', headers, body: JSON.stringify({ text: 'crash' }) })
  process.exit(0)
}
check((await fetch(`${url}/ws`)).status === 401, 'a connection without the token must be refused')
const ws = new WebSocket(url.replace('http', 'ws') + '/ws', { headers } as any)
const replies: string[] = []
ws.onmessage = e => { const m = JSON.parse(String(e.data)); if (m.type === 'reply') replies.push(m.text) }
await new Promise((resolve, reject) => { ws.onopen = resolve; ws.onerror = reject })
const reply = async (text: string) => {
  for (let i = 0; i < 100 && !replies.includes(text); i++) await Bun.sleep(100)
  check(replies.includes(text), `no reply "${text}", got ${JSON.stringify(replies)}`)
}
ws.send(JSON.stringify({ text: 'hello', source: 'rayban' }))
await reply('heard hello')
const form = new FormData()
form.set('text', 'look'); form.set('source', 'rayban'); form.set('image', new File([new Uint8Array(1234)], 'frame.jpg'))
check((await fetch(`${url}/upload`, { method: 'POST', headers, body: form })).status === 204, 'upload failed')
await reply('heard look with image 1234')
process.exit(0)
