<template>
  <div>
    <div class="head art">
      <div><h1>通知中心</h1><p class="lead">申請、邀請、成隊、報名提醒都會出現在這裡。要你回覆的事放在「待處理」。</p></div>
      <Squirrel pose="phone" :size="108" />
    </div>

    <div class="hub">
      <nav class="hub-side" aria-label="通知類別">
        <button v-for="c in cats" :key="c.key" type="button" :class="{ on: cat === c.key }" :aria-pressed="cat === c.key" @click="cat = c.key">
          <span>{{ c.label }}</span><span v-if="c.count" class="badge" style="border-color:#fff">{{ c.count }}</span></button>
        <router-link v-if="student" to="/account?tab=settings">通知設定 ›</router-link>
      </nav>

      <section class="hub-main">
        <div class="row between">
          <h2 style="margin:0">{{ current.label }}</h2>
          <button v-if="cat !== 'todo' && unread" type="button" class="btn sm white" :disabled="busy" @click="readAll">全部標為已讀</button>
        </div>
        <p class="sub small" style="margin:6px 0 0">{{ current.hint }}</p>

        <div v-if="!loaded" class="empty">載入中…</div>

        <!-- 待處理：等我回覆的申請與邀請、還沒給的隊友回饋 -->
        <template v-else-if="cat === 'todo'">
          <div v-if="!todos.length" class="empty"><b>沒有要處理的事</b>有人申請加入你的隊伍，或有隊長邀請你時，會出現在這裡。</div>
          <div v-else class="nlist">
            <div v-for="t in todos" :key="t.key" class="nitem unread">
              <div class="body"><h3>{{ t.title }}</h3><div class="sub small">{{ t.body }}</div></div>
              <div class="acts">
                <template v-if="t.engagementId">
                  <button class="btn sm" :disabled="busy" @click="respond(t, 'accept')">接受</button>
                  <button class="btn sm white" :disabled="busy" @click="respond(t, 'decline')">婉拒</button>
                </template>
                <router-link :to="t.link" class="btn sm white">{{ t.go }}</router-link>
              </div>
            </div>
          </div>
        </template>

        <template v-else>
          <div v-if="!shown.length" class="empty"><b>{{ cat === 'unread' ? '沒有未讀的通知' : '這一類還沒有通知' }}</b>{{ cat === 'unread' ? '都看過了。' : '' }}</div>
          <div v-else class="nlist">
            <div v-for="n in shown" :key="n.id" class="nitem" :class="{ unread: !n.readAt }">
              <div class="body">
                <h3>{{ n.title }} <span v-if="!n.readAt" class="tag yellow" style="margin-left:6px">未讀</span></h3>
                <div class="sub small">{{ n.body }}</div>
                <div class="sub small" style="margin-top:4px">{{ kindOf(n.type) }} · {{ fmtTime(n.createdAt) }}</div>
              </div>
              <div class="acts">
                <button v-if="n.link" type="button" class="btn sm white" @click="open(n)">查看</button>
                <button v-if="!n.readAt" type="button" class="btn sm white" :disabled="busy" @click="read(n)">標為已讀</button>
              </div>
            </div>
          </div>
          <p v-if="items.length >= 50" class="hint" style="margin-top:14px">只列最近 50 則。</p>
        </template>
      </section>
    </div>
  </div>
</template>
<script setup>
// 通知中心：小鈴鐺進來的整頁。左邊是類別，右邊是清單；「待處理」不是通知，是現在還在等我回覆的事。
import { ref, computed, onMounted, onUnmounted } from 'vue'
import { useRouter } from 'vue-router'
import { get, post, serverNow } from '../api'
import { store, fmtTime, hoursLeft } from '../store'
import { onEvent } from '../realtime'
import Squirrel from '../components/Squirrel.vue'

const router = useRouter()
const student = store.user.role !== 'ADMIN'
const items = ref([]), unread = ref(0), loaded = ref(false), busy = ref(false), cat = ref('all'), myTeams = ref([])
const GROUP = {
  INVITE: 'eng', APPLY: 'eng', REMINDER: 'eng', ACCEPTED: 'eng', DECLINED: 'eng', WITHDRAWN: 'eng', EXPIRED: 'eng', FULL: 'eng', JOINED_OTHER: 'eng', HOURS_FULL: 'eng',
  FORMED: 'team', CASE_CANCELLED: 'team', CASE_EXPIRED: 'team', MEMBER_JOINED: 'team', MEMBER_LEFT: 'team', MEMBER_REMOVED: 'team',
  REGISTERED: 'team', REG_REMINDER: 'team', REVIEW: 'team',
}
const groupOf = (type) => GROUP[type] || 'other'
const kindOf = (type) => ({ eng: '申請與邀請', team: '隊伍與報名', other: '帳號與資料' }[groupOf(type)])

// 等我回覆的申請（我是隊長）與邀請（我被邀請）：從對話列表來，和訊息頁看到的是同一份
const todos = computed(() => {
  const out = []
  for (const c of store.conversations) {
    if (c.kind !== 'TALK' || c.readOnly || c.engagement.status !== 'PENDING' || c.engagement.role !== 'RESPONDER') continue
    const invite = c.engagement.direction === 'INVITE'
    out.push({ key: 'e' + c.engagement.id, engagementId: c.engagement.id, link: '/messages/' + c.id, go: '去聊聊',
      title: invite ? `${c.peer?.name || '隊長'} 邀請你加入「${c.team.title}」` : `${c.peer?.name || '有同學'} 申請加入「${c.team.title}」`,
      body: `還有 ${hoursLeft(c.engagement.dueAt)} 小時可以回覆，逾時會自動失效。可以先聊聊再決定。` })
  }
  for (const t of myTeams.value) if (t.pendingReviews) out.push({ key: 'r' + t.id, link: `/cases/${t.id}/review`, go: '給回饋', title: `「${t.title}」結束了，給隊友一點回饋`, body: `還有 ${t.pendingReviews} 位隊友沒評。雙方都送出後才會公開。` })
  return out
})
const cats = computed(() => [
  { key: 'all', label: '全部通知', count: 0, hint: '最近 50 則，新的在上面。' },
  { key: 'unread', label: '未讀', count: unread.value, hint: '還沒看過的通知。' },
  { key: 'todo', label: '待處理', count: todos.value.length, hint: '現在還在等你回覆的事。處理完就會從這裡消失。' },
  { key: 'eng', label: '申請與邀請', count: 0, hint: '申請、邀請，以及對方接受、婉拒、取消、逾時的結果。' },
  { key: 'team', label: '隊伍與報名', count: 0, hint: '成隊、成員異動、報名截止提醒、比賽結束後的回饋。' },
  { key: 'other', label: '帳號與資料', count: 0, hint: '課程對照、畢業確認等和帳號有關的通知。' },
])
const current = computed(() => cats.value.find(c => c.key === cat.value))
const shown = computed(() => cat.value === 'all' ? items.value : cat.value === 'unread' ? items.value.filter(n => !n.readAt) : items.value.filter(n => groupOf(n.type) === cat.value))

async function load() {
  try { const r = await get('/me/notifications'); items.value = r.items; unread.value = store.unread = r.unread } catch (e) { store.notify(e.message, 'error') }
  loaded.value = true
}
async function loadTeams() {
  if (store.user.role === 'ADMIN') return
  try { myTeams.value = (await get('/cases?member=true')).filter(t => t.pendingReviews) } catch { /* 沒有也不影響通知清單 */ }
}
async function read(n) {
  if (n.readAt) return
  busy.value = true
  try { const r = await post(`/me/notifications/${n.id}/read`); n.readAt = new Date(serverNow()).toISOString(); unread.value = store.unread = r.unread }
  catch (e) { store.notify(e.message, 'error') } finally { busy.value = false }
}
async function open(n) { await read(n); router.push(n.link) }
async function readAll() {
  busy.value = true
  try { await post('/me/notifications/read-all'); const now = new Date(serverNow()).toISOString(); items.value.forEach(n => { n.readAt = n.readAt || now }); unread.value = store.unread = 0 }
  catch (e) { store.notify(e.message, 'error') } finally { busy.value = false }
}
async function respond(t, what) {
  busy.value = true
  try { await post(`/engagements/${t.engagementId}/${what}`); store.notify(what === 'accept' ? '成為隊友了，隊伍群組已經加好' : '已婉拒', 'success'); await store.loadConversations(); load() }
  catch (e) { store.notify(e.reasons?.length ? `${e.message}：${e.reasons.join('；')}` : e.message, 'error'); store.loadConversations() } finally { busy.value = false }
}
const off = onEvent((ev) => { if (['notification.new', 'resync'].includes(ev.type)) load() })
onMounted(() => { load(); loadTeams(); if (!store.convLoaded) store.loadConversations() })
onUnmounted(off)
</script>
