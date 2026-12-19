import { describe, expect, it } from 'vitest'
import { reduceAgentEvent } from '../src/store/agentEventReducer'
import type { Message } from '../src/types'

describe('AgentEvent reducer', () => {
  it('coalesces streaming deltas and completes the assistant message', () => {
    const initial: Message[] = []
    const first = reduceAgentEvent(initial, { type: 'message.delta', agentId: 'hermes', conversationId: 'c', runId: 'r', content: '你', timestamp: 1 })
    const second = reduceAgentEvent(first, { type: 'message.delta', agentId: 'hermes', conversationId: 'c', runId: 'r', content: '好', timestamp: 2 })
    const completed = reduceAgentEvent(second, { type: 'message.completed', agentId: 'hermes', conversationId: 'c', runId: 'r', timestamp: 3 })
    expect(completed).toHaveLength(1)
    expect(completed[0]).toMatchObject({ content: '你好', status: 'completed' })
  })

  it('renders tool events as tool messages', () => {
    const messages = reduceAgentEvent([], { type: 'tool.started', agentId: 'codex', conversationId: 'c', runId: 'r', toolName: 'command', content: 'npm test', timestamp: 1 })
    expect(messages[0]).toMatchObject({ role: 'tool', metadata: { toolName: 'command', eventType: 'tool.started' } })
  })
})
