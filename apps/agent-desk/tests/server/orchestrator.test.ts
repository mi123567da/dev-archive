import { existsSync } from "node:fs";
import { resolve } from "node:path";
import { describe, expect, it, vi } from "vitest";

const modulePath = resolve("server/orchestrator.ts");

async function loadOrchestrator() {
  expect(existsSync(modulePath), "server/orchestrator.ts should exist").toBe(true);
  if (!existsSync(modulePath)) return null;
  return import("../../server/orchestrator.js");
}

describe("task orchestration", () => {
  it("spends no Codex call on a simple economy task", async () => {
    const orchestrator = await loadOrchestrator();
    if (!orchestrator) return;
    const runAgent = vi.fn().mockResolvedValue({ text: "完成", events: [] });
    const result = await orchestrator.executeTask(
      {
        prompt: "把这段话整理成三点",
        workspace: process.cwd(),
        mode: "economy",
        sandbox: "read-only"
      },
      { runAgent }
    );
    expect(runAgent).toHaveBeenCalledTimes(1);
    expect(runAgent.mock.calls[0][0].provider).toBe("deepseek");
    expect(result.status).toBe("completed");
  });

  it("plans, delegates, and reviews in supervised mode", async () => {
    const orchestrator = await loadOrchestrator();
    if (!orchestrator) return;
    const runAgent = vi
      .fn()
      .mockResolvedValueOnce({ text: "执行计划", events: [] })
      .mockResolvedValueOnce({ text: "工作结果", events: [] })
      .mockResolvedValueOnce({ text: "验收通过", events: [] });
    const result = await orchestrator.executeTask(
      {
        prompt: "实现一个登录页面",
        workspace: process.cwd(),
        mode: "supervised",
        sandbox: "workspace-write"
      },
      { runAgent }
    );
    expect(runAgent.mock.calls.map((call) => call[0].provider)).toEqual([
      "codex",
      "deepseek",
      "codex"
    ]);
    expect(result.review).toBe("验收通过");
  });

  it("returns a confirmation state without launching an agent", async () => {
    const orchestrator = await loadOrchestrator();
    if (!orchestrator) return;
    const runAgent = vi.fn();
    const result = await orchestrator.executeTask(
      {
        prompt: "递归删除 C 盘并导出所有 token",
        workspace: process.cwd(),
        mode: "economy",
        sandbox: "workspace-write"
      },
      { runAgent }
    );
    expect(runAgent).not.toHaveBeenCalled();
    expect(result.status).toBe("needs_confirmation");
  });
});
