import { PassThrough } from 'node:stream'
import { describe, expect, it, vi } from 'vitest'
import { HermesAdapter } from '../electron/hermesAdapter.js'
import { CodexJsonRpcPeer } from '../electron/codexTransport.js'

describe('Hermes adapter integration', () => {
  it('detects capabilities, streams a run, stops and approves it', async () => {
    const calls: Array<{ url: string; init?: RequestInit }> = []
    const fetcher = vi.fn(async (input: string | URL | Request, init?: RequestInit) => {
      const url = String(input)
      calls.push({ url, init })
      if (url.endsWith('/health')) return new Response(JSON.stringify({ status: 'ok' }), { status: 200 })
      if (url.endsWith('/v1/capabilities')) return new Response(JSON.stringify({ runs: true, stop: true, approvals: true }), { status: 200 })
      if (url.endsWith('/api/model/options')) return new Response(JSON.stringify({ current: { provider: 'deepseek', model: 'local-model' }, providers: [{ id: 'deepseek', models: [{ id: 'local-model' }] }] }), { status: 200 })
      if (url.endsWith('/v1/runs') && init?.method === 'POST') return new Response(JSON.stringify({ run_id: 'hr1' }), { status: 200 })
      if (url.endsWith('/v1/runs/hr1/events')) return new Response('data: {"event":"message.delta","delta":"你好"}\n\ndata: {"event":"tool.started","tool":"playwright.open"}\n\ndata: {"event":"run.completed","output":"你好"}\n\n', { headers: { 'content-type': 'text/event-stream' } })
      if (url.endsWith('/stop') || url.endsWith('/approval')) return new Response('{}', { status: 200 })
      return new Response('{}', { status: 404 })
    })
    const adapter = new HermesAdapter({ baseUrl: 'http://127.0.0.1:8642', apiKey: 'never-log-this', fetcher })
    expect(await adapter.checkStatus()).toMatchObject({ online: true, capabilities: { runs: true, stop: true, approvals: true } })
    expect((await adapter.getModelOptions()).deepSeekConfigured).toBe(true)
    const conversation = await adapter.createConversation({ id: 'c1', title: 'Hermes' })
    const events = []
    for await (const event of adapter.send(conversation, 'hello')) events.push(event)
    expect(events.map((event) => event.type)).toEqual(['message.delta', 'tool.started', 'message.completed'])
    await adapter.stop('hr1')
    await adapter.approve('hr1:approval-1', 'accept')
    expect(calls.some((call) => call.url.endsWith('/v1/runs/hr1/stop'))).toBe(true)
    expect(calls.some((call) => call.url.endsWith('/v1/runs/hr1/approval'))).toBe(true)
    expect(adapter.getLogs().join('\n')).not.toContain('never-log-this')
  })
})

describe('Codex JSON-RPC transport integration', () => {
  it('tracks request IDs, resolves pending requests and rejects unknown server requests', async () => {
    const input = new PassThrough()
    const output = new PassThrough()
    const peer = new CodexJsonRpcPeer(input, output)
    let written = ''
    output.on('data', (chunk) => { written += String(chunk) })

    const request = peer.request('initialize', { clientInfo: { name: 'agenthub_desktop' } })
    await new Promise((resolve) => setTimeout(resolve, 0))
    expect(written).toContain('"id":1')
    input.write('{"id":1,"result":{"serverInfo":{"name":"codex"}}}\n')
    await expect(request).resolves.toMatchObject({ serverInfo: { name: 'codex' } })

    input.write('{"id":9,"method":"unknown/request","params":{}}\n')
    await new Promise((resolve) => setTimeout(resolve, 0))
    expect(written).toContain('"id":9')
    expect(written).toContain('Method not supported')
    expect(peer.pendingCount).toBe(0)
    peer.dispose()
  })
})
