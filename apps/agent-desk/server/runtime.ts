import { existsSync } from "node:fs";
import { join } from "node:path";

interface RuntimeOptions {
  platform?: NodeJS.Platform | string;
  appData?: string;
  nodePath?: string;
  exists?: (path: string) => boolean;
}

export interface CodexRuntime {
  executable: string;
  prefixArgs: string[];
}

export function resolveCodexRuntime(options: RuntimeOptions = {}): CodexRuntime {
  const platform = options.platform ?? process.platform;
  if (platform !== "win32") return { executable: "codex", prefixArgs: [] };

  const exists = options.exists ?? existsSync;
  const appData = options.appData ?? process.env.APPDATA;
  if (appData) {
    const cliEntry = join(appData, "npm", "node_modules", "@openai", "codex", "bin", "codex.js");
    if (exists(cliEntry)) {
      return { executable: options.nodePath ?? process.execPath, prefixArgs: [cliEntry] };
    }
  }

  return { executable: "codex.exe", prefixArgs: [] };
}
