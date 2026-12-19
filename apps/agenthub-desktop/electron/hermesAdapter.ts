import { randomUUID } from 'node:crypto'
import type { AgentAdapter, AgentEvent, Conversation } from './domain.js'
import { normalizeHermesEvent } from './eventNormalizer.js'
import { redact } from './redaction.js'
import { SseParser } from './sse.js'

type Fetcher = (input: string | URL | Request, init?: RequestInit) => Promise<Response>
type HermesCapabilities = { runs?: boolean; stop?: boolean; approvals?: boolean; responses?: boolean; chat_completions?: boolean; [key: string]: unknown }

export class HermesAdapter implements AgentAdapter {
  readonly id = 'hermes' as const
  private capabilities: HermesCapabilities = {}
  private readonly logs: string[] = []
  private readonly fetcher: Fetcher
  private readonly baseUrl: string
  private readonly apiKey?: string
  private readonly deepSeekConfiguredHint: boolean

  constructor(options: { baseUrl?: string; apiKey?: string; fetcher?: Fetcher; deepSeekConfigured?: boolean } = {}) {
    this.baseUrl = (options.baseUrl ?? 'http://127.0.0.1:8642').replace(/\/$/, '')
    this.apiKey = options.apiKey
    this.fetcher = options.fetcher ?? globalThis.fetch
    this.deepSeekConfiguredHint = options.deepSeekConfigured ?? false
  }

  async checkStatus() {
    try {
      const health = await this.request('/health')
      if (!health.ok) return { online: false, message: `Hermes health: HTTP ${health.status}` }
      const response = await this.request('/v1/capabilities')
      this.capabilities = response.ok ? await response.json() as HermesCapabilities : {}
      const endpoints = this.record(this.capabilities.endpoints)
      const capabilities = {
        runs: Boolean(this.capabilities.runs ?? endpoints.runs),
        stop: Boolean(this.capabilities.stop ?? endpoints.run_stop),
        approvals: Boolean(this.capabilities.approvals ?? endpoints.run_approval),
      }
      this.capabilities = { ...this.capabilities, ...capabilities }
      return { online: true, message: 'Hermes API Server 已连接', capabilities }
    } catch (error) { return { online: false, message: redact(error instanceof Error ? error.message : String(error)) } }
  }

  async getModelOptions() {
    const response = await this.request('/api/model/options')
    if (!response.ok) return { currentProvider: this.deepSeekConfiguredHint ? 'deepseek' : undefined, currentModel: undefined, deepSeekConfigured: this.deepSeekConfiguredHint, models: [] as Array<{ provider: string; model: string }> }
    const body = await response.json() as Record<string, unknown>
    const current = this.record(body.current ?? body.selected)
    const providers = Array.isArray(body.providers) ? body.providers : []
    const models = providers.flatMap((provider) => {
      const item = this.record(provider)
      const providerId = String(item.id ?? item.name ?? '')
      return (Array.isArray(item.models) ? item.models : []).map((model) => ({ provider: providerId, model: String(this.record(model).id ?? this.record(model).name ?? model) }))
    })
    return { currentProvider: this.string(current.provider), currentModel: this.string(current.model), deepSeekConfigured: models.some((item) => item.provider.toLowerCase() === 'deepseek'), models }
  }

  async createConversation(input: Partial<Conversation> = {}): Promise<Conversation> {
    const now = Date.now()
    return { id: input.id ?? randomUUID(), agentId: 'hermes', title: input.title ?? 'Hermes 新对话', createdAt: input.createdAt ?? now, updatedAt: input.updatedAt ?? now, ...(input.externalId ? { externalId: input.externalId } : {}), ...(input.workingDirectory ? { workingDirectory: input.workingDirectory } : {}), ...(input.model ? { model: input.model } : {}), ...(input.provider ? { provider: input.provider } : {}) }
  }

  async *send(conversation: Conversation, content: string, options: { model?: string; provider?: string; signal?: AbortSignal } = {}): AsyncIterable<AgentEvent> {
    const body: Record<string, unknown> = { input: content, session_id: conversation.id, conversation_history: [] }
    if (options.model) body.model = options.model
    if (options.provider) body.provider = options.provider
    if (this.capabilities.runs !== false) {
      const response = await this.request('/v1/runs', { method: 'POST', body: JSON.stringify(body), signal: options.signal })
      if (response.ok) {
        const created = await response.json() as Record<string, unknown>
        const runId = this.string(created.run_id ?? created.id) || randomUUID()
        yield* this.stream(`/v1/runs/${encodeURIComponent(runId)}/events`, conversation.id, runId, options.signal)
        return
      }
      if (![404, 405, 501].includes(response.status)) throw new Error(`Hermes run 创建失败: HTTP ${response.status}`)
    }
    const fallback = this.capabilities.responses !== false ? '/v1/responses' : '/v1/chat/completions'
    const runId = randomUUID()
    yield* this.streamPost(fallback, { ...body, stream: true, ...(fallback.endsWith('chat/completions') ? { messages: [{ role: 'user', content }] } : {}) }, conversation.id, runId, options.signal)
  }

  async stop(runId: string) {
    const response = await this.request(`/v1/runs/${encodeURIComponent(runId)}/stop`, { method: 'POST', body: '{}' })
    if (!response.ok) throw new Error(`Hermes 停止失败: HTTP ${response.status}`)
  }

  async approve(approvalId: string, decision: string) {
    const separator = approvalId.indexOf(':')
    const runId = separator < 0 ? approvalId : approvalId.slice(0, separator)
    const id = separator < 0 ? approvalId : approvalId.slice(separator + 1)
    const response = await this.request(`/v1/runs/${encodeURIComponent(runId)}/approval`, { method: 'POST', body: JSON.stringify({ approval_id: id, decision }) })
    if (!response.ok) throw new Error(`Hermes 审批失败: HTTP ${response.status}`)
  }

  async getToolsets() { const response = await this.request('/v1/toolsets'); return response.ok ? response.json() : null }
  getLogs() { return [...this.logs] }
  async dispose() {}

  private async *stream(path: string, conversationId: string, runId: string, signal?: AbortSignal) {
    const response = await this.request(path, { signal })
    yield* this.consumeSse(response, conversationId, runId)
  }

  private async *streamPost(path: string, body: unknown, conversationId: string, runId: string, signal?: AbortSignal) {
    const response = await this.request(path, { method: 'POST', body: JSON.stringify(body), signal })
    yield* this.consumeSse(response, conversationId, runId)
  }

  private async *consumeSse(response: Response, conversationId: string, runId: string): AsyncIterable<AgentEvent> {
    if (!response.ok || !response.body) throw new Error(`Hermes 事件流失败: HTTP ${response.status}`)
    const parser = new SseParser()
    const decoder = new TextDecoder()
    for await (const chunk of response.body as unknown as AsyncIterable<Uint8Array>) {
      for (const message of parser.push(decoder.decode(chunk, { stream: true }))) {
        const payload = this.parsePayload(message.data)
        const event = normalizeHermesEvent(message.event, payload, { agentId: 'hermes', conversationId, runId })
        if (event) yield event
        else this.addLog(`未知 Hermes 事件: ${message.event}`)
      }
    }
    for (const message of parser.push(decoder.decode())) { const event = normalizeHermesEvent(message.event, this.parsePayload(message.data), { agentId: 'hermes', conversationId, runId }); if (event) yield event }
    for (const message of parser.end()) { const event = normalizeHermesEvent(message.event, this.parsePayload(message.data), { agentId: 'hermes', conversationId, runId }); if (event) yield event }
  }

  private request(path: string, init: RequestInit = {}) {
    const headers = new Headers(init.headers)
    headers.set('accept', path.includes('events') ? 'text/event-stream' : 'application/json')
    if (init.body) headers.set('content-type', 'application/json')
    if (this.apiKey) headers.set('authorization', `Bearer ${this.apiKey}`)
    return this.fetcher(`${this.baseUrl}${path}`, { ...init, headers })
  }

  private parsePayload(data: string): unknown { try { return JSON.parse(data) as unknown } catch { return { content: data } } }
  private record(value: unknown) { return value && typeof value === 'object' ? value as Record<string, unknown> : {} }
  private string(value: unknown) { return typeof value === 'string' && value ? value : undefined }
  private addLog(value: string) { this.logs.push(redact(value)); if (this.logs.length > 200) this.logs.shift() }
}
