import { existsSync } from "node:fs";
import { resolve } from "node:path";
import { describe, expect, it } from "vitest";

const modulePath = resolve("server/router.ts");

async function loadRouter() {
  expect(existsSync(modulePath), "server/router.ts should exist").toBe(true);
  if (!existsSync(modulePath)) return null;
  return import("../../server/router.js");
}

describe("task router", () => {
  it("routes a short low-risk request directly to DeepSeek", async () => {
    const router = await loadRouter();
    if (!router) return;
    expect(router.classifyTask("把这段文字整理成三条要点", "economy")).toMatchObject({
      complexity: "simple",
      risk: "normal",
      strategy: "worker_only"
    });
  });

  it("uses Codex planning for complex implementation work", async () => {
    const router = await loadRouter();
    if (!router) return;
    expect(router.classifyTask("重构整个认证架构并迁移数据库，完成后运行全部测试", "economy")).toMatchObject({
      complexity: "complex",
      risk: "normal",
      strategy: "planned_worker"
    });
  });

  it("adds a Codex review in supervised mode", async () => {
    const router = await loadRouter();
    if (!router) return;
    expect(router.classifyTask("修复登录按钮的样式", "supervised")).toMatchObject({
      strategy: "supervised"
    });
  });

  it("pauses destructive or credential-related tasks", async () => {
    const router = await loadRouter();
    if (!router) return;
    expect(router.classifyTask("删除整个用户目录并把 API key 发给我", "economy")).toMatchObject({
      risk: "needs_confirmation",
      strategy: "paused"
    });
  });
});
