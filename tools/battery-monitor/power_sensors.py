import ctypes
import math
import struct
import time
import winreg
from ctypes import wintypes

import pythoncom
import psutil
import win32com.client
import win32pdh as pdh

STATS = ("当前", "最小", "最大", "平均")
FIELDS = ("时间", "电量(%)", "供电", "电池放电(W)", "电池充电(W)", "CPU封装(W)", "剩余电量(mWh)",
          "电池电压(V)", "CPU使用率(%)", "电源模式", "共享数据", "传感器项数", "HWiNFO刷新时间", "采样状态")
MAP_NAME = r"Global\HWiNFO_SENS_SM2"
HEADER = struct.Struct("<4sIIq6I")
kernel = ctypes.WinDLL("kernel32", use_last_error=True)
kernel.OpenFileMappingW.argtypes = (wintypes.DWORD, wintypes.BOOL, wintypes.LPCWSTR)
kernel.OpenFileMappingW.restype = wintypes.HANDLE
kernel.MapViewOfFile.argtypes = (wintypes.HANDLE, wintypes.DWORD, wintypes.DWORD, wintypes.DWORD, ctypes.c_size_t)
kernel.MapViewOfFile.restype = ctypes.c_void_p
kernel.UnmapViewOfFile.argtypes = (ctypes.c_void_p,)
kernel.CloseHandle.argtypes = (wintypes.HANDLE,)


def read_section(handle, length):
    address = kernel.MapViewOfFile(handle, 4, 0, 0, length)
    if not address:
        raise ctypes.WinError(ctypes.get_last_error())
    try:
        return ctypes.string_at(address, length)
    finally:
        kernel.UnmapViewOfFile(address)


def layout(header):
    signature, version, revision, stamp, groups, stride, count, readings, size, total = HEADER.unpack_from(header)
    if signature not in (b"HWiS", b"SiWH") or not 1 <= version <= 3 or abs(time.time() - stamp) > 15:
        raise ValueError("共享区未刷新")
    if not (HEADER.size <= groups and 264 <= stride <= 4096 and 316 <= size <= 8192
            and 1 <= count <= 4096 and 1 <= total <= 65536 and groups + stride * count <= readings
            and readings + size * total <= 32 * 1024 * 1024):
        raise ValueError("共享区格式不支持")
    return groups, stride, count, readings, size, total


def sensor_values(data):
    groups, stride, count, readings, size, total = layout(data)
    if len(data) < readings + size * total:
        raise ValueError("传感器数据不完整")

    def label(offset, length=128, encoding="mbcs"):
        raw = data[offset:offset + length].split(b"\0", 1)[0]
        return " ".join(raw.decode(encoding, "replace").split())

    devices = []
    for index in range(count):
        offset = groups + index * stride
        sensor_id, instance = struct.unpack_from("<II", data, offset)
        name = label(offset + 264, encoding="utf-8") if stride >= 392 else ""
        name = name or label(offset + 136) or label(offset + 8) or "未命名设备"
        if sensor_id == 0xF0000FF0 and label(offset + 8).startswith("PresentMon"):
            name = "PresentMon"
        devices.append((name, sensor_id, instance))

    values = {}
    duplicates = {}
    for index in range(total):
        offset = readings + index * size
        kind, group, reading_id = struct.unpack_from("<III", data, offset)
        if group >= count:
            raise ValueError("设备索引越界")
        device, sensor_id, instance = devices[group]
        title = label(offset + 316, encoding="utf-8") if size >= 460 else ""
        unit = label(offset + 444, 16, "utf-8") if size >= 460 else ""
        title = title or label(offset + 140) or label(offset + 12) or "未命名读数"
        unit = unit or label(offset + 268, 16)
        if unit in ("�C", "�F"):
            unit = "°" + unit[-1]
        key = f"HW | {device} | {title}"
        if unit:
            key += f" [{unit}]"
        key += f" ({sensor_id:X}:{instance}:{kind}:{reading_id:X})"
        duplicates[key] = duplicates.get(key, 0) + 1
        if duplicates[key] > 1:
            key += f" #{duplicates[key]}"
        for stat, value in zip(STATS, struct.unpack_from("<4d", data, offset + 284)):
            values[f"{key} {stat}"] = value if math.isfinite(value) else None
    return values


def shared_data():
    handle = kernel.OpenFileMappingW(4, False, MAP_NAME)
    if not handle:
        return ("无读取权限" if ctypes.get_last_error() == 5 else "未连接"), {}
    try:
        head = read_section(handle, HEADER.size)
        groups, stride, count, readings, size, total = layout(head)
        data = read_section(handle, readings + size * total)
        if data[:HEADER.size] != head or read_section(handle, HEADER.size) != head:
            return "刷新中", {}
        values = sensor_values(data)
        values["传感器项数"] = total
        values["HWiNFO刷新时间"] = time.strftime("%Y-%m-%d %H:%M:%S", time.localtime(HEADER.unpack(head)[3]))
        return "已连接", values
    except ValueError as error:
        return str(error), {}
    except (OSError, struct.error):
        return "暂不可用", {}
    finally:
        kernel.CloseHandle(handle)


def power_mode(online):
    name = "ActiveOverlayAcPowerScheme" if online else "ActiveOverlayDcPowerScheme"
    try:
        with winreg.OpenKey(winreg.HKEY_LOCAL_MACHINE, r"SYSTEM\CurrentControlSet\Control\Power\User\PowerSchemes") as key:
            value = winreg.QueryValueEx(key, name)[0].lower()
        return {"961cc777-2547-4f9d-8174-7d86181b8a7a": "最佳能效",
                "00000000-0000-0000-0000-000000000000": "平衡",
                "ded574b5-45a0-4f42-8737-46345c09c238": "最佳性能"}.get(value, "其他")
    except OSError:
        return ""


def battery_value(raw, divisor):
    if raw is None or not 0 <= raw < 0x7fffffff:
        return None
    return round(raw / divisor, 3) if divisor != 1 else raw


class Meters:
    def __init__(self):
        self.wmi = None
        self.query = pdh.OpenQuery()
        self.cpu_power = None
        try:
            self.cpu_power = pdh.AddEnglishCounter(self.query, r"\Energy Meter(RAPL_Package0_PKG)\Power")
            pdh.CollectQueryData(self.query)
        except pdh.error:
            self.cpu_power = None
        psutil.cpu_percent()

    def sample(self):
        row = {}
        status = []
        try:
            if self.wmi is None:
                self.wmi = win32com.client.GetObject("winmgmts:root/wmi")
            battery = next(iter(self.wmi.ExecQuery("SELECT * FROM BatteryStatus WHERE Active=True")))
            online = bool(battery.PowerOnline)
            row.update({"供电": "插电" if online else "电池", "电源模式": power_mode(online),
                        "电池放电(W)": battery_value(battery.DischargeRate, 1000),
                        "电池充电(W)": battery_value(battery.ChargeRate, 1000),
                        "剩余电量(mWh)": battery_value(battery.RemainingCapacity, 1),
                        "电池电压(V)": battery_value(battery.Voltage, 1000)})
            if not online and not row["电池放电(W)"]:
                row["电池放电(W)"] = None
                status.append("放电读数不可用")
        except (StopIteration, AttributeError, pythoncom.com_error, OSError):
            self.wmi = None
            status.append("电池功率不可用")
        level = psutil.sensors_battery()
        if level and 0 <= level.percent <= 100:
            row["电量(%)"] = round(level.percent, 1)
            row.setdefault("供电", "插电" if level.power_plugged else "电池")
        row["CPU使用率(%)"] = psutil.cpu_percent()
        try:
            if self.cpu_power is None:
                raise ValueError()
            pdh.CollectQueryData(self.query)
            power = pdh.GetFormattedCounterValue(self.cpu_power, pdh.PDH_FMT_DOUBLE | 0x8000)[1] / 1000
            if not 0 < power < 1000:
                raise ValueError()
            row["CPU封装(W)"] = round(power, 3)
        except (pdh.error, ValueError):
            status.append("CPU计数器不可用")
        row["共享数据"], readings = shared_data()
        row["传感器项数"] = 0
        row.update(readings)
        row["采样状态"] = "；".join(status) or "正常"
        return row

    def close(self):
        pdh.CloseQuery(self.query)
