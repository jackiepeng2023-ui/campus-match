<template>
  <div>
    <div class="head art">
      <div><h1>找比賽</h1><p class="lead">先選一場比賽，再開隊或找隊。報名在主辦單位的網站完成，日期與資格以官方公告為準。</p></div>
      <Squirrel pose="cheer" :size="108" />
    </div>

    <div class="filterbar">
      <label><span class="sr">搜尋比賽名稱、主辦單位或技能</span><input v-model="q" type="search" placeholder="搜尋比賽名稱、主辦單位、技能…" /></label>
      <select v-model="status" aria-label="報名狀態" style="width:auto"><option value="open">報名中</option><option value="closed">已截止</option><option value="all">全部</option></select>
    </div>
    <div class="fpills" style="margin-bottom:22px">
      <button type="button" class="fpill" :class="{ on: !category }" :aria-pressed="!category" @click="category = ''">全部</button>
      <button v-for="c in categories" :key="c" type="button" class="fpill" :class="{ on: category === c }" :aria-pressed="category === c" @click="category = category === c ? '' : c">{{ c }}</button>
    </div>
    <div class="listbar">
      <div class="sub small" role="status">{{ summary }}</div>
      <div class="row" style="gap:10px">
        <button v-if="student" id="submit-open" type="button" class="btn sm white" @click="submitting = true">找不到比賽？投稿一場</button>
        <ViewToggle v-model="view" page="competitions" />
      </div>
    </div>

    <div v-if="!loaded" class="empty">載入中…</div>
    <div v-else-if="!shown.length" class="card soft empty"><Squirrel pose="stand" :size="132" /><b>沒有符合條件的比賽</b>換個關鍵字，或把分類改回「全部」。
      <div style="margin-top:14px"><button class="btn sm white" @click="reset">看全部報名中的比賽</button></div></div>

    <div v-else-if="view === 'card'" class="tiles3">
      <article v-for="c in paged" :key="c.id" class="card tcard click">
        <div class="top-line">
          <span class="tag yellow">{{ c.category }}</span>
          <span class="row" style="gap:8px">
            <span class="tag" :class="c.status === 'CLOSED' ? 'grey' : c.applyDeadline ? 'green' : ''">{{ stateText(c) }}</span>
            <button v-if="student" type="button" class="wantbtn over" :class="{ on: c.wanted }" :aria-pressed="!!c.wanted" :disabled="wanting === c.id" @click="toggleWant(c)"><span>{{ c.wanted ? '★ 想參加' : '☆ 想參加' }}</span></button>
          </span>
        </div>
        <h3><router-link :to="'/competitions/' + c.id" class="stretch">{{ c.shortName || c.name }}</router-link></h3>
        <div class="meta">
          <template v-if="c.applyDeadline">報名截止 {{ md(c.applyDeadline) }} · <span :class="{ urgent: c.daysLeft >= 0 && c.daysLeft <= 7 }">{{ leftText(c.daysLeft) }}</span></template><template v-else>報名日期未公告</template>
          <br />每隊 {{ teamSizeText(c.teamMin, c.teamMax) }}
        </div>
        <div class="tags">
          <span v-if="c.advisorRequired" class="tag blue">需指導老師</span>
          <span v-for="s in c.skills.slice(0, 3)" :key="s.skillId" class="tag">{{ s.name }}</span>
        </div>
        <div class="foot">
          <span v-if="mine[c.id]" class="tag peach">我的隊伍：{{ mine[c.id].title }}</span>
          <b v-else-if="counts[c.id]">{{ counts[c.id] }} 隊正在找人</b>
          <span v-else class="why">{{ c.status === 'CLOSED' ? '報名已截止' : '還沒有隊伍' }}</span>
          <span class="row" style="gap:8px">
            <router-link :to="'/competitions/' + c.id" class="btn sm white">看這場比賽</router-link>
            <router-link v-if="mine[c.id]" :to="'/teams/' + mine[c.id].id" class="btn sm">到我的隊伍</router-link>
            <button v-else-if="canOpen(c)" type="button" class="btn sm" @click="opening = c.id">我要開隊</button>
          </span>
        </div>
      </article>
    </div>

    <div v-else class="listpanel">
      <table class="ltable">
        <thead><tr><th>比賽</th><th>領域</th><th>報名截止</th><th>每隊人數</th><th>指導老師</th><th>需要的技能</th><th>找人的隊伍</th><th><span class="sr">操作</span></th></tr></thead>
        <tbody>
          <tr v-for="c in paged" :key="c.id">
            <td><router-link :to="'/competitions/' + c.id" class="name">{{ c.shortName || c.name }}</router-link><div class="sub small">{{ c.organizer }}</div></td>
            <td data-label="領域"><span class="tag yellow">{{ c.category }}</span></td>
            <td data-label="報名截止" class="nowrap"><template v-if="c.applyDeadline">{{ md(c.applyDeadline) }}<span class="sub small" :class="{ urgent: c.daysLeft >= 0 && c.daysLeft <= 7 }">　{{ leftText(c.daysLeft) }}</span></template><span v-else class="sub">未公告</span></td>
            <td data-label="每隊人數" class="nowrap">{{ teamSizeText(c.teamMin, c.teamMax) }}</td>
            <td data-label="指導老師"><span v-if="c.advisorRequired === true" class="tag blue">需要</span><span v-else class="sub">{{ c.advisorRequired === false ? '不用' : '未註明' }}</span></td>
            <td data-label="需要的技能"><span v-for="s in c.skills.slice(0, 3)" :key="s.skillId" class="tag">{{ s.name }}</span></td>
            <td data-label="找人的隊伍" class="nowrap"><span v-if="mine[c.id]" class="tag peach">我的隊伍</span><template v-else-if="counts[c.id]">{{ counts[c.id] }} 隊</template><span v-else class="sub">還沒有</span></td>
            <td class="acts">
              <button v-if="student" type="button" class="wantbtn" :class="{ on: c.wanted }" :aria-pressed="!!c.wanted" :disabled="wanting === c.id" @click="toggleWant(c)"><span>{{ c.wanted ? '★ 想參加' : '☆ 想參加' }}</span></button>
              <router-link :to="'/competitions/' + c.id" class="btn sm white">看這場比賽</router-link>
              <router-link v-if="mine[c.id]" :to="'/teams/' + mine[c.id].id" class="btn sm">到我的隊伍</router-link>
              <button v-else-if="canOpen(c)" type="button" class="btn sm" @click="opening = c.id">我要開隊</button>
            </td>
          </tr>
        </tbody>
      </table>
    </div>
    <Pager v-model="page" :total="shown.length" :size="size" />

    <OpenTeamModal v-if="opening" :competition-id="opening" @close="opening = null" />
    <SubmitCompetition v-if="submitting" :categories="allCategories" @close="submitting = false" />
  </div>
</template>
<script setup>
import { ref, computed, watch, onMounted } from 'vue'
import { useRoute } from 'vue-router'
import { get, put, del } from '../api'
import { store, md, leftText, teamSizeText } from '../store'
import Squirrel from '../components/Squirrel.vue'
import ViewToggle, { savedView, pageSize } from '../components/ViewToggle.vue'
import Pager from '../components/Pager.vue'
import OpenTeamModal from '../components/OpenTeamModal.vue'
import SubmitCompetition from '../components/SubmitCompetition.vue'

const student = store.user.role !== 'ADMIN'
const all = ref([]), loaded = ref(false), q = ref(''), category = ref(''), status = ref('open'), counts = ref({}), mine = ref({})
const view = ref(savedView('competitions', 'card')), page = ref(1), opening = ref(null)
// 想參加的比賽：在這裡按，個人頁的成長方向就會先列這幾場。投稿：清單裡沒有的比賽，管理員核准後才上架
const route = useRoute(), wanting = ref(null), submitting = ref(student && route.query.submit === '1')
const allCategories = computed(() => [...new Set(all.value.map(c => c.category))])
async function toggleWant(c) {
  wanting.value = c.id
  try {
    const r = await (c.wanted ? del('/me/wanted-competitions/' + c.id) : put('/me/wanted-competitions/' + c.id))
    c.wanted = r.wanted
    store.notify(r.wanted ? `已加入想參加的比賽（${r.count}／${r.limit}），個人頁的成長方向會先列這幾場` : '已從想參加的比賽移除', 'success')
  } catch (e) { store.notify(e.message, 'error') } finally { wanting.value = null }
}
const size = computed(() => pageSize(view.value))

const inStatus = (c) => status.value === 'all' || (status.value === 'closed' ? c.status === 'CLOSED' : c.status !== 'CLOSED')
const categories = computed(() => [...new Set(all.value.filter(inStatus).map(c => c.category))])
// 還能報名的排前面，快截止的在最上面；已截止的排後面，最近截止的在前
const shown = computed(() => {
  const kw = q.value.trim().toLowerCase()
  return all.value.filter(c => inStatus(c) && (!category.value || c.category === category.value)
    && (!kw || (c.name + (c.shortName || '') + c.organizer + c.skills.map(s => s.name).join(' ')).toLowerCase().includes(kw)))
    .sort((a, b) => (a.status === 'CLOSED') - (b.status === 'CLOSED') || (a.status === 'CLOSED' ? (b.daysLeft ?? -9999) - (a.daysLeft ?? -9999) : (a.daysLeft ?? 9999) - (b.daysLeft ?? 9999)))
})
const paged = computed(() => shown.value.slice((page.value - 1) * size.value, page.value * size.value))
const summary = computed(() => !loaded.value ? '' : [
  { open: `${shown.value.length} 場還能報名的比賽`, closed: `${shown.value.length} 場已截止的比賽`, all: `${shown.value.length} 場比賽` }[status.value],
  status.value === 'closed' ? '最近截止的排前面' : '依報名截止日排序',
  view.value === 'card' ? '點卡片看規則、官方報名連結、正在找人的隊伍' : '點比賽名稱看規則、官方報名連結、正在找人的隊伍'].join(' · '))
const stateText = (c) => c.status === 'CLOSED' ? '已截止' : c.applyDeadline ? '報名中' : '日期未公告'
const canOpen = (c) => student && c.status === 'OPEN' && !!c.applyDeadline && c.teamMax !== 1
function reset() { q.value = ''; category.value = ''; status.value = 'open' }

watch([q, category, status, view], () => { page.value = 1 })
watch(categories, (list) => { if (category.value && !list.includes(category.value)) category.value = '' })
watch(page, () => window.scrollTo({ top: 0 }))
onMounted(async () => {
  try {
    const [list, wall, my] = await Promise.all([get('/competitions'), get('/cases/wall'), student ? get('/cases/wall?mine=true') : []])
    all.value = list
    const n = {}; for (const t of wall) n[t.competition.id] = (n[t.competition.id] || 0) + 1
    counts.value = n
    mine.value = Object.fromEntries(my.map(t => [t.competition.id, { id: t.id, title: t.title }]))
  } catch (e) { store.notify(e.message, 'error') }
  loaded.value = true
})
</script>
