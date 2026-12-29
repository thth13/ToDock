import { getDownloadUrl } from '@vercel/blob'
import { logDownload } from '../lib/events.mjs'
import { latestRelease } from '../lib/releases.mjs'

const headers = { 'Cache-Control': 'no-store' }

export default {
  async fetch(request) {
    if (!['GET', 'HEAD'].includes(request.method)) {
      return new Response(null, { status: 405, headers: { ...headers, Allow: 'GET, HEAD' } })
    }
    try {
      const params = new URL(request.url).searchParams
      const signal = AbortSignal.timeout(8000)
      const latest = await latestRelease({ abortSignal: signal })
      if (!latest?.notarized && params.has('info')) {
        console.warn('Release unavailable', latest ? 'Manifest missing notarization flag' : 'No releases/latest.json')
        return Response.json({ version: null }, { headers })
      }
      if (!latest?.notarized) throw Error('No release')
      const { version, sha256, base } = latest
      const dmg = new URL('ToDock-' + version + '.dmg', base).href
      const installer = getDownloadUrl(dmg)
      const checksum = getDownloadUrl(dmg + '.sha256')
      const location = params.has('checksum') ? checksum : installer
      const info = params.has('info')
      // Check public access without streaming the installer through the function.
      await Promise.all((info ? [installer, checksum] : [location]).map(async url => {
        const response = await fetch(url, { method: 'HEAD', signal, redirect: 'error', cache: 'no-store' })
        if (!response.ok || response.headers.get('content-length') === '0') throw Error('Missing file')
      }))
      if (info) return Response.json({ version, sha256, installer }, { headers })
      if (request.method === 'GET' && !params.has('checksum')) await logDownload(request, version)
      return new Response(null, { status: 307, headers: { ...headers, Location: location } })
    } catch (error) {
      console.error('Download unavailable', error.name, error.message === 'Missing file' ? 'Missing installer or checksum' : 'Release lookup failed')
      return new Response('ToDock download is currently unavailable. Please try again later.', {
        status: 503, headers: {
          ...headers, 'Retry-After': '60',
          // Says which setting to look at, never its value.
          'X-Reason': !process.env.BLOB_READ_WRITE_TOKEN ? 'no BLOB_READ_WRITE_TOKEN, have: ' + (Object.keys(process.env).filter(name => /BLOB|READ_WRITE/.test(name)).join(' ') || 'none') : error.name
        }
      })
    }
  }
}
