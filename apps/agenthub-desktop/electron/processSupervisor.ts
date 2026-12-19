import { spawn, type ChildProcessWithoutNullStreams, type SpawnOptionsWithoutStdio } from 'node:child_process'
import { redact } from './redaction.js'

export type ManagedProcess = {
  id: string; pid: number; command: string; args: string[]; startedByAgentHub: boolean; startedAt: number
  status: 'starting' | 'running' | 'stopping' | 'stopped' | 'failed'
}

export class ProcessSupervisor {
  private processes = new Map<string, ManagedProcess>()
  private children = new Map<string, ChildProcessWithoutNullStreams>()
  private logs: string[] = []

  start(id: string, command: string, args: string[], options: SpawnOptionsWithoutStdio = {}): ManagedProcess {
    const child = spawn(command, args, { ...options, stdio: ['pipe', 'pipe', 'pipe'], windowsHide: true })
    if (!child.pid) throw new Error(`无法启动进程 ${id}`)
    const managed: ManagedProcess = { id, pid: child.pid, command, args: [...args], startedByAgentHub: true, startedAt: Date.now(), status: 'running' }
    this.processes.set(id, managed)
    this.children.set(id, child)
    child.stderr.on('data', (data) => this.addLog(`[${id}] ${String(data)}`))
    child.on('exit', (code) => {
      managed.status = code === 0 || managed.status === 'stopping' ? 'stopped' : 'failed'
      this.children.delete(id)
    })
    return { ...managed, args: [...managed.args] }
  }

  registerExternal(input: { id: string; pid: number; command: string; args: string[] }) {
    this.processes.set(input.id, { ...input, args: [...input.args], startedByAgentHub: false, startedAt: Date.now(), status: 'running' })
  }

  registerOwnedForTest(input: { id: string; pid: number; command: string; args: string[] }) {
    this.processes.set(input.id, { ...input, args: [...input.args], startedByAgentHub: true, startedAt: Date.now(), status: 'running' })
  }

  getChild(id: string) { return this.children.get(id) }
  list() { return [...this.processes.values()].map((item) => ({ ...item, args: [...item.args] })) }
  listLogs() { return [...this.logs] }
  cleanupCandidates() { return this.list().filter((item) => item.startedByAgentHub && (item.status === 'running' || item.status === 'starting')) }

  async stop(id: string): Promise<void> {
    const managed = this.processes.get(id)
    const child = this.children.get(id)
    if (!managed?.startedByAgentHub || !child) return
    managed.status = 'stopping'
    child.kill('SIGTERM')
    await new Promise<void>((resolve) => {
      const timer = setTimeout(() => { if (!child.killed) child.kill('SIGKILL'); resolve() }, 3000)
      child.once('exit', () => { clearTimeout(timer); resolve() })
    })
  }

  async dispose() { await Promise.all(this.cleanupCandidates().map((item) => this.stop(item.id))) }

  private addLog(value: string) {
    this.logs.push(redact(value).trim())
    if (this.logs.length > 500) this.logs.splice(0, this.logs.length - 500)
  }
}
