import { describe, expect, it } from 'vitest'
import { mergePlaywrightConfig } from '../electron/hermesConfig.js'
import { normalizeHermesEvent, normalizeCodexNotification } from '../electron/eventNormalizer.js'
import { conversationSendSchema, approvalResolveSchema } from '../electron/ipcSchemas.js'
import { ProcessSupervisor } from '../electron/processSupervisor.js'

describe('Hermes configuration', () => {
  it('merges only Playwright MCP configuration and remains idempotent', () => {
    const original = 'model: existing\nprovider: deepseek\nmcp_servers:\n  other:\n    command: keep\n'
    const paths = { npxCommand: (process.env.SystemDrive + '\\Program Files\\nodejs\\npx.cmd'), profileDirectory: (process.env.SystemDrive + '\\Profile'), outputDirectory: (process.env.SystemDrive + '\\Output') }
    const once = mergePlaywrightConfig(original, paths)
    const twice = mergePlaywrightConfig(once, paths)
    expect(twice).toBe(once)
    expect(once).toContain('provider: deepseek')
    expect(once).toContain('other:')
    expect(once).toContain('@playwright/mcp@latest')
    expect(once).not.toContain('--headless')
  })

  it('safely consolidates duplicate legacy mcp_servers mappings', () => {
    const legacy = 'provider: deepseek\nmcp_servers:\n  first:\n    command: one\nmcp_servers:\n  second:\n    command: two\n'
    const result = mergePlaywrightConfig(legacy, { npxCommand: 'npx.cmd', profileDirectory: (process.env.SystemDrive + '\\Profile'), outputDirectory: (process.env.SystemDrive + '\\Output') })
    expect(result.match(/^mcp_servers:/gm)).toHaveLength(1)
    expect(result).toContain('first:')
    expect(result).toContain('second:')
    expect(result).toContain('playwright:')
  })
})

describe('event normalization', () => {
  it('maps Hermes token and tool events to the shared event model', () => {
    const base = { agentId: 'hermes' as const, conversationId: 'c1', runId: 'r1' }
    expect(normalizeHermesEvent('token', { content: '你' }, base)?.type).toBe('message.delta')
    expect(normalizeHermesEvent('tool_started', { tool_name: 'playwright.open' }, base)).toMatchObject({ type: 'tool.started', toolName: 'playwright.open' })
  })

  it('maps Codex deltas, command output and approvals without reasoning text', () => {
    const base = { agentId: 'codex' as const, conversationId: 'c1', runId: 'r1' }
    expect(normalizeCodexNotification({ method: 'item/agentMessage/delta', params: { delta: '完成' } }, base)).toMatchObject({ type: 'message.delta', content: '完成' })
    expect(normalizeCodexNotification({ method: 'item/commandExecution/outputDelta', params: { delta: 'ok' } }, base)).toMatchObject({ type: 'tool.completed', content: 'ok' })
    expect(normalizeCodexNotification({ method: 'item/reasoning/textDelta', params: { delta: 'secret chain' } }, base)).toBeNull()
  })
})

describe('IPC and process safety', () => {
  it('validates whitelisted IPC inputs', () => {
    expect(conversationSendSchema.parse({ conversationId: 'c1', content: 'hello' }).content).toBe('hello')
    expect(() => conversationSendSchema.parse({ conversationId: '', content: '' })).toThrow()
    expect(approvalResolveSchema.parse({ approvalId: 'a1', decision: 'decline' }).decision).toBe('decline')
    expect(() => approvalResolveSchema.parse({ approvalId: 'a1', decision: 'always' })).toThrow()
  })

  it('only considers AgentHub-owned processes eligible for cleanup', () => {
    const supervisor = new ProcessSupervisor()
    supervisor.registerExternal({ id: 'external', pid: 12, command: 'hermes', args: [] })
    supervisor.registerOwnedForTest({ id: 'owned', pid: 13, command: 'codex', args: [] })
    expect(supervisor.cleanupCandidates().map((item) => item.id)).toEqual(['owned'])
  })
})
