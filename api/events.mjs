import { relay } from '../lib/events.mjs'

const respond = status => new Response(null, { status })

export default {
  async fetch(request) {
    if (request.method !== 'POST') return respond(405)
    if (request.headers.get('origin') !== new URL(request.url).origin ||
        request.headers.get('content-type') !== 'application/json') return respond(403)
    const chunks = []
    let size = 0, event
    try {
      for await (const chunk of request.body ?? []) {
        size += chunk.byteLength
        if (size > 3072) return respond(413)
        chunks.push(chunk)
      }
      event = JSON.parse(Buffer.concat(chunks).toString('utf8'))
    } catch {
      return respond(400)
    }
    // Downloads are counted by /download itself. The log checks everything else.
    if (!event || event.kind === 'download') return respond(400)
    try {
      const status = await relay(request, event)
      return respond([204, 400].includes(status) ? status : 503)
    } catch {
      return respond(503)
    }
  }
}
