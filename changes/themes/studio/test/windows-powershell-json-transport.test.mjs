import test from "node:test";
import assert from "node:assert/strict";
import { spawnSync } from "node:child_process";
import { fileURLToPath } from "node:url";

const installer = fileURLToPath(new URL("../src/install-transaction.mjs", import.meta.url));

test("installer accepts participant JSON through a PowerShell-safe base64url argument", () => {
  const participant = Buffer.from("{}", "utf8").toString("base64url");
  const result = spawnSync(process.execPath, [
    installer,
    "participant-publish",
    "--participant-base64url",
    participant,
  ], { encoding: "utf8" });

  assert.equal(result.status, 1);
  assert.match(result.stderr, /install tree participant schema is invalid/);
  assert.doesNotMatch(result.stderr, /unknown or duplicate install option|participant JSON is invalid/);
});
