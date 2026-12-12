<template>
  <div>
    <div class="head art">
      <div><h1>個人管理中心</h1><p class="lead">{{ student ? '你的隊伍、申請與邀請，還有帳號設定都在這裡。' : '管理員帳號的設定。' }}</p></div>
      <Squirrel pose="stand" :size="104" />
    </div>

    <div class="hub">
      <nav class="hub-side" aria-label="個人管理">
        <button v-if="student" type="button" :class="{ on: tab === 'teams' }" :aria-pressed="tab === 'teams'" @click="go('teams')"><span>我的找隊友</span><span v-if="waiting" class="badge" style="border-color:#fff">{{ waiting }}</span></button>
        <button type="button" :class="{ on: tab === 'settings' }" :aria-pressed="tab === 'settings'" @click="go('settings')">帳號設定</button>
        <router-link v-if="student" to="/profile">我的個人履歷 ›</router-link>
        <router-link to="/notifications">通知中心 ›</router-link>
        <button type="button" @click="store.logout()">登出</button>
      </nav>

      <!-- 我的找隊友 -->
      <section v-if="tab === 'teams'" class="hub-main">
        <h2>我的找隊友</h2>
        <p class="sub small">你參加的隊伍，和還在等回覆的申請與邀請。</p>
        <div v-if="!loaded" class="empty">載入中…</div>
        <template v-else>
          <div class="row between" style="margin-top:18px"><h3 style="margin:0">我的隊伍（{{ active.length }}）</h3><router-link to="/teams" class="btn sm white">去找隊伍</router-link></div>
          <div v-if="!active.length" class="empty"><b>你還沒有隊伍</b>到「找隊友」找一隊申請，或選一場比賽自己開隊。</div>
          <div v-else class="nlist">
            <div v-for="t in active" :key="t.id" class="nitem">
              <div class="body">
                <h3>{{ t.title }} <span class="tag" :class="statusTag(t.status)" style="margin-left:6px">{{ labels.status[t.status] }}</span> <span v-if="t.ownerId === store.user.id" class="tag peach">我是隊長</span></h3>
                <div class="sub small">目前 {{ t.filled + 1 }}／{{ t.teamSize }} 人 · 報名截止 {{ md(fmtDate(t.applyDeadline)) }}{{ t.skillNames ? ' · 想找：' + t.skillNames : '' }}</div>
                <div v-if="t.pendingApplications" class="small urgent" style="margin-top:4px">有 {{ t.pendingApplications }} 筆申請在等你回覆</div>
              </div>
              <div class="acts"><router-link :to="'/teams/' + t.id" class="btn sm">進隊伍頁</router-link></div>
            </div>
          </div>

          <h3 style="margin:26px 0 0">申請與邀請（{{ pending.length }} 筆等回覆）</h3>
          <div v-if="!engagements.length" class="empty">還沒有申請或邀請的紀錄。</div>
          <div v-else class="nlist">
            <div v-for="e in engagements" :key="e.id" class="nitem" :class="{ unread: e.status === 'PENDING' }">
              <div class="body">
                <h3>{{ e.caseTitle }} <span class="tag" :class="e.status === 'PENDING' ? 'yellow' : e.status === 'ACCEPTED' ? 'green' : 'grey'" style="margin-left:6px">{{ engLabel(e.status, false) }}</span></h3>
                <div class="sub small">{{ e.direction === 'INVITE' ? `隊長 ${e.ownerName}（${e.ownerDepartment}）邀請你` : `你申請加入，隊長 ${e.ownerName}（${e.ownerDepartment}）` }} · {{ fmtTime(e.createdAt) }}
                  <template v-if="e.status === 'PENDING'"> · 還有 {{ hoursLeft(e.dueAt) }} 小時</template></div>
              </div>
              <div class="acts">
                <template v-if="e.status === 'PENDING' && e.direction === 'INVITE'">
                  <button class="btn sm" :disabled="busy" @click="respond(e, 'accept')">接受</button><button class="btn sm white" :disabled="busy" @click="respond(e, 'decline')">婉拒</button>
                </template>
                <ConfirmButton v-else-if="e.status === 'PENDING'" question="要取消這筆申請嗎？" yes="取消申請" :disabled="busy" @confirm="respond(e, 'withdraw')">取消申請</ConfirmButton>
                <router-link :to="'/messages?e=' + e.id" class="btn sm white">{{ e.status === 'PENDING' ? '去聊聊' : '看對話' }}</router-link>
              </div>
            </div>
          </div>

          <template v-if="ended.length">
            <h3 style="margin:26px 0 0">結束的隊伍（{{ ended.length }}）</h3>
            <div class="nlist">
              <div v-for="t in ended" :key="t.id" class="nitem">
                <div class="body"><h3>{{ t.title }} <span class="tag grey" style="margin-left:6px">{{ labels.status[t.status] }}</span></h3>
                  <div class="sub small">{{ fmtDate(t.startDate) }} ～ {{ fmtDate(t.endDate) }}</div></div>
                <div class="acts">
                  <router-link v-if="t.pendingReviews" :to="`/cases/${t.id}/review`" class="btn sm">給隊友回饋（{{ t.pendingReviews }}）</router-link>
                  <router-link :to="'/teams/' + t.id" class="btn sm white">看隊伍</router-link>
                </div>
              </div>
            </div>
          </template>
        </template>
      </section>

      <!-- 帳號設定 -->
      <section v-else class="hub-main">
        <h2>帳號設定</h2>
        <p class="sub small">基本資料來自註冊時填的內容。</p>
        <dl class="kvlist" style="margin-top:16px">
          <dt>姓名</dt><dd>{{ me.name }}</dd>
          <template v-if="student">
            <dt>學號</dt><dd>{{ me.studentNo }}</dd>
            <dt>Email</dt><dd>{{ me.email }}</dd>
            <dt>系所</dt><dd>{{ me.college }}／{{ me.department }}</dd>
            <dt>學制與年級</dt><dd>{{ labels.degree[me.degree] }} {{ grade(me.degree, me.year) }}{{ me.entryYear ? '（' + me.entryYear + ' 學年度入學）' : '' }}</dd>
            <dt>預計畢業</dt><dd>{{ me.expectedGraduation }}</dd>
          </template>
          <template v-else><dt>Email</dt><dd>{{ me.email }}</dd><dt>身分</dt><dd>管理員</dd></template>
        </dl>

        <template v-if="student">
          <h3 id="verify-settings" style="margin:26px 0 10px">信箱驗證</h3>
          <p v-if="me.emailVerified" class="sub small">你的信箱已經驗證。</p>
          <template v-else>
            <p class="small urgent" role="status">還沒驗證信箱：請到 {{ me.email }} 收信，點信裡的連結。驗證之前不能申請加入隊伍、邀請同學與傳訊息。</p>
            <div class="row" style="margin-top:8px">
              <button id="btn-resend-verify" type="button" class="btn sm" :disabled="busy" @click="resend">重新寄驗證信</button>
              <button type="button" class="btn sm white" :disabled="busy" @click="recheck">我已經驗證了</button>
            </div>
          </template>
        </template>

        <h3 id="lang-settings" style="margin:26px 0 10px">語言</h3>
        <p class="sub small">介面、通知和通知信會用這個語言。比賽簡章、科目名稱、老師資料與聊天訊息維持原文。</p>
        <LangSwitch id="lang-switch" style="margin-top:10px" />

        <template v-if="student">
          <h3 id="notify-settings" style="margin:26px 0 10px">通知</h3>
          <p class="sub small">{{ channels }}</p>
          <div class="switchrow" style="margin-top:10px">
            <div><b>隊伍動態</b>
              <div class="sub small">你的隊伍有人加入、退出，或隊長請人離開時通知你。關閉後，這幾種事不再出現在通知中心，也不寄信、不推播；隊伍頁和隊伍群組裡仍然看得到。</div></div>
            <button id="sw-notify-team" type="button" class="switch" role="switch" :aria-checked="!!prefs.notifyTeam" aria-label="隊伍動態的通知" :disabled="busy" @click="setNotify('notifyTeam')"></button>
          </div>
          <div class="switchrow">
            <div><b>新訊息</b>
              <div class="sub small">有人傳訊息給你、而你不在線上時，用 Email 與手機推播提醒你。提醒只寫「你有新訊息」，不放訊息內容{{ gapNote }}。關閉後不提醒；「訊息」頁的未讀數照常。</div></div>
            <button id="sw-notify-message" type="button" class="switch" role="switch" :aria-checked="!!prefs.notifyMessage" aria-label="新訊息的提醒" :disabled="busy" @click="setNotify('notifyMessage')"></button>
          </div>
          <p class="hint" style="margin-top:8px">固定會通知、不能關的：收到申請或邀請、對方的回覆（接受、婉拒、取消、逾時）、快到期的提醒、成隊、報名截止提醒、隊伍解散、你被請離隊伍、給隊友的回饋等。這些事需要你處理，或直接影響你的隊伍。</p>

          <h3 style="margin:26px 0 10px">同意與隱私</h3>
          <div class="switchrow">
            <div><b>AI 助理使用外部語言模型</b>
              <div class="sub small">開啟後，你輸入給 AI 助理的訊息與你的技能階級會傳到外部語言模型服務（Anthropic Claude API，由境外的服務商處理）；不含姓名、學號、Email、原始成績與分數，其他同學一律用代號。關閉時 AI 助理改用固定流程回覆，不傳送任何資料。<br>個人頁「成長方向」的「請 AI 回答」也要先開啟這一項，而且每一次送出前都會再列出要送的內容，你按「同意並送出」才送；關閉時只能自己複製去貼。</div></div>
            <button type="button" class="switch" role="switch" :aria-checked="!!me.aiConsent" aria-label="AI 助理使用外部語言模型" :disabled="busy" @click="setAi(!me.aiConsent)"></button>
          </div>
          <p class="hint" style="margin-top:8px">「開放找隊友」的開關、技能、合作偏好在<router-link to="/profile?tab=edit">個人頁的「編輯履歷」</router-link>。</p>

          <h3 id="block-settings" style="margin:26px 0 10px">封鎖名單</h3>
          <p class="sub small">封鎖之後，你們不能互相申請、邀請或在洽談對話傳訊息，也不會出現在對方的推薦名單與找同學裡；對方不會收到通知。要封鎖誰，在和他的對話上方按「封鎖」。</p>
          <div v-if="!blocks.length" class="empty" style="margin-top:8px">你沒有封鎖任何人。</div>
          <div v-else class="nlist">
            <div v-for="b in blocks" :key="b.userId" class="nitem">
              <div class="body"><h3>{{ b.name }}</h3><div class="sub small">{{ b.college }}／{{ b.department }} · 封鎖於 {{ fmtDate(b.createdAt) }}</div></div>
              <div class="acts"><button type="button" class="btn sm white" :disabled="busy" @click="unblock(b)">解除封鎖</button></div>
            </div>
          </div>

          <h3 style="margin:26px 0 10px">畢業與資料保存</h3>
          <p class="sub small">畢業 3 個月後去識別化、6 個月後刪除本人資料（含佐證與 AI 助理對話）；去識別化的隊伍與互評紀錄保留供統計。你也可以隨時刪除帳號。</p>
          <div class="row">
            <ConfirmButton question="確認已經畢業？之後會依上面的期限處理資料。" yes="我已畢業" :disabled="busy" @confirm="graduated">我已畢業</ConfirmButton>
            <ConfirmButton question="刪除後不能復原，本人資料會立即去識別化並刪除。" yes="刪除帳號" danger :disabled="busy" @confirm="deleteMe">刪除帳號</ConfirmButton>
          </div>
        </template>

        <h3 style="margin:26px 0 10px">登出</h3>
        <button type="button" class="btn white" @click="store.logout()">登出這台裝置</button>
      </section>
    </div>
  </div>
</template>
<script setup>
// 個人管理中心：頭像進來的整頁。「我的找隊友」看自己的隊伍、申請與邀請；「帳號設定」放基本資料、同意、畢業與刪除、登出。
import { ref, computed, onMounted, onUnmounted } from 'vue'
import { useRoute, useRouter } from 'vue-router'
import { get, post, put, del } from '../api'
import { store, labels, engLabel, md, fmtDate, fmtTime, hoursLeft, grade, statusTag } from '../store'
import { onEvent } from '../realtime'
import Squirrel from '../components/Squirrel.vue'
import ConfirmButton from '../components/ConfirmButton.vue'
import LangSwitch from '../components/LangSwitch.vue'

const route = useRoute(), router = useRouter()
const student = store.user.role !== 'ADMIN'
const tab = computed(() => student && route.query.tab !== 'settings' ? 'teams' : 'settings')
const me = computed(() => store.user)
const prefs = computed(() => store.user.profile || {})
// 通知會送到哪裡：站內一定有；Email 與手機推播要看這台伺服器有沒有設定（/meta 的 mailEnabled、pushEnabled）
const channels = computed(() => {
  const m = store.meta
  if (!m) return '通知會出現在站內的通知中心。'
  const u = store.user, mailed = m.mailEnabled && u.emailNotifications
  const extra = [mailed ? `寄到你註冊的信箱（${u.email}）` : '', m.pushEnabled ? '推播到已登記的手機 App' : ''].filter(Boolean)
  const missing = !m.mailEnabled && !m.pushEnabled ? '這台伺服器還沒有設定寄信與手機推播，目前只有站內通知。'
    : !m.mailEnabled ? '這台伺服器還沒有設定寄信，目前不會寄到信箱。'
    : (mailed ? '' : `這個帳號的信箱（${u.email}）是示範或測試用的，不是真的信箱，通知信不會寄出。`) + (m.pushEnabled ? '' : '這台伺服器還沒有設定手機推播。')
  return '通知會出現在站內的通知中心' + (extra.length ? '，也會' + extra.join('、') : '') + '。' + missing
})
const gapNote = computed(() => store.meta?.mailEnabled && store.meta.mailMessageGapMinutes > 0 ? `；同一個對話 ${store.meta.mailMessageGapMinutes} 分鐘內只寄一封信` : '')
const teams = ref([]), engagements = ref([]), loaded = ref(false), busy = ref(false)
const ACTIVE = ['OPEN', 'FORMED', 'IN_PROGRESS']
const active = computed(() => teams.value.filter(t => ACTIVE.includes(t.status)))
const ended = computed(() => teams.value.filter(t => !ACTIVE.includes(t.status) && t.status !== 'DRAFT'))
const pending = computed(() => engagements.value.filter(e => e.status === 'PENDING'))
const waiting = computed(() => pending.value.filter(e => e.direction === 'INVITE').length + active.value.reduce((n, t) => n + (t.pendingApplications || 0), 0))
const go = (t) => router.replace({ path: '/account', query: t === 'settings' ? { tab: 'settings' } : {} })

async function load() {
  if (!student) { loaded.value = true; return }
  try { [teams.value, engagements.value] = await Promise.all([get('/cases?member=true'), get('/me/engagements')]) } catch (e) { store.notify(e.message, 'error') }
  loaded.value = true
}
async function guard(fn, done) {
  busy.value = true
  try { await fn(); if (done) store.notify(done, 'success') } catch (e) { store.notify(e.reasons?.length ? `${e.message}：${e.reasons.join('；')}` : e.message, 'error') } finally { busy.value = false }
}
const respond = (e, what) => guard(async () => { await post(`/engagements/${e.id}/${what}`); await load(); store.loadConversations() }, { accept: '成為隊友了，隊伍群組已經加好', decline: '已婉拒', withdraw: '已取消' }[what])
const setNotify = (key) => { const on = !prefs.value[key]; return guard(async () => { await put('/me/profile', { [key]: on }); await store.loadMe() }, NOTIFY_DONE[key][on ? 1 : 0]) }
const NOTIFY_DONE = { notifyTeam: ['已關閉：有人加入、退出隊伍時不再通知', '已開啟：有人加入、退出隊伍時通知你'], notifyMessage: ['已關閉：不在線上時不再提醒新訊息', '已開啟：不在線上時提醒新訊息'] }
const setAi = (agree) => guard(async () => { await post('/me/consents/ai', { agree }); await store.loadMe() }, agree ? '已開啟' : '已關閉，AI 助理改用固定流程回覆')
const graduated = () => guard(async () => { await post('/me/graduation', { status: 'GRADUATED' }); await store.loadMe() }, '已記錄')
const deleteMe = () => guard(async () => { await del('/me'); store.logout() })
// 信箱驗證（FR-01）與封鎖名單（FR-19）
const blocks = ref([])
async function loadBlocks() { if (student) try { blocks.value = await get('/me/blocks') } catch { /* 下次打開再試 */ } }
const unblock = (b) => guard(async () => { await del(`/users/${b.userId}/block`); await loadBlocks() }, '已解除封鎖')
const resend = () => guard(async () => {
  const r = await post('/me/verify-email')
  if (r.verified) { await store.loadMe(); store.notify('你的信箱已經驗證過了', 'success') } else store.notify('驗證信寄出了，請到信箱收信', 'success')
})
const recheck = () => guard(async () => { await store.loadMe(); store.notify(store.user.emailVerified ? '已經驗證了' : '還沒驗證：請點信裡的連結，或重新寄一封', store.user.emailVerified ? 'success' : 'error') })
const off = onEvent((ev) => { if (['team.updated', 'engagement.updated', 'resync'].includes(ev.type)) load() })
onMounted(() => { load(); loadBlocks(); store.loadMeta().catch(() => { /* 拿不到就只說站內通知 */ }) }); onUnmounted(off)
</script>
