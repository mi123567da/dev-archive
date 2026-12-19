import type { Agent } from '../types'

export const initialAgents: Agent[] = [
  { id: 'codex', name: 'Codex', initials: 'CX', status: 'offline', statusText: '正在检测…', latestMessage: 'Codex App Server', unread: 0, accent: '#f3a847' },
  { id: 'hermes', name: 'Hermes', initials: 'HE', status: 'offline', statusText: '正在检测…', latestMessage: 'Hermes API Server', unread: 0, accent: '#8d96a3' },
  { id: 'ufo', name: 'UFO', initials: 'UF', status: 'offline', statusText: '尚未接入', latestMessage: '尚未接入', unread: 0, accent: '#7bdcb5' },
  { id: 'maibot', name: 'MaiBot', initials: 'MB', status: 'offline', statusText: '尚未接入', latestMessage: '尚未接入', unread: 0, accent: '#9d8cff' },
  { id: 'napcat', name: 'NapCat', initials: 'NC', status: 'offline', statusText: '尚未接入', latestMessage: '尚未接入', unread: 0, accent: '#6eb9ff' },
]
