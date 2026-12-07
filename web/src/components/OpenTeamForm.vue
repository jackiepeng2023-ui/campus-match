<template>
  <form @submit.prevent="openTeam">
    <div class="field"><label for="tname">隊名</label><input id="tname" v-model.trim="f.title" maxlength="40" required placeholder="例：太陽能小隊" /></div>
    <div class="field"><label for="tneed">還缺幾人</label>
      <div class="row"><input id="tneed" v-model.number="f.need" type="number" min="1" :max="maxNeed" required style="width:96px" /><span class="hint" style="margin:0">這場每隊 {{ teamSizeText(c.teamMin, c.teamMax) }}（含你自己）</span></div></div>
    <div class="field"><label>想找什麼樣的人（至少選 1 項）</label>
      <div class="tags">
        <label v-for="s in options" :key="s.id" class="pick" :class="{ on: picked.has(s.id) }"><input type="checkbox" :checked="picked.has(s.id)" @change="toggle(s.id)" />{{ s.name }}</label>
      </div>
      <select v-model.number="extra" style="margin-top:10px" aria-label="加其他技能" @change="addExtra"><option :value="null">＋ 其他技能…</option>
        <optgroup v-for="(list, cat) in groups" :key="cat" :label="cat"><option v-for="s in list" :key="s.id" :value="s.id" :disabled="options.some(o => o.id === s.id)">{{ s.name }}</option></optgroup></select>
    </div>
    <div v-if="picked.size" class="field"><label>哪些是一定要會的？（可不選）</label>
      <div class="tags"><label v-for="id in [...picked]" :key="id" class="pick" :class="{ on: must.has(id) }"><input type="checkbox" :checked="must.has(id)" @change="toggleMust(id)" />{{ nameOf(id) }}</label></div>
      <div class="hint">勾了「一定要會」的技能，不會的同學就不能申請；沒勾的只影響推薦順序。</div></div>
    <div class="field"><label for="tintro">一句話介紹（選填）</label><textarea id="tintro" v-model.trim="f.intro" maxlength="200" placeholder="例：想認真打進決賽，每週固定討論一次。"></textarea></div>
    <button class="btn block" :disabled="busy">開隊</button>
    <p class="hint" style="margin-top:10px">報名截止日（{{ md(c.applyDeadline) }}）和人數上限會自動帶入。開隊後就會出現在「找隊友」，也會幫你開好隊伍群組。</p>
  </form>
</template>
<script setup>
// 開隊表單（FR-06）：隊名、還缺幾人、想找的技能、一句話介紹。比賽頁右邊和「＋ 我要開隊」的彈窗共用。
import { ref, reactive, computed, watch, onMounted } from 'vue'
import { useRouter } from 'vue-router'
import { post } from '../api'
import { store, md, teamSizeText } from '../store'

const props = defineProps({ c: { type: Object, required: true } })
const emit = defineEmits(['opened'])
const router = useRouter()
const f = reactive({ title: '', need: 2, intro: '' }), picked = ref(new Set()), must = ref(new Set()), extras = ref([]), extra = ref(null), busy = ref(false)

const maxNeed = computed(() => props.c.teamMax ? props.c.teamMax - 1 : 20)
const options = computed(() => [...(props.c.skills || []).map(s => ({ id: s.skillId, name: s.name })), ...extras.value])
const groups = computed(() => { const g = {}; for (const s of store.meta?.skills || []) (g[s.category] ||= []).push(s); return g })
const nameOf = (sid) => options.value.find(o => o.id === sid)?.name || sid

function toggle(sid) {
  const s = new Set(picked.value)
  if (s.has(sid)) { s.delete(sid); const m = new Set(must.value); m.delete(sid); must.value = m }
  else if (s.size >= 6) return store.notify('想找的技能最多選 6 項', 'error')
  else s.add(sid)
  picked.value = s
}
function toggleMust(sid) { const m = new Set(must.value); m.has(sid) ? m.delete(sid) : m.add(sid); must.value = m }
function addExtra() {
  const s = (store.meta?.skills || []).find(x => x.id === extra.value)
  if (s && !options.value.some(o => o.id === s.id)) { extras.value = [...extras.value, { id: s.id, name: s.name }]; toggle(s.id) }
  extra.value = null
}
async function openTeam() {
  if (!picked.value.size) return store.notify('至少選 1 項想找的技能', 'error')
  busy.value = true
  try {
    const team = await post('/cases', { competitionId: props.c.id, title: f.title, need: f.need, intro: f.intro,
      skills: [...picked.value].map(sid => ({ skillId: sid, required: must.value.has(sid), minLevel: 1 })) })
    store.notify('開隊成功，已經出現在「找隊友」', 'success'); emit('opened', team); router.push('/teams/' + team.id)
  } catch (e) { store.notify(e.reasons?.length ? `${e.message}：${e.reasons.join('；')}` : e.message, 'error') } finally { busy.value = false }
}
// 換一場比賽時，人數上限和預設的技能清單跟著換
watch(() => props.c.id, () => { picked.value = new Set(); must.value = new Set(); extras.value = []; if (f.need > maxNeed.value) f.need = maxNeed.value })
onMounted(() => { store.loadMeta(); if (f.need > maxNeed.value) f.need = maxNeed.value })
</script>
