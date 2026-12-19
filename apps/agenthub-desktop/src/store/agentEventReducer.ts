import type { AgentEvent, Message } from '../types'

export function reduceAgentEvent(messages: Message[], event: AgentEvent): Message[] {
  if (event.type === 'message.delta') {
    const existing = messages.findIndex((item) => item.metadata?.runId === event.runId && item.role === 'assistant' && item.status === 'streaming')
    if (existing >= 0) return messages.map((item, index) => index === existing ? { ...item, content: item.content + event.content } : item)
    return [...messages, { id: `${event.runId}-assistant`, conversationId: event.conversationId, role: 'assistant', content: event.content, createdAt: event.timestamp, status: 'streaming', metadata: { runId: event.runId } }]
  }
  if (event.type === 'message.completed') return messages.map((item) => item.metadata?.runId === event.runId && item.role === 'assistant' ? { ...item, content: event.content || item.content, status: 'completed' } : item)
  if (event.type === 'tool.started' || event.type === 'tool.completed') return [...messages, { id: `${event.runId}-${event.timestamp}-${messages.length}`, conversationId: event.conversationId, role: 'tool', content: event.content || event.toolName, createdAt: event.timestamp, status: event.type === 'tool.completed' ? 'completed' : 'streaming', metadata: { ...event.metadata, runId: event.runId, toolName: event.toolName, eventType: event.type } }]
  if (event.type === 'approval.requested') return [...messages, { id: event.approvalId, conversationId: event.conversationId, role: 'tool', content: event.content, createdAt: event.timestamp, status: 'streaming', metadata: { runId: event.runId, approvalId: event.approvalId, options: event.options, eventType: event.type, ...event.metadata } }]
  if (event.type === 'error' && event.conversationId) return [...messages, { id: `${event.runId ?? 'error'}-${event.timestamp}`, conversationId: event.conversationId, role: 'system', content: event.content, createdAt: event.timestamp, status: 'failed' }]
  return messages
}
