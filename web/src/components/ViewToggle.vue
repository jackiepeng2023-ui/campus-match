<template>
  <div class="vt" role="group" aria-label="顯示方式">
    <button type="button" :class="{ on: modelValue === 'card' }" :aria-pressed="modelValue === 'card'" @click="pick('card')"><Ico name="grid" :size="16" />框框式</button>
    <button type="button" :class="{ on: modelValue === 'list' }" :aria-pressed="modelValue === 'list'" @click="pick('list')"><Ico name="rows" :size="16" />表列式</button>
  </div>
</template>
<script>
// 框框式／表列式的切換。選擇記在這台瀏覽器（每一頁各記一個）；讀不到或寫不進去就用預設值，不影響畫面。
const KEY = (page) => 'fomo.view.' + page
/** 讀上次的選擇；沒有就用 fallback（'card' 或 'list'） */
export function savedView(page, fallback = 'card') {
  try { const v = localStorage.getItem(KEY(page)); return v === 'card' || v === 'list' ? v : fallback } catch { return fallback }
}
/** 每頁筆數：框框式 12、表列式 20 */
export const pageSize = (view) => view === 'list' ? 20 : 12
</script>
<script setup>
import Ico from './Ico.vue'
const props = defineProps({ modelValue: { type: String, default: 'card' }, page: { type: String, required: true } })
const emit = defineEmits(['update:modelValue'])
function pick(v) {
  if (v === props.modelValue) return
  try { localStorage.setItem(KEY(props.page), v) } catch { /* 無痕視窗或被封鎖：這次照樣切換，只是下次不會記得 */ }
  emit('update:modelValue', v)
}
</script>
