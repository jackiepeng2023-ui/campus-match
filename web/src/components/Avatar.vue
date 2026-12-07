<template>
  <span class="ava" :style="{ width: size + 'px', height: size + 'px', fontSize: Math.round(size * 0.4) + 'px', borderRadius: Math.round(size * 0.32) + 'px' }">
    <img v-if="src" :src="src" alt="" decoding="async" /><template v-else>{{ initial(name) }}</template>
  </span>
</template>
<script>
import head from '../assets/brand/squirrel-head.webp'
import wink from '../assets/brand/squirrel-wink.webp'
import phone from '../assets/brand/sticker-phone.webp'
import cheer from '../assets/brand/sticker-cheer.webp'
/** 可以選的頭像：品牌松鼠圖（同學提供）；不選就用姓名的第一個字。不開放上傳照片。 */
export const AVATARS = { head, wink, phone, cheer }
</script>
<script setup>
import { computed } from 'vue'
import { initial } from '../store'
const props = defineProps({ name: { type: String, default: '' }, avatar: { type: String, default: null }, size: { type: Number, default: 52 } })
const src = computed(() => AVATARS[props.avatar] || null)
</script>
