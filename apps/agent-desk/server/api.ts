import { randomUUID } from "node:crypto";
import { existsSync, statSync } from "node:fs";
import { createServer, type IncomingMessage, type ServerResponse } from "node:http";
import { spawnSync } from "node:child_process";
import { resolve } from "node:path";
import { executeTask as defaultExecuteTask, type TaskRequest, type TaskResult } from "./orchestrator.js";
import { resolveCodexRuntime } from "./runtime.js";

interface TimelineEntry {
  stage: string;
  label: string;
  timestamp: string;
}

interface TaskRecord {
  id: string;
  request: TaskRequest;
  status: "queued" | "running" | "completed" | "needs_confirmation" | "failed";
  createdAt: string;
  timeline: TimelineEntry[];
  result?: TaskResult;
  error?: string;
}

interface ApiDependencies {
  hasDeepSeekKey?: () => boolean;
  hasCodexCli?: () => boolean;
  executeTask?: typeof defaultExecuteTask;
}

function sendJson(response: ServerResponse, status: number, body: unknown) {
  response.writeHead(status, {
    "content-type": "application/json; charset=utf-8",
    "cache-control": "no-store"
  });
  response.end(JSON.stringify(body));
}

async function readJson(request: IncomingMessage): Promise<unknown> {
  const chunks: Buffer[] = [];
  let size = 0;
  for await (const chunk of request) {
    const buffer = Buffer.from(chunk);
    size += buffer.length;
    if (size > 65_536) throw new Error("请求内容过大");
    chunks.push(buffer);
  }
  return JSON.parse(Buffer.concat(chunks).toString("utf8"));
}

function parseTaskRequest(body: unknown): TaskRequest {
  if (!body || typeof body !== "object") throw new Error("任务格式无效");
  const value = body as Record<string, unknown>;
  const prompt = typeof value.prompt === "string" ? value.prompt.trim() : "";
  const workspace = typeof value.workspace === "string" ? resolve(value.workspace) : "";
  const mode = value.mode === "supervised" ? "supervised" : "economy";
  const sandbox = value.sandbox === "workspace-write" ? "workspace-write" : "read-only";

  if (!prompt || prompt.length > 12_000) throw new Error("任务内容不能为空，且最多 12000 字");
  if (!workspace || !existsSync(workspace) || !statSync(workspace).isDirectory()) {
    throw new Error("工作目录不存在或不是文件夹");
  }
  return { prompt, workspace, mode, sandbox };
}

export function createApiServer(dependencies: ApiDependencies = {}) {
  const tasks = new Map<string, TaskRecord>();
  const hasDeepSeekKey = dependencies.hasDeepSeekKey ?? (() => Boolean(process.env.DEEPSEEK_API_KEY));
  const hasCodexCli = dependencies.hasCodexCli ?? (() => {
    const runtime = resolveCodexRuntime();
    const result = spawnSync(runtime.executable, [...runtime.prefixArgs, "--version"], { windowsHide: true, shell: false });
    return result.status === 0;
  });
  const execute = dependencies.executeTask ?? defaultExecuteTask;

  return createServer(async (request, response) => {
    const url = new URL(request.url ?? "/", "http://127.0.0.1");

    if (request.method === "GET" && url.pathname === "/api/status") {
      sendJson(response, 200, { codex: hasCodexCli(), deepseek: hasDeepSeekKey() });
      return;
    }

    if (request.method === "POST" && url.pathname === "/api/tasks") {
      try {
        const taskRequest = parseTaskRequest(await readJson(request));
        const id = randomUUID();
        const record: TaskRecord = {
          id,
          request: taskRequest,
          status: "queued",
          createdAt: new Date().toISOString(),
          timeline: []
        };
        tasks.set(id, record);
        sendJson(response, 202, { id, status: record.status });

        queueMicrotask(async () => {
          record.status = "running";
          try {
            record.result = await execute(taskRequest, {
              onStage: (stage, event) => {
                record.timeline.push({
                  stage,
                  label: event?.label ?? `${stage} 已启动`,
                  timestamp: event?.timestamp ?? new Date().toISOString()
                });
              }
            });
            record.status = record.result.status;
          } catch (error) {
            record.status = "failed";
            record.error = error instanceof Error ? error.message : "未知错误";
          }
        });
      } catch (error) {
        sendJson(response, 400, { error: error instanceof Error ? error.message : "请求无效" });
      }
      return;
    }

    const taskMatch = url.pathname.match(/^\/api\/tasks\/([a-f0-9-]+)$/i);
    if (request.method === "GET" && taskMatch) {
      const task = tasks.get(taskMatch[1]);
      if (!task) sendJson(response, 404, { error: "任务不存在" });
      else sendJson(response, 200, task);
      return;
    }

    sendJson(response, 404, { error: "未找到接口" });
  });
}
