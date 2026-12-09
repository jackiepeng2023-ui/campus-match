<template>
  <div class="chat">
    <div class="chat-side stack">
      <div class="card" style="padding:14px" v-if="st">
        <div class="row between"><strong>AI 助理</strong><span class="pill" :class="st.mode === 'LLM' ? 'purple' : ''">{{ st.mode === 'LLM' ? 'AI 模型' : '固定流程' }}</span></div>
        <p class="sub small" style="margin:6px 0 0">{{ st.mode === 'LLM' ? '由 AI 模型（Claude）決定要做哪些步驟、怎麼回答。' : st.notice }}</p>
        <p class="sub small" style="margin:6px 0 0" v-if="!st.aiConsent && st.llmEnabled"><router-link to="/account?tab=settings">到「帳號設定」同意之後，可以改由 AI 模型回覆</router-link></p>
        <div class="sub small" style="margin-top:8px">我能做的事：<div v-for="name in abilities" :key="name">· {{ name }}</div></div>
        <div class="sub small" style="margin-top:8px">今天已經問了 {{ st.usedToday }} 則，上限 {{ st.dailyLimit }} 則</div>
      </div>
      <div class="card" style="padding:10px">
        <button class="btn secondary sm" style="width:100%" @click="newSession">＋ 新對話</button>
        <div v-for="s in sessions" :key="s.id" class="sess-row">
          <button type="button" class="sess" :class="{ on: s.id === sid }" :title="s.title" @click="openSession(s.id)">{{ s.title || '（未命名）' }}</button>
          <button type="button" class="sess-del" title="刪除這個對話" :aria-label="'刪除對話「' + (s.title || '未命名') + '」'" :disabled="busy" @click="removeSession(s)">×</button>
        </div>
        <p v-if="sessions.length" class="sub small" style="margin:8px 4px 0">對話存在本系統，只有你看得到；刪除後訊息一併清除。</p>
      </div>
    </div>

    <!-- 浮動視窗的「紀錄」分頁：過去的對話，點一則回到「對話」分頁接著聊 -->
    <div v-if="pane === 'history'" class="ai-hist">
      <p v-if="!sessions.length" class="sub" style="margin:0">還沒有對話紀錄。問過問題之後，會列在這裡。</p>
      <div v-for="s in sessions" :key="s.id" class="hist-row">
        <button type="button" class="hist-open" :class="{ on: s.id === sid }" @click="pick(s.id)"><b>{{ s.title || '（未命名）' }}</b><span class="sub small">{{ fmtTime(s.updatedAt) }} · {{ s.messages }} 則訊息</span></button>
        <button type="button" class="hist-del" :aria-label="'刪除對話「' + (s.title || '未命名') + '」'" title="刪除這個對話" :disabled="busy" @click="removeSession(s)">×</button>
      </div>
      <p v-if="sessions.length" class="sub small" style="margin:4px 2px 0">對話存在本系統，只有你看得到；刪除後訊息一併清除。</p>
    </div>

    <div v-show="pane !== 'history'" class="stack">
      <div class="card" v-if="!messages.length">
        <div class="with-art intro" style="align-items:flex-start">
          <Squirrel pose="wink" :size="84" />
          <div style="min-width:0">
            <h2>說出你的目標，我來拆步驟</h2>
            <p class="sub" style="margin:0">我會先整理你的技能，再找適合的比賽、互補的隊友和專長相符的老師，每一步都看得到；要開隊或邀請隊友時，我只會準備草稿，由你按確認。</p>
          </div>
        </div>
        <div class="suggest" style="margin-top:14px"><button v-for="q in starters" :key="q" @click="send(q)">{{ q }}</button></div>
      </div>
      <template v-for="m in messages" :key="m.id">
        <div v-if="m.role === 'user'" class="bubble">{{ m.content }}</div>
        <div v-else class="card">
          <div class="row between">
            <div class="row"><span class="pill" :class="m.mode === 'LLM' ? 'purple' : ''">{{ m.status === 'RUNNING' ? '處理中' : m.mode === 'LLM' ? 'AI 模型回覆' : '固定流程回覆' }}</span>
              <span v-if="m.status !== 'RUNNING' && m.stop && !['END_TURN', 'RULE'].includes(m.stop)" class="pill orange">{{ labels.stop[m.stop] }}</span>
              <span v-if="m.checks && m.status !== 'RUNNING' && (m.mode === 'LLM' || !m.checks.ok)" class="pill" :class="m.checks.ok ? 'green' : 'red'" style="white-space:normal" title="回覆裡提到的日期和同學，都要在查到的資料裡找得到">{{ m.checks.ok ? '日期與人名已核對' : '這幾處對不上查到的資料：' + [...m.checks.unverified, ...m.checks.unknownTokens].join('、') }}</span></div>
            <span class="sub small" v-if="m.status !== 'RUNNING'">花了 {{ secs(m) }} 秒{{ m.toolCalls ? ' · 查了 ' + m.toolCalls + ' 次資料' : '' }}{{ m.toolErrors ? '（' + m.toolErrors + ' 次沒成功）' : '' }}</span>
          </div>
          <p v-if="m.notice" class="small" style="color:var(--orange-dark);margin:8px 0 0">{{ m.notice }}</p>
          <div class="trace" style="margin-top:10px" v-if="m.steps && m.steps.length || m.status === 'RUNNING'">
            <div class="row between"><strong class="small">{{ m.status === 'RUNNING' ? '正在處理' : '我做了 ' + m.steps.length + ' 個步驟' }}</strong>
              <button v-if="m.status !== 'RUNNING'" type="button" class="btn ghost sm steps-toggle" :aria-expanded="m._open ? 'true' : 'false'" @click="m._open = !m._open">{{ m._open ? '收起來' : '看步驟' }}</button></div>
            <template v-if="m.status === 'RUNNING' || m._open">
              <div v-for="s in m.steps" :key="s.seq" class="st"><span :aria-label="s.ok ? '完成' : '沒有成功'">{{ s.ok ? '✓' : '✗' }}</span><span class="pill" :class="{ COMPETITION: 'blue', STUDENT: 'green', TEACHER: 'purple', ACTION: 'orange' }[s.agent] || ''">{{ labels.agent[s.agent] || labels.agent.TOOL }}</span>
                <span>{{ s.summary }}</span></div>
              <div v-if="m.status === 'RUNNING'" class="st"><span class="spin"></span><span class="sub small" style="grid-column:2/-1">{{ (m.steps || []).length ? '看上一步的結果，決定下一步…' : '了解你的目標，安排步驟…' }}</span></div>
            </template>
          </div>
          <div class="answer" style="margin-top:12px" v-if="m.content">{{ m.content }}</div>
          <div style="margin-top:12px" v-if="m.cards && m.cards.length">
            <template v-for="(c, i) in m.cards" :key="i">
              <div v-if="c.type === 'profile'" class="acard"><h4><span class="pill">整理技能</span>你的技能：{{ c.total }} 項
                <span class="sub small">{{ Object.entries(c.byTier).map(([k, v]) => k + ' ' + v).join('、') }}｜{{ Object.entries(c.byTrust).map(([k, v]) => k + ' ' + v).join('、') }}</span></h4>
                <div class="row"><span v-for="s in c.top" :key="s.name" class="chip">{{ s.name }} <span class="lv">{{ s.tier }}</span> <span class="pill" :class="trustColor(s.trust)">{{ s.trustLabel }}</span></span><router-link to="/profile" class="small">看全部技能與佐證 →</router-link></div></div>
              <div v-else-if="c.type === 'competitions'" class="acard"><h4><span class="pill blue">找比賽</span>推薦的比賽 <span class="sub small">還能報名 {{ c.totalEligible }} 場，越前面越適合你</span></h4>
                <p class="sub small order-note" style="margin:0 0 8px">排序依據：和你的技能越相符的排越前面；一樣相符的，報名截止日近的在前；再一樣就照名稱。</p>
                <CompetitionCard v-for="x in c.recommended" :key="x.id" :c="x"><div class="suggest" style="margin-top:6px" v-if="i === lastCardIndex(m, 'competitions') && !busy"><button @click="send('幫我找「' + (x.shortName || x.name) + '」的隊友')">找這場比賽的隊友</button><button @click="send('「' + (x.shortName || x.name) + '」誰可以指導？')">找指導老師</button></div></CompetitionCard>
                <div v-if="!c.recommended.length" class="sub small">目前沒有你符合資格、和你的技能相關、而且還能報名的比賽。</div>
                <div v-if="c.skipped && (c.skipped.closed || c.skipped.ineligible || c.skipped.unrelated)" class="sub small" style="margin-top:8px">沒列出來的：報名已截止 {{ c.skipped.closed }} 場、學制不符 {{ c.skipped.ineligible }} 場、和你的技能沒有重疊 {{ c.skipped.unrelated }} 場。</div></div>
              <div v-else-if="c.type === 'competition'" class="acard"><h4><span class="pill blue">找比賽</span>這場比賽適不適合</h4><CompetitionCard :c="c" show-reasons />
                <div class="sub small" style="margin-top:6px">資料查證日 {{ c.checkedAt }}，日期與資格以<a :href="c.url || c.sourceUrl" target="_blank" rel="noopener">官方公告</a>為準。</div></div>
              <div v-else-if="c.type === 'competition_list'" class="acard"><h4><span class="pill blue">找比賽</span>搜尋「{{ c.keyword }}」：{{ c.items.length }} 場</h4><CompetitionCard v-for="x in c.items" :key="x.id" :c="x" /></div>
              <div v-else-if="c.type === 'teammates'" class="acard"><h4><span class="pill green">找隊友</span>互補的隊友 <span class="sub small">隊伍還缺 {{ c.gaps.length }} 項技能 · {{ c.totalCandidates }} 位同學補得上</span></h4><TeammatesCard :data="c" :limit="4" /></div>
              <div v-else-if="c.type === 'teachers'" class="acard"><h4><span class="pill purple">找老師</span>指導老師 <span class="sub small">專長相符 {{ c.totalMatched }} 位</span></h4><TeachersCard :data="c" /></div>
              <ActionCard v-else-if="c.type === 'action'" :card="c" @changed="loadSessions" />
            </template>
          </div>
          <div class="row between" style="margin-top:12px" v-if="m.status !== 'RUNNING'">
            <div class="row"><span class="sub small">這則回覆有幫助嗎？</span><button class="btn ghost sm" :style="m.feedback === 1 ? 'font-weight:800' : ''" @click="feedback(m, 1)">有幫助</button><button class="btn ghost sm" :style="m.feedback === -1 ? 'font-weight:800' : ''" @click="feedback(m, -1)">沒幫助</button></div>
            <button type="button" class="btn ghost sm" @click="downloadTrace">下載這次對話的完整紀錄</button>
          </div>
        </div>
      </template>
      <div ref="bottom"></div>
      <form class="card row" style="position:sticky;bottom:12px;padding:12px;flex-wrap:nowrap" @submit.prevent="send(text)">
        <input v-model="text" :disabled="busy" placeholder="例如：我想參加比賽，幫我規劃；幫我找互補的隊友；誰可以指導？" maxlength="2000" />
        <button class="btn" :disabled="busy || !text.trim()" style="white-space:nowrap">{{ busy ? '處理中…' : '送出' }}</button>
      </form>
    </div>
  </div>
</template>
<script setup>
import { ref, computed, onMounted, onBeforeUnmount, nextTick } from 'vue'
import { get, post, del } from '../api'
import { store, labels, trustColor, fmtTime } from '../store'
import CompetitionCard from '../components/CompetitionCard.vue'
import TeammatesCard from '../components/TeammatesCard.vue'
import TeachersCard from '../components/TeachersCard.vue'
import ActionCard from '../components/ActionCard.vue'
import Squirrel from '../components/Squirrel.vue'
defineProps({ pane: { type: String, default: 'chat' } })                   // 浮動視窗用：'chat' 或 'history'；整頁版不傳
const emit = defineEmits(['opened'])
const st = ref(null), sessions = ref([]), sid = ref(null), messages = ref([]), text = ref(''), busy = ref(false), bottom = ref(null)
const starters = ['我想參加比賽，幫我規劃', '我的技能強弱項是什麼？', '推薦我可以參加的比賽', '幫我找互補的隊友', '誰可以指導？']
const abilities = computed(() => [...new Set((st.value?.tools || []).map(t => t.agent))])                 // 整理技能、找比賽、找隊友、找老師、擬開隊草稿
const secs = (m) => Math.max(1, Math.round((m.durationMs || 0) / 1000))
const lastCardIndex = (m, type) => m.cards.map(c => c.type).lastIndexOf(type)
let timer = null, alive = true
const scroll = () => nextTick(() => bottom.value?.scrollIntoView({ behavior: 'smooth', block: 'end' }))
async function loadSessions() { sessions.value = await get('/assistant/sessions'); st.value = await get('/assistant/status') }
async function openSession(id) { sid.value = id; messages.value = (await get('/assistant/sessions/' + id)).messages; scroll(); const run = messages.value.find(m => m.status === 'RUNNING'); if (run) { busy.value = true; poll(run.id) } }
function newSession() { sid.value = null; messages.value = [] }
async function pick(id) { try { await openSession(id); emit('opened') } catch (e) { store.notify(e.message, 'error') } }
async function removeSession(s) {
  if (!confirm(`刪除對話「${s.title || '未命名'}」？裡面的訊息會一併刪除，無法復原。`)) return
  try { await del('/assistant/sessions/' + s.id); if (sid.value === s.id) newSession(); sessions.value = await get('/assistant/sessions') } catch (e) { store.notify(e.message, 'error') }
}
async function send(q) {
  q = (q || '').trim(); if (!q || busy.value) return
  busy.value = true; text.value = ''
  try {
    const r = await post('/assistant/messages', { sessionId: sid.value, text: q })
    sid.value = r.sessionId
    messages.value.push({ id: r.userMessageId, role: 'user', content: q }, { id: r.assistantMessageId, role: 'assistant', status: 'RUNNING', steps: [], cards: [], content: '' })
    scroll(); poll(r.assistantMessageId)
  } catch (e) { store.notify(e.message, 'error'); busy.value = false }
}
// 助理在背景處理：每 0.6 秒取一次進度，步驟與卡片會逐步出現；完成後步驟收起來，按「看步驟」再展開
function poll(id) {
  clearTimeout(timer)
  timer = setTimeout(async () => {
    if (!alive) return
    try {
      const m = await get('/assistant/messages/' + id), i = messages.value.findIndex(x => x.id === id)
      const grew = i >= 0 && ((m.steps || []).length !== (messages.value[i].steps || []).length || m.status !== messages.value[i].status)
      if (i >= 0) messages.value[i] = { ...m, _open: messages.value[i]._open }
      if (grew) scroll()
      if (m.status === 'RUNNING') poll(id); else { busy.value = false; loadSessions() }
    } catch (e) { busy.value = false; store.notify(e.message, 'error') }
  }, 600)
}
async function feedback(m, v) { try { await post(`/assistant/messages/${m.id}/feedback`, { value: v }); m.feedback = v; store.notify('已記錄，謝謝', 'success') } catch (e) { store.notify(e.message, 'error') } }
async function downloadTrace() {
  const t = await get(`/assistant/sessions/${sid.value}/trace`)
  const a = document.createElement('a'); a.href = URL.createObjectURL(new Blob([JSON.stringify(t, null, 2)], { type: 'application/json' })); a.download = `ai-chat-${sid.value}.json`; a.click()
}
onMounted(async () => { await store.loadMeta(); await loadSessions() })
onBeforeUnmount(() => { alive = false; clearTimeout(timer) })
defineExpose({ newSession })              // 浮動視窗的「新對話」按鈕會呼叫
</script>
