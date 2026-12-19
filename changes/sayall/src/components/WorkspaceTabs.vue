<script setup lang="ts">
import type { WorkspaceId } from '../navigation';
const props=defineProps<{active:WorkspaceId}>();
const emit=defineEmits<{select:[workspace:WorkspaceId]}>();
const tabs:{id:WorkspaceId;label:string}[]=[{id:'remote',label:'遥控器'},{id:'display',label:'亮度调节'},{id:'appearance',label:'主题壁纸'}];
function navigate(event:KeyboardEvent){const index=tabs.findIndex(t=>t.id===props.active);let next=index;if(event.key==='ArrowRight')next=(index+1)%tabs.length;else if(event.key==='ArrowLeft')next=(index+tabs.length-1)%tabs.length;else if(event.key==='Home')next=0;else if(event.key==='End')next=tabs.length-1;else return;event.preventDefault();emit('select',tabs[next].id);const buttons=(event.currentTarget as HTMLElement).parentElement?.querySelectorAll<HTMLButtonElement>('[role="tab"]');buttons?.[next].focus();}
</script>
<template><nav class="workspace-tabs" role="tablist" aria-label="功能切换"><button v-for="tab in tabs" :id="`workspace-tab-${tab.id}`" :key="tab.id" class="workspace-tab" :class="{selected:active===tab.id}" type="button" role="tab" aria-controls="workspace-panel" :aria-selected="active===tab.id" :tabindex="active===tab.id?0:-1" @click="emit('select',tab.id)" @keydown="navigate">{{tab.label}}</button></nav></template>
<style scoped>
.workspace-tabs{display:grid;grid-template-columns:repeat(3,minmax(0,1fr));gap:6px;height:58px;padding:8px 12px 0;background:var(--sidebar);border-bottom:1px solid var(--border-strong);position:sticky;top:0;z-index:20;box-sizing:border-box}.workspace-tab{display:flex;align-items:center;justify-content:center;border:1px solid transparent;border-bottom:0;border-radius:12px 12px 0 0;background:transparent;color:var(--text-secondary);font:inherit;font-weight:600;font-size:16px;cursor:pointer;position:relative}.workspace-tab:hover{background:var(--nav-hover);color:var(--text-primary)}.workspace-tab.selected{background:var(--surface-canvas);border-color:var(--border-strong);color:var(--text-primary)}.workspace-tab.selected:after{content:'';position:absolute;bottom:-1px;left:0;right:0;height:2px;background:var(--surface-canvas)}.workspace-tab:focus-visible{outline:2px solid var(--accent);outline-offset:-5px}
</style>
