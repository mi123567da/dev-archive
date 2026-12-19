export type AgentId = 'hermes' | 'codex' | 'ufo' | 'maibot' | 'napcat' | 'system'
export type Conversation = { id: string; agentId: AgentId; title: string; externalId?: string; workingDirectory?: string; model?: string; provider?: string; createdAt: number; updatedAt: number }
export type Message = { id: string; conversationId: string; role: 'user' | 'assistant' | 'system' | 'tool'; content: string; createdAt: number; status?: 'streaming' | 'completed' | 'failed' | 'cancelled'; metadata?: Record<string, unknown> }
export type AgentRun = { id: string; agentId: AgentId; conversationId: string; externalRunId?: string; externalTurnId?: string; status: 'queued' | 'running' | 'waiting_approval' | 'stopping' | 'completed' | 'failed' | 'cancelled'; startedAt: number; completedAt?: number; error?: string }
type EventBase = { agentId: AgentId; conversationId: string; runId: string; timestamp: number }
export type AgentEvent =
  | (EventBase & { type: 'message.delta'; content: string })
  | (EventBase & { type: 'message.completed'; content?: string })
  | (EventBase & { type: 'tool.started' | 'tool.completed'; toolName: string; content?: string; metadata?: Record<string, unknown> })
  | (EventBase & { type: 'approval.requested'; approvalId: string; content: string; options: string[]; metadata?: Record<string, unknown> })
  | { type: 'status' | 'log' | 'error'; agentId: AgentId; conversationId?: string; runId?: string; content: string; timestamp: number }

export type AgentStatus = 'online' | 'offline' | 'running' | 'connected'

export type Agent = {
  id: string
  name: string
  initials: string
  status: AgentStatus
  statusText: string
  latestMessage: string
  unread: number
  accent: string
}

export type ChatMessage = {
  id: string
  sender: 'user' | 'agent' | 'system'
  content: string
  timestamp: number
  streaming?: boolean
}

export type Task = {
  id: string
  agentId: string
  title: string
  status: 'running' | 'success' | 'failed' | 'stopped'
  startedAt: string
  logs: string[]
}

export type ThemeMode = 'light' | 'dark' | 'glass'

export type AppSettings = {
  theme: ThemeMode
  fontSize: number
  radius: number
  opacity: number
  backgroundImage: string
}
