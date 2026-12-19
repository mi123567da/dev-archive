export {}

declare global {
  interface Window {
    agentHub?: {
      platform: string
      version: string
      windowControls: {
        minimize: () => Promise<boolean>
        maximize: () => Promise<boolean>
        close: () => Promise<boolean>
      }
      agents: { list: () => Promise<Array<{ id: string; online: boolean; message?: string; capabilities?: Record<string, boolean> }>>; status: () => Promise<Array<{ id: string; online: boolean; message?: string; capabilities?: Record<string, boolean> }>> }
      conversations: {
        list: (agentId?: string) => Promise<import('./types').Conversation[]>
        messages: (conversationId: string) => Promise<import('./types').Message[]>
        create: (input: { agentId: string; title?: string; workingDirectory?: string }) => Promise<import('./types').Conversation>
        delete: (conversationId: string) => Promise<void>
        send: (input: { conversationId: string; content: string; model?: string; provider?: string }) => Promise<import('./types').AgentRun>
        stop: (runId: string) => Promise<void>
      }
      approvals: { resolve: (approvalId: string, decision: string) => Promise<void> }
      hermes: {
        modelOptions: () => Promise<{ currentProvider?: string; currentModel?: string; deepSeekConfigured: boolean; models: Array<{ provider: string; model: string }> }>
        configurePlaywright: () => Promise<{ backupPath: string; npxCommand: string; profileDirectory: string; outputDirectory: string }>
        restart: () => Promise<{ restarted: boolean; message?: string }>
        openModelConfiguration: () => Promise<boolean>
      }
      codex: { selectWorkingDirectory: () => Promise<string | null> }
      logs: { list: () => Promise<string[]> }
      settings: { get: () => Promise<{ mockAgents: boolean }>; set: (key: string, value: boolean) => Promise<unknown> }
      onAgentEvent: (listener: (event: import('./types').AgentEvent) => void) => () => void
    }
  }
}
