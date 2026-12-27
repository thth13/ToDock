import { BlobNotFoundError, head } from '@vercel/blob'

// Own folder, so several HutoFlow apps can share one store.
export const folder = 'todock/releases/'
export const manifestPath = folder + 'latest.json'

export async function findBlob(path, options) {
  try {
    return await head(path, options)
  } catch (error) {
    if (error instanceof BlobNotFoundError) return null
    throw error
  }
}

export async function latestRelease(options = {}) {
  const manifest = await findBlob(manifestPath, options)
  if (!manifest) return null

  // Key the public CDN request by the current revision of the mutable manifest.
  const url = new URL(manifest.url)
  url.searchParams.set('revision', manifest.etag)
  const response = await fetch(url, {
    redirect: 'error', cache: 'no-store', signal: options.abortSignal || AbortSignal.timeout(10000)
  })
  if (!response.ok) throw Error('Не удалось прочитать ' + manifestPath)
  const { version, sha256, notarized, update } = await response.json()
  if (typeof version !== 'string' || !/^\d+\.\d+\.\d+$/.test(version) ||
      typeof sha256 !== 'string' || !/^[a-f0-9]{64}$/.test(sha256) ||
      !Number.isSafeInteger(update?.build) || update.build < 1 ||
      !Number.isSafeInteger(update.size) || update.size < 1 ||
      typeof update.signature !== 'string' || !/^[A-Za-z0-9+/]{86}==$/.test(update.signature) ||
      typeof update.publicKey !== 'string' || !/^[A-Za-z0-9+/]{43}=$/.test(update.publicKey)) {
    throw Error('Некорректный файл ' + manifestPath)
  }
  return { version, sha256, update, notarized: notarized === true, etag: manifest.etag, base: new URL('.', url) }
}

/** The feed Sparkle reads inside the app. */
export function appcast({ version, update, dmg }) {
  return `<?xml version="1.0" encoding="utf-8"?>
<rss version="2.0" xmlns:sparkle="http://www.andymatuschak.org/xml-namespaces/sparkle">
  <channel>
    <title>ToDock</title>
    <item>
      <title>ToDock ${version}</title>
      <sparkle:version>${update.build}</sparkle:version>
      <sparkle:shortVersionString>${version}</sparkle:shortVersionString>
      <sparkle:minimumSystemVersion>14.0</sparkle:minimumSystemVersion>
      <enclosure url="${dmg.replaceAll('&', '&amp;')}" length="${update.size}" type="application/octet-stream" sparkle:edSignature="${update.signature}"/>
    </item>
  </channel>
</rss>`
}
