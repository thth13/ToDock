// The site's functions with a stand-in for Vercel Blob: nothing leaves this Mac.
import assert from 'node:assert/strict'
import { mock, test } from 'node:test'

class BlobNotFoundError extends Error {}
let manifest = null, missing = false
const base = 'https://store.public.blob.vercel-storage.com/todock/releases/'
mock.module('@vercel/blob', { namedExports: {
  BlobNotFoundError, getDownloadUrl: url => url + '?download=1',
  head: async path => { if (!manifest) throw new BlobNotFoundError(); assert.equal(path, 'todock/releases/latest.json'); return { url: base + 'latest.json', etag: 'abc' } }
} })
globalThis.fetch = async (url, options = {}) => options.method === 'HEAD'
  ? new Response(null, { status: missing ? 404 : 200, headers: { 'content-length': '10' } })
  : Response.json(manifest)
const download = (await import('../api/download.mjs')).default, feed = (await import('../api/appcast.mjs')).default
const get = (api, query = '', method = 'GET') => api.fetch(new Request('https://site.test/' + query, { method }))
const good = { version: '1.1.0', sha256: 'a'.repeat(64), notarized: true, update: { build: 2, size: 123, signature: 'A'.repeat(86) + '==', publicKey: 'B'.repeat(43) + '=' } }

test('before the first release', async () => {
  manifest = null
  assert.deepEqual(await (await get(download, '?info')).json(), { version: null })
  assert.equal((await get(download)).status, 503)
  assert.equal((await get(feed)).status, 503)
})
test('a release', async () => {
  manifest = good
  const file = await get(download)
  assert.equal(file.status, 307)
  assert.equal(file.headers.get('location'), base + 'ToDock-1.1.0.dmg?download=1')
  assert.equal((await (await get(download, '?info')).json()).version, '1.1.0')
  const xml = await (await get(feed)).text()
  for (const part of ['<sparkle:version>2<', '<sparkle:shortVersionString>1.1.0<', base + 'ToDock-1.1.0.dmg"', 'length="123"']) assert.ok(xml.includes(part), part)
})
test('nothing unchecked or broken is offered', async () => {
  manifest = { ...good, notarized: false }
  assert.equal((await get(feed)).status, 503); assert.equal((await get(download)).status, 503)
  manifest = { ...good, version: '1.1.0"><x' }
  assert.equal((await get(feed)).status, 503); assert.equal((await get(download)).status, 503)
  manifest = good; missing = true
  assert.equal((await get(download)).status, 503); missing = false
  assert.equal((await get(download, '', 'POST')).status, 405)
})
