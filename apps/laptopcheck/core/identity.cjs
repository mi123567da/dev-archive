const crypto = require("node:crypto");
const valid = (v) =>
  typeof v === "string" &&
  !/^(unknown|none|standard|system serial number|not specified|default string|to be filled.*|[0\s:-]+|[f\s:-]+|设备未提供|n\/a)$/i.test(
    v.trim(),
  ) &&
  v.trim().length > 2;
const norm = (v) =>
  String(v ?? "")
    .trim()
    .toUpperCase();
function compareHardware(a, b) {
  const out = [];
  const add = (name, x, y, unique, secondary) => {
    let status = "无法核验",
      reason = "缺少可靠唯一标识";
    if (valid(x?.[unique]) && valid(y?.[unique])) {
      if (norm(x[unique]) !== norm(y[unique])) {
        status = "不一致";
        reason = "唯一标识变化";
      } else if (
        secondary.some(
          (k) => x[k] != null && y[k] != null && norm(x[k]) !== norm(y[k]),
        )
      ) {
        status = "待复核";
        reason = "唯一标识匹配，但型号或配置发生变化";
      } else {
        status = "一致";
        reason = "本次可核验硬件标识一致";
      }
    } else if (
      secondary.some(
        (k) => x?.[k] != null && y?.[k] != null && norm(x[k]) !== norm(y[k]),
      )
    ) {
      status = "待复核";
      reason = "型号或配置变化，缺少唯一标识";
    }
    out.push({ name, status, reason, before: x ?? null, after: y ?? null });
  };
  add("整机", a.system, b.system, "serial", ["model"]);
  add(
    "主板",
    { serial: a.system.boardSerial, model: a.system.boardModel },
    { serial: b.system.boardSerial, model: b.system.boardModel },
    "serial",
    ["model"],
  );
  out.push({
    name: "CPU",
    status:
      a.cpu.model && b.cpu.model && norm(a.cpu.model) !== norm(b.cpu.model)
        ? "不一致"
        : "无法核验",
    reason: "CPU 型号可比较；不具有可读取的单颗唯一标识",
    before: a.cpu,
    after: b.cpu,
  });
  for (const [field, key, unique, secondary] of [
    ["memory", "slot", "serial", ["model", "capacityBytes"]],
    ["disks", "serial", "serial", ["model", "capacityBytes"]],
    ["gpu", "deviceId", "deviceId", ["model"]],
    ["network", "deviceId", "mac", ["model", "deviceId"]],
  ]) {
    const left = a[field] || [],
      right = b[field] || [],
      used = new Set();
    for (const x of left) {
      let i = right.findIndex(
        (y, j) =>
          !used.has(j) &&
          valid(x[unique]) &&
          norm(x[unique]) === norm(y[unique]),
      );
      if (field === "memory")
        i = right.findIndex(
          (y, j) =>
            !used.has(j) && x.slot != null && norm(x.slot) === norm(y.slot),
        );
      if (i < 0)
        i = right.findIndex(
          (y, j) =>
            !used.has(j) && x[key] != null && norm(x[key]) === norm(y[key]),
        );
      if (i < 0)
        i = right.findIndex(
          (y, j) => !used.has(j) && norm(x.model) === norm(y.model),
        );
      if (i >= 0) used.add(i);
      const y = right[i];
      add(`${field} · ${x.slot || x.model}`, x, y, unique, secondary);
      const row = out.at(-1);
      if (field === "gpu") {
        if (row.status === "一致") {
          row.status = "无法核验";
          row.reason =
            "PCI/PnP 标识匹配只能验证设备类别或位置，不能证明同一颗 GPU";
        } else if (row.status === "不一致") {
          row.status = "待复核";
          row.reason = "PCI/PnP 标识变化可能受驱动或枚举影响，需复核";
        }
      }
      if (field === "network" && row.status === "不一致") {
        row.status = "待复核";
        row.reason = "网络标识变化可能来自 MAC 随机化或驱动变化";
      }
      if (!y) {
        row.status = "待复核";
        row.reason = "清灰后未枚举到该设备";
      }
    }
    right.forEach((y, i) => {
      if (!used.has(i))
        out.push({
          name: `${field} · ${y.model}`,
          status: "待复核",
          reason: "清灰后新枚举到设备",
          before: null,
          after: y,
        });
    });
  }
  return out;
}
function deviceKey(s) {
  const id = valid(s.system.uuid)
    ? s.system.uuid
    : valid(s.system.serial)
      ? s.system.serial
      : null;
  return id
    ? crypto.createHash("sha256").update(norm(id)).digest("hex").slice(0, 24)
    : null;
}
module.exports = { compareHardware, deviceKey, valid };
