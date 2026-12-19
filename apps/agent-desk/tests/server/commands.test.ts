import { existsSync } from "node:fs";
import { resolve } from "node:path";
import { describe, expect, it } from "vitest";

const modulePath = resolve("server/commands.ts");

async function loadCommands() {
  expect(existsSync(modulePath), "server/commands.ts should exist").toBe(true);
  if (!existsSync(modulePath)) return null;
  return import("../../server/commands.js");
}

describe("agent command builder", () => {
  it("uses the Codex harness with the DeepSeek provider and least privilege", async () => {
    const commands = await loadCommands();
    if (!commands) return;
    const command = commands.buildAgentCommand({
      provider: "deepseek",
      prompt: "整理 README",
      workspace: (process.env.SystemDrive + '\\work'),
      sandbox: "read-only"
    });
    expect(command.executable).toBe("codex");
    expect(command.args).toContain("--ephemeral");
    expect(command.args).toContain("--json");
    expect(command.args).toContain("read-only");
    expect(command.args.join(" ")).toContain("model_provider=\"deepseek\"");
    expect(command.args.join(" ")).toContain("deepseek-v4-flash");
    expect(command.args.at(-1)).toBe("整理 README");
  });

  it("keeps the OpenAI supervisor separate from DeepSeek overrides", async () => {
    const commands = await loadCommands();
    if (!commands) return;
    const command = commands.buildAgentCommand({
      provider: "codex",
      prompt: "只审查结果",
      workspace: (process.env.SystemDrive + '\\work'),
      sandbox: "read-only"
    });
    expect(command.args.join(" ")).not.toContain("model_providers.deepseek");
    expect(command.args.join(" ")).toContain("model_reasoning_effort=\"medium\"");
  });
});
