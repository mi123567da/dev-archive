import { existsSync } from "node:fs";
import { resolve } from "node:path";
import type { AddressInfo } from "node:net";
import { afterEach, describe, expect, it, vi } from "vitest";

const modulePath = resolve("server/api.ts");
const servers: Array<{ close: () => void }> = [];

afterEach(() => {
  servers.splice(0).forEach((server) => server.close());
});

async function loadApi() {
  expect(existsSync(modulePath), "server/api.ts should exist").toBe(true);
  if (!existsSync(modulePath)) return null;
  return import("../../server/api.js");
}

describe("local API", () => {
  it("reports local agent availability without exposing credentials", async () => {
    const api = await loadApi();
    if (!api) return;
    const server = api.createApiServer({
      hasDeepSeekKey: () => true,
      hasCodexCli: () => true
    });
    servers.push(server);
    await new Promise<void>((resolveReady) => server.listen(0, "127.0.0.1", resolveReady));
    const port = (server.address() as AddressInfo).port;
    const response = await fetch(`http://127.0.0.1:${port}/api/status`);
    expect(await response.json()).toEqual({ codex: true, deepseek: true });
  });

  it("queues a valid task and returns its final result", async () => {
    const api = await loadApi();
    if (!api) return;
    const executeTask = vi.fn().mockResolvedValue({
      status: "completed",
      route: { complexity: "simple", risk: "normal", strategy: "worker_only", reason: "省额度" },
      output: "完成"
    });
    const server = api.createApiServer({ executeTask });
    servers.push(server);
    await new Promise<void>((resolveReady) => server.listen(0, "127.0.0.1", resolveReady));
    const port = (server.address() as AddressInfo).port;
    const created = await fetch(`http://127.0.0.1:${port}/api/tasks`, {
      method: "POST",
      headers: { "content-type": "application/json" },
      body: JSON.stringify({
        prompt: "整理 README",
        workspace: process.cwd(),
        mode: "economy",
        sandbox: "read-only"
      })
    });
    expect(created.status).toBe(202);
    const queued = (await created.json()) as { id: string };
    await new Promise((resolveWait) => setTimeout(resolveWait, 10));
    const response = await fetch(`http://127.0.0.1:${port}/api/tasks/${queued.id}`);
    const task = await response.json();
    expect(task).toMatchObject({ status: "completed", result: { output: "完成" } });
  });
});
