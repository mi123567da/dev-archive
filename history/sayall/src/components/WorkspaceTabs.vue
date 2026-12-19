<script setup lang="ts">
import type { WorkspaceId } from "../navigation";

const props = defineProps<{ active: WorkspaceId }>();
const emit = defineEmits<{ select: [workspace: WorkspaceId] }>();
const tabs: { id: WorkspaceId; label: string; path: string }[] = [
  { id: "remote", label: "语音与遥控器", path: "M3 10v4m4-8v12m5-15v18m5-14v10m4-7v4" },
  { id: "display", label: "亮度调节", path: "M16 12a4 4 0 1 1-8 0 4 4 0 1 1 8 0 M12 2v2m0 16v2M2 12h2m16 0h2M5 5l1.5 1.5m11 11L19 19M5 19l1.5-1.5m11-11L19 5" },
  { id: "appearance", label: "主题壁纸", path: "M20.8 14.6A9 9 0 0 1 9.4 3.2a9 9 0 1 0 11.4 11.4ZM17 3v6m-3-3h6" },
];

function navigate(event: KeyboardEvent) {
  const index = tabs.findIndex(t => t.id === props.active);
  let next = index;
  switch (event.key) {
    case "ArrowRight": next = (index + 1) % tabs.length; break;
    case "ArrowLeft": next = (index + tabs.length - 1) % tabs.length; break;
    case "Home": next = 0; break;
    case "End": next = tabs.length - 1; break;
    default: return;
  }
  event.preventDefault();
  emit("select", tabs[next].id);
  const group = (event.currentTarget as HTMLElement).parentElement;
  group?.querySelectorAll<HTMLButtonElement>('[role="tab"]')[next].focus();
}
</script>

<template>
  <nav class="workspace-tabs" role="tablist" aria-label="功能切换">
    <button v-for="tab in tabs" :id="'workspace-tab-' + tab.id" :key="tab.id"
      class="workspace-tab" :class="{ selected: active === tab.id }"
      type="button" role="tab" aria-controls="workspace-panel"
      :aria-selected="active === tab.id" :tabindex="active === tab.id ? 0 : -1"
      @click="emit('select', tab.id)" @keydown="navigate">
      <svg width="20" height="20" aria-hidden="true" viewBox="0 0 24 24" fill="none"
        stroke="currentColor" stroke-width="1.9" stroke-linecap="round" stroke-linejoin="round">
        <path :d="tab.path" />
      </svg>
      <span>{{ tab.label }}</span>
    </button>
  </nav>
</template>

<style scoped>
.workspace-tabs {
  position: sticky;
  top: 0;
  z-index: 20;
  height: var(--bar-height);
  display: flex;
  align-items: stretch;
  justify-content: center;
  gap: clamp(20px, 6vw, 90px);
  background: var(--bar);
  border-bottom: 1px solid var(--border);
}
.workspace-tab {
  position: relative;
  display: flex;
  align-items: center;
  justify-content: center;
  padding: 0 16px;
  gap: 10px;
  color: var(--text-nav);
  border: 0;
  background: transparent;
  font-weight: 600;
  font-size: 15px;
  cursor: pointer;
}
.workspace-tab:hover, .workspace-tab.selected { color: var(--pine); }
.workspace-tab.selected::after {
  content: "";
  position: absolute;
  bottom: 0;
  height: 3px;
  width: 42px;
  border-radius: 3px;
  background: currentColor;
}
.workspace-tab:focus-visible { outline: none; }
body:not(.pointer-nav) .workspace-tab:focus-visible span {
  text-decoration: underline 2px dotted;
  text-underline-offset: 5px;
}
@media (forced-colors: active) {
  .workspace-tab.selected { border-bottom: 3px solid CanvasText; }
}
</style>
