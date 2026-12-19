import { useEffect, useMemo, useRef, useState } from "react";
import {
  Bot,
  CheckCircle2,
  Clock3,
  Coins,
  FolderOpen,
  MessageSquareText,
  Send,
  ShieldCheck,
  UserRound,
  Wrench
} from "lucide-react";

type AgentMode = "economy" | "supervised";
type SandboxMode = "read-only" | "workspace-write";
type TaskStatus = "queued" | "running" | "completed" | "needs_confirmation" | "failed";

interface AgentStatus {
  codex: boolean;
  deepseek: boolean;
}

interface TaskRecord {
  id: string;
  status: TaskStatus;
  request?: { prompt: string };
  timeline?: Array<{ stage: string; label: string; timestamp: string }>;
  result?: {
    plan?: string;
    output?: string;
    review?: string;
    route?: { reason: string };
  };
  error?: string;
}

interface ChatMessage {
  id: string;
  sender: "system" | "user" | "codex" | "deepseek";
  name: string;
  text: string;
  time: string;
}

const defaultWorkspace = "./workspace";

const initialMessages: ChatMessage[] = [
  {
    id: "welcome",
    sender: "system",
    name: "调度中心",
    text: "已启用省额度路由：简单任务交给 DeepSeek，复杂任务才请 Codex 规划。高风险操作会先暂停。",
    time: "刚刚"
  }
];

const roleMeta = {
  system: { avatar: "控", className: "system" },
  user: { avatar: "我", className: "user" },
  codex: { avatar: "C", className: "codex" },
  deepseek: { avatar: "D", className: "deepseek" }
} as const;

const taskStatusLabels: Record<TaskStatus, string> = {
  queued: "排队中",
  running: "运行中",
  completed: "已完成",
  needs_confirmation: "待确认",
  failed: "执行失败"
};

function taskStatusLabel(status?: TaskStatus) {
  return status !== undefined && Object.hasOwn(taskStatusLabels, status) ? taskStatusLabels[status] : status;
}

function formatTime() {
  return new Intl.DateTimeFormat("zh-CN", { hour: "2-digit", minute: "2-digit" }).format(new Date());
}

export default function App() {
  const [agentStatus, setAgentStatus] = useState<AgentStatus>({ codex: false, deepseek: false });
  const [mode, setMode] = useState<AgentMode>("economy");
  const [sandbox, setSandbox] = useState<SandboxMode>("read-only");
  const [workspace, setWorkspace] = useState(() => localStorage.getItem("qq-agent-workspace") ?? defaultWorkspace);
  const [prompt, setPrompt] = useState("");
  const [messages, setMessages] = useState<ChatMessage[]>(initialMessages);
  const [tasks, setTasks] = useState<TaskRecord[]>([]);
  const [activeTask, setActiveTask] = useState<TaskRecord | null>(null);
  const [error, setError] = useState("");
  const chatEndRef = useRef<HTMLDivElement>(null);

  useEffect(() => {
    fetch("/api/status")
      .then((response) => response.json())
      .then(setAgentStatus)
      .catch(() => setError("无法连接本地调度服务，请确认后端已经启动。"));
  }, []);

  useEffect(() => {
    if (typeof chatEndRef.current?.scrollIntoView === "function") {
      chatEndRef.current.scrollIntoView({ behavior: "smooth" });
    }
  }, [messages, activeTask?.timeline?.length]);

  const busy = activeTask?.status === "queued" || activeTask?.status === "running";
  const routeLabel = useMemo(() => {
    if (mode === "supervised") return "Codex → DeepSeek → Codex";
    return "自动判断 → DeepSeek 优先";
  }, [mode]);

  const appendResultMessages = (task: TaskRecord) => {
    const additions: ChatMessage[] = [];
    if (task.result?.plan) {
      additions.push({ id: `${task.id}-plan`, sender: "codex", name: "Codex 规划师", text: task.result.plan, time: formatTime() });
    }
    if (task.result?.output) {
      additions.push({ id: `${task.id}-output`, sender: "deepseek", name: "DeepSeek 执行员", text: task.result.output, time: formatTime() });
    }
    if (task.result?.review) {
      additions.push({ id: `${task.id}-review`, sender: "codex", name: "Codex 监工", text: task.result.review, time: formatTime() });
    }
    if (task.status === "needs_confirmation") {
      additions.push({
        id: `${task.id}-paused`,
        sender: "system",
        name: "安全提醒",
        text: task.result?.route?.reason ?? "任务已暂停，需要你确认后才能继续。",
        time: formatTime()
      });
    }
    if (task.status === "failed") {
      additions.push({ id: `${task.id}-failed`, sender: "system", name: "运行错误", text: task.error ?? "任务执行失败。", time: formatTime() });
    }
    if (additions.length) setMessages((current) => [...current, ...additions]);
  };

  const pollTask = async (id: string) => {
    for (let attempt = 0; attempt < 1_200; attempt += 1) {
      await new Promise((resolve) => setTimeout(resolve, 900));
      const response = await fetch(`/api/tasks/${id}`);
      if (!response.ok) throw new Error("无法读取任务状态");
      const task = (await response.json()) as TaskRecord;
      setActiveTask(task);
      setTasks((current) => current.map((item) => (item.id === task.id ? task : item)));
      if (["completed", "needs_confirmation", "failed"].includes(task.status)) {
        appendResultMessages(task);
        return;
      }
    }
    throw new Error("任务运行时间过长，已停止前端等待。后台进程可能仍在运行。需要检查后再继续。");
  };

  const submitTask = async () => {
    const taskPrompt = prompt.trim();
    if (!taskPrompt || busy) return;
    setError("");
    localStorage.setItem("qq-agent-workspace", workspace);
    setMessages((current) => [
      ...current,
      { id: crypto.randomUUID(), sender: "user", name: "你", text: taskPrompt, time: formatTime() }
    ]);
    setPrompt("");

    try {
      const response = await fetch("/api/tasks", {
        method: "POST",
        headers: { "content-type": "application/json" },
        body: JSON.stringify({ prompt: taskPrompt, workspace, mode, sandbox })
      });
      const body = (await response.json()) as { id?: string; status?: TaskStatus; error?: string };
      if (!response.ok || !body.id) throw new Error(body.error ?? "任务提交失败");
      const queued: TaskRecord = { id: body.id, status: body.status ?? "queued", request: { prompt: taskPrompt }, timeline: [] };
      setActiveTask(queued);
      setTasks((current) => [queued, ...current]);
      await pollTask(body.id);
    } catch (caught) {
      setError(caught instanceof Error ? caught.message : "任务提交失败");
    }
  };

  return (
    <main className="desktop-shell">
      <section className="qq-window" aria-label="QQ 风格 AI 调度台">
        <header className="titlebar">
          <div className="brand-lockup">
            <div className="penguin-mark" aria-hidden="true">企</div>
            <div>
              <h1>AI 调度台</h1>
              <p>QQ AGENT DESK · 本地模式</p>
            </div>
          </div>
          <div className="window-buttons" aria-hidden="true"><span>—</span><span>□</span><span>×</span></div>
        </header>

        <div className="profile-strip">
          <div className="profile-avatar">调</div>
          <div className="profile-copy">
            <strong>总调度员</strong>
            <span>在线 · 先省额度，再办好事情</span>
          </div>
          <div className="service-lights">
            <span className={agentStatus.deepseek ? "online" : "offline"}>DeepSeek</span>
            <span className={agentStatus.codex ? "online" : "offline"}>Codex</span>
          </div>
        </div>

        <div className="workspace-grid">
          <aside className="buddy-panel">
            <div className="panel-heading"><MessageSquareText size={15} /> 任务联系人</div>
            <div className="buddy-list">
              <button className="buddy active" type="button">
                <span className="buddy-avatar codex">C</span>
                <span><strong>Codex 监工</strong><small>规划与验收 · 按需上线</small></span>
                <i className={agentStatus.codex ? "presence online" : "presence"} />
              </button>
              <button className="buddy" type="button">
                <span className="buddy-avatar deepseek">D</span>
                <span><strong>DeepSeek 执行员</strong><small>主要工作进程</small></span>
                <i className={agentStatus.deepseek ? "presence online" : "presence"} />
              </button>
              <button className="buddy" type="button">
                <span className="buddy-avatar router">路</span>
                <span><strong>本地路由器</strong><small>规则判断 · 不花额度</small></span>
                <i className="presence online" />
              </button>
            </div>

            <div className="panel-heading task-heading"><Clock3 size={15} /> 最近任务</div>
            <div className="task-list">
              {tasks.length === 0 ? <p className="empty-list">还没有任务记录</p> : tasks.map((task) => (
                <button type="button" className={activeTask?.id === task.id ? "task-row active" : "task-row"} key={task.id} onClick={() => setActiveTask(task)}>
                  <span>{task.status === "completed" ? <CheckCircle2 size={14} /> : <Clock3 size={14} />}</span>
                  <span><strong>{task.request?.prompt ?? "未命名任务"}</strong><small>{taskStatusLabel(task.status)}</small></span>
                </button>
              ))}
            </div>
          </aside>

          <section className="chat-panel">
            <div className="chat-toolbar">
              <div><strong>总调度群</strong><span>{routeLabel}</span></div>
              <span className="quota-chip"><Coins size={14} /> Codex 节省模式</span>
            </div>

            <div className="message-scroll" aria-live="polite">
              <div className="day-divider"><span>今天</span></div>
              {messages.map((message) => {
                const meta = roleMeta[message.sender];
                return (
                  <article className={`message ${meta.className}`} key={message.id}>
                    <div className="message-avatar">{meta.avatar}</div>
                    <div className="message-body">
                      <header><strong>{message.name}</strong><time>{message.time}</time></header>
                      <div className="bubble">{message.text}</div>
                    </div>
                  </article>
                );
              })}
              {busy && (
                <article className="message system working">
                  <div className="message-avatar">…</div>
                  <div className="message-body">
                    <header><strong>正在处理</strong><time>{taskStatusLabel(activeTask?.status)}</time></header>
                    <div className="bubble">
                      {(activeTask?.timeline?.at(-1)?.label) ?? "路由器正在分配任务"}
                      <span className="typing-dots"><i /><i /><i /></span>
                    </div>
                  </div>
                </article>
              )}
              <div ref={chatEndRef} />
            </div>

            <div className="composer">
              <div className="mode-row" aria-label="调度模式">
                <button type="button" className={mode === "economy" ? "mode active" : "mode"} onClick={() => setMode("economy")}><Coins size={15} />省额度</button>
                <button type="button" className={mode === "supervised" ? "mode active" : "mode"} onClick={() => setMode("supervised")}><ShieldCheck size={15} />严格监工</button>
                <button type="button" className={sandbox === "workspace-write" ? "permission writable" : "permission"} onClick={() => setSandbox((value) => value === "read-only" ? "workspace-write" : "read-only")}>
                  <Wrench size={14} />{sandbox === "read-only" ? "只读" : "允许改文件"}
                </button>
              </div>
              <label className="workspace-field">
                <FolderOpen size={15} />
                <span>工作目录</span>
                <input value={workspace} onChange={(event) => setWorkspace(event.target.value)} />
              </label>
              <div className="input-row">
                <label className="sr-only" htmlFor="task-prompt">任务内容</label>
                <textarea id="task-prompt" aria-label="任务内容" value={prompt} onChange={(event) => setPrompt(event.target.value)} onKeyDown={(event) => {
                  if (event.nativeEvent.isComposing || event.nativeEvent.keyCode === 229) return;
                  if (event.key === "Enter" && !event.shiftKey) {
                    event.preventDefault();
                    void submitTask();
                  }
                }} placeholder="给调度台下任务，Enter 发送，Shift+Enter 换行" />
                <button className="send-button" type="button" aria-label="发送任务" disabled={!prompt.trim() || busy} onClick={() => void submitTask()}><Send size={19} /></button>
              </div>
              {error && <p className="error-banner">{error}</p>}
            </div>
          </section>

          <aside className="info-panel">
            <div className="panel-heading"><ShieldCheck size={15} /> 调度规则</div>
            <div className="route-board">
              <div className="route-step"><span>1</span><div><strong>本地识别</strong><small>零模型调用</small></div></div>
              <div className="route-line" />
              <div className="route-step worker"><span>2</span><div><strong>DeepSeek 工作</strong><small>执行与工具调用</small></div></div>
              <div className="route-line optional" />
              <div className="route-step supervisor"><span>3</span><div><strong>Codex 监工</strong><small>复杂任务才介入</small></div></div>
            </div>
            <div className="notice-box">
              <strong>群公告</strong>
              <p>默认只读。允许改文件后，DeepSeek 才能写入当前工作目录。</p>
              <p>删除、凭据、付款与生产发布会自动暂停。</p>
            </div>
            <div className="member-count"><UserRound size={15} /><span>3 个代理在线候命</span><Bot size={18} /></div>
          </aside>
        </div>

        <footer className="statusbar">
          <span>本机回环连接</span>
          <span>{sandbox === "read-only" ? "只读沙箱" : "工作区可写"}</span>
          <span>{mode === "economy" ? "额度优先" : "质量优先"}</span>
        </footer>
      </section>
    </main>
  );
}
