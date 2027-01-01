// The same visit log as macseason.net/events.js. No names, addresses or typed text.
(() => {
  function start() {
    if (location.protocol !== 'https:' || !crypto.randomUUID) return
    let source = ''
    try {
      const url = new URL(document.referrer)
      if (['https:', 'http:'].includes(url.protocol)) source = url.hostname
    } catch { /* Direct or withheld. */ }
    const external = source && source !== location.hostname
    let previous
    try {
      previous = document.cookie.match(/(?:^|; )td_visit=([a-f0-9-]{36})\|([a-z0-9.-]{0,253})(?:;|$)/)
    } catch { /* Fall back to a page-local ID. */ }
    const params = new URLSearchParams(location.search)
    const utm = {}
    for (const key of ['source', 'medium', 'campaign', 'term', 'content']) {
      const value = params.get('utm_' + key)?.trim().slice(0, 100)
      if (value && !/[\x00-\x1f@?&#]/.test(value)) utm[key] = value
    }
    const entry = performance.getEntriesByType('navigation')[0]?.type === 'navigate'
    const fresh = !previous || (entry && (external || Object.keys(utm).length > 0))
    const visit = fresh ? crypto.randomUUID() : previous[1]
    const referrer = fresh ? (external ? source : '') : previous[2]

    // A random ID kept for 90 days tells returning people from new ones.
    let visitor
    try {
      visitor = document.cookie.match(/(?:^|; )td_visitor=([a-f0-9-]{36})(?:;|$)/)?.[1]
      if (!visitor) {
        visitor = crypto.randomUUID()
        document.cookie = 'td_visitor=' + visitor + '; Max-Age=7776000; Path=/; Secure; SameSite=Lax'
        // Without cookies every visit stands alone.
        if (!document.cookie.includes(visitor)) visitor = undefined
      }
    } catch { visitor = undefined }

    function track(kind, control, activeMs) {
      try {
        document.cookie = 'td_visit=' + visit + '|' + referrer +
          '; Max-Age=1800; Path=/; Secure; SameSite=Lax'
      } catch { /* Storage disabled. */ }
      fetch('/api/events', {
        method: 'POST', keepalive: true, redirect: 'error', referrerPolicy: 'origin',
        headers: { 'Content-Type': 'application/json', 'X-WebDriver': navigator.webdriver ? '1' : '0' },
        body: JSON.stringify({ visit, visitor, referrer, page: 'index', kind, control, activeMs,
          utm: kind === 'visit' ? utm : undefined })
      }).catch(() => {})
    }
    track(fresh ? 'visit' : 'page')

    trackErrors(track)
    trackActiveTime(track)

    function onScroll() {
      if (scrollY <= 0 || scrollY + innerHeight < document.documentElement.scrollHeight - 5) return
      removeEventListener('scroll', onScroll)
      track('bottom')
    }
    addEventListener('scroll', onScroll, { passive: true })

    document.addEventListener('click', event => {
      const target = event.target.closest('button, a[href], summary, [role="button"]')
      if (!event.isTrusted || !target || target.matches(':disabled')) return
      const panel = target.closest('#shell')
      const block = target.closest('header, footer, section')
      const area = block?.id || block?.classList[0] || block?.localName || 'main'
      // Tasks in the demo panel can hold what the visitor typed, so never send their text.
      if (panel) return track('click', 'panel · ' + (target.getAttribute('aria-label') || target.dataset.tab || 'Task'))
      const label = target.getAttribute('aria-label') || target.textContent.trim().replace(/\s+/g, ' ')
      track('click', (area + ' · ' + (label || target.id)).slice(0, 120))
    }, true)
  }
  function trackActiveTime(track) {
    let since = !document.hidden && document.hasFocus() ? performance.now() : null
    let lastInput = since ?? -Infinity
    let pending = 0

    function update(resume, flush) {
      const now = performance.now()
      if (since !== null) pending += Math.max(0, Math.min(now, lastInput + 30000) - since)
      if (resume && !document.hidden && document.hasFocus()) lastInput = now
      since = !document.hidden && document.hasFocus() && now < lastInput + 30000 ? now : null
      if ((flush || pending >= 15000) && pending >= 1) {
        track('active', undefined, Math.round(pending))
        pending = 0
      }
    }
    for (const type of ['focus', 'pageshow', 'keydown', 'pointerdown', 'pointermove', 'scroll', 'touchstart']) {
      addEventListener(type, () => update(true, false), { passive: true })
    }
    document.addEventListener('visibilitychange', () => update(!document.hidden, true))
    addEventListener('blur', () => update(false, true))
    addEventListener('pagehide', () => {
      update(false, true)
      since = null
    })
    setInterval(() => update(false, true), 15000)
  }

  function trackErrors(track) {
    const seen = new Set()
    function report(type, error, file, line, column) {
      // Messages, rejection values and stacks can contain checkout details.
      const name = ['TypeError', 'ReferenceError', 'SyntaxError', 'RangeError', 'URIError',
        'EvalError', 'AggregateError', 'DOMException'].includes(error?.name) ? error.name : 'Error'
      let detail = type + ' · ' + name
      if (file) {
        try {
          const url = new URL(file)
          const script = url.pathname.split('/').pop()
          if (url.origin === location.origin && /^[\w.-]{1,50}\.js$/.test(script)) {
            detail += ' · ' + script + ':' + line + ':' + column
          }
        } catch { /* Omit non-URL script names. */ }
      }
      if (seen.size >= 10 || seen.has(detail)) return
      seen.add(detail)
      track('js_error', detail)
    }
    addEventListener('error', e => report('Error', e.error, e.filename, e.lineno, e.colno))
    addEventListener('unhandledrejection', e => report('Rejection', e.reason))
  }

  if (document.prerendering) document.addEventListener('prerenderingchange', start, { once: true })
  else start()
})()
