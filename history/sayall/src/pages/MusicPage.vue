<script setup lang="ts">
import { ref } from "vue";
import { invoke } from "@tauri-apps/api/core";
const message = ref("");
const commands = [
  { action: "previous", label: "上一首", icon: "M5 5h2v14H5zM19 5v14L8 12z" },
  { action: "play", label: "播放 / 暂停", icon: "M4 5l9 7-9 7zM15 5h2v14h-2zM19 5h2v14h-2z" },
  { action: "next", label: "下一首", icon: "M17 5h2v14h-2zM5 5v14l11-7z" },
];
async function control(action: string, label: string) {
  try {
    await invoke("media_control", { action });
    message.value = "已发送「" + label + "」";
  } catch (e) { message.value = String(e); }
}
</script>
<template>
  <section>
    <header class="page-header"><h1>音乐控制</h1></header>
    <article class="card player">
      <svg width="114" height="114" viewBox="0 0 114 114" aria-hidden="true">
        <circle cx="57" cy="57" r="54" fill="#223f39"/>
        <g fill="none" stroke="#83b29e" stroke-width="1" opacity=".5">
          <circle v-for="r in [29,33,37,42,46,50]" :key="r" cx="57" cy="57" :r="r"/>
        </g>
        <circle cx="57" cy="57" r="22" fill="#f4c08d"/><circle cx="57" cy="57" r="5" fill="#213e35"/>
      </svg>
      <div>
        <h2>系统媒体键</h2>
        <p class="desktop-muted">控制当前播放器，不会改变遥控器的按键设置。</p>
        <div class="desktop-actions">
          <button v-for="item in commands" :key="item.action" type="button" class="secondary-button" @click="control(item.action, item.label)">
            <svg viewBox="0 0 24 24" fill="currentColor" width="20" height="20" aria-hidden="true"><path :d="item.icon"/></svg>
            {{ item.label }}
          </button>
        </div>
        <p v-if="message" role="status" class="desktop-muted">{{ message }}</p>
      </div>
    </article>
  </section>
</template>
<style scoped>
.player { display: flex; align-items: center; gap: 28px; padding: 28px; background: linear-gradient(110deg, var(--pine-soft), var(--card) 70%); }
.desktop-actions { margin-top: 18px; }
button { display: flex; align-items: center; gap: 5px; padding: 8px 14px; }
button:nth-child(2) { color: white; background: #23634e; }
button:hover { border-color: var(--pine); }
</style>
