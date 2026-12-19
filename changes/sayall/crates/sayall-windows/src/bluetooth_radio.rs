//! 蓝牙无线电恢复，用于重置 Windows BLE 语音链路。
//!
//! 背景（2026-09-05 真机取证 + 调研，结论记入 ATTRIBUTION.md 延迟调研来源节）：
//! - 应用被强杀（未走正常关闭）后，Windows 侧可能残留僵死的 GATT/HID 链路
//!   或服务缓存：FromIdAsync 与缓存特征发现仍可返回对象，但 CCCD 订阅写入
//!   以 E_ABORT（设备不可达）失败，普通重试循环永远无法恢复。
//! - 公开 API 中只有"关开蓝牙无线电"能触达这类 OS 侧僵死（Qt 论坛实测同
//!   结论：重启应用无效，系统关开蓝牙是唯一修复）；对"OS HID 栈持有链路"
//!   的场景，BluetoothLEDevice.Close 只释放本进程引用，无法清除（微软官方
//!   文档措辞"仅当本应用是唯一持有连接的应用"）。
//! - Windows.Devices.Radios.Radio 从未打包桌面进程可用、无需提权
//!   （2026-09-05 本机 x64 实测：SetStateAsync 直接返回 RadioAccessStatus
//!   =Allowed，开关周期后应用重连循环立即成功，GATT 日志取证）。
//!
//! 使用约束：
//! - BLE 工作线程串行处理手动与低速恢复请求，并对两者使用同一冷却期。
//! - 调用 RequestAccessAsync 并检查 Allowed 后才改变状态。权限获准后在进程内缓存。
//! - 同一个无线电关闭三秒后重新开启。退出时跳过剩余等待，优先恢复开启状态。

use std::future::IntoFuture;
use std::mem::size_of;
use std::os::windows::ffi::OsStrExt;
use std::path::PathBuf;
use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::{Mutex, OnceLock};
use std::time::{Duration, Instant};

use windows::core::{w, PCWSTR};
use windows::Devices::Enumeration::DeviceInformation;
use windows::Devices::Radios::{Radio, RadioAccessStatus, RadioKind, RadioState};
use windows::Win32::Devices::DeviceAndDriverInstallation::{
    SetupDiDestroyDeviceInfoList, SetupDiEnumDeviceInfo, SetupDiGetClassDevsW,
    SetupDiGetDeviceInstanceIdW, SetupDiGetDevicePropertyW, DIGCF_PRESENT, GUID_DEVCLASS_BLUETOOTH,
    HDEVINFO, SP_DEVINFO_DATA,
};
use windows::Win32::Devices::Properties::{DEVPKEY_Device_Service, DEVPROPTYPE};
use windows::Win32::Foundation::{
    CloseHandle, ERROR_CANCELLED, ERROR_NO_MORE_ITEMS, WAIT_OBJECT_0,
};
use windows::Win32::System::Threading::{GetExitCodeProcess, WaitForSingleObject};
use windows::Win32::UI::Shell::{
    ShellExecuteExW, SEE_MASK_FLAG_NO_UI, SEE_MASK_NOASYNC, SEE_MASK_NOCLOSEPROCESS,
    SHELLEXECUTEINFOW,
};
use windows::Win32::UI::WindowsAndMessaging::SW_HIDE;

/// 自动无线电重启开关（2026-11-22 禁用）：
/// 现场实证在双 BLE 外设（如蓝牙键盘 + 休眠中的小米遥控器）场景下，周期性调用
/// `Radio::SetStateAsync(Off/On)` 或 `pnputil /restart-device` 会反复切断整机蓝牙
/// 链路，导致蓝牙键盘长时卡顿与按键积压。保留常量供编译期与单测锁定为关闭态。
pub const AUTO_RADIO_RECOVERY_ENABLED: bool = false;

/// 连续失败多少次后触发一次无线电恢复（按默认退避 2/4/8/16/30s，第 5 次
/// 失败约在 60 秒后——足够覆盖常规的 RPA 解析滞后与瞬时掉线，又不至于让
/// 用户等太久）。
pub const RADIO_RECOVERY_AFTER_FAILURES: u32 = 5;
/// 每个恢复窗口最多执行次数，达到上限后进入冷却，避免无线电连续抖动。
pub const RADIO_RECOVERY_MAX_CYCLES: u32 = 2;
/// 窗口耗尽后的冷却时间；冷却结束会重新获得恢复预算，不能永久退化成普通重连。
pub const RADIO_RECOVERY_RETRY_COOLDOWN: Duration = Duration::from_secs(60);
/// 关→开的间隔：给协议栈和外设留出链路拆除时间。
const RADIO_RECOVERY_OFF_HOLD: Duration = Duration::from_secs(3);
/// SetStateAsync 只表示请求已受理，实际 State 异步变化。2026-09-12 现场日志
/// 证明旧实现会在 API 返回后 0-5ms 立即读取旧状态并误判失败；这里给系统
/// 蓝牙栈一个有界转换窗口，并持续复读公开 State 属性确认实际结果。
const RADIO_STATE_TRANSITION_TIMEOUT: Duration = Duration::from_secs(5);
const RADIO_STATE_POLL_INTERVAL: Duration = Duration::from_millis(50);
static RADIO_ACCESS_ALLOWED: AtomicBool = AtomicBool::new(false);
static PNP_RECOVERY_PROMPTED: AtomicBool = AtomicBool::new(false);
static CACHED_BLUETOOTH_RADIO: OnceLock<Mutex<Option<Radio>>> = OnceLock::new();

const PNP_RECOVERY_PROCESS_TIMEOUT: Duration = Duration::from_secs(45);
const PNP_RECOVERY_VERIFY_TIMEOUT: Duration = Duration::from_secs(15);

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
struct PnpRecoveryError {
    code: &'static str,
    message: &'static str,
}

impl PnpRecoveryError {
    const fn new(code: &'static str, message: &'static str) -> Self {
        Self { code, message }
    }
}

struct DeviceInfoSet(HDEVINFO);

impl Drop for DeviceInfoSet {
    fn drop(&mut self) {
        let _ = unsafe { SetupDiDestroyDeviceInfoList(self.0) };
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct RadioRecoveryCycle {
    pub cycle: u32,
    pub window: u32,
    pub reopened: bool,
}

/// 每个窗口最多执行两次无线电恢复；窗口耗尽后冷却，再自动开启下一窗口。
#[derive(Debug)]
pub struct RadioRecoveryBudget {
    cycles_done: u32,
    window: u32,
    resume_at: Option<Instant>,
}

impl Default for RadioRecoveryBudget {
    fn default() -> Self {
        Self {
            cycles_done: 0,
            window: 1,
            resume_at: None,
        }
    }
}

impl RadioRecoveryBudget {
    pub fn begin_cycle(
        &mut self,
        consecutive_failures: u32,
        now: Instant,
    ) -> Option<RadioRecoveryCycle> {
        if !AUTO_RADIO_RECOVERY_ENABLED {
            return None;
        }
        let mut reopened = false;
        if self.cycles_done >= RADIO_RECOVERY_MAX_CYCLES {
            if !self.resume_at.is_some_and(|resume_at| now >= resume_at) {
                return None;
            }
            self.cycles_done = 0;
            self.resume_at = None;
            self.window = self.window.saturating_add(1);
            reopened = true;
        }
        if !should_cycle(consecutive_failures, self.cycles_done) {
            return None;
        }
        self.cycles_done += 1;
        if self.cycles_done >= RADIO_RECOVERY_MAX_CYCLES {
            self.resume_at = Some(now + RADIO_RECOVERY_RETRY_COOLDOWN);
        }
        Some(RadioRecoveryCycle {
            cycle: self.cycles_done,
            window: self.window,
            reopened,
        })
    }

    pub fn reset(&mut self) {
        *self = Self::default();
    }
}

fn radio_cache() -> &'static Mutex<Option<Radio>> {
    CACHED_BLUETOOTH_RADIO.get_or_init(|| Mutex::new(None))
}

fn cached_bluetooth_radio() -> Option<Radio> {
    radio_cache()
        .lock()
        .unwrap_or_else(|poisoned| poisoned.into_inner())
        .clone()
}

fn cache_bluetooth_radio(radio: &Radio) {
    *radio_cache()
        .lock()
        .unwrap_or_else(|poisoned| poisoned.into_inner()) = Some(radio.clone());
}

/// 纯决策：是否应触发无线电恢复（单元测试覆盖）。
pub fn should_cycle(consecutive_failures: u32, cycles_done: u32) -> bool {
    AUTO_RADIO_RECOVERY_ENABLED
        && consecutive_failures >= RADIO_RECOVERY_AFTER_FAILURES
        && cycles_done < RADIO_RECOVERY_MAX_CYCLES
}

/// **系统蓝牙栈僵死**的错误码（`ble::ble_error_code` 的输出）。
///
/// 这些码表示 OS 侧 BLE 栈已耗尽/链路僵死，而不是"遥控器暂时不可达"。
/// 2026-09-16 实测：此态下无线电 Off/On 与提权 PnP 重启**均无效**——
/// Off/On 报"执行成功"143 次，其后连接只恢复 3 次（2.10%），与同事件内
/// 不开关的对照组（0.62%）统计上不可区分。命中即跳过一切恢复动作，
/// 只保留普通重连——继续开关只会空转。
///
/// 证据与复算：`ATTRIBUTION.md`「2026-09-16 A/B 对照」、
/// `Testing/WindowsBleResourceRecovery.md`、`scripts/analyze-radio-recovery-ab.py`。
pub const STACK_EXHAUSTED_ERROR_CODES: [&str; 2] =
    ["windows_resource_exhausted", "winrt_operation_aborted"];

/// 该错误码是否属于"恢复手段已证明无效"的僵死态（单元测试覆盖）。
///
/// 只认常量里的码。**不要**在这里另写一份 `matches!` 字面量——两处定义会各自
/// 漂移：往 `STACK_EXHAUSTED_ERROR_CODES` 加码却忘了同步函数，测试照样通过，
/// 而分流会静默漏掉新码（2026-09-16 复查发现过这个隐患）。
pub fn is_stack_exhausted(error_code: &str) -> bool {
    STACK_EXHAUSTED_ERROR_CODES.contains(&error_code)
}

fn find_bluetooth_radio_from_snapshot() -> windows::core::Result<Option<Radio>> {
    let operation = Radio::GetRadiosAsync()?;
    let radios = futures::executor::block_on(operation.into_future())?;
    let count = radios.Size()?;
    for index in 0..count {
        let radio = radios.GetAt(index)?;
        if radio.Kind()? == RadioKind::Bluetooth {
            return Ok(Some(radio));
        }
    }
    Ok(None)
}

fn find_bluetooth_radio_from_device_query() -> windows::core::Result<Option<Radio>> {
    let selector = Radio::GetDeviceSelector()?;
    let operation = DeviceInformation::FindAllAsyncAqsFilter(&selector)?;
    let devices = futures::executor::block_on(operation.into_future())?;
    let count = devices.Size()?;
    for index in 0..count {
        let id = devices.GetAt(index)?.Id()?;
        let operation = Radio::FromIdAsync(&id)?;
        let radio = futures::executor::block_on(operation.into_future())?;
        if radio.Kind()? == RadioKind::Bluetooth {
            return Ok(Some(radio));
        }
    }
    Ok(None)
}

fn find_bluetooth_radio_uncached() -> windows::core::Result<Option<Radio>> {
    match find_bluetooth_radio_from_snapshot() {
        Ok(Some(radio)) => Ok(Some(radio)),
        Ok(None) => {
            crate::ble::gatt_note(
                "radio_cycle stage=enumerate phase=fallback reason=snapshot_empty method=device_query"
                    .to_owned(),
            );
            find_bluetooth_radio_from_device_query()
        }
        Err(error) => {
            // 保真落盘 HRESULT（2026-09-16）：此前两条枚举入口的失败原因都被
            // 压成 `snapshot_failed`，看不出是 0x80070008（资源耗尽）还是
            // 0x80004004（E_ABORT）或别的码——而不同码指向的故障层不同，
            // 这是根因分析的首要盲区。错误文本只含 WinRT 描述与 HRESULT。
            crate::ble::gatt_note(crate::resource_probe::resource_probe_note(
                "radio_enumerate_failed",
                &format!(
                    "reason=snapshot_failed method=device_query hresult=0x{:08X} raw_error={error}",
                    error.code().0 as u32
                ),
            ));
            find_bluetooth_radio_from_device_query()
        }
    }
}

fn find_bluetooth_radio() -> windows::core::Result<Option<Radio>> {
    if let Some(radio) = cached_bluetooth_radio() {
        crate::ble::gatt_note(
            "radio_cycle stage=enumerate phase=completed terminal_result=passed source=prewarmed_cache"
                .to_owned(),
        );
        return Ok(Some(radio));
    }
    let radio = find_bluetooth_radio_uncached()?;
    if let Some(radio) = radio.as_ref() {
        cache_bluetooth_radio(radio);
    }
    Ok(radio)
}

fn request_access() -> windows::core::Result<RadioAccessStatus> {
    if RADIO_ACCESS_ALLOWED.load(Ordering::Acquire) {
        return Ok(RadioAccessStatus::Allowed);
    }
    let operation = Radio::RequestAccessAsync()?;
    let access = futures::executor::block_on(operation.into_future())?;
    if access == RadioAccessStatus::Allowed {
        RADIO_ACCESS_ALLOWED.store(true, Ordering::Release);
    }
    Ok(access)
}

fn hresult_matches(error: &windows::core::Error, win32_code: u32) -> bool {
    error.code().0 as u32 & 0xFFFF == win32_code
}

fn is_bluetooth_stack_resource_failure(error: &windows::core::Error) -> bool {
    matches!(error.code().0 as u32, 0x8007_0008 | 0x8000_4004)
}

fn utf16_property(buffer: &[u8]) -> String {
    let words = buffer
        .chunks_exact(size_of::<u16>())
        .map(|bytes| u16::from_le_bytes([bytes[0], bytes[1]]))
        .take_while(|word| *word != 0)
        .collect::<Vec<_>>();
    String::from_utf16_lossy(&words)
}

fn device_service(info_set: HDEVINFO, device: &SP_DEVINFO_DATA) -> windows::core::Result<String> {
    let mut property_type = DEVPROPTYPE::default();
    let mut required = 0u32;
    let _ = unsafe {
        SetupDiGetDevicePropertyW(
            info_set,
            device,
            &DEVPKEY_Device_Service,
            &mut property_type,
            None,
            Some(&mut required),
            0,
        )
    };
    if required == 0 {
        return Ok(String::new());
    }
    let mut buffer = vec![0u8; required as usize];
    unsafe {
        SetupDiGetDevicePropertyW(
            info_set,
            device,
            &DEVPKEY_Device_Service,
            &mut property_type,
            Some(&mut buffer),
            None,
            0,
        )?;
    }
    Ok(utf16_property(&buffer))
}

fn device_instance_id(
    info_set: HDEVINFO,
    device: &SP_DEVINFO_DATA,
) -> windows::core::Result<String> {
    let mut required = 0u32;
    let _ = unsafe { SetupDiGetDeviceInstanceIdW(info_set, device, None, Some(&mut required)) };
    if required == 0 {
        return Err(windows::core::Error::from_thread());
    }
    let mut buffer = vec![0u16; required as usize];
    unsafe { SetupDiGetDeviceInstanceIdW(info_set, device, Some(&mut buffer), None)? };
    Ok(String::from_utf16_lossy(
        &buffer[..buffer
            .iter()
            .position(|word| *word == 0)
            .unwrap_or(buffer.len())],
    ))
}

fn find_bthusb_adapter_instance_id() -> Result<String, PnpRecoveryError> {
    let raw_set = unsafe {
        SetupDiGetClassDevsW(
            Some(&GUID_DEVCLASS_BLUETOOTH),
            PCWSTR::null(),
            None,
            DIGCF_PRESENT,
        )
    }
    .map_err(|_| {
        PnpRecoveryError::new("adapter_enumeration_failed", "无法枚举蓝牙适配器设备节点")
    })?;
    let info_set = DeviceInfoSet(raw_set);
    let mut matches = Vec::new();
    let mut index = 0u32;
    loop {
        let mut device = SP_DEVINFO_DATA {
            cbSize: size_of::<SP_DEVINFO_DATA>() as u32,
            ..Default::default()
        };
        match unsafe { SetupDiEnumDeviceInfo(info_set.0, index, &mut device) } {
            Ok(()) => index += 1,
            Err(error) if hresult_matches(&error, ERROR_NO_MORE_ITEMS.0) => break,
            Err(_) => {
                return Err(PnpRecoveryError::new(
                    "adapter_enumeration_failed",
                    "枚举蓝牙适配器设备节点失败",
                ));
            }
        }
        let service = device_service(info_set.0, &device).map_err(|_| {
            PnpRecoveryError::new("adapter_property_failed", "读取蓝牙适配器属性失败")
        })?;
        if service.eq_ignore_ascii_case("BTHUSB") {
            matches.push(device_instance_id(info_set.0, &device).map_err(|_| {
                PnpRecoveryError::new("adapter_identity_failed", "读取蓝牙适配器设备标识失败")
            })?);
        }
    }
    match matches.len() {
        1 => Ok(matches.pop().expect("one BTHUSB adapter was counted")),
        0 => Err(PnpRecoveryError::new(
            "adapter_missing",
            "未找到可恢复的 USB 蓝牙适配器",
        )),
        _ => Err(PnpRecoveryError::new(
            "adapter_ambiguous",
            "检测到多个 USB 蓝牙适配器，无法安全选择恢复目标",
        )),
    }
}

fn pnputil_path() -> Result<PathBuf, PnpRecoveryError> {
    let system_root = std::env::var_os("SystemRoot")
        .ok_or_else(|| PnpRecoveryError::new("system_path_missing", "无法定位 Windows 系统目录"))?;
    let path = PathBuf::from(system_root)
        .join("System32")
        .join("pnputil.exe");
    if path.is_file() {
        Ok(path)
    } else {
        Err(PnpRecoveryError::new(
            "pnputil_missing",
            "Windows PnP 设备恢复工具不可用",
        ))
    }
}

fn is_safe_pnp_instance_id(instance_id: &str) -> bool {
    !instance_id.is_empty()
        && instance_id.len() <= 512
        && !instance_id
            .chars()
            .any(|character| matches!(character, '\0' | '"' | '\r' | '\n'))
}

fn launch_elevated_pnp_restart(instance_id: &str) -> Result<(), PnpRecoveryError> {
    if !is_safe_pnp_instance_id(instance_id) {
        return Err(PnpRecoveryError::new(
            "adapter_identity_invalid",
            "蓝牙适配器设备标识无效",
        ));
    }
    let executable = pnputil_path()?;
    let executable_wide = executable
        .as_os_str()
        .encode_wide()
        .chain(Some(0))
        .collect::<Vec<_>>();
    let parameters = format!("/restart-device \"{instance_id}\"");
    let parameters_wide = parameters.encode_utf16().chain(Some(0)).collect::<Vec<_>>();
    let mut execute = SHELLEXECUTEINFOW {
        cbSize: size_of::<SHELLEXECUTEINFOW>() as u32,
        fMask: SEE_MASK_NOCLOSEPROCESS | SEE_MASK_NOASYNC | SEE_MASK_FLAG_NO_UI,
        lpVerb: w!("runas"),
        lpFile: PCWSTR(executable_wide.as_ptr()),
        lpParameters: PCWSTR(parameters_wide.as_ptr()),
        nShow: SW_HIDE.0,
        ..Default::default()
    };
    unsafe { ShellExecuteExW(&mut execute) }.map_err(|error| {
        if hresult_matches(&error, ERROR_CANCELLED.0) {
            PnpRecoveryError::new("elevation_cancelled", "蓝牙适配器自动恢复未获得系统授权")
        } else {
            PnpRecoveryError::new("helper_launch_failed", "无法启动蓝牙适配器自动恢复")
        }
    })?;
    if execute.hProcess.is_invalid() {
        return Err(PnpRecoveryError::new(
            "helper_process_missing",
            "蓝牙适配器自动恢复进程未启动",
        ));
    }
    let wait = unsafe {
        WaitForSingleObject(
            execute.hProcess,
            PNP_RECOVERY_PROCESS_TIMEOUT.as_millis() as u32,
        )
    };
    if wait != WAIT_OBJECT_0 {
        let _ = unsafe { CloseHandle(execute.hProcess) };
        return Err(PnpRecoveryError::new(
            "helper_timeout",
            "蓝牙适配器自动恢复超时",
        ));
    }
    let mut exit_code = u32::MAX;
    let exit_result = unsafe { GetExitCodeProcess(execute.hProcess, &mut exit_code) };
    let _ = unsafe { CloseHandle(execute.hProcess) };
    exit_result.map_err(|_| {
        PnpRecoveryError::new("helper_result_failed", "无法读取蓝牙适配器自动恢复结果")
    })?;
    if exit_code != 0 {
        return Err(PnpRecoveryError::new(
            "helper_failed",
            "Windows 未能重启蓝牙适配器",
        ));
    }
    Ok(())
}

fn verify_pnp_recovery() -> Result<(), PnpRecoveryError> {
    let deadline = Instant::now() + PNP_RECOVERY_VERIFY_TIMEOUT;
    loop {
        if let Ok(Some(radio)) = find_bluetooth_radio_from_snapshot() {
            cache_bluetooth_radio(&radio);
            return Ok(());
        }
        if Instant::now() >= deadline {
            return Err(PnpRecoveryError::new(
                "stack_verification_failed",
                "蓝牙适配器已请求重启，但系统 BLE 栈仍不可用",
            ));
        }
        std::thread::sleep(Duration::from_millis(500));
    }
}

fn recover_bluetooth_stack_with_pnp() -> Result<(), String> {
    if PNP_RECOVERY_PROMPTED.swap(true, Ordering::AcqRel) {
        return Err("本次运行已请求过系统级蓝牙恢复；应用将继续自动重连".to_owned());
    }
    let started = Instant::now();
    crate::ble::gatt_note(
        "pnp_radio_recovery phase=requested reason=winrt_stack_unavailable elevation=required"
            .to_owned(),
    );
    let result = find_bthusb_adapter_instance_id()
        .and_then(|instance_id| launch_elevated_pnp_restart(&instance_id))
        .and_then(|()| verify_pnp_recovery());
    match result {
        Ok(()) => {
            crate::ble::gatt_note(format!(
                "pnp_radio_recovery phase=completed terminal_result=passed elapsed_ms={}",
                started.elapsed().as_millis()
            ));
            Ok(())
        }
        Err(error) => {
            crate::ble::gatt_note(format!(
                "pnp_radio_recovery phase=completed terminal_result=failed error_code={} retryable={} elapsed_ms={}",
                error.code,
                error.code != "elevation_cancelled",
                started.elapsed().as_millis()
            ));
            Err(error.message.to_owned())
        }
    }
}

/// 在 Tauri setup 的 UI 线程预先取得无线电对象和控制权限。
/// 自动无线电重启禁用后不再预先枚举或请求控制权限，只记录跳过日志。
#[allow(dead_code)]
pub fn prepare_bluetooth_radio_recovery() {
    if !AUTO_RADIO_RECOVERY_ENABLED {
        crate::ble::gatt_note(
            "radio_recovery_prepare phase=completed terminal_result=skipped reason=auto_radio_cycle_disabled"
                .to_owned(),
        );
        return;
    }
    let started = Instant::now();
    crate::ble::gatt_note("radio_recovery_prepare phase=requested".to_owned());
    let radio = match find_bluetooth_radio_uncached() {
        Ok(Some(radio)) => radio,
        Ok(None) => {
            crate::ble::gatt_note(format!(
                "radio_recovery_prepare phase=completed terminal_result=failed error_code=bluetooth_radio_missing cache=unavailable retryable=true elapsed_ms={}",
                started.elapsed().as_millis()
            ));
            return;
        }
        Err(error) => {
            crate::ble::gatt_note(format!(
                "radio_recovery_prepare phase=completed terminal_result=failed error_code={} cache=unavailable retryable=true elapsed_ms={}",
                if error.code().0 as u32 == 0x8007_0008 {
                    "windows_resource_exhausted"
                } else {
                    "prepare_failed"
                },
                started.elapsed().as_millis()
            ));
            return;
        }
    };
    cache_bluetooth_radio(&radio);
    match request_access() {
        Ok(RadioAccessStatus::Allowed) => crate::ble::gatt_note(format!(
            "radio_recovery_prepare phase=completed terminal_result=passed cache=ready access=allowed elapsed_ms={}",
            started.elapsed().as_millis()
        )),
        Ok(_) => crate::ble::gatt_note(format!(
            "radio_recovery_prepare phase=completed terminal_result=failed error_code=access_denied cache=ready retryable=true elapsed_ms={}",
            started.elapsed().as_millis()
        )),
        Err(error) => crate::ble::gatt_note(format!(
            "radio_recovery_prepare phase=completed terminal_result=failed error_code={} cache=ready retryable=true elapsed_ms={}",
            if error.code().0 as u32 == 0x8007_0008 {
                "windows_resource_exhausted"
            } else {
                "prepare_failed"
            },
            started.elapsed().as_millis()
        )),
    }
}

/// 启动预热失败但后续 BLE 已恢复时，再补建无线电缓存，为下一次僵死保留恢复句柄。
#[allow(dead_code)]
pub fn refresh_bluetooth_radio_cache() {
    if !AUTO_RADIO_RECOVERY_ENABLED {
        return;
    }
    // A completed BLE connection proves that any prior system-level recovery
    // attempt finished. Permit one future UAC recovery if this process later
    // encounters a new, independently exhausted stack.
    PNP_RECOVERY_PROMPTED.store(false, Ordering::Release);
    if cached_bluetooth_radio().is_some() {
        return;
    }
    if let Ok(Some(radio)) = find_bluetooth_radio_uncached() {
        cache_bluetooth_radio(&radio);
        crate::ble::gatt_note(
            "radio_recovery_prepare phase=completed terminal_result=passed cache=refreshed_after_connection"
                .to_owned(),
        );
    }
}

struct RadioRestoreGuard<F: FnMut() -> Result<(), String>> {
    turn_on: F,
    restored: bool,
}

impl<F: FnMut() -> Result<(), String>> RadioRestoreGuard<F> {
    fn new(turn_on: F) -> Self {
        Self {
            turn_on,
            restored: false,
        }
    }

    fn restore(&mut self) -> Result<(), String> {
        (self.turn_on)()?;
        self.restored = true;
        Ok(())
    }
}

impl<F: FnMut() -> Result<(), String>> Drop for RadioRestoreGuard<F> {
    fn drop(&mut self) {
        if !self.restored {
            if let Err(error) = self.restore() {
                crate::ble::gatt_note(format!(
                    "radio_cycle stage=restore_guard result=failed error={error}"
                ));
            }
        }
    }
}

fn transition_radio(radio: &Radio, target: RadioState, exiting: &AtomicBool) -> Result<(), String> {
    const ASYNC_STARTED: i32 = 0; // WinRT AsyncStatus::Started
    const EXIT_ON_TIMEOUT: Duration = Duration::from_millis(1200);
    let mut deadline = Instant::now() + RADIO_STATE_TRANSITION_TIMEOUT;
    let mut exit_budget_applied = false;
    let mut check_deadline = || {
        if exiting.load(Ordering::Acquire) {
            if target == RadioState::Off {
                return Err("正在退出，取消关闭蓝牙无线电".to_owned());
            }
            if !exit_budget_applied {
                deadline = deadline.min(Instant::now() + EXIT_ON_TIMEOUT);
                exit_budget_applied = true;
            }
        }
        if Instant::now() >= deadline {
            return Err(format!("等待蓝牙无线电状态 {target:?} 超时"));
        }
        Ok(())
    };
    check_deadline()?;
    let operation = radio
        .SetStateAsync(target)
        .map_err(|error| error.to_string())?;
    loop {
        if let Err(error) = check_deadline() {
            if target == RadioState::Off {
                let _ = operation.Cancel();
            }
            return Err(error);
        }
        if operation.Status().map_err(|error| error.to_string())?.0 != ASYNC_STARTED {
            break;
        }
        std::thread::sleep(RADIO_STATE_POLL_INTERVAL);
    }
    let access = operation.GetResults().map_err(|error| error.to_string())?;
    if access != RadioAccessStatus::Allowed {
        return Err(format!(
            "设置蓝牙无线电状态 {target:?} 未获允许（{access:?}）"
        ));
    }
    loop {
        if radio.State().map_err(|error| error.to_string())? == target {
            return Ok(());
        }
        check_deadline()?;
        std::thread::sleep(RADIO_STATE_POLL_INTERVAL);
    }
}

fn cycle_radio(radio: &Radio, exiting: &AtomicBool) -> Result<(), String> {
    if exiting.load(Ordering::Acquire) {
        return Err("正在退出，已取消蓝牙无线电重置".to_owned());
    }
    let state = radio.State().map_err(|error| error.to_string())?;
    if state != RadioState::On {
        return Err(format!(
            "蓝牙无线电当前状态为 {state:?}，需要处于开启状态才能重置"
        ));
    }

    // Off 的调用或状态回读失败后，仍把同一实例恢复到 On。
    let mut restore = RadioRestoreGuard::new(|| transition_radio(radio, RadioState::On, exiting));
    let off_result = transition_radio(radio, RadioState::Off, exiting);
    if off_result.is_ok() {
        let hold_until = Instant::now() + RADIO_RECOVERY_OFF_HOLD;
        while !exiting.load(Ordering::Acquire) {
            let remaining = hold_until.saturating_duration_since(Instant::now());
            if remaining.is_zero() {
                break;
            }
            std::thread::sleep(remaining.min(RADIO_STATE_POLL_INTERVAL));
        }
    }
    restore.restore().or_else(|error| {
        crate::ble::gatt_note(format!(
            "radio_cycle stage=radio_on result=retry error={error}"
        ));
        restore.restore()
    })?;
    off_result
}

/// BLE worker 专用。手动与低速恢复共用 WinRT 的关开实现。
pub(crate) fn reset_voice_link_radio(exiting: &AtomicBool) -> Result<(), String> {
    if exiting.load(Ordering::Acquire) {
        return Err("正在退出，已取消蓝牙无线电重置".to_owned());
    }
    let access =
        request_access().map_err(|error| format!("请求蓝牙无线电控制权限失败：{error}"))?;
    if access != RadioAccessStatus::Allowed {
        return Err(format!("蓝牙无线电控制权限不可用（{access:?}）"));
    }
    let radio = find_bluetooth_radio()
        .map_err(|error| format!("枚举蓝牙无线电失败：{error}"))?
        .ok_or_else(|| "未找到蓝牙无线电".to_owned())?;
    cycle_radio(&radio, exiting)
}

/// 旧版连续建链失败恢复入口，保留历史 PnP 回退。
/// 返回 Err 时已尽力把无线电恢复打开；调用方在冷却后开启下一恢复窗口。
#[allow(dead_code)]
pub fn cycle_bluetooth_radio() -> Result<(), String> {
    if !AUTO_RADIO_RECOVERY_ENABLED {
        return Err("已禁用自动蓝牙无线电重启，避免切断其他蓝牙外设连接".to_owned());
    }
    crate::ble::gatt_note("radio_cycle stage=request_access phase=requested".to_owned());
    let access = match request_access() {
        Ok(access) => access,
        Err(error) => {
            if is_bluetooth_stack_resource_failure(&error) {
                crate::ble::gatt_note(
                    "radio_cycle stage=request_access phase=fallback method=pnp_restart reason=winrt_stack_unavailable"
                        .to_owned(),
                );
                return recover_bluetooth_stack_with_pnp();
            }
            crate::ble::gatt_note(
                "radio_cycle stage=request_access phase=completed terminal_result=failed error_code=request_failed retryable=true"
                    .to_owned(),
            );
            return Err(format!("请求蓝牙无线电控制权限失败：{error}"));
        }
    };
    crate::ble::gatt_note(format!(
        "radio_cycle stage=request_access phase=completed terminal_result={} access_status={access:?}",
        if access == RadioAccessStatus::Allowed {
            "passed"
        } else {
            "failed"
        }
    ));
    if access != RadioAccessStatus::Allowed {
        return Err(format!("蓝牙无线电控制权限不可用（{access:?}）"));
    }

    let radio = match find_bluetooth_radio() {
        Ok(Some(radio)) => radio,
        Ok(None) => {
            crate::ble::gatt_note(
                "radio_cycle stage=enumerate phase=completed terminal_result=failed error_code=bluetooth_radio_missing retryable=false"
                    .to_owned(),
            );
            return Err("未找到蓝牙无线电".to_owned());
        }
        Err(error) => {
            if is_bluetooth_stack_resource_failure(&error) {
                crate::ble::gatt_note(
                    "radio_cycle stage=enumerate phase=fallback method=pnp_restart reason=winrt_stack_unavailable"
                        .to_owned(),
                );
                return recover_bluetooth_stack_with_pnp();
            }
            crate::ble::gatt_note(format!(
                "radio_cycle stage=enumerate phase=completed terminal_result=failed error_code={} retryable=true",
                if error.code().0 as u32 == 0x8007_0008 {
                    "windows_resource_exhausted"
                } else {
                    "enumeration_failed"
                }
            ));
            return Err(format!("枚举蓝牙无线电失败：{error}"));
        }
    };

    cycle_radio(&radio, &AtomicBool::new(false))
}

#[cfg(test)]
mod tests {
    use super::*;
    use windows::core::HRESULT;
    use windows::Win32::System::WinRT::{RoInitialize, RoUninitialize, RO_INIT_MULTITHREADED};

    #[test]
    fn restore_guard_retries_on_drop_after_an_on_failure() {
        let mut attempts = 0;
        {
            let mut guard = RadioRestoreGuard::new(|| {
                attempts += 1;
                if attempts == 1 {
                    Err("on failed".to_owned())
                } else {
                    Ok(())
                }
            });
            assert!(guard.restore().is_err());
        }
        assert_eq!(attempts, 2);
    }

    #[test]
    fn restore_guard_does_not_repeat_a_confirmed_on() {
        let mut attempts = 0;
        {
            let mut guard = RadioRestoreGuard::new(|| {
                attempts += 1;
                Ok(())
            });
            assert!(guard.restore().is_ok());
        }
        assert_eq!(attempts, 1);
    }

    #[test]
    fn cycles_only_after_threshold_and_within_cap() {
        // 自动无线电恢复已禁用：无论连续失败多少次都不会自动开关全机蓝牙。
        assert!(!AUTO_RADIO_RECOVERY_ENABLED);
        assert!(!should_cycle(0, 0));
        assert!(!should_cycle(1, 0));
        assert!(!should_cycle(4, 0));
        assert!(!should_cycle(5, 0));
        assert!(!should_cycle(9, 1));
        assert!(!should_cycle(5, 2));
        assert!(!should_cycle(30, 2));
        assert!(!should_cycle(100, 0));
    }

    #[test]
    fn exhausted_recovery_budget_reopens_after_cooldown() {
        let started = Instant::now();
        let mut budget = RadioRecoveryBudget::default();

        assert_eq!(budget.begin_cycle(4, started), None);
        assert_eq!(budget.begin_cycle(5, started), None);
        assert_eq!(
            budget.begin_cycle(30, started + RADIO_RECOVERY_RETRY_COOLDOWN),
            None
        );
    }

    #[test]
    fn successful_connection_resets_recovery_budget() {
        let started = Instant::now();
        let mut budget = RadioRecoveryBudget::default();
        let _ = budget.begin_cycle(5, started);
        budget.reset();

        assert_eq!(budget.begin_cycle(5, started), None);
    }

    #[test]
    fn window_advances_only_when_a_cooldown_reopens_the_budget() {
        let started = Instant::now();
        let mut budget = RadioRecoveryBudget::default();

        assert_eq!(budget.begin_cycle(5, started), None);
        assert_eq!(
            budget.begin_cycle(5, started + RADIO_RECOVERY_RETRY_COOLDOWN),
            None
        );
    }

    /// 分流的唯一判据。这里**故意**只断言常量里的两个码 + 边界样本，不再抄
    /// 一份字面量：`is_stack_exhausted` 与 `STACK_EXHAUSTED_ERROR_CODES` 必须
    /// 同源，否则往常量加码会静默漏掉分流。
    #[test]
    fn exhausted_stack_is_recognised_and_everything_else_is_not() {
        for code in STACK_EXHAUSTED_ERROR_CODES {
            assert!(is_stack_exhausted(code), "{code} 应被判为僵死态");
        }

        // 近似但不相同的码不能误命中——它们是可恢复的正常失败。
        for code in [
            "windows_resource_exhausted_",
            "WINRT_OPERATION_ABORTED",
            "operation_aborted",
            "",
            "timeout",
        ] {
            assert!(!is_stack_exhausted(code), "{code} 不该被判为僵死态");
        }

        assert_eq!(STACK_EXHAUSTED_ERROR_CODES.len(), 2);
    }

    #[test]
    fn pnp_recovery_only_accepts_one_literal_device_instance_id() {
        assert!(is_safe_pnp_instance_id("USB\\VID_1234&PID_5678\\INSTANCE"));
        assert!(!is_safe_pnp_instance_id(""));
        assert!(!is_safe_pnp_instance_id("USB\\DEVICE\" /restart-device"));
        assert!(!is_safe_pnp_instance_id("USB\\DEVICE\nNEXT"));
        assert!(!is_safe_pnp_instance_id(&"x".repeat(513)));
    }

    #[test]
    fn pnp_fallback_is_limited_to_exhausted_or_aborted_bluetooth_stack() {
        assert!(is_bluetooth_stack_resource_failure(
            &windows::core::Error::from_hresult(HRESULT(0x8007_0008_u32 as i32))
        ));
        assert!(is_bluetooth_stack_resource_failure(
            &windows::core::Error::from_hresult(HRESULT(0x8000_4004_u32 as i32))
        ));
        assert!(!is_bluetooth_stack_resource_failure(
            &windows::core::Error::from_hresult(HRESULT(0x8007_0005_u32 as i32))
        ));
    }

    #[test]
    #[ignore = "shows UAC and restarts the host Bluetooth adapter; run explicitly for recovery validation"]
    fn live_pnp_recovery_restores_winrt_radio_enumeration() {
        PNP_RECOVERY_PROMPTED.store(false, Ordering::Release);
        let result = recover_bluetooth_stack_with_pnp();
        assert!(result.is_ok(), "PnP recovery failed: {result:?}");
    }

    #[test]
    #[ignore = "toggles the host Bluetooth radio; run explicitly for recovery validation"]
    fn live_radio_cycle_restores_the_radio_to_on() {
        unsafe {
            RoInitialize(RO_INIT_MULTITHREADED).expect("initialize WinRT MTA");
        }
        let result = reset_voice_link_radio(&AtomicBool::new(false));
        unsafe {
            RoUninitialize();
        }
        assert!(result.is_ok(), "radio recovery failed: {result:?}");
    }
}
