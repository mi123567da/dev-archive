import { copyFile, mkdir, readFile, rename, writeFile } from 'node:fs/promises'
import { randomBytes } from 'node:crypto'
import path from 'node:path'

export async function ensureHermesApiEnvironment(home: string) {
  await mkdir(home, { recursive: true })
  const envPath = path.join(home, '.env')
  let source = ''
  try { source = await readFile(envPath, 'utf8') } catch (error) { if ((error as NodeJS.ErrnoException).code !== 'ENOENT') throw error }
  const lines = source ? source.replace(/\r\n/g, '\n').split('\n') : []
  const values = new Map<string, string>()
  for (const line of lines) { const match = /^([A-Za-z_][A-Za-z0-9_]*)=(.*)$/.exec(line); if (match) values.set(match[1], match[2]) }
  let changed = false
  if (!values.has('API_SERVER_ENABLED')) { lines.push('API_SERVER_ENABLED=true'); values.set('API_SERVER_ENABLED', 'true'); changed = true }
  if (!values.has('API_SERVER_HOST')) { lines.push('API_SERVER_HOST=127.0.0.1'); values.set('API_SERVER_HOST', '127.0.0.1'); changed = true }
  if (!values.has('API_SERVER_PORT')) { lines.push('API_SERVER_PORT=8642'); values.set('API_SERVER_PORT', '8642'); changed = true }
  if (!values.has('API_SERVER_KEY')) { const key = randomBytes(32).toString('hex'); lines.push(`API_SERVER_KEY=${key}`); values.set('API_SERVER_KEY', key); changed = true }
  let backupPath: string | undefined
  if (changed) {
    if (source) { backupPath = `${envPath}.${new Date().toISOString().replace(/[:.]/g, '-')}.bak`; await copyFile(envPath, backupPath) }
    const temporary = `${envPath}.${process.pid}.tmp`
    await writeFile(temporary, `${lines.filter((line, index) => line || index < lines.length - 1).join('\n')}\n`, { encoding: 'utf8', mode: 0o600 })
    await rename(temporary, envPath)
  }
  return { envPath, backupPath, changed, apiKey: values.get('API_SERVER_KEY'), deepSeekConfigured: values.has('DEEPSEEK_API_KEY'), apiServerEnabled: values.get('API_SERVER_ENABLED')?.toLowerCase() === 'true' }
}
