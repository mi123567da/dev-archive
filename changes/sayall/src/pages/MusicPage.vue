<script setup lang="ts">
import { ref } from 'vue'; import { invoke } from '@tauri-apps/api/core';
const message=ref('');
async function control(action:string){try{await invoke('media_control',{action});message.value='已发送'+action}catch(e){message.value=String(e)}}
</script>
<template><section class="page"><h1>音乐控制</h1><p>使用系统媒体键控制当前播放器，不影响遥控器。</p><button @click="control('previous')">上一首</button><button @click="control('play')">播放 / 暂停</button><button @click="control('next')">下一首</button><p>{{message}}</p></section></template>
<style scoped>.page{padding:32px}button{margin-right:12px}</style>