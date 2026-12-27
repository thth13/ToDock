import { execFileSync, spawnSync } from 'node:child_process'
import { updateKey } from './update-key.mjs'
import { createHash, sign } from 'node:crypto'
import { existsSync, readFileSync } from 'node:fs'
import { resolve } from 'node:path'
import { setTimeout as delay } from 'node:timers/promises'
import { put } from '@vercel/blob'
import { findBlob, folder, latestRelease, manifestPath } from '../lib/releases.mjs'

process.chdir(resolve(import.meta.dirname, '..'))
const hash = data => createHash('sha256').update(data).digest('hex')
const run = (command, ...args) => execFileSync(command, args, { stdio: 'inherit' })

function verifyDeveloperID(path) {
  const identity = process.env.TODOCK_IDENTITY
  if (!identity?.startsWith('Developer ID Application: ')) throw Error('Укажите TODOCK_IDENTITY в .env.release')
  run('codesign', '--verify', '--strict', path)
  const details = spawnSync('codesign', ['-d', '--verbose=4', path], { encoding: 'utf8' })
  if (details.status !== 0 || !details.stderr.split('\n').includes('Authority=' + identity)) {
    throw Error('Подпись DMG не совпадает с TODOCK_IDENTITY')
  }
  run('xcrun', 'stapler', 'validate', path)
  run('spctl', '--assess', '--type', 'open', '--context', 'context:primary-signature', path)
}

function releaseFiles() {
  if (process.argv.length > 2) throw Error('Only signed releases can be published')
  const dir = 'dist'
  const plist = dir + '/ToDock.app/Contents/Info.plist'
  if (!existsSync(plist)) throw Error('Не найден релиз в ' + dir + '/')
  const version = execFileSync('plutil', ['-extract', 'CFBundleShortVersionString', 'raw', '-o', '-', plist], { encoding: 'utf8' }).trim()
  if (!/^\d+\.\d+\.\d+$/.test(version)) throw Error('Проверьте версию Release')
  const name = 'ToDock-' + version + '.dmg'
  const path = dir + '/' + name
  verifyDeveloperID(path)
  const dmg = readFileSync(path)
  const sha256 = hash(dmg)
  const checksum = readFileSync(path + '.sha256')
  if (checksum.toString().trimEnd() !== sha256 + '  ' + name) throw Error('Неверная контрольная сумма ' + name)
  const field = key => execFileSync('plutil', ['-extract', key, 'raw', '-o', '-', plist], { encoding: 'utf8' }).trim()
  const build = Number(field('CFBundleVersion'))
  if (!Number.isSafeInteger(build) || build < 1) throw Error('Проверьте app/BUILD_NUMBER')
  const { privateKey, publicKey } = updateKey()
  if (field('SUPublicEDKey') !== publicKey) throw Error('Ключ не совпадает с ключом сборки')
  const signature = sign(null, dmg, privateKey).toString('base64')
  const update = { build, size: dmg.length, publicKey, signature }
  return { name, version, sha256, dmg, checksum, update }
}

async function upload(file, body, contentType, token) {
  const path = folder + file
  const blob = await findBlob(path, { token }) ?? await put(path, body, {
    token, access: 'public', addRandomSuffix: false, allowOverwrite: false,
    contentType, multipart: body.length > 5 * 1024 * 1024
  })
  const copy = await fetch(blob.downloadUrl, { redirect: 'error', signal: AbortSignal.timeout(180000) })
  if (!copy.ok) throw Error(file + ' недоступен публично. Проверьте настройки Vercel Blob.')
  const digest = createHash('sha256')
  for await (const chunk of copy.body) digest.update(chunk)
  if (digest.digest('hex') !== hash(body)) {
    throw Error(file + ' отличается от локального файла. Для новой сборки повысьте версию.')
  }
  console.log('Проверен', file)
}

async function publish() {
  const token = process.env.BLOB_READ_WRITE_TOKEN
  if (!token) throw Error('Укажите BLOB_READ_WRITE_TOKEN в .env.publish')
  const { name, version, sha256, dmg, checksum, update } = releaseFiles()
  const latest = await latestRelease({ token })
  if (latest && version.localeCompare(latest.version, 'en', { numeric: true }) < 0) {
    throw Error('Уже опубликована более новая версия ' + latest.version)
  }
  if (version === latest?.version && sha256 !== latest.sha256) throw Error('Повысьте версию сборки')

  if (latest?.update) {
    if (latest.update.publicKey !== update.publicKey) throw Error('Восстановите ключ предыдущего релиза')
    if (version === latest.version ? update.build !== latest.update.build : update.build <= latest.update.build) {
      throw Error('Для каждой новой версии повышайте app/BUILD_NUMBER')
    }
  }

  console.log('Публикация', name, 'в Vercel Blob')
  await upload(name, dmg, 'application/x-apple-diskimage', token)
  await upload(name + '.sha256', checksum, 'text/plain', token)
  if (latest?.version !== version || !latest.notarized || !latest.update) {
    await put(manifestPath, JSON.stringify({ version, sha256, update, notarized: true }), {
      token, access: 'public', addRandomSuffix: false, contentType: 'application/json',
      cacheControlMaxAge: 60, allowOverwrite: Boolean(latest),
      ...(latest && { ifMatch: latest.etag })
    })
  }
  // The previous manifest may still be cached. Retry reads only.
  let current
  for (const seconds of [0, 2, 4, 8, 16, 35]) {
    if (seconds) {
      console.log(`Vercel Blob пока не подтвердил ${version}. Повторная проверка через ${seconds} с.`)
      await delay(seconds * 1000)
    }
    current = await latestRelease({ token })
    if (current?.version === version && current.sha256 === sha256 && current.notarized &&
        current.update?.signature === update.signature && current.update.build === update.build &&
        current.update.publicKey === update.publicKey && current.update.size === update.size) {
      console.log('Опубликован ToDock ' + version + '. Проверьте /download на сайте.')
      return
    }
  }
  throw Error(`Не удалось подтвердить данные ${version} в Vercel Blob (получена версия ${current?.version ?? 'неизвестна'}). Проверьте /download?info на сайте.`)
}

publish().catch(error => {
  console.error(error.message)
  process.exitCode = 1
})
