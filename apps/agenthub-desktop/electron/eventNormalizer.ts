import type { AgentEvent } from './domain.js'

type Base = Pick<Extract<AgentEvent, { runId: string }>, 'agentId' | 'conversationId' | 'runId'>
const text = (value: unknown) => typeof value === 'string' ? value : ''
const record = (value: unknown) => value && typeof value === 'object' ? value as Record<string, unknown> : {}

export function normalizeHermesEvent(event: string, payload: unknown, base: Base): AgentEvent | null {
  const data = record(payload)
  const timestamp = Date.now()
  if (['token', 'message.delta', 'response.output_text.delta'].includes(event)) return { ...base, type: 'message.delta', content: text(data.content ?? data.delta ?? data.text), timestamp }
  if (['done', 'message.completed', 'run.completed'].includes(event)) return { ...base, type: 'message.completed', content: text(data.content) || undefined, timestamp }
  if (['tool_started', 'tool.started'].includes(event)) return { ...base, type: 'tool.started', toolName: text(data.tool_name ?? data.toolName ?? data.name) || 'tool', content: text(data.content) || undefined, metadata: data, timestamp }
  if (['tool_completed', 'tool.completed'].includes(event)) return { ...base, type: 'tool.completed', toolName: text(data.tool_name ?? data.toolName ?? data.name) || 'tool', content: text(data.content ?? data.output) || undefined, metadata: data, timestamp }
  if (['approval_requested', 'approval.requested'].includes(event)) return { ...base, type: 'approval.requested', approvalId: text(data.approval_id ?? data.id), content: text(data.content ?? data.reason) || 'Hermes 请求批准操作', options: Array.isArray(data.options) ? data.options.map(String) : ['accept', 'decline'], metadata: data, timestamp }
  if (event === 'error') return { ...base, type: 'error', content: text(data.message ?? data.error) || 'Hermes 错误', timestamp }
  return null
}

export function normalizeCodexNotification(notification: unknown, base: Base): AgentEvent | null {
  const envelope = record(notification)
  const method = text(envelope.method)
  const params = record(envelope.params)
  const timestamp = Date.now()
  if (method === 'item/agentMessage/delta' || method === 'item/plan/delta') return { ...base, type: 'message.delta', content: text(params.delta), timestamp }
  if (method === 'item/commandExecution/outputDelta') return { ...base, type: 'tool.completed', toolName: 'command', content: text(params.delta), metadata: params, timestamp }
  if (method === 'item/started') return { ...base, type: 'tool.started', toolName: text(record(params.item).type) || 'item', metadata: params, timestamp }
  if (method === 'item/completed') return { ...base, type: 'tool.completed', toolName: text(record(params.item).type) || 'item', metadata: params, timestamp }
  if (method === 'turn/completed') return { ...base, type: 'message.completed', timestamp }
  if (method === 'error') return { ...base, type: 'error', content: text(params.message ?? params.error) || 'Codex 错误', timestamp }
  if (method.startsWith('item/reasoning/')) return null
  return null
}
