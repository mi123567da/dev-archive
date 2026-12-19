import { useEffect, useMemo, useRef, useState } from 'react'
import ReactMarkdown from 'react-markdown'
import { CheckCircle2, CircleStop, Cog, FolderInput, ListTodo, MessageSquareText, Minus, PanelLeftClose, PanelLeftOpen, Plus, RefreshCw, Send, Settings2, Square, TerminalSquare, XCircle } from 'lucide-react'
import { useAppStore } from './store/useAppStore'
import type { Agent, AgentRun, Message } from './types'

const EMPTY_MESSAGES: Message[] = []

const runStatusLabels: Record<AgentRun['status'], string> = {
  queued: '排队中',
  running: '运行中',
  waiting_approval: '等待批准',
  stopping: '正在停止',
  completed: '已完成',
  failed: '执行失败',
  cancelled: '已取消',
}

function runStatusLabel(status: AgentRun['status']) {
  return Object.hasOwn(runStatusLabels, status) ? runStatusLabels[status] : status
}

function WindowActions() {
  const control = (action: 'minimize' | 'maximize' | 'close') => { void window.agentHub?.windowControls[action]() }
  return <div className="classic-window-actions"><button aria-label="最小化" onClick={() => control('minimize')}><Minus size={13} /></button><button aria-label="最大化或还原" onClick={() => control('maximize')}><Square size={10} /></button><button aria-label="关闭" onClick={() => control('close')}><XCircle size={13} /></button></div>
}

function Avatar({ agent, size = 'normal' }: { agent: Agent; size?: 'small' | 'normal' | 'large' }) {
  return <div className={`avatar avatar-${size}`} style={{ '--agent-accent': agent.accent } as React.CSSProperties}><span>{agent.initials}</span><i className={`presence presence-${agent.status}`} /></div>
}

function ApprovalCard({ message }: { message: Message }) {
  const resolve = useAppStore((state) => state.resolveApproval)
  const approvalId = String(message.metadata?.approvalId ?? '')
  const options = Array.isArray(message.metadata?.options) ? message.metadata.options.map(String) : []
  return <div className="approval-card"><strong>需要你的批准</strong><p>{message.content}</p>{message.metadata?.cwd ? <small>目录：{String(message.metadata.cwd)}</small> : null}<div className="approval-actions">{options.map((option) => <button key={option} className={option === 'accept' ? 'primary-button' : 'secondary-button'} disabled={message.status !== 'streaming'} onClick={() => void resolve(approvalId, option)}>{option === 'accept' ? '本次允许' : option === 'acceptForSession' ? '本会话允许' : option === 'decline' ? '拒绝' : '取消'}</button>)}</div></div>
}

function MessageContent({ message }: { message: Message }) {
  if (message.metadata?.eventType === 'approval.requested') return <ApprovalCard message={message} />
  if (message.role === 'tool') return <div className="tool-card"><strong>{String(message.metadata?.toolName ?? '工具事件')}</strong><pre>{message.content}</pre></div>
  return <div className="bubble"><ReactMarkdown>{message.content}</ReactMarkdown>{message.status === 'streaming' ? <span className="typing-caret" /> : null}</div>
}

function ChatView() {
  const agents = useAppStore((state) => state.agents)
  const activeAgentId = useAppStore((state) => state.activeAgentId)
  const conversationId = useAppStore((state) => state.activeConversationId)
  const conversation = useAppStore((state) => state.conversations.find((item) => item.id === state.activeConversationId))
  const messageMap = useAppStore((state) => state.messages)
  const messages = conversationId ? messageMap[conversationId] ?? EMPTY_MESSAGES : EMPTY_MESSAGES
  const runs = useAppStore((state) => state.runs)
  const sendMessage = useAppStore((state) => state.sendMessage)
  const stopReply = useAppStore((state) => state.stopReply)
  const createConversation = useAppStore((state) => state.createConversation)
  const selectWorkingDirectory = useAppStore((state) => state.selectWorkingDirectory)
  const modelOptions = useAppStore((state) => state.modelOptions)
  const selectedModel = useAppStore((state) => state.selectedModel)
  const selectedProvider = useAppStore((state) => state.selectedProvider)
  const setModel = useAppStore((state) => state.setModel)
  const [draft, setDraft] = useState('')
  const [error, setError] = useState('')
  const scrollRef = useRef<HTMLDivElement>(null)
  const agent = agents.find((item) => item.id === activeAgentId) ?? agents[0]
  const supported = activeAgentId === 'hermes' || activeAgentId === 'codex'
  const isRunning = runs.some((run) => run.conversationId === conversationId && ['running', 'waiting_approval', 'stopping'].includes(run.status)) || messages.some((message) => message.status === 'streaming')
  useEffect(() => { scrollRef.current?.scrollTo({ top: scrollRef.current.scrollHeight, behavior: 'smooth' }) }, [messages])
  const submit = async () => { if (!draft.trim()) return; const content = draft; setDraft(''); setError(''); try { await sendMessage(content) } catch (reason) { setError(reason instanceof Error ? reason.message : String(reason)); setDraft(content) } }

  return <section className="chat-panel">
    <header className="chat-header"><Avatar agent={agent} size="small" /><div><h1>{agent.name}</h1><p><i className={`presence-inline presence-${agent.status}`} />{agent.statusText}</p></div><div className="header-tools">
      {activeAgentId === 'hermes' ? <select aria-label="Hermes 模型" value={selectedModel && selectedProvider ? `${selectedProvider}/${selectedModel}` : ''} onChange={(event) => setModel(event.target.value)}><option value="">Hermes 当前模型</option>{modelOptions.models.map((item) => <option key={`${item.provider}/${item.model}`} value={`${item.provider}/${item.model}`}>{item.provider} / {item.model}</option>)}</select> : null}
      {activeAgentId === 'codex' ? <button title="选择工作目录" onClick={() => void selectWorkingDirectory()}><FolderInput size={18} /></button> : null}<button title="Agent 信息"><Settings2 size={18} /></button></div></header>
    <div className="retro-notice"><TerminalSquare size={15} />{supported ? `真实 ${agent.name} 连接 · ${conversation ? conversation.title : '尚未创建对话'}${conversation?.externalId ? ` · ${conversation.externalId.slice(0, 10)}…` : ''}` : '尚未接入 · 本轮不会生成模拟回复'}</div>
    <div className="messages" ref={scrollRef}>{messages.length ? messages.map((message) => <article key={message.id} className={`message-row ${message.role === 'user' ? 'mine' : ''} ${message.role === 'system' ? 'system' : ''}`}>{message.role !== 'system' ? message.role === 'user' ? <div className="avatar avatar-small user-avatar"><span>ME</span></div> : <Avatar agent={agent} size="small" /> : null}<div className="message-body">{message.role !== 'system' ? <div className="message-meta"><strong>{message.role === 'user' ? '我' : message.role === 'tool' ? '工具' : agent.name}</strong><time>{new Date(message.createdAt).toLocaleTimeString('zh-CN', { hour: '2-digit', minute: '2-digit' })}</time></div> : null}<MessageContent message={message} /></div></article>) : <div className="empty-state"><h2>{supported ? '开始真实会话' : `${agent.name} 尚未接入`}</h2><p>{supported ? '消息和运行记录将由 Electron 主进程持久化。' : '该入口仅保留状态，不会生成模拟消息。'}</p>{supported ? <button className="primary-button" onClick={() => void createConversation()}><Plus size={15} />新建对话</button> : null}</div>}</div>
    {error ? <div className="inline-error">{error}</div> : null}
    <div className="composer"><textarea aria-label="消息内容" value={draft} disabled={!supported} onChange={(event) => setDraft(event.target.value)} onKeyDown={(event) => { if (event.nativeEvent.isComposing || event.nativeEvent.keyCode === 229) return; if (event.key === 'Enter' && !event.shiftKey) { event.preventDefault(); void submit() } }} placeholder={supported ? `发送给 ${agent.name}…` : `${agent.name} 尚未接入`} /><div className="composer-actions"><small>{conversation?.workingDirectory ? `工作目录：${conversation.workingDirectory}` : 'Enter 发送 · Shift+Enter 换行'}</small><button className="secondary-button" disabled={!isRunning} onClick={() => void stopReply()}><CircleStop size={15} />停止</button><button className="primary-button" disabled={!supported || !draft.trim()} onClick={() => void submit()}><Send size={15} />发送</button></div></div>
  </section>
}

function TasksView() {
  const runs = useAppStore((state) => state.runs)
  const stop = useAppStore((state) => state.stopReply)
  return <section className="content-page"><div className="page-title"><small>REAL RUNS</small><h1>任务记录</h1><p>真实 Hermes 与 Codex 运行状态。</p></div><div className="task-table">{runs.length ? runs.map((run: AgentRun) => <article key={run.id}><div className="task-table-top"><span className={`task-status task-${run.status === 'completed' ? 'success' : run.status === 'failed' ? 'failed' : 'running'}`}>{run.status === 'completed' ? <CheckCircle2 size={13} /> : run.status === 'failed' ? <XCircle size={13} /> : <CircleStop size={13} />}{runStatusLabel(run.status)}</span><time>{new Date(run.startedAt).toLocaleString('zh-CN')}</time></div><h3>{run.agentId} · {run.id.slice(0, 8)}</h3>{run.error ? <p>{run.error}</p> : null}{['running', 'waiting_approval'].includes(run.status) ? <button className="secondary-button" onClick={() => void stop()}><Square size={13} />停止任务</button> : null}</article>) : <div className="empty-state"><p>暂无运行记录</p></div>}</div></section>
}

function SettingsView() {
  const settings = useAppStore((state) => state.settings)
  const updateSettings = useAppStore((state) => state.updateSettings)
  const modelOptions = useAppStore((state) => state.modelOptions)
  const playwright = useAppStore((state) => state.playwright)
  const logs = useAppStore((state) => state.logs)
  const configure = useAppStore((state) => state.configurePlaywright)
  const restart = useAppStore((state) => state.restartHermes)
  const openModel = useAppStore((state) => state.openHermesModelConfiguration)
  const refresh = useAppStore((state) => state.refreshStatuses)
  return <section className="content-page settings-page"><div className="page-title"><small>LOCAL CONTROL PLANE</small><h1>系统控制台</h1><p>密钥不会发送到 Renderer；这里只显示能力与脱敏日志。</p></div><div className="settings-card"><h2>Hermes / DeepSeek</h2><div className="setting-row"><div><b>DeepSeek</b><small>{modelOptions.deepSeekConfigured ? '已在 Hermes 中配置' : '尚未在 Hermes 中配置'}</small></div><button className="secondary-button" onClick={() => void openModel()}>打开 Hermes 模型配置</button></div><div className="setting-row"><div><b>Playwright MCP</b><small>{playwright.configured ? '已配置 · 浏览器模式：可见' : '尚未由 AgentHub 配置'}</small>{playwright.message ? <small>{playwright.message}</small> : null}</div><button className="primary-button" onClick={() => void configure()}>配置 Playwright MCP</button></div>{playwright.profileDirectory ? <div className="mini-log"><p>Profile：{playwright.profileDirectory}</p><p>输出：{playwright.outputDirectory}</p></div> : null}<div className="settings-footer"><button className="secondary-button" onClick={() => void restart()}>重启 Hermes</button><button className="secondary-button" onClick={() => void refresh()}><RefreshCw size={15} />重试连接</button></div></div><div className="settings-card"><h2>最近脱敏日志</h2><div className="mini-log">{logs.length ? logs.slice(-30).map((line, index) => <p key={`${index}-${line}`}>{line}</p>) : <p>暂无日志</p>}</div></div><div className="settings-card"><h2>外观</h2><div className="theme-options">{(['light', 'dark', 'glass'] as const).map((theme) => <button key={theme} className={settings.theme === theme ? 'active' : ''} onClick={() => updateSettings({ theme })}><span className={`theme-preview preview-${theme}`} /><b>{theme === 'light' ? '浅色' : theme === 'dark' ? '深色' : '玻璃'}</b></button>)}</div></div></section>
}

function AiSwitcher({ collapsed, onToggle }: { collapsed: boolean; onToggle: () => void }) {
  const agents = useAppStore((state) => state.agents); const active = useAppStore((state) => state.activeAgentId); const view = useAppStore((state) => state.view); const selectAgent = useAppStore((state) => state.selectAgent); const selectView = useAppStore((state) => state.selectView)
  return <aside className="ai-switcher" data-testid="ai-switcher"><div className="ai-switcher-brand">AH</div><span className="ai-switcher-label">更换 AI</span><div className="ai-buttons">{agents.map((agent) => <button key={agent.id} className={view === 'messages' && active === agent.id ? 'active' : ''} onClick={() => void selectAgent(agent.id)} title={agent.name}><Avatar agent={agent} size="small" /><span>{agent.name}</span></button>)}</div><div className="ai-switcher-bottom"><button className={view === 'tasks' ? 'active' : ''} onClick={() => selectView('tasks')} title="任务"><ListTodo size={19} /></button><button className={view === 'settings' ? 'active' : ''} onClick={() => selectView('settings')} title="设置"><Cog size={19} /></button>{collapsed ? <button onClick={onToggle} title="展开会话栏"><PanelLeftOpen size={19} /></button> : null}</div></aside>
}

function ConversationList({ onCollapse }: { onCollapse: () => void }) {
  const agents = useAppStore((state) => state.agents); const active = useAppStore((state) => state.activeAgentId); const allConversations = useAppStore((state) => state.conversations); const conversations = useMemo(() => allConversations.filter((item) => item.agentId === active), [allConversations, active]); const activeConversation = useAppStore((state) => state.activeConversationId); const select = useAppStore((state) => state.selectConversation); const create = useAppStore((state) => state.createConversation); const agent = agents.find((item) => item.id === active) ?? agents[0]; const supported = active === 'hermes' || active === 'codex'
  return <aside className="conversation-sidebar" data-testid="conversation-list"><header><div><small>当前 AI</small><h2>{agent.name}</h2></div><button onClick={onCollapse}><PanelLeftClose size={18} /></button></header><button className="new-conversation" disabled={!supported} onClick={() => void create()}><Plus size={16} />新建对话</button><div className="conversation-heading"><span>对话</span><small>{conversations.length}</small></div><div className="conversation-items">{conversations.map((conversation) => <button key={conversation.id} className={conversation.id === activeConversation ? 'active' : ''} onClick={() => void select(conversation.id)}><MessageSquareText size={16} /><span><b>{conversation.title}</b><small>{conversation.externalId ? `Thread ${conversation.externalId.slice(0, 8)}…` : conversation.workingDirectory ?? '本地会话'}</small></span><time>{new Date(conversation.updatedAt).toLocaleTimeString('zh-CN', { hour: '2-digit', minute: '2-digit' })}</time></button>)}</div><footer><i className={`presence-inline presence-${agent.status}`} />{agent.statusText}</footer></aside>
}

function App() {
  const view = useAppStore((state) => state.view); const settings = useAppStore((state) => state.settings); const initialize = useAppStore((state) => state.initialize); const [collapsed, setCollapsed] = useState(false)
  useEffect(() => { void initialize() }, [initialize])
  const style = useMemo(() => ({ '--ui-font-size': `${settings.fontSize}px`, '--ui-radius': `${settings.radius}px`, '--ui-opacity': settings.opacity / 100, '--custom-background': settings.backgroundImage ? `url("${settings.backgroundImage}")` : 'none' }) as React.CSSProperties, [settings])
  return <main className={`app-shell unified-shell theme-${settings.theme}`} style={style}><section className="unified-app-window" data-testid="unified-app-window"><header className="unified-titlebar"><div><span>AH</span><b>AgentHub Desktop</b><small>真实本地 Agent 控制台</small></div><WindowActions /></header><div className={`unified-body ${collapsed ? 'sidebar-collapsed' : ''}`}><AiSwitcher collapsed={collapsed} onToggle={() => setCollapsed(false)} />{!collapsed ? <ConversationList onCollapse={() => setCollapsed(true)} /> : null}<div className="unified-workspace">{view === 'messages' ? <ChatView /> : view === 'tasks' ? <TasksView /> : <SettingsView />}</div></div></section></main>
}

export default App
