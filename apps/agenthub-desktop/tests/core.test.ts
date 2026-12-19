import { mkdtemp, readFile, writeFile } from 'node:fs/promises'
import { tmpdir } from 'node:os'
import path from 'node:path'
import { describe, expect, it } from 'vitest'
import { ConversationRepository } from '../electron/conversationRepository.js'
import { JsonlParser } from '../electron/jsonl.js'
import { redact } from '../electron/redaction.js'
import { SseParser } from '../electron/sse.js'

describe('protocol parsers', () => {
  it('parses SSE split at arbitrary boundaries with multiline data and comments', () => {
    const parser = new SseParser()
    const events = [
      ...parser.push(': ping\r\nevent: message.delta\r\ndata: hello'),
      ...parser.push('\r\ndata: world\r\n\r'),
      ...parser.push('\n'),
      ...parser.end(),
    ]
    expect(events).toEqual([{ event: 'message.delta', data: 'hello\nworld' }])
  })

  it('parses JSONL split across chunks and rejects malformed complete lines', () => {
    const parser = new JsonlParser()
    expect(parser.push('{"id":1')).toEqual([])
    expect(parser.push('}\n{"method":"ok"}\n')).toEqual([{ id: 1 }, { method: 'ok' }])
    expect(() => parser.push('{bad}\n')).toThrow(/JSONL/)
  })
})

describe('conversation repository', () => {
  it('writes atomically and preserves a corrupt source as a recovery copy', async () => {
    const directory = await mkdtemp(path.join(tmpdir(), 'agenthub-repo-'))
    const repository = new ConversationRepository(directory)
    await repository.load()
    const conversation = await repository.createConversation({ agentId: 'codex', title: '测试' })
    await repository.appendMessage({ conversationId: conversation.id, role: 'user', content: 'hello' })
    expect((await repository.listMessages(conversation.id))[0]?.content).toBe('hello')

    const file = path.join(directory, 'agenthub-data.json')
    expect(JSON.parse(await readFile(file, 'utf8')).conversations).toHaveLength(1)
    await writeFile(file, '{broken', 'utf8')
    const recovered = new ConversationRepository(directory)
    await recovered.load()
    expect((await recovered.listConversations())).toEqual([])
    expect((await readFile(file, 'utf8')).startsWith('{broken')).toBe(true)
    expect((await recovered.getRecoveryFiles()).length).toBe(1)
  })
})

describe('redaction', () => {
  it('removes secrets from headers, URLs and environment-style values', () => {
    const value = redact('Authorization: Bearer abc123 DEEPSEEK_API_KEY=supersecret https://x.test?token=hello')
    expect(value).not.toContain('abc123')
    expect(value).not.toContain('supersecret')
    expect(value).not.toContain('hello')
    expect(value).toContain('[REDACTED]')
  })
})
