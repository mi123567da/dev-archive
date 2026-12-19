import { runAgent as defaultRunAgent, type AgentEvent, type AgentRunResult, type RunAgentInput } from "./agent.js";
import type { SandboxMode } from "./commands.js";
import { classifyTask, type AgentMode, type RouteDecision } from "./router.js";

export interface TaskRequest {
  prompt: string;
  workspace: string;
  mode: AgentMode;
  sandbox: SandboxMode;
}

export interface TaskResult {
  status: "completed" | "needs_confirmation";
  route: RouteDecision;
  plan?: string;
  output?: string;
  review?: string;
}

interface OrchestratorDependencies {
  runAgent?: (input: RunAgentInput) => Promise<AgentRunResult>;
  onStage?: (stage: string, event?: AgentEvent) => void;
}

const plannerPrompt = (task: string) => `你是任务规划师。只制定一份短而可执行的计划，不要修改文件，不要运行命令。\n\n用户任务：\n${task}`;
const workerPrompt = (task: string, plan?: string) => `你是执行代理。完成用户任务，优先复用现有代码和工具，做最小修改并自行验证。\n\n用户任务：\n${task}${plan ? `\n\nCodex 规划：\n${plan}` : ""}`;
const reviewerPrompt = (task: string, output: string) => `你是只读验收代理。检查工作区现状与执行结果是否满足任务，不要修改文件。明确给出通过、问题和下一步。\n\n原任务：\n${task}\n\nDeepSeek 报告：\n${output}`;

export async function executeTask(
  request: TaskRequest,
  dependencies: OrchestratorDependencies = {}
): Promise<TaskResult> {
  const route = classifyTask(request.prompt, request.mode);
  if (route.strategy === "paused") {
    return { status: "needs_confirmation", route };
  }

  const run = dependencies.runAgent ?? defaultRunAgent;
  const invoke = (stage: string, input: RunAgentInput) => {
    dependencies.onStage?.(stage);
    return run({
      ...input,
      onEvent: (event) => dependencies.onStage?.(stage, event)
    });
  };

  let plan: string | undefined;
  if (route.strategy === "planned_worker" || route.strategy === "supervised") {
    const result = await invoke("planner", {
      provider: "codex",
      prompt: plannerPrompt(request.prompt),
      workspace: request.workspace,
      sandbox: "read-only"
    });
    plan = result.text;
  }

  const work = await invoke("worker", {
    provider: "deepseek",
    prompt: workerPrompt(request.prompt, plan),
    workspace: request.workspace,
    sandbox: request.sandbox
  });

  let review: string | undefined;
  if (route.strategy === "supervised") {
    const result = await invoke("reviewer", {
      provider: "codex",
      prompt: reviewerPrompt(request.prompt, work.text),
      workspace: request.workspace,
      sandbox: "read-only"
    });
    review = result.text;
  }

  return { status: "completed", route, plan, output: work.text, review };
}
