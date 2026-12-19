<script setup lang="ts">
import {computed,onMounted,ref} from 'vue';
import {getDesktopSnapshot,saveDesktopSettings,setBrightness,logicalBrightness,type DesktopSnapshot} from '../lib/desktop-tools';
const snapshot=ref<DesktopSnapshot|null>(null);const error=ref('');const busy=ref(false);const saved=ref('');
const level=computed(()=>{const s=snapshot.value;if(!s)return 0;const m=s.monitors.find(m=>m.internal)??s.monitors[0];return m?logicalBrightness(m,s.settings):0});
async function refresh(){try{snapshot.value=await getDesktopSnapshot();error.value=snapshot.value.lastError??''}catch(e){error.value=String(e)}}
async function setLevel(e:Event,target?:string){
  if(!snapshot.value || busy.value)return;
  const input=e.target as HTMLInputElement;
  busy.value=true;error.value='';
  try {
    snapshot.value.monitors=await setBrightness(Number(input.value),target);
  }catch(err){
    await refresh();
    const m=snapshot.value?.monitors.find(m=>m.id===target);
    input.value=String(m&&snapshot.value?logicalBrightness(m,snapshot.value.settings):level.value);
    error.value=String(err);
  }finally{busy.value=false}
}
async function save(){
  if(!snapshot.value || busy.value)return;
  busy.value=true;saved.value='';error.value='';
  try{
    if(Object.values(snapshot.value.settings.ranges).some(r=>r.min>=r.max || r.min<0 || r.max>100 || !Number.isInteger(r.min)||!Number.isInteger(r.max))){
      error.value='最低亮度须小于最高亮度，范围为 0 到 100 的整数';return;
    }
    await saveDesktopSettings(snapshot.value.settings);saved.value='设置已保存'
  }catch(e){await refresh();error.value=String(e)}finally{busy.value=false}
}
function ensureRange(id:string){if(snapshot.value&&!snapshot.value.settings.ranges[id])snapshot.value.settings.ranges[id]={min:0,max:100}}
const fields = [
  { id: "min", title: "最低值", fallback: 0 },
  { id: "max", title: "最高值", fallback: 100 },
] as const;
onMounted(refresh);
</script>
<template>
  <section class="desktop-page display">
    <header class="desktop-heading">
      <div><h1>亮度与双屏同步</h1></div>
      <button type="button" class="secondary-button" :disabled="busy" @click="refresh">刷新显示器</button>
    </header>
    <p v-if="error" role="alert" class="desktop-error">{{ error }}</p>
    <template v-if="snapshot">
      <p v-if="!snapshot.monitors.length" class="desktop-error">未检测到可调节的屏幕，请检查外接屏幕的 DDC/CI 功能。</p>
      <section class="desktop-card unified">
        <div class="desktop-row">
          <label class="screen-name" for="linked-brightness">
            <svg width="22" height="22" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linecap="round" aria-hidden="true">
              <circle cx="12" cy="12" r="4"/><path d="M12 2v2m0 16v2M2 12h2m16 0h2M5 5l1.5 1.5m11 11L19 19M5 19l1.5-1.5m11-11L19 5"/>
            </svg>
            <strong>统一亮度</strong>
          </label>
          <output for="linked-brightness">{{ snapshot.settings.linked && snapshot.monitors.length ? level + '%' : '—' }}</output>
        </div>
        <input id="linked-brightness" class="brightness-slider" type="range" min="0" max="100" :value="level"
          :disabled="busy || !snapshot.settings.linked || !snapshot.monitors.length" @change="setLevel($event)">
        <div class="controls">
          <label><input id="link-screens" v-model="snapshot.settings.linked" type="checkbox" :disabled="busy" @change="save">双屏联动</label>
          <label><input id="follow-windows" v-model="snapshot.settings.followWindows" type="checkbox" :disabled="busy" @change="save">跟随 Windows 亮度滑块</label>
          <span v-if="snapshot.hotkeysReady" class="desktop-muted"><kbd>Ctrl + Alt + PgUp / PgDn</kbd> 每次 {{ snapshot.settings.linked ? '同步' : '' }}调节 5%</span>
        </div>
        <p v-if="!snapshot.hotkeysReady" class="desktop-muted">快捷键暂未启用，请确认旧亮度软件已退出。</p>
        <p v-if="!snapshot.settings.linked" class="desktop-muted">屏幕可单独调节。快捷键优先调内屏，没有内屏时调主屏。</p>
      </section>
      <div class="desktop-section-title"><h2>每块屏幕的亮度范围</h2></div>
      <div class="desktop-grid">
        <section v-for="(m,index) in snapshot.monitors" :key="m.id" class="desktop-card monitor">
          <div class="desktop-row">
            <strong class="screen-name">
              <svg aria-hidden="true" width="22" height="22" viewBox="0 0 24 24" stroke="currentColor" stroke-width="1.7" stroke-linecap="round" fill="none">
                <rect x="3" y="4" width="18" :height="m.internal ? 13 : 12" rx="2"/>
                <path :d="m.internal ? 'M1 20h22' : 'M12 16v4m-5 0h10'"/>
              </svg>
              {{ m.name }}
            </strong>
            <output :for="'screen-brightness-' + index">{{ m.brightness }}%</output>
          </div>
          <label :for="'screen-brightness-' + index" class="desktop-muted">{{ snapshot.settings.linked ? '同步调节所有屏幕' : '单独调节这块屏幕' }}</label>
          <input :id="'screen-brightness-' + index" class="brightness-slider" type="range" min="0" max="100"
            :value="logicalBrightness(m, snapshot.settings)" :disabled="busy" @change="setLevel($event, snapshot.settings.linked ? undefined : m.id)">
          <div class="range-fields">
            <label v-for="field in fields" :key="field.id">{{ field.title }}
              <input type="number" :min="field.id === 'min' ? 0 : 1" :max="field.id === 'min' ? 99 : 100"
                :aria-label="m.name + field.title" :disabled="busy"
                :value="snapshot.settings.ranges[m.id]?.[field.id] ?? field.fallback"
                @change="ensureRange(m.id); snapshot.settings.ranges[m.id][field.id] = Number(($event.target as HTMLInputElement).value)">
            </label>
          </div>
        </section>
      </div>
      <div class="desktop-actions">
        <button type="button" class="primary-button" :disabled="busy || !snapshot.monitors.length" @click="save">保存亮度范围</button>
        <span class="desktop-muted" role="status">{{ saved || "两屏显示同一白底页面时，可调整最低和最高值，让亮度看起来接近。" }}</span>
      </div>
    </template>
  </section>
</template>
<style scoped>
.unified { background: linear-gradient(105deg, var(--card), var(--amber-soft)); }
.screen-name, .controls, .controls label { display: flex; align-items: center; gap: 9px; }
.screen-name { font-size: 16px; }
.screen-name svg { color: var(--pine); }
.unified svg, .unified output { color: var(--amber); }
.unified input[type="range"] { accent-color: var(--amber); }
.controls { flex-wrap: wrap; gap: 10px 26px; font-size: 14px; }
.controls label { cursor: pointer; }
.controls span { margin: 0 0 0 auto; }
output { color: var(--pine); font-size: 23px; font-weight: 650; font-variant-numeric: tabular-nums; }
.unified output { font-size: 28px; }
.monitor .range-fields { margin: 0; }
.monitor .desktop-muted { display: block; }
.monitor:only-child { grid-column: 1 / -1; }
.desktop-actions .desktop-muted { margin: 0; }
</style>
