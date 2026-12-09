<template>
  <div>
    <div class="banner">
      <img :src="banner" :srcset="`${bannerSmall} 1024w, ${banner} 2048w`" sizes="(max-width: 1250px) 100vw, 1206px" width="2048" height="682"
           alt="Fomo鬆 橫幅：找到跨系夥伴，讓你的創意有人一起完成" fetchpriority="high" />
    </div>
    <div class="head">
      <div>
        <div class="title-row"><h1>找隊友</h1><button v-if="!admin" type="button" class="btn" @click="opening = true">＋ 我要開隊</button></div>
        <p class="lead">看哪些隊伍在找人，或找可以邀請的同學。</p>
      </div>
    </div>

    <div class="subtabs" role="tablist" aria-label="找隊友">
      <router-link to="/teams" role="tab" :class="{ on: tab === 'teams' }" :aria-selected="tab === 'teams'">找隊伍</router-link>
      <router-link to="/teams?tab=people" role="tab" :class="{ on: tab === 'people' }" :aria-selected="tab === 'people'">找同學</router-link>
    </div>

    <PeopleTab v-if="tab === 'people'" @open-team="opening = true" />
    <template v-else>
      <form class="filterbar" @submit.prevent="load">
        <label><span class="sr">搜尋比賽、隊名或技能</span><input v-model="q" type="search" placeholder="搜尋比賽、隊名、技能…" /></label>
        <button class="btn">搜尋</button>
      </form>
      <div class="fpills" style="margin-bottom:22px">
        <button type="button" class="fpill" :class="{ on: !fit && !category && !mine }" :aria-pressed="!fit && !category && !mine" @click="reset">全部</button>
        <button v-if="!admin" type="button" class="fpill" :class="{ on: fit }" :aria-pressed="fit" @click="fit = !fit; mine = false; load()">適合我</button>
        <button v-if="!admin" type="button" class="fpill" :class="{ on: mine }" :aria-pressed="mine" @click="mine = !mine; fit = false; load()">我的隊伍</button>
        <button v-for="c in categories" :key="c" type="button" class="fpill" :class="{ on: category === c }" :aria-pressed="category === c" @click="category = category === c ? '' : c">{{ c }}</button>
      </div>
      <div class="listbar">
        <div class="sub small" role="status">{{ summary }}</div>
        <ViewToggle v-model="view" page="teams" />
      </div>

      <div v-if="!loaded" class="empty">載入中…</div>
      <div v-else-if="!shown.length" class="card soft empty">
        <Squirrel pose="stand" :size="132" />
        <b>{{ mine ? '你還沒有加入任何隊伍' : filtered ? '沒有符合條件的隊伍' : '目前沒有隊伍在找人' }}</b>
        {{ mine ? '按「＋ 我要開隊」選一場比賽開隊，或在這裡找一隊申請。' : filtered ? '換個關鍵字，或清除篩選看看全部。' : '當第一個開隊的人：開隊只要填隊名和想找的技能。' }}
        <div class="row" style="justify-content:center;margin-top:14px">
          <button v-if="filtered || mine" class="btn sm white" @click="reset">看全部隊伍</button>
          <button v-if="!admin" type="button" class="btn sm" @click="opening = true">我要開隊</button>
        </div>
      </div>

      <div v-else-if="view === 'card'" class="tiles4">
        <article v-for="t in paged" :key="t.id" class="card tcard click" @click="openCard(t, $event)">
          <div class="top-line">
            <span class="tag yellow">{{ t.competition.category }}</span>
            <span>{{ md(t.competition.applyDeadline) }} 截止 · <span :class="{ urgent: t.competition.daysLeft <= 7 }">{{ leftText(t.competition.daysLeft) }}</span></span>
          </div>
          <h3>{{ t.competition.name }}</h3>
          <div class="meta">{{ t.title }} · 隊長 {{ t.owner.name }}（{{ t.owner.department }}）· 目前 {{ t.members }}／{{ t.teamSize }} 人<template v-if="t.hoursPerWeek"> · 每週 {{ t.hoursPerWeek }} 小時</template></div>
          <p v-if="t.intro" class="intro">{{ t.intro }}</p>
          <div class="tags">
            <span v-for="s in skillsOf(t)" :key="s.skillId" class="tag" :class="{ peach: s.required }" :title="s.required ? '一定要會' : '會的話加分'">{{ s.name }}<span v-if="s.required" class="tag-req">必</span></span>
            <span v-if="t.competition.advisorRequired" class="tag blue">需指導老師</span>
          </div>
          <div v-if="noteOf(t).length" class="tags"><span v-for="g in noteOf(t)" :key="g.text" :class="g.cls">{{ g.text }}</span></div>
          <div class="foot">
            <b v-if="t.status === 'OPEN'">缺 {{ t.need }} 人</b><span v-else class="tag" :class="statusTag(t.status)">{{ labels.status[t.status] }}</span>
            <router-link v-if="t.my.pending" :to="'/messages?e=' + t.my.pending.id" class="btn sm">去聊聊</router-link>
            <button v-else type="button" class="btn sm" @click.stop="openCard(t)">{{ t.my.isMember ? '進隊伍頁' : '看看這隊' }}</button>
          </div>
        </article>
      </div>

      <div v-else class="listpanel">
        <table class="ltable">
          <thead><tr><th>比賽</th><th>隊伍</th><th>缺的技能</th><th>人數</th><th>報名截止</th><th><span class="sr">操作</span></th></tr></thead>
          <tbody>
            <tr v-for="t in paged" :key="t.id" class="rowlink" @click="openCard(t, $event)">
              <td><span class="name">{{ t.competition.name }}</span><div><span class="tag yellow">{{ t.competition.category }}</span></div></td>
              <td data-label="隊伍"><b>{{ t.title }}</b><span class="sub small">　隊長 {{ t.owner.name }}</span>
                <div v-if="noteOf(t).length" class="tags" style="margin-top:4px"><span v-for="g in noteOf(t)" :key="g.text" :class="g.cls">{{ g.text }}</span></div></td>
              <td data-label="缺的技能"><span v-for="s in skillsOf(t)" :key="s.skillId" class="tag" :class="{ peach: s.required }">{{ s.name }}<span v-if="s.required" class="tag-req">必</span></span>
                <span v-if="t.competition.advisorRequired" class="tag blue">需指導老師</span></td>
              <td data-label="人數" class="nowrap">目前 {{ t.members }}／{{ t.teamSize }} 人<template v-if="t.status === 'OPEN'">　<b>缺 {{ t.need }} 人</b><span v-if="t.hoursPerWeek" class="sub small">　每週 {{ t.hoursPerWeek }} 小時</span></template></td>
              <td data-label="報名截止" class="nowrap">{{ md(t.competition.applyDeadline) }}<span class="sub small" :class="{ urgent: t.competition.daysLeft <= 7 }">　{{ leftText(t.competition.daysLeft) }}</span></td>
              <td class="acts">
                <router-link v-if="t.my.pending" :to="'/messages?e=' + t.my.pending.id" class="btn sm">去聊聊</router-link>
                <button v-else type="button" class="btn sm" @click.stop="openCard(t)">{{ t.my.isMember ? '進隊伍頁' : '看看這隊' }}</button>
              </td>
            </tr>
          </tbody>
        </table>
      </div>
      <Pager v-model="page" :total="shown.length" :size="size" />
    </template>

    <TeamPeek v-if="peek" :t="peek" @close="peek = null" @changed="load" />
    <OpenTeamModal v-if="opening" @close="opening = false" />
  </div>
</template>
<script setup>
import { ref, computed, watch, onMounted, onUnmounted } from 'vue'
import { useRoute, useRouter } from 'vue-router'
import { get } from '../api'
import { store, labels, md, leftText, statusTag } from '../store'
import { onEvent } from '../realtime'
import Squirrel from '../components/Squirrel.vue'
import ViewToggle, { savedView, pageSize } from '../components/ViewToggle.vue'
import Pager from '../components/Pager.vue'
import TeamPeek from '../components/TeamPeek.vue'
import OpenTeamModal from '../components/OpenTeamModal.vue'
import PeopleTab from '../components/PeopleTab.vue'
import banner from '../assets/brand/banner-teammates.webp'
import bannerSmall from '../assets/brand/banner-teammates-1024.webp'

const route = useRoute(), router = useRouter()
const admin = store.user.role === 'ADMIN'
const tab = computed(() => route.query.tab === 'people' && !admin ? 'people' : 'teams')
const teams = ref([]), loaded = ref(false), q = ref(''), fit = ref(false), mine = ref(false), category = ref('')
const view = ref(savedView('teams', 'card')), page = ref(1), peek = ref(null), opening = ref(false)
const size = computed(() => pageSize(view.value))
const categories = computed(() => [...new Set(teams.value.map(t => t.competition.category))])
const filtered = computed(() => !!(q.value.trim() || fit.value || category.value))
// 「適合我」由後端依排序結果排好；其餘依報名截止日，快截止的排前面
const shown = computed(() => {
  const list = teams.value.filter(t => !category.value || t.competition.category === category.value)
  return fit.value ? list : [...list].sort((a, b) => (a.competition.daysLeft ?? 9999) - (b.competition.daysLeft ?? 9999) || b.id - a.id)
})
const paged = computed(() => shown.value.slice((page.value - 1) * size.value, page.value * size.value))
const summary = computed(() => !loaded.value ? '' : mine.value ? `我參加的隊伍 ${shown.value.length} 支` : fit.value ? `${shown.value.length} 隊適合你，最適合的排前面` : `${shown.value.length} 隊正在找人 · 依報名截止日排序 · 標「必」的技能一定要會`)
const skillsOf = (t) => t.roles.flatMap(r => r.skills).slice(0, 4)
/** 卡片上和我有關的一行：我是隊長、我的隊伍、等回覆，或白話的適合理由 */
function noteOf(t) {
  if (t.my.isOwner) return [{ text: '我是隊長', cls: 'tag peach' }]
  if (t.my.isMember) return [{ text: '我的隊伍', cls: 'tag peach' }]
  if (t.my.pending) return [{ text: t.my.pending.direction === 'INVITE' ? '隊長邀請了你' : '已申請，等回覆', cls: 'tag peach' }]
  if (t.fit && t.fit.passed) return t.fit.tags.map(g => ({ text: g, cls: 'tag green' }))
  if (t.fit && t.fit.blocked.length) return [{ text: t.fit.blocked[0], cls: 'why' }]
  return []
}
/** 點卡片：隊長與成員進隊伍頁，其他人先開彈窗；點到卡片裡的連結或按鈕時不攔 */
function openCard(t, ev) {
  if (ev && ev.target.closest('a, button')) return
  if (t.my.isOwner || t.my.isMember) router.push('/teams/' + t.id)
  else peek.value = t
}

async function load() {
  const p = new URLSearchParams()
  if (q.value.trim()) p.set('q', q.value.trim())
  if (fit.value) p.set('fit', 'true')
  if (mine.value) p.set('mine', 'true')
  try { teams.value = await get('/cases/wall' + (p.size ? '?' + p : '')) } catch (e) { store.notify(e.message, 'error') }
  loaded.value = true
  if (category.value && !categories.value.includes(category.value)) category.value = ''
  if (peek.value) peek.value = teams.value.find(t => t.id === peek.value.id) || null
}
function reset() { q.value = ''; fit.value = mine.value = false; category.value = ''; load() }
watch([category, view, fit, mine], () => { page.value = 1 })
watch(page, () => document.querySelector('.subtabs')?.scrollIntoView({ block: 'start' }))
// 隊伍或申請有變動時（有人加入、成隊、被邀請）重新整理
const off = onEvent((ev) => { if (['team.updated', 'engagement.updated', 'resync'].includes(ev.type)) load() })
onMounted(load); onUnmounted(off)
</script>
