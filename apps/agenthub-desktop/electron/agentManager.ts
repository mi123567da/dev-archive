import { randomUUID } from 'node:crypto'
import { EventEmitter } from 'node:events'
import type { AgentAdapter, AgentEvent, AgentId, AgentRun, Conversation } from './domain.js'
import { ConversationRepository } from './conversationRepository.js'

export class AgentManager extends EventEmitter {
  private adapters = new Map<AgentId, AgentAdapter>()
  private controllers = new Map<string, AbortController>()

  constructor(private readonly repository: ConversationRepository) { super() }
  register(adapter: AgentAdapter) { this.adapters.set(adapter.id, adapter) }

  async listAgents() {
    return Promise.all((['hermes', 'codex', 'ufo', 'maibot', 'napcat'] as AgentId[]).map(async (id) => {
      const adapter = this.adapters.get(id)
      if (!adapter) return { id, online: false, message: '尚未接入', capabilities: {} }
      return { id, ...(await adapter.checkStatus()) }
    }))
  }

  listConversations(agentId?: AgentId) { return this.repository.listConversations(agentId) }
  listMessages(conversationId: string) { return this.repository.listMessages(conversationId) }
  listRuns(conversationId?: string) { return this.repository.listRuns(conversationId) }

  async createConversation(input: { agentId: AgentId; title?: string; workingDirectory?: string }) {
    const adapter = this.adapters.get(input.agentId)
    if (!adapter) throw new Error(`${input.agentId} 尚未接入`)
    const conversation = await adapter.createConversation(input as Partial<Conversation>)
    return this.repository.createConversation({ ...conversation, agentId: input.agentId })
  }

  deleteConversation(id: string) { return this.repository.deleteConversation(id) }

  async send(input: { conversationId: string; content: string; model?: string; provider?: string }) {
    const conversation = await this.repository.getConversation(input.conversationId)
    if (!conversation) throw new Error('会话不存在')
    const adapter = this.adapters.get(conversation.agentId)
    if (!adapter) throw new Error(`${conversation.agentId} 尚未接入`)
    await this.repository.appendMessage({ conversationId: conversation.id, role: 'user', content: input.content, status: 'completed' })
    const run: AgentRun = { id: randomUUID(), agentId: conversation.agentId, conversationId: conversation.id, status: 'running', startedAt: Date.now() }
    await this.repository.upsertRun(run)
    const controller = new AbortController()
    this.controllers.set(run.id, controller)
    void this.consume(adapter, conversation, input.content, run, { model: input.model, provider: input.provider, signal: controller.signal })
    return run
  }

  async stop(runId: string) { const runs = await this.repository.listRuns(); const run = runs.find((item) => item.id === runId); if (!run) throw new Error('运行不存在'); run.status = 'stopping'; await this.repository.upsertRun(run); this.controllers.get(runId)?.abort(); await this.adapters.get(run.agentId)?.stop(run.externalRunId ?? runId) }
  async approve(approvalId: string, decision: string) { for (const adapter of this.adapters.values()) { if (!adapter.approve) continue; try { await adapter.approve(approvalId, decision); return } catch { /* try owning adapter */ } }; throw new Error('审批请求不存在或已失效') }
  async dispose() { for (const controller of this.controllers.values()) controller.abort(); await Promise.all([...this.adapters.values()].map((adapter) => adapter.dispose())) }

  private async consume(adapter: AgentAdapter, conversation: Conversation, content: string, run: AgentRun, options: { model?: string; provider?: string; signal: AbortSignal }) {
    let assistant = ''
    try {
      for await (const event of adapter.send(conversation, content, options)) {
        if (event.runId && !run.externalRunId) run.externalRunId = event.runId
        if (event.type === 'message.delta') assistant += event.content
        if (event.type === 'approval.requested') run.status = 'waiting_approval'
        this.emit('event', event)
      }
      if (assistant) await this.repository.appendMessage({ conversationId: conversation.id, role: 'assistant', content: assistant, status: 'completed' })
      run.status = 'completed'; run.completedAt = Date.now()
    } catch (error) {
      run.status = options.signal.aborted ? 'cancelled' : 'failed'; run.completedAt = Date.now(); run.error = error instanceof Error ? error.message : String(error)
      const event: AgentEvent = { type: 'error', agentId: run.agentId, conversationId: run.conversationId, runId: run.id, content: run.error, timestamp: Date.now() }
      this.emit('event', event)
    } finally { this.controllers.delete(run.id); await this.repository.upsertRun(run) }
  }
}
