import { z } from 'zod'

const id = z.string().trim().min(1).max(200)
export const conversationCreateSchema = z.object({ agentId: z.enum(['hermes', 'codex']), title: z.string().trim().min(1).max(200).optional(), workingDirectory: z.string().max(32_768).optional() })
export const conversationDeleteSchema = z.object({ conversationId: id })
export const conversationSendSchema = z.object({ conversationId: id, content: z.string().trim().min(1).max(1_000_000), model: z.string().max(200).optional(), provider: z.string().max(200).optional() })
export const conversationStopSchema = z.object({ runId: id })
export const approvalResolveSchema = z.object({ approvalId: id, decision: z.enum(['accept', 'acceptForSession', 'decline', 'cancel']) })
export const openPathSchema = z.object({ path: z.string().min(1).max(32_768) })
export const settingsSetSchema = z.object({ key: z.enum(['mockAgents']), value: z.boolean() })
