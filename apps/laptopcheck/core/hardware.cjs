"use strict";

const { execFile } = require("node:child_process");
const path = require("node:path");
const { promisify } = require("node:util");

const execFileAsync = promisify(execFile);
// PowerShell receives an actual filesystem path, outside Electron's virtual ASAR.
const SCRIPT = path
  .join(__dirname, "collect.ps1")
  .replace(/([\\/])app\.asar([\\/])/, "$1app.asar.unpacked$2");

function nullable(value) {
  return value === undefined || value === "" ? null : value;
}

function numberOrNull(value) {
  if (value === undefined || value === null || value === "") return null;
  const number = Number(value);
  return Number.isFinite(number) ? number : null;
}

function mapAcLineStatus(value) {
  if (value === null || value === undefined || value === "") return null;
  if (Number(value) === 1) return true;
  if (Number(value) === 0) return false;
  return null;
}

function normalize(payload) {
  const one = (items) => (Array.isArray(items) ? items[0] : items) || {};
  const system = one(payload.system);
  const cpu = one(payload.cpu);
  const battery = one(payload.battery);
  const mapList = (items, mapper) =>
    (Array.isArray(items) ? items : []).map(mapper);

  return {
    capturedAt: payload.capturedAt || new Date().toISOString(),
    toolVersion: "1.0.0",
    raw: payload.raw || {},
    errors: Array.isArray(payload.errors) ? payload.errors : [],
    system: {
      manufacturer: nullable(system.manufacturer),
      model: nullable(system.model),
      serial: nullable(system.serial),
      uuid: nullable(system.uuid),
      os: nullable(system.os),
      bios: nullable(system.bios),
      boardModel: nullable(system.boardModel),
      boardSerial: nullable(system.boardSerial),
    },
    cpu: {
      model: nullable(cpu.model),
      cores: numberOrNull(cpu.cores),
      threads: numberOrNull(cpu.threads),
      maxMHz: numberOrNull(cpu.maxMHz),
      currentMHz: numberOrNull(cpu.currentMHz),
    },
    gpu: mapList(payload.gpu, (item) => ({
      model: nullable(item.model),
      deviceId: nullable(item.deviceId),
      vramBytes: numberOrNull(item.vramBytes),
      vramUncertain: item.vramUncertain ?? null,
      driver: nullable(item.driver),
      pnpStatus: nullable(item.pnpStatus),
      pnpProblem: item.pnpProblem ?? null,
    })),
    memory: mapList(payload.memory, (item) => ({
      slot: nullable(item.slot),
      capacityBytes: numberOrNull(item.capacityBytes),
      speedMHz: numberOrNull(item.speedMHz),
      manufacturer: nullable(item.manufacturer),
      model: nullable(item.model),
      serial: nullable(item.serial),
    })),
    disks: mapList(payload.disks, (item) => ({
      model: nullable(item.model),
      capacityBytes: numberOrNull(item.capacityBytes),
      serial: nullable(item.serial),
      interface: nullable(item.interface),
      health: nullable(item.health),
      healthSource: nullable(item.healthSource),
      smartSupported: item.smartSupported ?? null,
      pnpStatus: nullable(item.pnpStatus),
      pnpProblem: item.pnpProblem ?? null,
      driverVersion: nullable(item.driverVersion),
    })),
    network: mapList(payload.network, (item) => ({
      model: nullable(item.model),
      deviceId: nullable(item.deviceId),
      mac: nullable(item.mac),
      kind: nullable(item.kind),
      status: nullable(item.status),
      enabled: item.enabled ?? null,
      connected: item.connected ?? null,
      pnpStatus: nullable(item.pnpStatus),
      pnpProblem: item.pnpProblem ?? null,
      driverVersion: nullable(item.driverVersion),
    })),
    battery: {
      designCapacity: numberOrNull(battery.designCapacity),
      fullChargeCapacity: numberOrNull(battery.fullChargeCapacity),
      cycles: numberOrNull(battery.cycles),
      acLineStatus: numberOrNull(battery.acLineStatus),
      acOnline:
        battery.acSource === "GetSystemPowerStatus"
          ? mapAcLineStatus(battery.acLineStatus)
          : (battery.acOnline ?? null),
      acSource: nullable(battery.acSource),
      acBatteryFlag: numberOrNull(battery.acBatteryFlag),
      acBatteryLifePercent: numberOrNull(battery.acBatteryLifePercent),
      acErrorCode: numberOrNull(battery.acErrorCode),
      deviceId: nullable(battery.deviceId),
      pnpStatus: nullable(battery.pnpStatus),
      pnpProblem: battery.pnpProblem ?? null,
      driverVersion: nullable(battery.driverVersion),
    },
    screen: mapList(payload.screen, (item) => ({
      ...item,
      pnpStatus: nullable(item.pnpStatus),
      pnpProblem: item.pnpProblem ?? null,
      driverVersion: nullable(item.driverVersion),
    })),
    audio: mapList(payload.audio, (item) => ({
      ...item,
      pnpStatus: nullable(item.pnpStatus),
      pnpProblem: item.pnpProblem ?? null,
      driverVersion: nullable(item.driverVersion),
    })),
    camera: mapList(payload.camera, (item) => ({
      ...item,
      pnpStatus: nullable(item.pnpStatus),
      pnpProblem: item.pnpProblem ?? null,
      driverVersion: nullable(item.driverVersion),
    })),
    usb: mapList(payload.usb, (item) => ({
      ...item,
      pnpStatus: nullable(item.pnpStatus),
      pnpProblem: item.pnpProblem ?? null,
      driverVersion: nullable(item.driverVersion),
    })),
    powerMode: nullable(payload.powerMode),
  };
}

async function collectHardware() {
  if (process.platform !== "win32") {
    throw new Error("Hardware collection requires Windows PowerShell and CIM.");
  }
  const { stdout } = await execFileAsync(
    "powershell.exe",
    [
      "-NoLogo",
      "-NoProfile",
      "-NonInteractive",
      "-ExecutionPolicy",
      "Bypass",
      "-File",
      SCRIPT,
    ],
    {
      windowsHide: true,
      timeout: 45000,
      maxBuffer: 8 * 1024 * 1024,
      encoding: "utf8",
    },
  );
  return normalize(JSON.parse(stdout));
}

function healthChecks(snapshot) {
  const devices = [];
  const add = (
    category,
    item,
    {
      driverVersion = item.driver ?? item.driverVersion ?? null,
      pnpStatus = item.pnpStatus ?? item.status ?? null,
      problem = item.pnpProblem ?? item.problem ?? null,
    } = {},
  ) => {
    devices.push({
      category,
      model: item.model ?? item.name ?? null,
      deviceId: item.deviceId ?? null,
      pnpStatus,
      problem,
      driver: {
        installed:
          problem === 0 || problem === "0"
            ? true
            : pnpStatus === "OK"
              ? true
              : problem != null || pnpStatus === "Error"
                ? false
                : null,
        version: driverVersion,
      },
      // PnP presence and status do not demonstrate successful device communication.
      communication: { status: "not-tested", detail: null },
    });
  };

  for (const item of snapshot.gpu ?? []) add("gpu", item);
  for (const item of snapshot.network ?? []) {
    const hint =
      `${item.kind ?? ""} ${item.model ?? ""} ${item.deviceId ?? ""}`.toLowerCase();
    const category = /bluetooth|bth/.test(hint)
      ? "bluetooth"
      : /wi-?fi|wireless|802\.11/.test(hint)
        ? "wifi"
        : "network";
    add(category, item);
  }
  for (const item of snapshot.audio ?? []) add("audio", item);
  for (const item of snapshot.camera ?? []) add("camera", item);
  for (const item of snapshot.usb ?? []) add("usb", item);
  for (const item of snapshot.screen ?? []) add("screen", item);
  if (snapshot.battery)
    add("battery", {
      model: "Battery",
      deviceId: snapshot.battery.deviceId ?? null,
      status: snapshot.battery.pnpStatus ?? null,
      problem: snapshot.battery.pnpProblem ?? null,
    });
  for (const item of snapshot.disks ?? [])
    add("disk", item, {
      pnpStatus: item.pnpStatus ?? null,
      problem: item.pnpProblem ?? null,
    });
  return devices;
}

module.exports = { collectHardware, healthChecks, mapAcLineStatus };
