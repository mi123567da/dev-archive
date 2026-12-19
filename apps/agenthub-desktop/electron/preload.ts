import { contextBridge, ipcRenderer } from 'electron'

contextBridge.exposeInMainWorld('agentHub', {
  platform: process.platform,
  version: '0.1.0',
  windowControls: {
    minimize: () => ipcRenderer.invoke('window-control', 'minimize'),
    maximize: () => ipcRenderer.invoke('window-control', 'maximize'),
    close: () => ipcRenderer.invoke('window-control', 'close'),
  },
  agents: {
    list: () => ipcRenderer.invoke('agent:list'),
    status: () => ipcRenderer.invoke('agent:status'),
  },
  conversations: {
    list: (agentId?: string) => ipcRenderer.invoke('conversation:list', { agentId }),
    messages: (conversationId: string) => ipcRenderer.invoke('conversation:messages', { conversationId }),
    create: (input: { agentId: string; title?: string; workingDirectory?: string }) => ipcRenderer.invoke('conversation:create', input),
    delete: (conversationId: string) => ipcRenderer.invoke('conversation:delete', { conversationId }),
    send: (input: { conversationId: string; content: string; model?: string; provider?: string }) => ipcRenderer.invoke('conversation:send', input),
    stop: (runId: string) => ipcRenderer.invoke('conversation:stop', { runId }),
  },
  approvals: { resolve: (approvalId: string, decision: string) => ipcRenderer.invoke('approval:resolve', { approvalId, decision }) },
  hermes: {
    modelOptions: () => ipcRenderer.invoke('hermes:model-options'),
    configurePlaywright: () => ipcRenderer.invoke('hermes:configure-playwright'),
    restart: () => ipcRenderer.invoke('hermes:restart'),
    openModelConfiguration: () => ipcRenderer.invoke('hermes:open-model-configuration'),
  },
  codex: { selectWorkingDirectory: () => ipcRenderer.invoke('codex:select-working-directory') },
  logs: { list: () => ipcRenderer.invoke('logs:list') },
  settings: { get: () => ipcRenderer.invoke('settings:get'), set: (key: string, value: boolean) => ipcRenderer.invoke('settings:set', { key, value }) },
  onAgentEvent: (listener: (event: unknown) => void) => {
    const handler = (_event: Electron.IpcRendererEvent, value: unknown) => listener(value)
    ipcRenderer.on('agent:event', handler)
    return () => ipcRenderer.removeListener('agent:event', handler)
  },
})
