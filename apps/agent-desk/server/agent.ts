import { spawn } from "node:child_process";
import { createInterface } from "node:readline";
import { buildAgentCommand, type AgentCommandInput } from "./commands.js";
import { resolveCodexRuntime } from "./runtime.js";

export interface AgentEvent {
  type: string;
  label: string;
  timestamp: string;
}

export interface AgentRunResult {
  text: string;
  events: AgentEvent[];
}

export interface RunAgentInput extends AgentCommandInput {
  onEvent?: (event: AgentEvent) => void;
}

function describeEvent(event: Record<string, unknown>): string | null {
  if (event.type === "turn.started") return "已开始处理";
  if (event.type === "turn.completed") return "处理完成";
  if (event.type === "turn.failed") return "处理失败";
  if (event.type === "error") return "运行发生错误";
  const item = event.item as Record<string, unknown> | undefined;
  if (event.type === "item.started" && item?.type === "command_execution") return "正在使用终端工具";
  if (event.type === "item.started" && item?.type === "mcp_tool_call") return "正在调用集成工具";
  if (event.type === "item.completed" && item?.type === "file_change") return "已更新工作区文件";
  return null;
}

export function runAgent(input: RunAgentInput): Promise<AgentRunResult> {
  const command = buildAgentCommand(input);
  const runtime = resolveCodexRuntime();

  return new Promise((resolve, reject) => {
    const child = spawn(runtime.executable, [...runtime.prefixArgs, ...command.args], {
      cwd: input.workspace,
      env: process.env,
      windowsHide: true,
      shell: false,
      stdio: ["ignore", "pipe", "pipe"]
    });
    const events: AgentEvent[] = [];
    const messages: string[] = [];
    let stderr = "";

    const pushEvent = (type: string, label: string) => {
      const event = { type, label, timestamp: new Date().toISOString() };
      events.push(event);
      input.onEvent?.(event);
    };

    const output = createInterface({ input: child.stdout });
    output.on("line", (line) => {
      try {
        const event = JSON.parse(line) as Record<string, unknown>;
        const label = describeEvent(event);
        if (label) pushEvent(String(event.type), label);
        const item = event.item as Record<string, unknown> | undefined;
        if (event.type === "item.completed" && item?.type === "agent_message" && typeof item.text === "string") {
          messages.push(item.text);
        }
      } catch {
        if (line.trim()) messages.push(line.trim());
      }
    });

    child.stderr.on("data", (chunk: Buffer) => {
      if (stderr.length < 2_000_000) stderr += chunk.toString("utf8");
    });
    child.on("error", reject);
    child.on("close", (code) => {
      if (code !== 0) {
        reject(new Error(stderr.trim() || `Agent process exited with code ${code}`));
        return;
      }
      resolve({ text: messages.at(-1) ?? "任务已完成，但没有返回文字结果。", events });
    });
  });
}
