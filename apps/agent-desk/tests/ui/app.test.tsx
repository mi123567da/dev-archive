import { existsSync } from "node:fs";
import { resolve } from "node:path";
import { fireEvent, render, screen, waitFor } from "@testing-library/react";
import { expect, it, vi } from "vitest";

it("renders the QQ-style agent desk with quota-saving controls", async () => {
  const modulePath = resolve("src/App.tsx");
  expect(existsSync(modulePath), "src/App.tsx should exist").toBe(true);
  if (!existsSync(modulePath)) return;

  const fetchMock = vi.fn().mockImplementation(async (input: RequestInfo | URL) => {
    const url = String(input);
    if (url === "/api/status") {
      return { ok: true, json: async () => ({ codex: true, deepseek: true }) };
    }
    if (url === "/api/tasks") {
      return { ok: true, json: async () => ({ id: "task-1", status: "queued" }) };
    }
    return {
      ok: true,
      json: async () => ({
        id: "task-1",
        status: "completed",
        request: { prompt: "整理 README" },
        timeline: [],
        result: { output: "完成", route: { reason: "省额度" } }
      })
    };
  });
  vi.stubGlobal("fetch", fetchMock);
  const appImport = "../../src/App.js";
  const { default: App } = await import(/* @vite-ignore */ appImport);
  render(<App />);

  expect(screen.getByText("AI 调度台")).toBeInTheDocument();
  expect(screen.getByText("省额度")).toBeInTheDocument();
  expect(screen.getByText("严格监工")).toBeInTheDocument();
  expect(screen.getByRole("button", { name: "发送任务" })).toBeInTheDocument();

  fireEvent.change(screen.getByLabelText("任务内容"), { target: { value: "整理 README" } });
  fireEvent.click(screen.getByRole("button", { name: "发送任务" }));
  await waitFor(() => {
    expect(fetchMock).toHaveBeenCalledWith(
      "/api/tasks",
      expect.objectContaining({ method: "POST" })
    );
  });
});
