<template>
  <form @submit.prevent="openTeam">
    <div class="field"><label for="tname">隊名</label><input id="tname" v-model.trim="f.title" maxlength="40" required placeholder="例：太陽能小隊" /></div>

    <fieldset id="size-rule" class="field rule-box">
      <legend>每隊人數（以官方報名公告為準）</legend>
      <div v-if="!editSize" class="row">
        <strong>{{ teamSizeText(f.sizeMin, f.sizeMax) }}</strong>
        <a v-if="c.url" :href="c.url" target="_blank" rel="noopener" class="btn tiny white">看官方公告 <Ico name="out" :size="14" /></a>
        <button type="button" id="size-edit" class="btn tiny white" @click="editSize = true">和公告不一樣，我來改</button>
      </div>
      <div v-else>
        <p v-if="noData" class="hint" style="margin:0 0 8px">這場比賽還沒有每隊人數的資料。請打開官方公告，把上下限填進來；系統會通知管理員補資料。</p>
        <div class="row">
          <label for="tmin" class="small">至少</label><input id="tmin" v-model.number="f.sizeMin" type="number" min="1" max="50" style="width:84px" />
          <label for="tmax" class="small">最多</label><input id="tmax" v-model.number="f.sizeMax" type="number" min="1" max="50" style="width:84px" /><span class="small">人</span>
          <a v-if="c.url" :href="c.url" target="_blank" rel="noopener" class="btn tiny white">看官方公告 <Ico name="out" :size="14" /></a>
        </div>
      </div>
      <div class="row" style="margin-top:10px">
        <button type="button" id="size-confirm" class="btn sm" :class="{ secondary: confirmed }" :disabled="!sizeReady" :aria-pressed="confirmed" @click="confirmed = !confirmed">{{ confirmed ? '✓ 人數已確認' : '人數確認' }}</button>
        <span class="hint" style="margin:0">{{ !sizeReady ? sizeProblem : confirmed ? '已對照官方公告。' : '對照官方公告後按這顆，才能開隊。' }}</span>
      </div>
    </fieldset>

    <div class="field"><label for="tneed">還缺幾人</label>
      <div class="row"><input id="tneed" v-model.number="f.need" type="number" :min="minNeed" :max="maxNeed" required :disabled="!sizeReady" style="width:96px" />
        <span class="hint" style="margin:0">{{ sizeReady ? `含你自己，可以填 ${minNeed === maxNeed ? minNeed : minNeed + ' 到 ' + maxNeed}` : '先填好每隊人數' }}</span></div></div>
    <div class="field"><label for="thours">每週需要投入幾小時</label>
      <div class="row"><input id="thours" v-model.number="f.hoursPerWeek" type="number" min="1" max="40" required style="width:96px" />
        <span class="hint" style="margin:0">隊友每週要有這麼多時間才能加入。{{ mine }}</span></div>
      <p v-if="short" id="thours-short" class="hint" role="alert" style="color:var(--red)">{{ short }}</p></div>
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
    <button class="btn block" :disabled="busy || !confirmed" :title="confirmed ? '' : '先按「人數確認」'">開隊</button>
    <p class="hint" style="margin-top:10px">報名截止日（{{ md(c.applyDeadline) }}）會自動帶入。開隊後就會出現在「找隊友」，也會幫你開好隊伍群組。</p>
  </form>
</template>
<script setup>
// 開隊表單（FR-06）：隊名、每隊人數的確認、還缺幾人、每週時數、想找的技能、一句話介紹。比賽頁右邊和「＋ 我要開隊」的彈窗共用。
// 人數規定以官方報名公告為準（待改進事項 題 5、5-a）：比賽資料有就帶出來，隊長對照公告後按「人數確認」；
// 資料缺漏或和公告不一樣時，隊長自己填上下限，後端會通知管理員補資料。
import { ref, reactive, computed, watch, onMounted } from 'vue'
import { useRouter } from 'vue-router'
import { get, post } from '../api'
import { store, md, teamSizeText } from '../store'
import Ico from './Ico.vue'

const props = defineProps({ c: { type: Object, required: true } })
const emit = defineEmits(['opened'])
const router = useRouter()
const f = reactive({ title: '', need: 2, intro: '', hoursPerWeek: 4, sizeMin: null, sizeMax: null })
const picked = ref(new Set()), must = ref(new Set()), extras = ref([]), extra = ref(null), busy = ref(false)
const editSize = ref(false), confirmed = ref(false), me = ref(null)

const noData = computed(() => props.c.teamMin == null || props.c.teamMax == null)
const whole = (n) => Number.isInteger(n)
const sizeProblem = computed(() => !whole(f.sizeMin) || !whole(f.sizeMax) ? '上下限都要填。'
  : f.sizeMin < 1 || f.sizeMax < f.sizeMin || f.sizeMax > 50 ? '上限不能小於下限，最多 50 人。'
  : f.sizeMax <= 1 ? '這場是個人賽，不需要開隊。' : '')
const sizeReady = computed(() => !sizeProblem.value)
const minNeed = computed(() => sizeReady.value ? Math.max(1, f.sizeMin - 1) : 1)
const maxNeed = computed(() => sizeReady.value ? f.sizeMax - 1 : 1)
const mine = computed(() => {
  const h = me.value?.availability?.hoursPerWeek
  if (h == null) return ''
  const used = me.value.committedHours || 0
  return used ? `你每週可投入 ${h} 小時，其他隊伍已佔用 ${used} 小時。` : `你每週可投入 ${h} 小時。`
})
// 開隊也會佔用自己的每週時數（待改進事項 6-b）：不夠的話先講，不用等送出才知道
const short = computed(() => {
  const h = me.value?.availability?.hoursPerWeek
  if (h == null || !Number.isInteger(f.hoursPerWeek)) return ''
  const left = Math.max(0, h - (me.value.committedHours || 0))
  return f.hoursPerWeek > left ? `你每週還能投入 ${left} 小時，不夠開這支隊伍。可以到個人頁調高每週時數，或先退出其他隊伍。` : ''
})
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
const clampNeed = () => { if (sizeReady.value) f.need = Math.min(Math.max(f.need || minNeed.value, minNeed.value), maxNeed.value) }
async function openTeam() {
  if (!confirmed.value) return store.notify('先對照官方公告，按「人數確認」', 'error')
  if (!picked.value.size) return store.notify('至少選 1 項想找的技能', 'error')
  busy.value = true
  try {
    const team = await post('/cases', { competitionId: props.c.id, title: f.title, need: f.need, intro: f.intro, hoursPerWeek: f.hoursPerWeek,
      sizeConfirmed: true, ...(editSize.value ? { sizeMin: f.sizeMin, sizeMax: f.sizeMax } : {}),
      skills: [...picked.value].map(sid => ({ skillId: sid, required: must.value.has(sid), minLevel: 1 })) })
    store.notify('開隊成功，已經出現在「找隊友」', 'success'); emit('opened', team); router.push('/teams/' + team.id)
  } catch (e) { store.notify(e.reasons?.length ? `${e.message}：${e.reasons.join('；')}` : e.message, 'error') } finally { busy.value = false }
}
// 比賽資料帶出每隊人數；沒有資料就直接進入自己填的狀態
function loadRule() {
  f.sizeMin = props.c.teamMin ?? null; f.sizeMax = props.c.teamMax ?? null
  editSize.value = noData.value; confirmed.value = false
  clampNeed()
}
// 上下限一改，要重新確認；還缺幾人跟著收進範圍
watch(() => [f.sizeMin, f.sizeMax], () => { confirmed.value = false; clampNeed() })
// 換一場比賽時，人數規定和預設的技能清單跟著換
watch(() => props.c.id, () => { picked.value = new Set(); must.value = new Set(); extras.value = []; loadRule() })
onMounted(async () => {
  store.loadMeta(); loadRule()
  try { me.value = await get('/me') } catch { /* 沒有也不影響開隊 */ }
})
</script>
<style scoped>
.rule-box { border: 2px solid var(--line-strong); border-radius: 14px; padding: 12px 14px; margin-inline: 0; min-width: 0; }
.rule-box legend { font-weight: 700; padding: 0 6px; }
</style>
