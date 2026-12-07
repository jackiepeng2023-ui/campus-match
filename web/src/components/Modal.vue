<template>
  <div class="overlay" @mousedown.self="$emit('close')">
    <div ref="box" class="modal" :class="{ wide }" role="dialog" aria-modal="true" :aria-label="title" tabindex="-1" @keydown.esc.stop="$emit('close')" @keydown.tab="trap">
      <div class="modal-head">
        <div style="min-width:0"><slot name="head"><h2>{{ title }}</h2></slot></div>
        <button type="button" class="close" aria-label="關閉" @click="$emit('close')">×</button>
      </div>
      <slot />
    </div>
  </div>
</template>
<script setup>
// 彈窗：點外面或按 Esc 關閉；開著的時候背景不捲動、Tab 只在彈窗裡面繞，關掉後焦點回到原來的按鈕
import { ref, onMounted, onUnmounted } from 'vue'
defineProps({ title: { type: String, default: '' }, wide: Boolean })
defineEmits(['close'])
const box = ref(null)
let before = null
/** Tab 走到最後一個可以操作的元件就繞回第一個，不會跑到彈窗後面的頁面 */
function trap(e) {
  const els = [...box.value.querySelectorAll('a[href], button:not([disabled]), input:not([disabled]), select:not([disabled]), textarea:not([disabled])')].filter(el => el.offsetParent !== null)
  if (!els.length) return e.preventDefault()
  const first = els[0], last = els[els.length - 1], at = document.activeElement
  if (e.shiftKey && (at === first || at === box.value)) { e.preventDefault(); last.focus() }
  else if (!e.shiftKey && at === last) { e.preventDefault(); first.focus() }
}
onMounted(() => { before = document.activeElement; document.body.style.overflow = 'hidden'; box.value?.focus() })
onUnmounted(() => { document.body.style.overflow = ''; if (before && before.focus) before.focus() })
</script>
