import { randomUUID } from 'node:crypto'
import { EventEmitter } from 'node:events'
import type { ChildProcessWithoutNullStreams } from 'node:child_process'
import type { AgentAdapter, AgentEvent, Conversation } from './domain.js'
import type { InitializeParams } from './codex-protocol/InitializeParams.js'
import type { ThreadStartParams } from './codex-protocol/v2/ThreadStartParams.js'
import type { ThreadResumeParams } from './codex-protocol/v2/ThreadResumeParams.js'
import type { TurnStartParams } from './codex-protocol/v2/TurnStartParams.js'
import type { TurnInterruptParams } from './codex-protocol/v2/TurnInterruptParams.js'
import type { CommandExecutionApprovalDecision } from './codex-protocol/v2/CommandExecutionApprovalDecision.js'
import type { FileChangeApprovalDecision } from './codex-protocol/v2/FileChangeApprovalDecision.js'
import { AsyncQueue } from './asyncQueue.js'
import { CodexJsonRpcPeer } from './codexTransport.js'
import { normalizeCodexNotification } from './eventNormalizer.js'
import { ProcessSupervisor } from './processSupervisor.js'

type RpcEnvelope = { id: number | string; method: string; params: Record<string, unknown> }
type ActiveRun = { runId: string; threadId: string; turnId?: string; conversationId: string; queue: AsyncQueue<AgentEvent> }

export class CodexAdapter extends EventEmitter implements AgentAdapter {
  readonly id = 'codex' as const
  private peer?: CodexJsonRpcPeer
  private child?: ChildProcessWithoutNullStreams
  private active = new Map<string, ActiveRun>()
  private approvals = new Map<string, { peerId: number | string; kind: 'command' | 'file'; runId: string }>()

  constructor(private readonly supervisor: ProcessSupervisor, private readonly command: string, private readonly version: string) { super() }

  async checkStatus() {
    try { await this.ensureConnected(); return { online: true, message: 'Codex App Server 已连接', capabilities: { threads: true, turns: true, stop: true, approvals: true } } }
    catch (error) { return { online: false, message: error instanceof Error ? error.message : String(error) } }
  }

  async createConversation(input: Partial<Conversation> = {}): Promise<Conversation> {
    const now = Date.now()
    return { id: input.id ?? randomUUID(), agentId: 'codex', title: input.title ?? 'Codex 新对话', createdAt: input.createdAt ?? now, updatedAt: input.updatedAt ?? now, ...(input.externalId ? { externalId: input.externalId } : {}), ...(input.workingDirectory ? { workingDirectory: input.workingDirectory } : {}) }
  }

  async *send(conversation: Conversation, content: string, options: { model?: string; signal?: AbortSignal } = {}): AsyncIterable<AgentEvent> {
    const peer = await this.ensureConnected()
    let threadId = conversation.externalId
    if (threadId) {
      const params: ThreadResumeParams = { threadId, ...(conversation.workingDirectory ? { cwd: conversation.workingDirectory } : {}) }
      await peer.request('thread/resume', params)
    } else {
      const params: ThreadStartParams = { ...(conversation.workingDirectory ? { cwd: conversation.workingDirectory } : {}) }
      const response = await peer.request('thread/start', params) as Record<string, unknown>
      threadId = this.extractId(response.thread) ?? this.extractId(response)
      if (!threadId) throw new Error('Codex thread/start 未返回 thread id')
      this.emit('threadCreated', { conversationId: conversation.id, threadId })
    }
    const turnParams: TurnStartParams = { threadId, input: [{ type: 'text', text: content, text_elements: [] }], ...(options.model ? { model: options.model } : {}) }
    const response = await peer.request('turn/start', turnParams) as Record<string, unknown>
    const turnId = this.extractId(response.turn) ?? this.extractId(response)
    if (!turnId) throw new Error('Codex turn/start 未返回 turn id')
    const runId = randomUUID()
    const queue = new AsyncQueue<AgentEvent>()
    this.active.set(runId, { runId, threadId, turnId, conversationId: conversation.id, queue })
    options.signal?.addEventListener('abort', () => { void this.stop(runId) }, { once: true })
    yield { type: 'status', agentId: 'codex', conversationId: conversation.id, runId, content: `Codex turn ${this.short(turnId)} 已开始`, timestamp: Date.now() }
    yield* queue
  }

  async stop(runId: string) {
    const run = this.active.get(runId)
    if (!run?.turnId) throw new Error('Codex 运行不存在或尚未返回 turn id')
    const params: TurnInterruptParams = { threadId: run.threadId, turnId: run.turnId }
    await (await this.ensureConnected()).request('turn/interrupt', params)
  }

  async approve(approvalId: string, decision: string) {
    const approval = this.approvals.get(approvalId)
    if (!approval || !this.peer) throw new Error('审批请求已失效')
    const valid = ['accept', 'acceptForSession', 'decline', 'cancel'] as const
    if (!valid.includes(decision as typeof valid[number])) throw new Error('不支持的审批决定')
    if (approval.kind === 'command') this.peer.respond(approval.peerId, { decision: decision as CommandExecutionApprovalDecision })
    else this.peer.respond(approval.peerId, { decision: decision as FileChangeApprovalDecision })
    this.approvals.delete(approvalId)
  }

  async dispose() {
    for (const approval of this.approvals.values()) this.peer?.respond(approval.peerId, { decision: 'cancel' })
    this.approvals.clear()
    this.peer?.dispose()
    this.peer = undefined
    await this.supervisor.stop('codex-app-server')
  }

  private async ensureConnected(): Promise<CodexJsonRpcPeer> {
    if (this.peer && this.child && !this.child.killed) return this.peer
    const managed = this.supervisor.start('codex-app-server', this.command, ['app-server', '--stdio'])
    this.child = this.supervisor.getChild(managed.id)
    if (!this.child) throw new Error('Codex App Server 子进程不可用')
    const peer = new CodexJsonRpcPeer(this.child.stdout, this.child.stdin)
    peer.on('notification', (message) => this.onNotification(message as { method: string; params?: unknown }))
    peer.on('serverRequest', (message) => this.onServerRequest(message as RpcEnvelope))
    this.child.once('exit', () => { peer.dispose(); if (this.peer === peer) this.peer = undefined; for (const run of this.active.values()) { run.queue.push({ type: 'error', agentId: 'codex', conversationId: run.conversationId, runId: run.runId, content: 'Codex App Server 异常退出', timestamp: Date.now() }); run.queue.end() }; this.active.clear() })
    const params: InitializeParams = { clientInfo: { name: 'agenthub_desktop', title: 'AgentHub Desktop', version: this.version }, capabilities: null }
    await peer.request('initialize', params)
    peer.notify('initialized')
    this.peer = peer
    return peer
  }

  private onNotification(notification: { method: string; params?: unknown }) {
    const params = this.record(notification.params)
    const threadId = this.string(params.threadId)
    const turnId = this.extractId(params.turn) ?? this.string(params.turnId)
    for (const [runId, run] of this.active) {
      if (threadId && run.threadId !== threadId) continue
      if (turnId && run.turnId && run.turnId !== turnId) continue
      const event = normalizeCodexNotification(notification, { agentId: 'codex', conversationId: run.conversationId, runId })
      if (event) run.queue.push(event)
      if (notification.method === 'turn/completed') { run.queue.end(); this.active.delete(runId) }
    }
  }

  private onServerRequest(request: RpcEnvelope) {
    const params = request.params
    const run = [...this.active.values()].find((item) => item.threadId === this.string(params.threadId) && (!item.turnId || item.turnId === this.string(params.turnId)))
    if (!run || !this.peer) { this.peer?.reject(request.id, -32602, 'No active AgentHub run for approval'); return }
    const approvalId = `${request.method.includes('commandExecution') ? 'command' : 'file'}:${request.id}`
    const kind = request.method.includes('commandExecution') ? 'command' : 'file'
    this.approvals.set(approvalId, { peerId: request.id, kind, runId: run.runId })
    const content = kind === 'command' ? this.string(params.command) || 'Codex 请求执行命令' : this.string(params.reason) || 'Codex 请求修改文件'
    run.queue.push({ type: 'approval.requested', agentId: 'codex', conversationId: run.conversationId, runId: run.runId, approvalId, content, options: ['accept', 'acceptForSession', 'decline', 'cancel'], metadata: { cwd: params.cwd, reason: params.reason, kind }, timestamp: Date.now() })
  }

  private record(value: unknown) { return value && typeof value === 'object' ? value as Record<string, unknown> : {} }
  private string(value: unknown) { return typeof value === 'string' ? value : undefined }
  private extractId(value: unknown) { const item = this.record(value); return this.string(item.id ?? item.threadId ?? item.turnId) }
  private short(value: string) { return value.length > 12 ? `${value.slice(0, 8)}…` : value }
}
