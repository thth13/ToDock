// Visits and downloads go into the activity log shared with MacSeason, under the
// project "todock". Its server writes them, so this site needs no database key.
const log = 'https://www.macseason.net/api/events'

/** Relays one event for the visitor behind `request`. Resolves to an HTTP status. */
export async function relay(request, event, timeout = 6000) {
  // Local runs and previews must not count.
  if (process.env.VERCEL_ENV !== 'production') return 204
  const response = await fetch(log, {
    method: 'POST', redirect: 'error', signal: AbortSignal.timeout(timeout),
    headers: {
      'Content-Type': 'application/json',
      'X-Site-Project': 'todock',
      'X-Site-Country': request.headers.get('x-vercel-ip-country') || '',
      'X-MacSeason-WebDriver': request.headers.get('x-webdriver') === '1' ? '1' : '0',
      'User-Agent': request.headers.get('user-agent') || 'none'
    },
    body: JSON.stringify(event)
  })
  return response.status
}

/** Counts a download where it happens, so links from other places count too. */
export async function logDownload(request, version) {
  if (/prefetch|prerender/.test(request.headers.get('sec-purpose') || request.headers.get('purpose') || '')) return
  const [, visit = crypto.randomUUID(), from] =
    request.headers.get('cookie')?.match(/(?:^|; )td_visit=([a-f0-9-]{36})\|([a-z0-9.-]{0,253})(?:;|$)/) || []
  const visitor = request.headers.get('cookie')?.match(/(?:^|; )td_visitor=([a-f0-9-]{36})(?:;|$)/)?.[1]
  let referrer = from
  if (referrer === undefined) {
    try {
      const host = new URL(request.headers.get('referer')).hostname
      if (host !== new URL(request.url).hostname) referrer = host
    } catch { /* Direct or withheld. */ }
  }
  try {
    const status = await relay(request, { visit, visitor, kind: 'download', page: 'index', control: version, referrer }, 2500)
    if (status !== 204) console.error('Download not counted', status)
  } catch (error) {
    // The visitor gets the installer either way.
    console.error('Download not counted', error.name)
  }
}
