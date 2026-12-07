<template>
  <div>
    <div class="head art">
      <div><h1>找老師</h1><p class="lead">列出全部老師，依優先順序排好。資料取自各系所的公開網頁；要聯絡老師，請從系所網頁。</p></div>
      <Squirrel pose="wink" :size="100" />
    </div>

    <div class="filterbar">
      <label class="fixed"><span class="sr">排序依據</span>
        <select v-model="basis" style="min-width:min(330px, 100%)">
          <optgroup v-if="myComps.length" label="我的隊伍的比賽">
            <option v-for="c in myComps" :key="c.id" :value="'c' + c.id">排序依據：我的隊伍的比賽（{{ c.name }}）</option>
          </optgroup>
          <optgroup label="還能報名的比賽">
            <option v-for="c in otherComps" :key="c.id" :value="'c' + c.id">排序依據：{{ c.name }}</option>
          </optgroup>
          <optgroup label="不看比賽"><option value="dept">排序依據：我的系所優先</option></optgroup>
        </select></label>
      <label><span class="sr">搜尋姓名、系所或專長</span><input v-model="q" type="search" placeholder="搜尋姓名、系所、專長…" /></label>
      <select v-model="dept" aria-label="系所" style="width:auto;max-width:100%">
        <option :value="null">全部系所（{{ departments.length }}）</option>
        <option v-for="d in departments" :key="d.id" :value="d.id">{{ d.name }}（{{ d.count }}）</option>
      </select>
    </div>

    <template v-if="data">
      <div v-if="data.needs.length" class="tags" style="margin-bottom:14px">
        <span class="sub small">這場比賽需要</span>
        <span v-for="n in data.needs" :key="n.skillId" class="tag" :class="{ peach: n.core }">{{ n.name }}<span v-if="n.core" class="tag-req">核心</span></span>
      </div>
      <div class="hintbar">{{ explain }}</div>

      <div class="listbar">
        <div class="row" style="gap:6px 14px"><h2 style="margin:0">{{ heading }}</h2><span class="sub small" role="status">{{ range }}</span></div>
        <ViewToggle v-model="view" page="teachers" />
      </div>

      <div v-if="!data.items.length" class="card soft empty"><Squirrel pose="stand" :size="120" /><b>沒有符合條件的老師</b>換個關鍵字，或把系所改回「全部系所」。
        <div style="margin-top:14px"><button class="btn sm white" @click="q = ''; dept = null">清除篩選</button></div></div>

      <div v-else-if="view === 'card'" class="tiles3">
        <template v-for="(t, i) in data.items" :key="t.teacherId">
          <h3 v-if="i > 0 && t.section !== data.items[i - 1].section" class="cv-wide" style="grid-column:1/-1;margin:10px 0 0">{{ sectionTitle(t.section) }}</h3>
          <article class="card tcard" style="min-height:0">
            <div class="top-line"><span class="tag yellow">{{ t.department }}</span><span>{{ t.title }}</span></div>
            <h3>{{ t.name }}</h3>
            <div class="meta">專長：{{ t.expertise || '系所網頁沒有列出' }}</div>
            <div v-if="t.matched.length" class="tags"><span class="sub small">相符</span><span v-for="m in t.matched" :key="m.skillId" class="tag blue">{{ m.name }}</span></div>
            <div class="meta">{{ relationText[t.relation] }}{{ t.coachingHit ? ' · ' + t.coachingHit : '' }}</div>
            <div class="foot"><span class="why">平台不提供聯絡方式</span>
              <a v-if="t.profileUrl" :href="t.profileUrl" target="_blank" rel="noopener" class="btn sm">系所網頁 <Ico name="out" :size="14" /></a></div>
          </article>
        </template>
      </div>

      <div v-else class="listpanel">
        <table class="ltable">
          <thead><tr><th>老師</th><th>系所</th><th>專長</th><th>相符的技能</th><th>其他依據</th><th><span class="sr">系所網頁</span></th></tr></thead>
          <tbody>
            <template v-for="(t, i) in data.items" :key="t.teacherId">
              <tr v-if="t.section !== 'ALL' && (i === 0 || t.section !== data.items[i - 1].section)" class="sec"><td colspan="6">{{ sectionTitle(t.section) }}</td></tr>
              <tr>
                <td><b>{{ t.name }}</b><div class="sub small">{{ t.title }}</div></td>
                <td data-label="系所">{{ t.department }}</td>
                <td data-label="專長" class="sub">{{ t.expertise || '系所網頁沒有列出' }}</td>
                <td data-label="相符的技能"><span v-for="m in t.matched" :key="m.skillId" class="tag blue">{{ m.name }}</span><span v-if="!t.matched.length && data.needs.length" class="sub">沒有</span></td>
                <td data-label="其他依據">{{ relationText[t.relation] }}<div v-if="t.coachingHit" class="sub small">{{ t.coachingHit }}</div></td>
                <td class="acts"><a v-if="t.profileUrl" :href="t.profileUrl" target="_blank" rel="noopener" class="btn sm">系所網頁 <Ico name="out" :size="14" /></a></td>
              </tr>
            </template>
          </tbody>
        </table>
      </div>
      <Pager v-model="page" :total="data.filtered" :size="size" />

      <p class="sub small" style="margin-top:22px">藍色標籤是系統依系所網頁的專長文字整理出的技能，沒有逐筆審核，以系所網頁為準。{{ data.crawledAt ? `資料擷取日 ${data.crawledAt}。` : '' }}平台沒有老師的聯絡方式，也不會替你聯絡老師。老師若不希望被列出，可以請平台管理員下架。</p>
    </template>
    <div v-else class="empty">載入中…</div>
  </div>
</template>
<script setup>
// 找老師：全部老師依優先順序完整排列（伺服器排好、分頁回傳）。不顯示名次與分數；順序就是結果。
import { ref, computed, watch, nextTick, onMounted } from 'vue'
import { useRoute, useRouter } from 'vue-router'
import { get } from '../api'
import { store, relationText } from '../store'
import Ico from '../components/Ico.vue'
import Squirrel from '../components/Squirrel.vue'
import ViewToggle, { savedView, pageSize } from '../components/ViewToggle.vue'
import Pager from '../components/Pager.vue'

const route = useRoute(), router = useRouter()
const data = ref(null), basis = ref('dept'), q = ref(''), dept = ref(null), page = ref(1), view = ref(savedView('teachers', 'list'))
const myComps = ref([]), otherComps = ref([]), departments = ref([]), ready = ref(false)
const size = computed(() => pageSize(view.value))
const compId = computed(() => basis.value.startsWith('c') ? +basis.value.slice(1) : null)

const sectionTitle = (s) => s === 'MATCHED' ? `專長相符（${data.value.matchedFiltered} 位）` : `其他老師（${data.value.filtered - data.value.matchedFiltered} 位）`
const heading = computed(() => {
  const d = data.value
  if (!d || !d.items.length) return '老師'
  if (d.basis.type !== 'COMPETITION') return `全部老師（${d.filtered} 位）`
  return view.value === 'card' ? sectionTitle(d.items[0].section) : `全部老師（${d.filtered} 位）`
})
const range = computed(() => { const d = data.value; return d && d.filtered ? `第 ${d.from}–${d.to} 位 · 每頁 ${d.size} 位` : '' })
const explain = computed(() => {
  const d = data.value
  if (d.basis.type === 'COMPETITION')
    return `共 ${d.total} 位老師，全部依優先順序排列：先排專長相符的 ${d.matchedTotal} 位，再排其他 ${d.total - d.matchedTotal} 位。順序代表和「${d.basis.competitionName}」需要的技能相符的程度，不是對老師的評價。`
  return `共 ${d.total} 位老師，全部依優先順序排列：先排和你同系（${d.basis.department}）的老師，再排同學院、其他學院；同一層裡有競賽指導經歷的排前面。選一場比賽，就會改依那場比賽需要的技能排。`
})

let seq = 0, timer = null
async function load() {
  const n = ++seq, p = new URLSearchParams({ page: page.value, size: size.value })
  if (compId.value) p.set('competitionId', compId.value)
  if (q.value.trim()) p.set('q', q.value.trim())
  if (dept.value) p.set('departmentId', dept.value)
  try {
    const r = await get('/teachers/ranking?' + p)
    if (n !== seq) return                                              // 只留最後一次查詢的結果
    data.value = r; departments.value = r.departments
    if (r.page !== page.value) page.value = r.page
  } catch (e) { if (n === seq) store.notify(e.message, 'error') }
}
watch([basis, dept, view], () => { if (!ready.value) return; if (page.value !== 1) page.value = 1; else load() })
watch(q, () => { clearTimeout(timer); timer = setTimeout(() => { if (page.value !== 1) page.value = 1; else load() }, 300) })      // 打字停 0.3 秒才查
watch(page, () => { if (!ready.value) return; load(); window.scrollTo({ top: 0 }) })
watch(basis, (b) => { if (ready.value) router.replace({ path: '/teachers', query: b === 'dept' ? {} : { competition: b.slice(1) } }) })

onMounted(async () => {
  try {
    const [open, mine] = await Promise.all([get('/competitions?status=open'), store.user.role === 'ADMIN' ? [] : get('/cases/wall?mine=true')])
    const mineIds = new Set(mine.map(t => t.competition.id))
    myComps.value = mine.map(t => ({ id: t.competition.id, name: t.competition.name }))
    otherComps.value = open.filter(c => !mineIds.has(c.id)).sort((a, b) => (a.daysLeft ?? 9999) - (b.daysLeft ?? 9999)).map(c => ({ id: c.id, name: c.shortName || c.name }))
    // 預設的排序依據：網址指定的比賽 → 我的隊伍的比賽 → 我的系所
    const want = +route.query.competition || null
    if (want && [...myComps.value, ...otherComps.value].some(c => c.id === want)) basis.value = 'c' + want
    else if (want) { otherComps.value = [{ id: want, name: '指定的比賽' }, ...otherComps.value]; basis.value = 'c' + want }
    else if (myComps.value.length) basis.value = 'c' + myComps.value[0].id
  } catch (e) { store.notify(e.message, 'error') }
  await nextTick(); ready.value = true                               // 上面設定預設值觸發的監看先跑完，才開始回應使用者的操作
  await load()
  const named = data.value?.basis
  if (named?.competitionId) { const o = otherComps.value.find(c => c.id === named.competitionId); if (o && o.name === '指定的比賽') o.name = named.competitionName }
})
</script>
