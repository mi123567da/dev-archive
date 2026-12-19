<script setup lang="ts">
import { computed, onMounted, onUnmounted, ref } from "vue";
import { listen } from "@tauri-apps/api/event";
import { invoke } from "@tauri-apps/api/core";
import type { ThemeSnapshot } from "../lib/desktop-tools";

const view = ref<ThemeSnapshot | null>(null);
const light = ref("");
const dark = ref("");
const lightTime = ref("07:00");
const darkTime = ref("19:00");
const scheduled = ref(false);
const busy = ref(false);
const error = ref("");
const message = ref("");
const locked = computed(() => busy.value || !view.value || view.value.canRestore);
const status = computed(() => {
  const v = view.value;
  if (!v || v.dark === null) return "待确认";
  return v.mixed ? "混合主题" : v.dark ? "深色" : "浅色";
});
const shortcutNames = ["Alt + Q", "Alt + W"];
function shortcut(index: number) {
  if (!view.value?.shortcuts) return "";
  return shortcutNames[index] + (view.value.available[index] ? "" : " · 已占用");
}
let revision = 0;
let disposed = false;
let stopListening: (() => void) | undefined;
let timer: ReturnType<typeof setInterval> | undefined;
async function read() {
  if (busy.value) return;
  const seq = ++revision;
  try {
    const s = await invoke<ThemeSnapshot>("get_theme_snapshot");
    if (seq !== revision) return;
    if (view.value?.canRestore !== s.canRestore || view.value?.dark !== s.dark) message.value = "";
    if (!view.value) {
      light.value = s.lightWallpaper;
      dark.value = s.darkWallpaper;
      lightTime.value = s.lightTime;
      darkTime.value = s.darkTime;
      scheduled.value = s.scheduled;
    }
    view.value = s;
    error.value = s.lastError ?? "";
  } catch (e) { if (seq === revision) error.value = String(e); }
}
async function apply(command: string, args?: Record<string, unknown>, confirmation = "设置已保存") {
  if (busy.value) return;
  revision++;
  busy.value = true;
  error.value = message.value = "";
  try {
    const result = await invoke<ThemeSnapshot>(command, args);
    view.value = result;
    if (result.lastError) error.value = result.lastError;
    else message.value = confirmation;
  } catch (e) {
    busy.value = false;
    await read();
    error.value = String(e);
  } finally { busy.value = false; }
}
onMounted(() => {
  void read();
  window.addEventListener("focus", read);
  if ("__TAURI_INTERNALS__" in window) {
    void listen("desktop-theme-changed", () => { if (!disposed) void read(); })
      .then(stop => { if (disposed) stop(); else stopListening = stop; })
      .catch(() => undefined);
  }
  timer = setInterval(() => { if (!document.hidden) void read(); }, 8_000);
});
onUnmounted(() => {
  disposed = true;
  stopListening?.();
  revision++;
  window.removeEventListener("focus", read);
  clearInterval(timer);
});
</script>
<template>
  <section class="desktop-page appearance">
    <header class="desktop-heading">
      <div class="title">
        <h1>主题与壁纸</h1>
        <span class="state" aria-live="polite">{{ status }}</span>
      </div>
      <label class="key-check">
        <input type="checkbox" aria-label="启用主题快捷键" :checked="view?.shortcuts" :disabled="busy || !view"
          @change="apply('set_theme_shortcuts', { enabled: !view?.shortcuts })">
        启用主题快捷键
      </label>
    </header>

    <div class="desktop-grid">
      <button id="day-desktop" class="scene day" type="button" :disabled="locked"
        :aria-pressed="!!view && view.dark === false && !view.mixed"
        :aria-keyshortcuts="view?.shortcuts && view.available[0] ? 'Alt+Q' : undefined"
        @click="apply('set_dark_mode', { dark: false }, '已切换到浅色')">
        <svg viewBox="0 0 480 168" preserveAspectRatio="xMaxYMid slice" aria-hidden="true">
          <defs>
            <linearGradient id="sunrise" x2="0" y2="1">
              <stop stop-color="#f8d8aa"/><stop offset="1" stop-color="#fff1cc"/>
            </linearGradient>
            <linearGradient id="haze">
              <stop stop-color="#f9e6c7"/><stop offset="1" stop-color="#f9e6c7" stop-opacity="0"/>
            </linearGradient>
          </defs>
          <path fill="url(#sunrise)" d="M0 0h480v168H0z"/>
          <circle cx="366" cy="65" r="43" fill="#fff0c3" opacity=".58"/>
          <circle cx="366" cy="65" r="30" fill="#fff9db"/>
          <path fill="#eab382" d="M100 159Q200 118 268 115C320 112 331 84 378 92S429 72 480 75V168H100Z"/>
          <path fill="#95aa8f" d="M135 168Q237 107 266 94Q289 84 329 104T414 96L480 74V168Z"/>
          <path fill="#5d8a76" d="M232 168C260 145 309 122 351 123S444 96 480 90V168Z"/>
          <path fill="#315e50" d="M300 168Q340 147 387 146T480 122V168Z"/>
          <path fill="#fce8c4" d="M255 147Q290 135 341 136C382 139 339 144 351 145L378 148L342 150C325 145 361 141 332 140Q298 139 255 147Z"/>
          <path fill="url(#haze)" d="M0 0h310v168H0z"/>
          <path d="M266 53q5-2 10 3 4-8 12-9m-39-7q5 0 7 3 4-5 8-5" stroke="#765235" fill="none" stroke-width="1.6" stroke-linecap="round"/>
        </svg>
        <span class="scene-copy">
          <strong>浅色模式</strong>
          <span>{{ view?.lightWallpaper ? "配合浅色壁纸" : "沿用原桌面壁纸" }}</span>
          <kbd v-if="view?.shortcuts">{{ shortcut(0) }}</kbd>
          <span v-else class="manual">切换到浅色 →</span>
        </span>
      </button>

      <button id="dark-desktop" class="scene night" type="button" :disabled="locked"
        :aria-pressed="!!view && view.dark === true && !view.mixed"
        :aria-keyshortcuts="view?.shortcuts && view.available[1] ? 'Alt+W' : undefined"
        @click="apply('set_dark_mode', { dark: true }, '已切换到深色')">
        <svg viewBox="0 0 480 168" preserveAspectRatio="xMaxYMid slice" aria-hidden="true">
          <defs>
            <linearGradient id="nightfall" x1="0" y1="0" x2=".86" y2="1">
              <stop stop-color="#101625"/><stop offset=".63" stop-color="#263346"/><stop offset="1" stop-color="#52677b"/>
            </linearGradient>
          </defs>
          <path fill="url(#nightfall)" d="M0 0h480v168H0z"/>
          <circle cx="369" cy="60" r="45" fill="#dddaba" opacity=".05"/>
          <path fill="#fff0c2" d="M373 32a28 28 0 1 0 23 41 28 28 0 0 1-23-41Z"/>
          <g fill="#fdf3d4">
            <path d="M288 39l1.5 5.5L295 46l-5.5 1.5L288 53l-1.5-5.5L281 46l5.5-1.5ZM421 62l1 4 4 1-4 1-1 4-1-4-4-1 4-1Z"/>
            <circle cx="318" cy="25" r="1.2"/><circle cx="418" cy="34" r="1.5"/>
            <circle cx="271" cy="80" r="1.2"/><circle cx="229" cy="27" r="1.1"/>
            <circle cx="392" cy="20" r="1"/><circle cx="457" cy="50" r="1.1"/>
            <circle cx="323" cy="69" r="1.5"/><circle cx="252" cy="51" r="1.3"/>
          </g>
          <path fill="#41566b" d="M165 168Q215 128 278 111T374 115C425 125 440 81 480 80V168Z"/>
          <path fill="#213b48" d="M213 168C286 130 327 133 370 125S438 99 480 100V168Z"/>
          <path fill="#10232d" d="M287 168Q332 146 379 146T480 123V168Z"/>
          <g fill="#10232d">
            <path id="pine" d="M412 146v-6h-13l8-14h-5l8-13h-5l9-17 9 17h-5l8 13h-5l8 14h-13v6Z"/>
            <use href="#pine" transform="translate(117 28) scale(.78)"/>
            <use href="#pine" transform="translate(-50 -36) scale(1.22)"/>
          </g>
        </svg>
        <span class="scene-copy">
          <strong>深色模式</strong>
          <span>{{ view?.darkWallpaper ? "配合深色壁纸" : "沿用原桌面壁纸" }}</span>
          <kbd v-if="view?.shortcuts">{{ shortcut(1) }}</kbd>
          <span v-else class="manual">切换到深色 →</span>
        </span>
      </button>
    </div>
    <div class="feedback">
      <span v-if="error" role="alert" class="desktop-error">{{ error }}</span>
      <span v-else role="status" class="desktop-muted">{{ busy ? "正在确认桌面状态…" : message ||
        (view?.canRestore ? "上一次切换尚未完成，请先恢复原桌面。" : "同时切换 Windows 和应用的颜色模式，并在各屏幕上使用对应壁纸。") }}</span>
      <button v-if="view?.canRestore" id="restore-desktop" type="button" class="secondary-button" :disabled="busy"
        @click="apply('restore_desktop', undefined, '原桌面已恢复')">恢复原桌面</button>
    </div>

    <div class="desktop-grid">
      <section class="desktop-card">
        <div class="desktop-row">
          <h2>自动切换 <small v-if="view?.paused && view.scheduled">已暂停</small></h2>
          <label class="key-check"><input v-model="scheduled" aria-label="自动切换" type="checkbox" :disabled="locked">启用</label>
        </div>
        <div class="range-fields">
          <label>切换到浅色<input v-model="lightTime" type="time" aria-label="切换到浅色的时间" :disabled="locked"></label>
          <label>切换到深色<input v-model="darkTime" type="time" aria-label="切换到深色的时间" :disabled="locked"></label>
        </div>
        <div class="desktop-actions">
          <button class="primary-button" type="button" :disabled="locked" @click="apply('save_theme_schedule',{light:lightTime,dark:darkTime,enabled:scheduled})">保存切换时间</button>
          <button class="secondary-button" type="button" :disabled="locked || !view?.scheduled || !view.paused" @click="apply('resume_theme_schedule',undefined,'自动切换已恢复')">恢复自动切换</button>
        </div>
        <p class="desktop-muted">按本机时间切换日常壁纸。手动切换后，定时会暂停。</p>
      </section>
      <section class="desktop-card">
        <div class="desktop-row">
          <h2>日常壁纸</h2>
        </div>
        <p class="desktop-muted">快捷键、托盘菜单和定时切换共用这里的浅色和深色壁纸。</p>
        <details>
          <summary>编辑壁纸路径</summary>
          <label class="wallpaper-field">浅色壁纸<input v-model.trim="light" aria-label="浅色壁纸路径" type="text" placeholder="沿用当前壁纸"></label>
          <label class="wallpaper-field">深色壁纸<input v-model.trim="dark" aria-label="深色壁纸路径" type="text" placeholder="沿用当前壁纸"></label>
          <button class="secondary-button" type="button" :disabled="busy || !view" @click="apply('set_wallpaper_paths',{light,dark})">保存壁纸对应关系</button>
          <p class="desktop-muted">支持本地 PNG、JPEG 或 BMP 文件。留空时沿用原壁纸。</p>
        </details>
      </section>
    </div>
  </section>
</template>

<style scoped>
.title, .key-check, .state { display: flex; align-items: center; gap: 10px; }
.key-check { font-size: 14px; cursor: pointer; gap: 7px; }
.state { color: var(--pine); font-size: 13px; font-weight: 600; gap: 6px; margin-left: 5px; }
.state::before { content: ""; width: 7px; height: 7px; border-radius: 50%; background: currentColor; }
.scene {
  position: relative;
  overflow: hidden;
  text-align: left;
  padding: 0;
  height: clamp(148px, 15.2vw, 174px);
  border: 0;
  border-radius: 16px;
  color: #3d3024;
  cursor: pointer;
  box-shadow: 0 3px 9px var(--shadow-card);
}
.scene.night { background: #151c2b; color: #faf8f2; }
.scene svg { position: absolute; inset: 0; width: 100%; height: 100%; }
.scene-copy { position: relative; display: flex; flex-direction: column; align-items: start; gap: 5px; padding: 20px 24px; }
.scene-copy strong { font-size: 22px; font-weight: 650; }
.scene-copy span { font-size: 14px; }
.scene-copy kbd, .scene-copy .manual { margin-top: 14px; }
.scene-copy kbd { color: inherit; background: #fffbefad; border-color: #88623855; }
.night kbd { color: #fff; background: #ffffff14; border-color: #ffffff45; }
.scene-copy .manual { font-size: 13px; font-weight: 600; }
.scene:not(:disabled):hover { filter: brightness(1.045); box-shadow: 0 5px 16px var(--shadow-control); }
.scene:not(:disabled):active { filter: brightness(.97); }
.feedback { min-height: 50px; display: flex; align-items: center; gap: 14px; }
.feedback .desktop-muted { margin: 0 2px; }
.desktop-card .desktop-row { min-height: 30px; }
.desktop-card .desktop-muted { margin-top: 13px; }
h2 small { padding: 3px 7px; margin-left: 4px; background: var(--amber-soft); color: var(--amber); border-radius: 5px; font-size: 12px; font-weight: 500; }
details { margin-top: 14px; font-size: 14px; border-top: 1px solid var(--border); }
summary { color: var(--pine); padding-top: 13px; cursor: pointer; font-weight: 600; }
.wallpaper-field { margin: 14px 0; }
@media (forced-colors: active) {
  .scene { border: 1px solid ButtonText; }
  .scene svg { display: none; }
}
</style>
