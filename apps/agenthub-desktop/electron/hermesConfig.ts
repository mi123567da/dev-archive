import { copyFile, mkdir, readFile, writeFile } from 'node:fs/promises'
import path from 'node:path'
import { isMap, parseDocument } from 'yaml'

export type PlaywrightPaths = { npxCommand: string; profileDirectory: string; outputDirectory: string }

export function mergePlaywrightConfig(source: string, paths: PlaywrightPaths): string {
  const document = parseDocument(source || '{}', { uniqueKeys: false })
  if (document.errors.length) throw document.errors[0]
  if (!isMap(document.contents)) throw new Error('Hermes config.yaml 顶层必须是 YAML mapping')
  const root = document.contents
  const pairs = root.items.filter((pair) => String(pair.key) === 'mcp_servers')
  const servers: Record<string, unknown> = {}
  for (const pair of pairs) Object.assign(servers, pair.value && 'toJSON' in pair.value ? pair.value.toJSON() as Record<string, unknown> : {})
  servers.playwright = {
    command: paths.npxCommand,
    args: ['-y', '@playwright/mcp@latest', '--user-data-dir', paths.profileDirectory, '--output-dir', paths.outputDirectory],
    tools: { prompts: false, resources: false },
  }
  if (pairs.length) {
    const mutablePair = pairs[0] as unknown as { value: unknown }
    mutablePair.value = document.createNode(servers)
    root.items = root.items.filter((pair, index) => String(pair.key) !== 'mcp_servers' || index === root.items.indexOf(pairs[0]))
  } else (root as unknown as { set: (key: string, value: unknown) => void }).set('mcp_servers', servers)
  return document.toString({ lineWidth: 0 })
}

export async function configureHermesPlaywright(configPath: string, paths: PlaywrightPaths) {
  const source = await readFile(configPath, 'utf8')
  const timestamp = new Date().toISOString().replace(/[:.]/g, '-')
  const backupPath = `${configPath}.${timestamp}.bak`
  await copyFile(configPath, backupPath)
  await mkdir(paths.profileDirectory, { recursive: true })
  await mkdir(paths.outputDirectory, { recursive: true })
  const merged = mergePlaywrightConfig(source, paths)
  const temporary = path.join(path.dirname(configPath), `.${path.basename(configPath)}.${process.pid}.tmp`)
  await writeFile(temporary, merged, 'utf8')
  const { rename } = await import('node:fs/promises')
  await rename(temporary, configPath)
  return { backupPath, ...paths }
}
