import { existsSync } from "node:fs";
import { resolve } from "node:path";
import { describe, expect, it } from "vitest";

const modulePath = resolve("server/runtime.ts");

async function loadRuntime() {
  expect(existsSync(modulePath), "server/runtime.ts should exist").toBe(true);
  if (!existsSync(modulePath)) return null;
  return import("../../server/runtime.js");
}

describe("Codex runtime resolution", () => {
  it("uses the global npm JavaScript entry on Windows", async () => {
    const runtime = await loadRuntime();
    if (!runtime) return;
    const result = runtime.resolveCodexRuntime({
      platform: "win32",
      appData: (process.env.SystemDrive + '\\Users\\demo\\AppData\\Roaming'),
      nodePath: (process.env.SystemDrive + '\\Program Files\\nodejs\\node.exe'),
      exists: () => true
    });
    expect(result.executable).toBe((process.env.SystemDrive + '\\Program Files\\nodejs\\node.exe'));
    expect(result.prefixArgs[0]).toContain("@openai\\codex\\bin\\codex.js");
  });

  it("uses the codex executable on non-Windows systems", async () => {
    const runtime = await loadRuntime();
    if (!runtime) return;
    expect(runtime.resolveCodexRuntime({ platform: "linux", exists: () => false })).toEqual({
      executable: "codex",
      prefixArgs: []
    });
  });
});
