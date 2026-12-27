// npm run setup:site -- https://todock.example.com
// Remembers the site's final address: the app looks for updates there, the page names it for search and link previews.
import { readFileSync, writeFileSync } from 'node:fs'
import { resolve } from 'node:path'

process.chdir(resolve(import.meta.dirname, '..'))
const given = process.argv[2]
const url = URL.canParse(given) && new URL(given)
if (!url || url.protocol !== 'https:' || url.pathname !== '/') {
  console.error('Укажите адрес сайта, например: npm run setup:site -- https://todock.vercel.app')
  process.exit(1)
}
const site = url.origin
const page = await fetch(site, { redirect: 'manual', signal: AbortSignal.timeout(10000) }).catch(() => null)
if (page?.status >= 300 && page?.status < 400) {
  console.error(`${site} перенаправляет на ${page.headers.get('location')}. Укажите конечный адрес.`)
  process.exit(1)
}
if (!page?.ok) console.warn(`${site} пока не открывается. Адрес сохранён, проверьте его до выпуска.`)

writeFileSync('site.json', JSON.stringify({ url: site }, null, 2) + '\n')
const file = 'landing/index.html'
const tags = `<!--site--><link rel="canonical" href="${site}/"><meta property="og:url" content="${site}/"><meta property="og:image" content="${site}/og.jpg"><meta name="twitter:image" content="${site}/og.jpg"><!--/site-->`
const html = readFileSync(file, 'utf8')
if (!/<!--site-->.*?<!--\/site-->/s.test(html)) throw Error('В landing/index.html нет места для адреса сайта')
writeFileSync(file, html.replace(/<!--site-->.*?<!--\/site-->/s, tags))
writeFileSync('landing/robots.txt', `User-agent: *\nAllow: /\nDisallow: /api/\n\nSitemap: ${site}/sitemap.xml\n`)
writeFileSync('landing/sitemap.xml', `<?xml version="1.0" encoding="UTF-8"?>\n<urlset xmlns="http://www.sitemaps.org/schemas/sitemap/0.9"><url><loc>${site}/</loc></url></urlset>\n`)
console.log('Адрес сайта:', site)
