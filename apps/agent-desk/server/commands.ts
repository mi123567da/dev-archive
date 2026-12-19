export type AgentProvider = "deepseek" | "codex";
export type SandboxMode = "read-only" | "workspace-write";

export interface AgentCommandInput {
  provider: AgentProvider;
  prompt: string;
  workspace: string;
  sandbox: SandboxMode;
}

export interface AgentCommand {
  executable: string;
  args: string[];
}

export function buildAgentCommand(input: AgentCommandInput): AgentCommand {
  const args = [
    "exec",
    "--ephemeral",
    "--json",
    "--color",
    "never",
    "--skip-git-repo-check",
    "-C",
    input.workspace,
    "-s",
    input.sandbox
  ];

  if (input.provider === "deepseek") {
    args.push(
      "-c",
      'model_provider="deepseek"',
      "-c",
      'model="deepseek-v4-flash"',
      "-c",
      'model_reasoning_effort="high"',
      "-c",
      'model_providers.deepseek.name="DeepSeek"',
      "-c",
      'model_providers.deepseek.base_url="https://api.deepseek.com/"',
      "-c",
      'model_providers.deepseek.wire_api="responses"',
      "-c",
      'model_providers.deepseek.env_key="DEEPSEEK_API_KEY"',
      "-c",
      "model_providers.deepseek.requires_openai_auth=false"
    );
  } else {
    args.push("-c", 'model_reasoning_effort="medium"');
  }

  args.push(input.prompt);
  return { executable: "codex", args };
}
