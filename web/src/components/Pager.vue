<template>
  <nav v-if="pages > 1" class="pager" aria-label="分頁">
    <button type="button" class="pg" :disabled="modelValue <= 1" @click="go(modelValue - 1)">‹ 上一頁</button>
    <template v-for="(p, i) in shown" :key="i">
      <span v-if="p === 0" class="muted" aria-hidden="true">…</span>
      <button v-else type="button" class="pg" :class="{ on: p === modelValue }" :aria-current="p === modelValue ? 'page' : null" :aria-label="`第 ${p} 頁`" @click="go(p)">{{ p }}</button>
    </template>
    <button type="button" class="pg" :disabled="modelValue >= pages" @click="go(modelValue + 1)">下一頁 ›</button>
  </nav>
</template>
<script setup>
// 分頁列：第一頁、最後一頁、目前頁的前後各一頁，中間用 … 省略
import { computed } from 'vue'
const props = defineProps({ modelValue: { type: Number, default: 1 }, total: { type: Number, default: 0 }, size: { type: Number, default: 12 } })
const emit = defineEmits(['update:modelValue'])
const pages = computed(() => Math.max(1, Math.ceil(props.total / props.size)))
const shown = computed(() => {
  const n = pages.value, cur = props.modelValue, keep = new Set([1, 2, n - 1, n, cur - 1, cur, cur + 1].filter(p => p >= 1 && p <= n))
  const out = []; let prev = 0
  for (const p of [...keep].sort((a, b) => a - b)) { if (p - prev > 1) out.push(0); out.push(p); prev = p }
  return out
})
function go(p) { if (p >= 1 && p <= pages.value && p !== props.modelValue) emit('update:modelValue', p) }
</script>
