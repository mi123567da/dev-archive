import { copyFile, mkdir, readFile, readdir, rename, writeFile } from 'node:fs/promises'
import path from 'node:path'
import { randomUUID } from 'node:crypto'
import { z } from 'zod'
import type { AgentId, AgentRun, Conversation, Message } from './domain.js'

const agentIdSchema = z.enum(['hermes', 'codex', 'ufo', 'maibot', 'napcat', 'system'])
const conversationSchema = z.object({ id: z.string(), agentId: agentIdSchema, title: z.string(), externalId: z.string().optional(), workingDirectory: z.string().optional(), model: z.string().optional(), provider: z.string().optional(), createdAt: z.number(), updatedAt: z.number() })
const messageSchema = z.object({ id: z.string(), conversationId: z.string(), role: z.enum(['user', 'assistant', 'system', 'tool']), content: z.string(), createdAt: z.number(), status: z.enum(['streaming', 'completed', 'failed', 'cancelled']).optional(), metadata: z.record(z.string(), z.unknown()).optional() })
const runSchema = z.object({ id: z.string(), agentId: agentIdSchema, conversationId: z.string(), externalRunId: z.string().optional(), externalTurnId: z.string().optional(), status: z.enum(['queued', 'running', 'waiting_approval', 'stopping', 'completed', 'failed', 'cancelled']), startedAt: z.number(), completedAt: z.number().optional(), error: z.string().optional() })
const dataSchema = z.object({ version: z.literal(1), conversations: z.array(conversationSchema), messages: z.array(messageSchema), runs: z.array(runSchema), adapterMappings: z.record(z.string(), z.string()) })
type RepositoryData = z.infer<typeof dataSchema>

const emptyData = (): RepositoryData => ({ version: 1, conversations: [], messages: [], runs: [], adapterMappings: {} })

export class ConversationRepository {
  private readonly file: string
  private data: RepositoryData = emptyData()
  private queue: Promise<void> = Promise.resolve()

  constructor(private readonly directory: string) { this.file = path.join(directory, 'agenthub-data.json') }

  async load() {
    await mkdir(this.directory, { recursive: true })
    try { this.data = dataSchema.parse(JSON.parse(await readFile(this.file, 'utf8'))) }
    catch (error) {
      const code = (error as NodeJS.ErrnoException).code
      if (code === 'ENOENT') { this.data = emptyData(); return }
      const recovery = `${this.file}.corrupt-${new Date().toISOString().replace(/[:.]/g, '-')}`
      await copyFile(this.file, recovery)
      this.data = emptyData()
    }
  }

  async listConversations(agentId?: AgentId) { return this.data.conversations.filter((item) => !agentId || item.agentId === agentId).map((item) => ({ ...item })) as Conversation[] }
  async listMessages(conversationId: string) { return this.data.messages.filter((item) => item.conversationId === conversationId).map((item) => ({ ...item })) as Message[] }
  async listRuns(conversationId?: string) { return this.data.runs.filter((item) => !conversationId || item.conversationId === conversationId).map((item) => ({ ...item })) as AgentRun[] }
  async getConversation(id: string) { const item = this.data.conversations.find((value) => value.id === id); return item ? { ...item } as Conversation : undefined }

  async createConversation(input: { agentId: AgentId; title?: string; externalId?: string; workingDirectory?: string; model?: string; provider?: string }) {
    const now = Date.now()
    const item: Conversation = { id: randomUUID(), agentId: input.agentId, title: input.title ?? '新对话', createdAt: now, updatedAt: now, ...(input.externalId ? { externalId: input.externalId } : {}), ...(input.workingDirectory ? { workingDirectory: input.workingDirectory } : {}), ...(input.model ? { model: input.model } : {}), ...(input.provider ? { provider: input.provider } : {}) }
    this.data.conversations.push(item)
    await this.persist()
    return { ...item }
  }

  async updateConversation(id: string, patch: Partial<Conversation>) { const index = this.data.conversations.findIndex((item) => item.id === id); if (index < 0) throw new Error('会话不存在'); this.data.conversations[index] = { ...this.data.conversations[index], ...patch, id, updatedAt: Date.now() }; await this.persist(); return { ...this.data.conversations[index] } as Conversation }
  async deleteConversation(id: string) { this.data.conversations = this.data.conversations.filter((item) => item.id !== id); this.data.messages = this.data.messages.filter((item) => item.conversationId !== id); this.data.runs = this.data.runs.filter((item) => item.conversationId !== id); await this.persist() }
  async appendMessage(input: Omit<Message, 'id' | 'createdAt'> & Partial<Pick<Message, 'id' | 'createdAt'>>) { const item: Message = { ...input, id: input.id ?? randomUUID(), createdAt: input.createdAt ?? Date.now() }; this.data.messages.push(item); await this.persist(); return { ...item } }
  async upsertRun(run: AgentRun) { const index = this.data.runs.findIndex((item) => item.id === run.id); if (index < 0) this.data.runs.push(run); else this.data.runs[index] = run; await this.persist() }
  async setMapping(key: string, value: string) { this.data.adapterMappings[key] = value; await this.persist() }
  async getRecoveryFiles() { try { return (await readdir(this.directory)).filter((name) => name.startsWith('agenthub-data.json.corrupt-')) } catch { return [] } }

  private async persist() {
    this.queue = this.queue.then(async () => {
      const temporary = `${this.file}.${process.pid}.${randomUUID()}.tmp`
      await writeFile(temporary, `${JSON.stringify(this.data, null, 2)}\n`, 'utf8')
      await rename(temporary, this.file)
    })
    await this.queue
  }
}
