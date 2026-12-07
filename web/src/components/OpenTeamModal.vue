<template>
  <Modal title="我要開隊" @close="$emit('close')">
    <div class="field">
      <label for="tcomp">先選一場比賽</label>
      <select id="tcomp" v-model.number="compId" :disabled="!loaded">
        <option :value="null">{{ loaded ? (options.length ? '選一場還能報名的比賽…' : '目前沒有可以開隊的比賽') : '載入中…' }}</option>
        <option v-for="o in options" :key="o.id" :value="o.id" :disabled="!!o.mine">{{ o.name }}（{{ md(o.applyDeadline) }} 截止{{ o.mine ? '，你已經在「' + o.mine + '」' : '' }}）</option>
      </select>
      <div class="hint">只列報名還沒截止、可以組隊的比賽。同一場比賽只能參加一隊。<router-link to="/competitions" @click="$emit('close')">看全部比賽</router-link></div>
    </div>
    <div v-if="loading" class="empty">載入中…</div>
    <template v-else-if="comp">
      <div class="tags" style="margin-bottom:14px">
        <span class="tag yellow">{{ comp.category }}</span><span class="tag line">每隊 {{ teamSizeText(comp.teamMin, comp.teamMax) }}</span>
        <span v-if="comp.advisorRequired" class="tag blue">需指導老師</span><span class="tag">{{ leftText(comp.daysLeft) }}</span>
      </div>
      <OpenTeamForm :c="comp" @opened="$emit('close')" />
    </template>
  </Modal>
</template>
<script setup>
// 「＋ 我要開隊」的彈窗：先選比賽，再填開隊的四個欄位。從找比賽的卡片進來時已經帶好比賽。
import { ref, watch, onMounted } from 'vue'
import { get } from '../api'
import { store, md, leftText, teamSizeText } from '../store'
import Modal from './Modal.vue'
import OpenTeamForm from './OpenTeamForm.vue'

const props = defineProps({ competitionId: { type: Number, default: null } })
defineEmits(['close'])
const options = ref([]), loaded = ref(false), compId = ref(props.competitionId), comp = ref(null), loading = ref(false)

async function pick(id) {
  comp.value = null
  if (!id) return
  loading.value = true
  try { const c = await get('/competitions/' + id); if (compId.value === id) comp.value = c } catch (e) { store.notify(e.message, 'error') } finally { loading.value = false }
}
watch(compId, pick)
onMounted(async () => {
  try {
    const [list, mine] = await Promise.all([get('/competitions?status=open'), get('/cases/wall?mine=true')])
    const my = Object.fromEntries(mine.map(t => [t.competition.id, t.title]))
    options.value = list.filter(c => c.status === 'OPEN' && c.applyDeadline && c.teamMax !== 1)
      .sort((a, b) => (a.daysLeft ?? 9999) - (b.daysLeft ?? 9999)).map(c => ({ id: c.id, name: c.shortName || c.name, applyDeadline: c.applyDeadline, mine: my[c.id] || '' }))
  } catch (e) { store.notify(e.message, 'error') }
  loaded.value = true
  if (compId.value) pick(compId.value)
})
</script>
