<template>
  <div>
    <div class="hintbar">
      <template v-if="team">依你的隊伍「{{ team.title }}」還缺的技能排序，最適合的排前面。只列開放被邀請的同學{{ data ? `；還能邀請 ${data.basis.invitable} 人` : '' }}。</template>
      <template v-else-if="teams.length">只列開放被邀請的同學。選一支你的隊伍，就會依那支隊伍還缺的技能排序。</template>
      <template v-else>只列開放被邀請的同學。你還沒有招募中的隊伍：按「邀請」時，會先請你開隊。</template>
    </div>

    <div class="filterbar">
      <label v-if="teams.length" class="fixed"><span class="sr">排序依據</span>
        <select v-model="caseId" style="min-width:min(280px, 100%)">
          <option v-for="t in teams" :key="t.caseId" :value="t.caseId">推薦給我的隊伍：{{ t.title }}（{{ t.competition }}）</option>
          <option :value="null">不依隊伍排序</option>
        </select></label>
      <label><span class="sr">搜尋姓名、系所或技能</span><input v-model="q" type="search" placeholder="搜尋姓名、系所、技能…" /></label>
      <select v-model="skillId" aria-label="技能" style="width:auto;max-width:100%">
        <option :value="null">全部技能</option>
        <optgroup v-for="(list, cat) in groups" :key="cat" :label="cat"><option v-for="s in list" :key="s.id" :value="s.id">{{ s.name }}</option></optgroup>
      </select>
    </div>
    <div v-if="needs.length" class="fpills" style="margin-bottom:22px">
      <button type="button" class="fpill" :class="{ on: !skillId }" :aria-pressed="!skillId" @click="skillId = null">全部</button>
      <button v-for="n in needs" :key="n.skillId" type="button" class="fpill" :class="{ on: skillId === n.skillId }" :aria-pressed="skillId === n.skillId" @click="skillId = skillId === n.skillId ? null : n.skillId">會{{ n.name }}</button>
    </div>
    <div class="listbar">
      <div class="sub small" role="status">{{ summary }}</div>
      <ViewToggle v-model="view" page="people" />
    </div>

    <div v-if="!data" class="empty">載入中…</div>
    <div v-else-if="!data.items.length" class="card soft empty"><Squirrel pose="stand" :size="120" /><b>沒有符合條件的同學</b>換個關鍵字或技能看看。
      <div style="margin-top:14px"><button class="btn sm white" @click="q = ''; skillId = null">清除篩選</button></div></div>

    <div v-else-if="view === 'card'" class="tiles4">
      <article v-for="p in data.items" :key="p.userId" class="card tcard pcard">
        <div class="top-line">
          <span v-if="p.recommended" class="rank" :class="'m' + (p.medal || 0)">{{ medalText[p.medal] || '推薦' }}</span><span v-else></span>
          <span>開放被邀請</span>
        </div>
        <div class="person"><Avatar :name="p.name" :avatar="p.avatar" />
          <div><h3>{{ p.name }}</h3><div class="sub small">{{ p.department }} · {{ grade(p.degree, p.year) }}</div></div></div>
        <div class="tags">
          <span v-for="s in p.skills" :key="s.skillId" class="tag" :class="{ yellow: s.wanted }">{{ s.name }} {{ s.tier }}</span>
          <span v-if="p.moreSkills" class="why">＋{{ p.moreSkills }} 項</span>
        </div>
        <div class="meta">{{ relationText[p.relation] }} · 每週可投入 {{ p.hoursPerWeek }} 小時{{ freeText(p) }}<br />可合作時間：{{ slotSummary(p.timeSlots) }}</div>
        <div v-if="p.reasons.length || p.blocked.length" class="tags">
          <span v-for="g in p.reasons" :key="g" class="tag green">{{ g }}</span>
          <span v-if="p.blocked.length" class="why">{{ p.blocked[0] }}</span>
        </div>
        <div class="peer"><div class="peer-title">合作互評</div>
          <div class="peer-tags"><span v-for="t in p.tags" :key="t.code" class="peer-tag">{{ t.label }} ×{{ t.count }}</span><span v-if="!p.tags.length" class="why">還沒有互評</span></div></div>
        <div class="foot">
          <router-link :to="'/users/' + p.userId" class="btn sm white">看履歷</router-link>
          <router-link v-if="p.pending" :to="'/messages?e=' + p.pending.id" class="btn sm white">{{ p.pending.direction === 'INVITE' ? '已邀請，去聊聊' : '他申請了，去聊聊' }}</router-link>
          <button v-else type="button" class="btn sm" :disabled="!!team && !p.recommended" @click="startInvite(p)">邀請</button>
        </div>
      </article>
    </div>

    <div v-else class="listpanel">
      <table class="ltable">
        <thead><tr><th v-if="team">推薦</th><th>同學</th><th>技能</th><th>每週時間</th><th>合作互評</th><th><span class="sr">操作</span></th></tr></thead>
        <tbody>
          <tr v-for="p in data.items" :key="p.userId">
            <td v-if="team"><span v-if="p.recommended" class="rank" :class="'m' + (p.medal || 0)">{{ medalText[p.medal] || '推薦' }}</span><span v-else class="why">{{ p.blocked[0] || '' }}</span></td>
            <td><div class="person"><Avatar :name="p.name" :avatar="p.avatar" :size="40" /><div><b>{{ p.name }}</b><div class="sub small">{{ p.department }} · {{ grade(p.degree, p.year) }}</div></div></div></td>
            <td data-label="技能"><span v-for="s in p.skills" :key="s.skillId" class="tag" :class="{ yellow: s.wanted }">{{ s.name }} {{ s.tier }}</span><span v-if="p.moreSkills" class="why">＋{{ p.moreSkills }} 項</span></td>
            <td data-label="每週時間">{{ p.hoursPerWeek }} 小時{{ freeText(p) }}<div class="sub small">{{ slotSummary(p.timeSlots) }}</div></td>
            <td data-label="合作互評"><span class="peer-tags"><span v-for="t in p.tags" :key="t.code" class="peer-tag">{{ t.label }} ×{{ t.count }}</span><span v-if="!p.tags.length" class="sub">還沒有互評</span></span></td>
            <td class="acts">
              <router-link :to="'/users/' + p.userId" class="btn sm white">看履歷</router-link>
              <router-link v-if="p.pending" :to="'/messages?e=' + p.pending.id" class="btn sm white">去聊聊</router-link>
              <button v-else type="button" class="btn sm" :disabled="!!team && !p.recommended" @click="startInvite(p)">邀請</button>
            </td>
          </tr>
        </tbody>
      </table>
    </div>
    <Pager v-if="data" v-model="page" :total="data.filtered" :size="size" />

    <Modal v-if="inviting" :title="`邀請 ${inviting.name}`" @close="inviting = null">
      <p class="sub">邀請 {{ inviting.name }}（{{ inviting.department }} · {{ grade(inviting.degree, inviting.year) }}）加入「{{ team.title }}」。送出後會開一個你們兩個人的對話，對方 72 小時內沒回覆會自動失效。</p>
      <form @submit.prevent="invite">
        <label for="inv-note">想跟 {{ inviting.name }} 說的話（選填）</label>
        <textarea id="inv-note" v-model="note" maxlength="300" placeholder="例：看到你會資料分析，想邀請你一起打這場比賽。"></textarea>
        <div class="row" style="margin-top:12px"><button class="btn" :disabled="busy">送出邀請</button><button type="button" class="btn white" @click="inviting = null">先不要</button></div>
      </form>
    </Modal>
  </div>
</template>
<script setup>
// 每週時數會被隊伍佔用（待改進事項 6-b）：別的隊伍已經佔掉一部分時，寫出還能投入幾小時
const freeText = (p) => p.freeHours != null && p.freeHours < p.hoursPerWeek ? `（還能投入 ${p.freeHours}）` : ''
// 找隊友的「找同學」分頁（FR-08、FR-09）：開放被邀請的同學。我有招募中的隊伍時依隊伍還缺的技能排序，前三名有獎牌；
// 伺服器只回傳順序與獎牌，不回傳分數。
import { ref, computed, watch, nextTick, onMounted, onUnmounted } from 'vue'
import { useRoute } from 'vue-router'
import { get, post } from '../api'
import { store, grade, slotSummary, relationText, medalText } from '../store'
import { onEvent } from '../realtime'
import Squirrel from './Squirrel.vue'
import Avatar from './Avatar.vue'
import Modal from './Modal.vue'
import ViewToggle, { savedView, pageSize } from './ViewToggle.vue'
import Pager from './Pager.vue'

const emit = defineEmits(['open-team'])
const route = useRoute()
const data = ref(null), teams = ref([]), caseId = ref(null), skillId = ref(+route.query.skill || null), q = ref(''), page = ref(1), view = ref(savedView('people', 'card')), ready = ref(false)
const inviting = ref(null), note = ref(''), busy = ref(false)
const size = computed(() => pageSize(view.value))
const team = computed(() => teams.value.find(t => t.caseId === caseId.value) || null)
const needs = computed(() => data.value?.basis.needs || [])
const groups = computed(() => { const g = {}; for (const s of store.meta?.skills || []) (g[s.category] ||= []).push(s); return g })
const summary = computed(() => {
  const d = data.value
  if (!d) return ''
  const how = d.basis.type === 'TEAM' ? `依你的隊伍還缺的技能排序，其中 ${d.recommendedTotal} 位現在可以邀請` : d.basis.type === 'SKILL' ? '依這項技能的階級排序' : '跨學院的排前面，其次是同學院不同系、同系'
  return `${d.filtered} 位開放被邀請的同學 · ${how}`
})

let seq = 0, timer = null
async function load() {
  const n = ++seq, p = new URLSearchParams({ page: page.value, size: size.value })
  if (caseId.value) p.set('caseId', caseId.value)
  if (skillId.value) p.set('skillId', skillId.value)
  if (q.value.trim()) p.set('q', q.value.trim())
  try {
    const r = await get('/people?' + p)
    if (n !== seq) return
    data.value = r; teams.value = r.myTeams
    if (r.page !== page.value) page.value = r.page
  } catch (e) {
    if (n !== seq) return
    if (e.status === 403 && caseId.value) { caseId.value = null; return load() }       // 隊伍剛成隊或解散：改成不依隊伍排序
    store.notify(e.message, 'error')
  }
}
function startInvite(p) {
  if (!team.value) { store.notify(teams.value.length ? '先在上面選要邀請他加入的隊伍' : '先開隊，才能邀請同學', 'info'); if (!teams.value.length) emit('open-team'); return }
  inviting.value = p; note.value = ''
}
async function invite() {
  busy.value = true
  try {
    await post(`/roles/${data.value.basis.roleId}/engagements`, { direction: 'INVITE', userId: inviting.value.userId, message: note.value.trim() })
    store.notify(`邀請送出了，等 ${inviting.value.name} 回覆`, 'success'); inviting.value = null; await load()
  } catch (e) { store.notify(e.reasons?.length ? `${e.message}：${e.reasons.join('；')}` : e.message, 'error') } finally { busy.value = false }
}
watch([caseId, skillId, view], () => { if (!ready.value) return; if (page.value !== 1) page.value = 1; else load() })
watch(q, () => { clearTimeout(timer); timer = setTimeout(() => { if (page.value !== 1) page.value = 1; else load() }, 300) })
watch(page, () => { if (!ready.value) return; load(); document.querySelector('.subtabs')?.scrollIntoView({ block: 'start' }) })
const off = onEvent((ev) => { if (ready.value && ['team.updated', 'engagement.updated', 'resync'].includes(ev.type)) load() })
onMounted(async () => {
  store.loadMeta()
  await load()                                                          // 第一次先拿到我當隊長的隊伍
  if (teams.value.length) { caseId.value = teams.value[0].caseId; await nextTick() }
  ready.value = true
  if (caseId.value) await load()
})
onUnmounted(off)
</script>
