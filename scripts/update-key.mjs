import { createPrivateKey, createPublicKey, generateKeyPairSync } from 'node:crypto'
import { homedir } from 'node:os'
import { join } from 'node:path'
import { existsSync, readFileSync, writeFileSync } from 'node:fs'

// TODOCK_UPDATE_KEY points tests at a throwaway key.
const file = process.env.TODOCK_UPDATE_KEY || join(homedir(), '.todock-updates.pem')

export function updateKey() {
  if (!existsSync(file)) throw Error('Восстановите ~/.todock-updates.pem или для первого релиза выполните npm run setup:updates')
  const pem = readFileSync(file)
  const privateKey = createPrivateKey(pem)
  if (privateKey.asymmetricKeyType !== 'ed25519') throw Error('Неверный ключ обновлений')
  const { x } = createPublicKey(privateKey).export({ format: 'jwk' })
  return { privateKey, publicKey: Buffer.from(x, 'base64url').toString('base64') }
}

if (process.argv[1] === import.meta.filename) {
  const { privateKey } = generateKeyPairSync('ed25519')
  writeFileSync(file, privateKey.export({ type: 'pkcs8', format: 'pem' }), { flag: 'wx', mode: 0o600 })
  console.log('Сохраните резервную копию ~/.todock-updates.pem в защищённом месте.')
}
