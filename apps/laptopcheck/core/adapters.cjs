"use strict";

const { spawn, execFile } = require("node:child_process");
const { promisify } = require("node:util");
const path = require("node:path");

const execFileAsync = promisify(execFile);

function finite(value) {
  if (typeof value === "number") return Number.isFinite(value) ? value : null;
  if (value === undefined || value === null) return null;
  let text = String(value)
    .trim()
    .replace(/[\u00a0\s]/g, "")
    .replace(/[，]/g, ",");
  if (!text || /^[-–—]$/.test(text)) return null;
  // Handle both 1,234.5 and 1.234,5, as well as decimal-comma values.
  if (/^-?\d{1,3}(\.\d{3})+,\d+$/.test(text))
    text = text.replace(/\./g, "").replace(",", ".");
  else if (/^-?\d{1,3}(,\d{3})+\.\d+$/.test(text))
    text = text.replace(/,/g, "");
  else if (/^-?\d+,\d+$/.test(text)) text = text.replace(",", ".");
  else text = text.replace(/,/g, "");
  const match = text.match(/^-?\d+(?:\.\d+)?(?:e[+-]?\d+)?/i);
  if (!match) return null;
  const number = Number(match[0]);
  return Number.isFinite(number) ? number : null;
}

function parseCpuz(text) {
  if (typeof text !== "string") return { single: null, multi: null };
  const result = { single: null, multi: null };
  const patterns = {
    single:
      /^\s*(?:single(?:\s*[- ]?thread)?|单线程)[^\r\n]*?(?:[:=]\s*|\s+)(\d[\d.,]*)(?:\s*(?:pts?|points?|分))?\s*$/i,
    multi:
      /^\s*(?:multi(?:\s*[- ]?thread)?|多线程)[^\r\n]*?(?:[:=]\s*|\s+)(\d[\d.,]*)(?:\s*(?:pts?|points?|分))?\s*$/i,
  };
  for (const key of Object.keys(patterns)) {
    for (const line of text.split(/\r?\n/)) {
      const match = line.match(patterns[key]);
      if (match) {
        result[key] = finite(match[1]);
        break;
      }
    }
  }
  return result;
}

function parseFurmark(input) {
  let text = typeof input === "string" ? input : "";
  let data = null;
  if (text.trim().startsWith("{") || text.trim().startsWith("[")) {
    try {
      data = JSON.parse(text);
    } catch {
      /* fall through to text parser */
    }
  }
  const objects = [];
  const visit = (value) => {
    if (!value || typeof value !== "object") return;
    if (Array.isArray(value)) return value.forEach(visit);
    objects.push(value);
    Object.values(value).forEach(visit);
  };
  if (data) visit(data);
  const getJson = (keys) => {
    for (const obj of objects)
      for (const [key, value] of Object.entries(obj)) {
        const normalized = key.toLowerCase().replace(/[^a-z]/g, "");
        if (
          keys.includes(normalized) &&
          (typeof value === "string" || typeof value === "number")
        )
          return value;
      }
    return null;
  };
  const textValue = (regex) => {
    const m = text.match(regex);
    return m ? m[1].trim() : null;
  };
  const stats = text.match(
    /^\s*-\s*FPS\s*\(\s*min\s*\/\s*avg\s*\/\s*max\s*\)\s*[:=]\s*([\d.,]+)\s*\/\s*([\d.,]+)\s*\/\s*([\d.,]+)\s*$/im,
  );
  const avg =
    getJson(["averagefps", "avgfps"]) ??
    (stats ? stats[2] : null) ??
    textValue(
      /(?:average|avg(?:\.|erage)?)\s*(?:frame\s*rate|fps)\s*[:=]\s*([\d.,]+)/i,
    ) ??
    textValue(/(?:平均帧率|平均\s*FPS)\s*[:：=]\s*([\d.,]+)/i);
  const min =
    getJson(["minimumfps", "minfps"]) ??
    (stats ? stats[1] : null) ??
    textValue(
      /(?:minimum|min(?:imum)?)\s*(?:frame\s*rate|fps)\s*[:=]\s*([\d.,]+)/i,
    ) ??
    textValue(/(?:最低帧率|最小\s*FPS)\s*[:：=]\s*([\d.,]+)/i);
  let gpu = getJson([
    "gpu",
    "gpuname",
    "adapter",
    "adaptername",
    "graphicscard",
  ]);
  gpu ??= textValue(/^\s*-\s*renderer\s*[:：=]\s*([^\r\n]+)/im);
  gpu ??= textValue(
    /^\s*-\s*GPU\s*\d+\s*:\s*([^\r\n]+?)(?:\s*\[[^\]]+\])?\s*$/im,
  );
  gpu ??= textValue(
    /(?:GPU(?:\s*name)?|Graphics\s*Card|显卡)\s*[:：=]\s*([^\r\n]+)/i,
  );
  return {
    avgFps: finite(avg),
    minFps: finite(min),
    gpu: typeof gpu === "string" && gpu.trim() ? gpu.trim() : null,
  };
}

function parseCsv(text, delimiter) {
  const rows = [];
  let row = [],
    field = "",
    quoted = false;
  for (let i = 0; i < text.length; i += 1) {
    const ch = text[i];
    if (quoted) {
      if (ch === '"' && text[i + 1] === '"') {
        field += '"';
        i += 1;
      } else if (ch === '"') quoted = false;
      else field += ch;
    } else if (ch === '"') quoted = true;
    else if (ch === delimiter) {
      row.push(field);
      field = "";
    } else if (ch === "\n" || ch === "\r") {
      if (ch === "\r" && text[i + 1] === "\n") i += 1;
      row.push(field);
      field = "";
      if (row.some((cell) => cell.trim() !== "")) rows.push(row);
      row = [];
    } else field += ch;
  }
  row.push(field);
  if (row.some((cell) => cell.trim() !== "")) rows.push(row);
  return rows;
}

function detectDelimiter(text) {
  const lines = text
    .replace(/^\uFEFF/, "")
    .split(/\r?\n/)
    .slice(0, 12);
  const counts = [",", ";", "\t"].map((delimiter) => {
    let count = 0;
    for (const line of lines) {
      let quoted = false;
      for (let i = 0; i < line.length; i += 1) {
        if (line[i] === '"') {
          if (quoted && line[i + 1] === '"') i += 1;
          else quoted = !quoted;
        } else if (!quoted && line[i] === delimiter) count += 1;
      }
    }
    return [delimiter, count];
  });
  return counts.sort((a, b) => b[1] - a[1])[0][0];
}

function parseSensors(text, mapping = {}) {
  if (typeof text !== "string" || !text.trim()) return [];
  const rows = parseCsv(text.replace(/^\uFEFF/, ""), detectDelimiter(text));
  if (rows.length < 2) return [];
  const normalize = (name) =>
    String(name ?? "")
      .trim()
      .replace(/^\uFEFF/, "")
      .toLowerCase();
  const configuredNames = Object.values(mapping).flatMap((spec) =>
    Array.isArray(spec)
      ? spec.filter((part) => typeof part === "string")
      : typeof spec === "string"
        ? [spec]
        : [],
  );
  let headerIndex = rows.findIndex((row) => {
    const headers = row.map(normalize);
    return (
      configuredNames.length > 0 &&
      configuredNames.every((name) => headers.includes(normalize(name)))
    );
  });
  const isAidaHeader = (row) => {
    const values = row.map(normalize);
    return values.includes("date") && values.includes("time");
  };
  if (headerIndex < 0) headerIndex = rows.findIndex(isAidaHeader);
  if (headerIndex < 0) headerIndex = 0;
  const headers = rows[headerIndex].map(normalize);
  const fields = [
    "timestamp",
    "cpuTemp",
    "gpuTemp",
    "cpuPower",
    "gpuPower",
    "cpuMHz",
    "gpuMHz",
    "cpuFan",
    "gpuFan",
  ];
  const indexes = {};
  for (const field of fields) {
    const spec = mapping[field];
    if (Number.isInteger(spec)) indexes[field] = spec;
    else if (typeof spec === "string")
      indexes[field] = headers.indexOf(normalize(spec));
    else if (
      Array.isArray(spec) &&
      spec.every((part) => Number.isInteger(part))
    )
      indexes[field] = spec;
    else if (
      Array.isArray(spec) &&
      spec.every((part) => typeof part === "string")
    )
      indexes[field] = spec.map((name) => headers.indexOf(normalize(name)));
    else indexes[field] = -1;
  }
  const isAida = isAidaHeader(rows[headerIndex]);
  const unitPattern =
    /^(?:°?c|°?f|mhz|khz|ghz|mv|v|w|mw|%|rpm|mb|gb|bytes?|s|ms|-)$/i;
  const dataRows = rows.slice(headerIndex + 1).filter((cells, offset) => {
    const first = (cells.find((cell) => cell.trim()) || "").trim();
    if (!first || first.startsWith("*")) return false;
    const units = cells.filter((cell) => unitPattern.test(cell.trim())).length;
    if (isAida && offset === 0 && units >= 2) return false;
    return true;
  });
  return dataRows.map((cells) => {
    const item = {};
    for (const field of fields) {
      const index = indexes[field];
      const value = Array.isArray(index)
        ? index
            .map((i) => cells[i]?.trim() || "")
            .filter(Boolean)
            .join(" ") || undefined
        : Number.isInteger(index) && index >= 0
          ? cells[index]
          : undefined;
      item[field] =
        field === "timestamp" ? value?.trim() || null : finite(value);
    }
    return item;
  });
}

function median(values) {
  const sorted = (Array.isArray(values) ? values : [])
    .map(finite)
    .filter((n) => n !== null)
    .sort((a, b) => a - b);
  if (!sorted.length) return null;
  const mid = Math.floor(sorted.length / 2);
  return sorted.length % 2 ? sorted[mid] : (sorted[mid - 1] + sorted[mid]) / 2;
}

function killOwnedProcess(child) {
  if (!child.pid || child.exitCode !== null) return Promise.resolve();
  if (process.platform === "win32") {
    return execFileAsync(
      "taskkill.exe",
      ["/PID", String(child.pid), "/T", "/F"],
      { windowsHide: true, timeout: 10000 },
    ).catch(() => {
      try {
        child.kill("SIGKILL");
      } catch {
        /* process may have exited */
      }
    });
  }
  try {
    child.kill("SIGKILL");
  } catch {
    /* process may have exited */
  }
  return Promise.resolve();
}

function runTool(exe, args = [], options = {}) {
  if (typeof exe !== "string" || !exe.trim())
    return Promise.reject(new TypeError("exe must be a non-empty path"));
  if (!Array.isArray(args) || args.some((arg) => typeof arg !== "string"))
    return Promise.reject(new TypeError("args must be an array of strings"));
  const {
    cwd,
    timeout = 60000,
    signal,
    onOutput,
    maxOutputBytes = 1024 * 1024,
  } = options;
  if (!Number.isSafeInteger(maxOutputBytes) || maxOutputBytes < 0)
    return Promise.reject(
      new TypeError("maxOutputBytes must be a non-negative safe integer"),
    );
  if (signal?.aborted)
    return Promise.reject(
      Object.assign(new Error("Tool execution aborted"), {
        name: "AbortError",
      }),
    );
  return new Promise((resolve, reject) => {
    let timer,
      settled = false,
      closeInfo = null,
      stopPromise = null;
    const child = spawn(exe, args, {
      cwd,
      windowsHide: true,
      shell: false,
      stdio: ["ignore", "pipe", "pipe"],
    });
    let stdoutBuffer = Buffer.alloc(0),
      stderrBuffer = Buffer.alloc(0),
      stdoutBytes = 0,
      stderrBytes = 0;
    const closed = new Promise((resolve) =>
      child.once("close", (code, closeSignal) => {
        closeInfo = { code, signal: closeSignal };
        resolve(closeInfo);
      }),
    );
    const getOutput = () => ({
      stdout: stdoutBuffer.toString("utf8"),
      stderr: stderrBuffer.toString("utf8"),
    });
    const complete = (error, result) => {
      if (settled) return;
      settled = true;
      clearTimeout(timer);
      signal?.removeEventListener("abort", abort);
      error ? reject(error) : resolve(result);
    };
    const stop = (error) => {
      if (stopPromise) return stopPromise;
      stopPromise = (async () => {
        await killOwnedProcess(child);
        const ended = closeInfo || (await closed);
        const output = getOutput();
        Object.assign(error, output, {
          exitCode: ended.code,
          signal: ended.signal,
        });
        complete(error);
      })();
      return stopPromise;
    };
    const abort = () => {
      void stop(
        Object.assign(new Error("Tool execution aborted"), {
          name: "AbortError",
        }),
      );
    };
    signal?.addEventListener("abort", abort, { once: true });
    const append = (stream, chunk) => {
      let buffer = stream === "stdout" ? stdoutBuffer : stderrBuffer;
      if (stream === "stdout") stdoutBytes += chunk.length;
      else stderrBytes += chunk.length;
      const available = Math.max(0, maxOutputBytes - buffer.length);
      if (available > 0)
        buffer = Buffer.concat([buffer, chunk.subarray(0, available)]);
      if (stream === "stdout") stdoutBuffer = buffer;
      else stderrBuffer = buffer;
      try {
        onOutput?.({ stream, chunk: chunk.toString("utf8") });
      } catch {
        /* output observers cannot break process cleanup */
      }
    };
    child.stdout.on("data", (chunk) => append("stdout", chunk));
    child.stderr.on("data", (chunk) => append("stderr", chunk));
    child.once("error", (error) => {
      if (!stopPromise) complete(error);
    });
    child.once("close", (code, closeSignal) => {
      if (stopPromise) return;
      const output = getOutput();
      const result = {
        code,
        signal: closeSignal,
        ...output,
        stdoutTruncated: stdoutBytes > stdoutBuffer.length,
        stderrTruncated: stderrBytes > stderrBuffer.length,
      };
      if (code !== 0)
        complete(
          Object.assign(
            new Error(
              `Tool exited with code ${code === null ? closeSignal : code}`,
            ),
            {
              code: "ETOOL_EXIT",
              exitCode: code,
              signal: closeSignal,
              ...output,
            },
          ),
          null,
        );
      else complete(null, result);
    });
    timer = setTimeout(
      () => {
        void stop(
          Object.assign(new Error(`Tool timed out after ${timeout} ms`), {
            code: "ETIMEDOUT",
          }),
        );
      },
      Math.max(1, timeout),
    );
  });
}

async function toolInfo(exe) {
  const fullPath = path.resolve(exe);
  const path64 = Buffer.from(fullPath, "utf8").toString("base64");
  const script = `[Console]::OutputEncoding=[Text.UTF8Encoding]::new($false); $exe=[Text.Encoding]::UTF8.GetString([Convert]::FromBase64String('${path64}')); $v=[Diagnostics.FileVersionInfo]::GetVersionInfo($exe); $s=[IO.File]::OpenRead($exe); $h=[Security.Cryptography.SHA256]::Create(); try{$hash=[BitConverter]::ToString($h.ComputeHash($s)).Replace('-','')}finally{$s.Dispose();$h.Dispose()}; [pscustomobject]@{path=$exe;sha256=$hash;version=$v.FileVersion} | ConvertTo-Json -Compress`;
  const encoded = Buffer.from(script, "utf16le").toString("base64");
  const { stdout } = await execFileAsync(
    "powershell.exe",
    ["-NoLogo", "-NoProfile", "-NonInteractive", "-EncodedCommand", encoded],
    { windowsHide: true, timeout: 15000, encoding: "utf8" },
  );
  const info = JSON.parse(stdout.trim());
  return {
    path: info.path,
    sha256: info.sha256,
    version: info.version || null,
  };
}

function resolveToolProfile(profile, info, values = {}) {
  if (
    !profile ||
    typeof profile !== "object" ||
    !Array.isArray(profile.args) ||
    profile.args.some((arg) => typeof arg !== "string")
  )
    throw new TypeError("A profile with an args string array is required");
  if (
    !info ||
    typeof info !== "object" ||
    !profile.sha256 ||
    !profile.version ||
    profile.sha256.toLowerCase() !== String(info.sha256 || "").toLowerCase() ||
    profile.version !== info.version
  ) {
    throw new Error(
      "Tool profile does not match the verified executable version and SHA-256",
    );
  }
  const substitutions = {
    output: values.output,
    outputDir:
      values.outputDir ||
      (values.output ? path.dirname(values.output) : undefined),
    seconds: values.seconds,
    gpu: values.gpu,
  };
  for (const key of ["output", "seconds", "gpu", "outputDir"]) {
    if (
      substitutions[key] === undefined ||
      substitutions[key] === null ||
      String(substitutions[key]) === ""
    )
      throw new TypeError(`Missing profile value: ${key}`);
  }
  const seconds = Number(substitutions.seconds);
  if (!Number.isFinite(seconds) || seconds <= 0)
    throw new TypeError("seconds must be a positive number");
  substitutions.seconds = String(seconds);
  return profile.args.map((arg) => {
    const resolved = arg.replace(
      /\{(output|outputDir|seconds|gpu)\}/g,
      (_, key) => String(substitutions[key]),
    );
    if (/\{[^{}]+\}/.test(resolved))
      throw new Error(
        `Unsupported tool profile placeholder in argument: ${arg}`,
      );
    return resolved;
  });
}

module.exports = {
  parseCpuz,
  parseFurmark,
  parseSensors,
  median,
  runTool,
  toolInfo,
  resolveToolProfile,
};
