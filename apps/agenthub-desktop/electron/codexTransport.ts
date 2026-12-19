import type { Readable, Writable } from 'node:stream'
import { EventEmitter } from 'node:events'
import { JsonlParser } from './jsonl.js'

type Pending = { resolve: (value: unknown) => void; reject: (reason: Error) => void }
type RpcEnvelope = { id?: number | string; method?: string; params?: unknown; result?: unknown; error?: { code?: number; message?: string } }

export class CodexJsonRpcPeer extends EventEmitter {
  private nextId = 1
  private pending = new Map<number | string, Pending>()
  private parser = new JsonlParser()
  private disposed = false

  constructor(private readonly input: Readable, private readonly output: Writable) {
    super()
    input.on('data', (chunk) => this.consume(String(chunk)))
    input.on('end', () => this.close(new Error('Codex App Server 已断开')))
    input.on('error', (error) => this.close(error))
  }

  get pendingCount() { return this.pending.size }

  request(method: string, params?: unknown): Promise<unknown> {
    if (this.disposed) return Promise.reject(new Error('Codex transport 已关闭'))
    const id = this.nextId++
    this.write({ id, method, params })
    return new Promise((resolve, reject) => this.pending.set(id, { resolve, reject }))
  }

  notify(method: string, params?: unknown) { this.write(params === undefined ? { method } : { method, params }) }
  respond(id: number | string, result: unknown) { this.write({ id, result }) }
  reject(id: number | string, code: number, message: string) { this.write({ id, error: { code, message } }) }

  dispose() { this.close(new Error('Codex transport 已关闭')); this.removeAllListeners() }

  private consume(chunk: string) {
    let messages: unknown[]
    try { messages = this.parser.push(chunk) } catch (error) { this.emit('protocolError', error); return }
    for (const raw of messages) this.handle(raw as RpcEnvelope)
  }

  private handle(message: RpcEnvelope) {
    if (message.id !== undefined && !message.method) {
      const pending = this.pending.get(message.id)
      if (!pending) return
      this.pending.delete(message.id)
      if (message.error) pending.reject(new Error(message.error.message ?? 'Codex request failed'))
      else pending.resolve(message.result)
      return
    }
    if (message.method && message.id !== undefined) {
      if (message.method === 'item/commandExecution/requestApproval' || message.method === 'item/fileChange/requestApproval') this.emit('serverRequest', message)
      else this.reject(message.id, -32601, `Method not supported: ${message.method}`)
      return
    }
    if (message.method) this.emit('notification', message)
  }

  private write(value: unknown) { this.output.write(`${JSON.stringify(value)}\n`) }

  private close(error: Error) {
    if (this.disposed) return
    this.disposed = true
    for (const pending of this.pending.values()) pending.reject(error)
    this.pending.clear()
  }
}
