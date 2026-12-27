// local:   a disk image for this Mac, without updates.
// release: signed, checked by Apple, with updates. Uploads nothing.
import { execFileSync } from 'node:child_process'
import { createHash } from 'node:crypto'
import { cpSync, existsSync, mkdirSync, mkdtempSync, readFileSync, renameSync, rmSync, writeFileSync } from 'node:fs'
import { join, resolve } from 'node:path'
import { updateKey } from './update-key.mjs'

process.chdir(resolve(import.meta.dirname, '..'))
const [mode, wanted] = process.argv.slice(2)
const release = mode === 'release'
const identity = process.env.TODOCK_IDENTITY
const profile = process.env.TODOCK_NOTARY_PROFILE
const run = (command, args, env = {}) => execFileSync(command, args, { stdio: 'inherit', env: { ...process.env, ...env } })
const read = (command, ...args) => execFileSync(command, args, { encoding: 'utf8' }).trim()
const text = file => readFileSync(file, 'utf8').trim()
const newer = (a, b) => a.localeCompare(b, 'en', { numeric: true }) > 0

function settings() {
  const version = text('app/VERSION'), build = Number(text('app/BUILD_NUMBER'))
  if (!release) return { version, build, env: { FEED: '', UPDATE_KEY: '' } }
  if (!existsSync('site.json')) throw Error('Сначала укажите адрес сайта: npm run setup:site -- https://…')
  const site = JSON.parse(text('site.json')).url
  const { publicKey } = updateKey()
  if (!identity?.startsWith('Developer ID Application: ') || !read('security', 'find-identity', '-v', '-p', 'codesigning').includes(`"${identity}"`)) {
    throw Error('Укажите полное имя сертификата в TODOCK_IDENTITY (.env.release)')
  }
  if (!profile) throw Error('Укажите TODOCK_NOTARY_PROFILE в .env.release')
  read('xcrun', 'notarytool', 'history', '--keychain-profile', profile)
  const next = wanted ?? version.replace(/\d+$/, patch => String(Number(patch) + 1))
  if (!/^\d+\.\d+\.\d+$/.test(next) || !newer(next, version)) throw Error(`Новая версия должна быть выше ${version}`)
  console.log(`ToDock ${version} (${build}) → ${next} (${build + 1})`)
  return { version: next, build: build + 1, env: { FEED: site + '/api/appcast', UPDATE_KEY: publicKey, SIGN: identity, TIMESTAMP: '--timestamp' } }
}

function notarize(dmg) {
  run('codesign', ['--sign', identity, '--timestamp', '--identifier', 'com.hutoflow.todock.dmg', dmg])
  console.log('Apple проверяет образ, это занимает несколько минут…')
  const { id, status } = JSON.parse(read('xcrun', 'notarytool', 'submit', dmg, '--keychain-profile', profile, '--wait', '--output-format', 'json'))
  console.log('Ответ Apple:', status, id)
  if (status !== 'Accepted') {
    if (id) run('xcrun', ['notarytool', 'log', id, '--keychain-profile', profile])
    throw Error('Apple не приняла образ')
  }
  run('xcrun', ['stapler', 'staple', dmg])
  run('xcrun', ['stapler', 'validate', dmg])
  run('spctl', ['--assess', '--type', 'open', '--context', 'context:primary-signature', '--verbose', dmg])
}

function main() {
  if (!['local', 'release'].includes(mode)) throw Error('Используйте npm run dmg или npm run release')
  const { version, build, env } = settings()
  const out = resolve('dist', release ? '' : 'local')
  mkdirSync(out, { recursive: true })
  const work = mkdtempSync(join(out, '.package-'))
  try {
    run('app/build.sh', [], { ...env, VERSION: version, BUILD: String(build), OUT: work })
    const app = join(work, 'ToDock.app'), name = `ToDock-${version}${release ? '' : '-local'}.dmg`, dmg = join(work, name)
    run('app/make-dmg.sh', [app, dmg])
    if (release) notarize(dmg)
    run('hdiutil', ['verify', '-quiet', dmg])
    writeFileSync(dmg + '.sha256', createHash('sha256').update(readFileSync(dmg)).digest('hex') + '  ' + name + '\n')
    rmSync(join(out, 'ToDock.app'), { recursive: true, force: true })
    cpSync(app, join(out, 'ToDock.app'), { recursive: true, verbatimSymlinks: true })
    for (const file of [name, name + '.sha256']) renameSync(join(work, file), join(out, file))
    if (release) { writeFileSync('app/VERSION', version + '\n'); writeFileSync('app/BUILD_NUMBER', build + '\n') }
    console.log('Готово:', join(out, name))
    if (release) console.log('Опубликовать: npm run publish:mac')
  } finally { rmSync(work, { recursive: true, force: true }) }
}

try { main() } catch (error) { console.error(error.message); process.exitCode = 1 }
