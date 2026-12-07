<template>
  <div>
    <div v-if="!data.teachers.length" class="sub small">老師名單裡沒有專長相符的老師。</div>
    <p v-else class="sub small" style="margin:0 0 8px">越前面越優先：先看專長和需要的技能相不相符，再看指導經驗與系所。順序不是對老師的評價。</p>
    <div v-for="t in data.teachers" :key="t.teacherId" class="item-row">
      <label style="display:flex;gap:8px;align-items:center;margin:0;color:var(--text);font-size:14px;flex-wrap:wrap"><input v-if="selectable" type="radio" style="width:auto" :checked="modelValue === t.teacherId" @click="$emit('update:modelValue', modelValue === t.teacherId ? null : t.teacherId)" />
        <strong>{{ t.name }}</strong> <span class="sub small">{{ t.title }} · {{ t.college }} {{ t.department }}</span>
        <a v-if="t.profileUrl || t.sourceUrl" class="small" :href="t.profileUrl || t.sourceUrl" target="_blank" rel="noopener">系所網頁 ↗</a></label>
      <div class="kv" style="margin-top:6px">
        <span>相符的原因</span><ul class="tight" style="margin:0"><li v-for="r in t.reasons" :key="r">{{ r }}</li></ul>
        <span>要先確認</span><ul class="tight" style="margin:0;color:var(--orange-dark)"><li v-for="r in t.toConfirm" :key="r">{{ r }}</li></ul>
      </div>
    </div>
    <p class="sub small" style="margin:8px 0 0">老師不是平台的使用者，平台不會替你聯絡老師；請自己聯絡，並逐項確認。</p>
  </div>
</template>
<script setup>
// AI 助理的老師卡片：依優先順序排列（和「找老師」頁同一套順序），不顯示分數與分項
defineProps({ data: Object, selectable: Boolean, modelValue: Number })
defineEmits(['update:modelValue'])
</script>
