import { appcast, latestRelease } from '../lib/releases.mjs'

const headers = { 'Cache-Control': 'no-store' }

export default {
  async fetch(request) {
    if (!['GET', 'HEAD'].includes(request.method)) {
      return new Response(null, { status: 405, headers: { ...headers, Allow: 'GET, HEAD' } })
    }
    try {
      const release = await latestRelease()
      if (!release?.notarized) return new Response(null, { status: 503, headers })
      // Point to the immutable file even if another release goes live during download.
      const xml = appcast({ ...release, dmg: new URL('ToDock-' + release.version + '.dmg', release.base).href })
      return new Response(request.method === 'HEAD' ? null : xml, {
        headers: { ...headers, 'Content-Type': 'application/rss+xml; charset=utf-8' }
      })
    } catch (error) {
      console.error('Appcast unavailable', error.name)
      return new Response(null, { status: 503, headers })
    }
  }
}
