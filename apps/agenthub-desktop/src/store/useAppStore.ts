import { create } from 'zustand'
import { persist } from 'zustand/middleware'
import { initialAgents } from '../data/mockData'
import type { Agent, AgentId, AgentRun, AppSettings, Conversation, Message } from '../types'
import { reduceAgentEvent } from './agentEventReducer'

type AppView = 'messages' | 'agents' | 'tasks' | 'settings'
type ModelOptions = { currentProvider?: string; currentModel?: string; deepSeekConfigured: boolean; models: Array<{ provider: string; model: string }> }
type PlaywrightStatus = { configured: boolean; profileDirectory?: string; outputDirectory?: string; message?: string }

const defaultSettings: AppSettings = { theme: 'light', fontSize: 15, radius: 18, opacity: 92, backgroundImage: '' }
let unsubscribeEvents: (() => void) | undefined

type AppState = {
  view: AppView
  activeAgentId: AgentId
  activeConversationId?: string
  agents: Agent[]
  conversations: Conversation[]
  messages: Record<string, Message[]>
  runs: AgentRun[]
  settings: AppSettings
  initialized: boolean
  modelOptions: ModelOptions
  selectedModel?: string
  selectedProvider?: string
  playwright: PlaywrightStatus
  logs: string[]
  initialize: () => Promise<void>
  refreshStatuses: () => Promise<void>
  selectView: (view: AppView) => void
  selectAgent: (agentId: string) => Promise<void>
  selectConversation: (conversationId: string) => Promise<void>
  createConversation: () => Promise<Conversation | undefined>
  deleteConversation: (conversationId: string) => Promise<void>
  sendMessage: (content: string) => Promise<void>
  stopReply: () => Promise<void>
  resolveApproval: (approvalId: string, decision: string) => Promise<void>
  selectWorkingDirectory: () => Promise<void>
  setModel: (value: string) => void
  configurePlaywright: () => Promise<void>
  restartHermes: () => Promise<void>
  openHermesModelConfiguration: () => Promise<void>
  updateSettings: (settings: Partial<AppSettings>) => void
  resetSettings: () => void
  resetDemo: () => void
}

const updateAgentStatus = (agents: Agent[], statuses: Array<{ id: string; online: boolean; message?: string }>) => agents.map((agent) => {
  const status = statuses.find((item) => item.id === agent.id)
  if (!status) return agent
  const unavailable = ['ufo', 'maibot', 'napcat'].includes(agent.id)
  return { ...agent, status: status.online ? 'online' as const : 'offline' as const, statusText: unavailable ? '尚未接入' : status.message ?? (status.online ? '在线' : '离线'), latestMessage: unavailable ? '尚未接入' : status.message ?? agent.latestMessage, unread: 0 }
})

export const useAppStore = create<AppState>()(
  persist((set, get) => ({
    view: 'messages', activeAgentId: 'codex', agents: initialAgents.map((agent) => ({ ...agent, status: 'offline', statusText: ['ufo', 'maibot', 'napcat'].includes(agent.id) ? '尚未接入' : '正在检测…', unread: 0 })), conversations: [], messages: {}, runs: [], settings: defaultSettings, initialized: false,
    modelOptions: { deepSeekConfigured: false, models: [] }, playwright: { configured: false }, logs: [],
    initialize: async () => {
      const api = window.agentHub
      if (!api || get().initialized) return
      unsubscribeEvents?.()
      unsubscribeEvents = api.onAgentEvent((event) => set((state) => ({ messages: { ...state.messages, [event.conversationId ?? 'system']: event.conversationId ? reduceAgentEvent(state.messages[event.conversationId] ?? [], event) : state.messages.system ?? [] } })))
      const [statuses, conversations, modelOptions, logs] = await Promise.all([api.agents.list(), api.conversations.list(), api.hermes.modelOptions().catch((): ModelOptions => ({ deepSeekConfigured: false, models: [] })), api.logs.list()])
      const activeConversation = conversations.find((item) => item.agentId === get().activeAgentId) ?? conversations[0]
      const messages = activeConversation ? await api.conversations.messages(activeConversation.id) : []
      set((state) => ({ initialized: true, agents: updateAgentStatus(state.agents, statuses), conversations, activeConversationId: activeConversation?.id, activeAgentId: activeConversation?.agentId ?? state.activeAgentId, messages: activeConversation ? { ...state.messages, [activeConversation.id]: messages } : state.messages, modelOptions, selectedModel: modelOptions.currentModel, selectedProvider: modelOptions.currentProvider, logs }))
    },
    refreshStatuses: async () => { const api = window.agentHub; if (!api) return; const [statuses, logs] = await Promise.all([api.agents.status(), api.logs.list()]); set((state) => ({ agents: updateAgentStatus(state.agents, statuses), logs })) },
    selectView: (view) => set({ view }),
    selectAgent: async (agentId) => {
      const id = agentId as AgentId
      set({ view: 'messages', activeAgentId: id })
      const conversation = get().conversations.find((item) => item.agentId === id)
      if (conversation) await get().selectConversation(conversation.id)
      else set({ activeConversationId: undefined })
    },
    selectConversation: async (conversationId) => { const api = window.agentHub; const conversation = get().conversations.find((item) => item.id === conversationId); if (!api || !conversation) return; const messages = await api.conversations.messages(conversationId); set((state) => ({ view: 'messages', activeAgentId: conversation.agentId, activeConversationId: conversationId, messages: { ...state.messages, [conversationId]: messages } })) },
    createConversation: async () => {
      const api = window.agentHub
      if (!api || !['hermes', 'codex'].includes(get().activeAgentId)) return undefined
      let workingDirectory: string | undefined
      if (get().activeAgentId === 'codex') workingDirectory = (await api.codex.selectWorkingDirectory()) ?? undefined
      const conversation = await api.conversations.create({ agentId: get().activeAgentId, title: `${get().activeAgentId === 'codex' ? 'Codex' : 'Hermes'} 新对话`, workingDirectory })
      set((state) => ({ conversations: [conversation, ...state.conversations], activeConversationId: conversation.id, messages: { ...state.messages, [conversation.id]: [] } }))
      return conversation
    },
    deleteConversation: async (conversationId) => { const api = window.agentHub; if (!api) return; await api.conversations.delete(conversationId); const conversations = get().conversations.filter((item) => item.id !== conversationId); const next = conversations.find((item) => item.agentId === get().activeAgentId); set({ conversations, activeConversationId: next?.id }) },
    sendMessage: async (rawContent) => {
      const content = rawContent.trim(); if (!content) return
      const api = window.agentHub; if (!api) return
      if (!['hermes', 'codex'].includes(get().activeAgentId)) throw new Error(`${get().activeAgentId} 尚未接入`)
      let conversationId = get().activeConversationId
      if (!conversationId) conversationId = (await get().createConversation())?.id
      if (!conversationId) return
      const message: Message = { id: crypto.randomUUID(), conversationId, role: 'user', content, createdAt: Date.now(), status: 'completed' }
      set((state) => ({ messages: { ...state.messages, [conversationId!]: [...(state.messages[conversationId!] ?? []), message] } }))
      const run = await api.conversations.send({ conversationId, content, model: get().selectedModel, provider: get().selectedProvider })
      set((state) => ({ runs: [run, ...state.runs] }))
    },
    stopReply: async () => { const run = get().runs.find((item) => item.conversationId === get().activeConversationId && ['running', 'waiting_approval'].includes(item.status)); if (run) { await window.agentHub?.conversations.stop(run.id); set((state) => ({ runs: state.runs.map((item) => item.id === run.id ? { ...item, status: 'stopping' } : item) })) } },
    resolveApproval: async (approvalId, decision) => { await window.agentHub?.approvals.resolve(approvalId, decision); set((state) => ({ messages: Object.fromEntries(Object.entries(state.messages).map(([id, messages]) => [id, messages.map((message) => message.metadata?.approvalId === approvalId ? { ...message, status: decision === 'decline' || decision === 'cancel' ? 'cancelled' : 'completed' } : message)])) })) },
    selectWorkingDirectory: async () => { const directory = await window.agentHub?.codex.selectWorkingDirectory(); const id = get().activeConversationId; if (!directory || !id) return; set((state) => ({ conversations: state.conversations.map((item) => item.id === id ? { ...item, workingDirectory: directory } : item) })) },
    setModel: (value) => { const option = get().modelOptions.models.find((item) => `${item.provider}/${item.model}` === value); if (option) set({ selectedProvider: option.provider, selectedModel: option.model }) },
    configurePlaywright: async () => { try { const result = await window.agentHub?.hermes.configurePlaywright(); if (result) set({ playwright: { configured: true, profileDirectory: result.profileDirectory, outputDirectory: result.outputDirectory, message: '已配置；请重新加载或重启 Hermes' } }) } catch (error) { set({ playwright: { configured: false, message: error instanceof Error ? error.message : String(error) } }) } },
    restartHermes: async () => { const result = await window.agentHub?.hermes.restart(); set((state) => ({ playwright: { ...state.playwright, message: result?.message ?? (result?.restarted ? 'Hermes 已重启' : state.playwright.message) } })); await get().refreshStatuses() },
    openHermesModelConfiguration: async () => { await window.agentHub?.hermes.openModelConfiguration() },
    updateSettings: (settings) => set((state) => ({ settings: { ...state.settings, ...settings } })), resetSettings: () => set({ settings: defaultSettings }),
    resetDemo: () => set({ view: 'messages', activeAgentId: 'codex', activeConversationId: undefined, conversations: [], messages: {}, runs: [], settings: defaultSettings, initialized: false, modelOptions: { deepSeekConfigured: false, models: [] }, playwright: { configured: false }, logs: [] }),
  }), { name: 'agenthub-settings', partialize: (state) => ({ settings: state.settings }) }),
)
