<script setup lang="ts">
import {computed,onMounted,ref} from 'vue';
import {getDesktopSnapshot,saveDesktopSettings,setBrightness,logicalBrightness,type DesktopSnapshot} from '../lib/desktop-tools';
const snapshot=ref<DesktopSnapshot|null>(null);const error=ref('');const busy=ref(false);const saved=ref('');
const level=computed(()=>{const s=snapshot.value;if(!s)return 0;const m=s.monitors.find(m=>m.internal)??s.monitors[0];return m?logicalBrightness(m,s.settings):0});
async function refresh(){try{snapshot.value=await getDesktopSnapshot();error.value=''}catch(e){error.value=String(e)}}
async function setLevel(e:Event,target?:string){busy.value=true;try{await setBrightness(Number((e.target as HTMLInputElement).value),target);await refresh()}catch(e){error.value=String(e)}finally{busy.value=false}}
async function save(){if(!snapshot.value)return;busy.value=true;saved.value='';try{await saveDesktopSettings(snapshot.value.settings);saved.value='设置已保存'}catch(e){error.value=String(e)}finally{busy.value=false}}
function ensureRange(id:string){if(snapshot.value&&!snapshot.value.settings.ranges[id])snapshot.value.settings.ranges[id]={min:0,max:100}}
onMounted(refresh);
</script>
<template><section class="desktop-page"><header class="desktop-heading"><div><p class="desktop-eyebrow">显示器</p><h1>亮度与双屏同步</h1><p>使用这里的滑块，或继续拖动 Windows 原来的亮度滑块。</p></div><button type="button" class="secondary-button" @click="refresh">刷新显示器</button></header>
<p v-if="error" role="alert" class="desktop-error">{{error}}</p>
<template v-if="snapshot"><div class="desktop-card"><div class="desktop-row"><label for="linked-brightness"><strong>统一亮度</strong></label><output>{{level}}%</output></div><input id="linked-brightness" class="brightness-slider" type="range" min="0" max="100" :value="level" :disabled="busy" @change="setLevel($event)"><div class="desktop-row"><label for="follow-windows">跟随 Windows 亮度滑块</label><input id="follow-windows" v-model="snapshot.settings.followWindows" type="checkbox" @change="save"></div><div class="desktop-row"><label for="link-screens">双屏联动</label><input id="link-screens" v-model="snapshot.settings.linked" type="checkbox" @change="save"></div><p class="desktop-muted">Ctrl + Alt + PageUp 调亮，Ctrl + Alt + PageDown 调暗，每次 5%。</p><p v-if="!snapshot.hotkeysReady" class="desktop-muted">快捷键暂未启用，请确认旧亮度软件已退出。</p></div>
<div class="desktop-section-title"><h2>每块屏幕的亮度范围</h2><p>两屏显示相同白底页面，分别调整最低和最高值，让它们看起来接近。</p></div>
<div v-for="(m,index) in snapshot.monitors" :key="m.id" class="desktop-card"><div class="desktop-row"><strong>{{m.name}}</strong><span>{{m.brightness}}%</span></div><label :for="`screen-brightness-${index}`" class="desktop-muted">{{snapshot.settings.linked?'调节两块屏幕':'单独调节这块屏幕'}}</label><input :id="`screen-brightness-${index}`" class="brightness-slider" type="range" min="0" max="100" :value="logicalBrightness(m,snapshot.settings)" :disabled="busy" @change="setLevel($event,snapshot.settings.linked?undefined:m.id)">
<div class="range-fields"><label>最低值<input type="number" min="0" max="99" :aria-label="`${m.name}最低值`" :value="snapshot.settings.ranges[m.id]?.min??0" @change="ensureRange(m.id);snapshot.settings.ranges[m.id].min=Number(($event.target as HTMLInputElement).value)"></label><label>最高值<input type="number" min="1" max="100" :aria-label="`${m.name}最高值`" :value="snapshot.settings.ranges[m.id]?.max??100" @change="ensureRange(m.id);snapshot.settings.ranges[m.id].max=Number(($event.target as HTMLInputElement).value)"></label></div></div>
<button type="button" class="primary-button" :disabled="busy" @click="save">保存亮度范围</button><span class="desktop-muted" role="status">{{saved}}</span><p class="desktop-muted">保存后移动一次亮度滑块，检查最低、最高和中间亮度。校准时可以暂时关闭“双屏联动”。</p></template>
</section></template>
