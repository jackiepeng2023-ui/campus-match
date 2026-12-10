import { reactive } from 'vue'
import { get, put, setToken, token, serverNow } from './api'
import { isEn, locale, keep, td, adoptLocale, chosenHere, clearChosen } from './i18n'

// 極簡全域狀態：登入者、參考資料、通知未讀數、對話列表（訊息分頁的紅點由它算）
let reloadTimer = null
export const store = reactive({
  user: null, meta: null, unread: 0, toast: null,
  conversations: [], convLoaded: false, activeConversation: null,
  get unreadMessages() { return this.conversations.reduce((n, c) => n + (c.unread || 0), 0) },
  async loadMe() {
    if (!token()) { this.user = null; return null }
    try { this.user = await get('/me'); this.unread = this.user.unreadNotifications || 0 } catch { this.user = null }
    if (this.user) syncLocale(this.user)
    return this.user
  },
  /** 剛登入或註冊完（使用者資料是登入的回應直接帶回來的，沒有經過 loadMe）：把語言和帳號對齊 */
  syncLocale() { if (this.user) syncLocale(this.user) },
  async loadMeta() { if (!this.meta) this.meta = await get('/meta'); return this.meta },
  async loadConversations() {
    if (!this.user) return []
    try { this.conversations = await get('/conversations'); this.convLoaded = true } catch { /* 下一次事件或輪詢再試 */ }
    return this.conversations
  },
  /** 短時間內來好幾個事件時只重新載入一次 */
  loadConversationsSoon() { clearTimeout(reloadTimer); reloadTimer = setTimeout(() => this.loadConversations(), 150) },
  async refreshUnread() { try { this.unread = (await get('/me/notifications')).unread } catch { /* 不影響畫面 */ } },
  logout() { setToken(null); this.user = null; this.conversations = []; this.convLoaded = false; location.hash = '#/login' },
  notify(message, kind = 'info') { this.toast = { message, kind, id: Date.now() }; setTimeout(() => { if (this.toast && Date.now() - this.toast.id >= 3500) this.toast = null }, 3600) },

  /** WebSocket 推送（或輪詢備援）進來的事件 */
  onRealtime(ev) {
    if (!this.user) return
    if (ev.type === 'message.new') {
      const c = this.conversations.find(x => x.id === ev.conversationId), m = ev.message
      if (!c) return this.loadConversationsSoon()
      c.lastMessage = { id: m.id, kind: m.kind, body: String(m.body || '').replace(/\s+/g, ' ').slice(0, 60), senderId: m.senderId, senderName: m.senderName, createdAt: m.createdAt }
      c.lastMessageAt = m.createdAt
      if (m.senderId !== this.user.id && this.activeConversation !== c.id) c.unread = (c.unread || 0) + 1
      this.conversations = [c, ...this.conversations.filter(x => x !== c)]
    } else if (['conversation.updated', 'engagement.updated', 'team.updated', 'resync', 'poll'].includes(ev.type)) this.loadConversationsSoon()
    if (ev.type === 'notification.new') { this.unread = ev.unread; this.notify(ev.notification.title) }
    if (ev.type === 'resync' || ev.type === 'poll') this.refreshUnread()
  },
})

export const labels = {
  type: { PROJECT: '專題', COMPETITION: '比賽', SHORT_TERM: '短期支援', RESEARCH: '研究協作' },
  status: { DRAFT: '草稿', OPEN: '招募中', FORMED: '已成隊', IN_PROGRESS: '已報名', CLOSING: '結束確認中', CLOSED: '已結束', CANCELLED: '已解散', EXPIRED: '截止未成隊' },
  eng: { PENDING: '等回覆', ACCEPTED: '已成為隊友', DECLINED: '已婉拒', WITHDRAWN: '已取消', EXPIRED: '回覆截止時間已到，自動結束', FULL: '名額已滿，自動結束',
         JOINED_OTHER: '已加入其他隊伍，自動結束', HOURS_FULL: '每週時數已排滿，自動結束', TEAM_CLOSED: '隊伍已停止招募，自動結束' },
  degree: { BACHELOR: '學士', MASTER: '碩士', PHD: '博士' },
  attribution: { AUTHORSHIP: '論文掛名', ACK: '致謝', NONE: '無' },
  level: { CAMPUS: '校內', NATIONAL: '全國', INTERNATIONAL: '國際' },
  rank: { FIRST: '第一名', TOP3: '前三名', HONORABLE: '佳作', FINALIST: '入圍' },
  factor: { S: '技能符合', T: '時間配合', R: '評價', P: '回應率', C: '跨系互補' },
  tier: ['未達初階', '初階', '中階', '進階'],                                   // D53 三階等級（門檻見 /meta 的 levelBands）
  trust: { VERIFIED: '已驗證', COURSE: '修課成績', SELF: '自述' },              // D54 可信狀態
  evidence: { COURSE: '課程', CERTIFICATE: '證照', PORTFOLIO: '作品集', COMPETITION: '競賽', CASE: '結案', SELF: '自評' },
  importance: { CORE: '核心', SUPPORT: '輔助' },
  agent: { PROFILE: '整理技能', COMPETITION: '找比賽', STUDENT: '找隊友', TEACHER: '找老師', ACTION: '擬開隊草稿', TOOL: '其他' },         // AI 助理每一步在做什麼
  stop: { END_TURN: '完成', RULE: '完成', FALLBACK: 'AI 模型連不上，改用固定流程', MAX_STEPS: '步驟太多，先停在這裡', MAX_TOKENS: '回覆太長，後面被截掉', REFUSAL: '這個要求幫不上忙', ERROR: '發生錯誤' },
}
// 申請或邀請的狀態文字。自動結束裡有兩種原因出在加入的那個人身上，要講清楚是誰：隊長看到「對方…」，本人看到「你…」（待改進事項 6-c）
export function engLabel(status, iAmOwner) {
  if (status === 'JOINED_OTHER') return iAmOwner ? '對方已加入其他隊伍，自動結束' : '你已加入其他隊伍，自動結束'
  if (status === 'HOURS_FULL') return iAmOwner ? '對方的每週時數已排滿，自動結束' : '你的每週時數已排滿，自動結束'
  return labels.eng[status] || status
}
export const trustColor = (t) => ({ VERIFIED: 'green', COURSE: 'blue', SELF: 'orange', 已驗證: 'green', 修課成績: 'blue', 自述: 'orange' }[t] || '')
export const tierColor = (t) => ({ 3: 'purple', 2: 'blue', 1: '', 0: '', 進階: 'purple', 中階: 'blue' }[t] || '')
export const statusTag = (st) => ({ OPEN: 'peach', FORMED: 'green', IN_PROGRESS: 'green', CLOSED: 'grey', CANCELLED: 'grey', EXPIRED: 'grey' }[st] || '')
export const bandsText = (bands) => (bands || []).filter(b => !b.degreeGroup || b.degreeGroup === 'BACHELOR').map((b, i, a) => `${td(b.name)} ${b.minScore}–${a[i + 1] ? a[i + 1].minScore - 1 : 100}`).join('、')
export const fmtDate = (s) => s ? String(s).slice(0, 10) : ''
export const fmtTime = (s) => !s ? '' : isEn ? new Date(s).toLocaleString('en-US', { hourCycle: 'h23', month: 'short', day: 'numeric', hour: '2-digit', minute: '2-digit' })
  : new Date(s).toLocaleString('zh-TW', { hour12: false, month: '2-digit', day: '2-digit', hour: '2-digit', minute: '2-digit' })
export const hoursLeft = (s) => s ? Math.max(0, Math.round((new Date(s) - serverNow()) / 36e5)) : 0      // 用伺服器時間算，見 api.js
export const statusColor = (st) => ({ OPEN: 'blue', FORMED: 'green', IN_PROGRESS: 'green', CLOSING: 'orange', CLOSED: 'purple', CANCELLED: 'red', EXPIRED: 'red' }[st] || '')

// ---- 3.1 畫面用的小工具 ----
export const initial = (name) => (name || '?').trim().slice(0, 1)
const MON = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec']
/** 月日。中文 11/30；英文寫 Nov 30（英文的 11/30 有「月/日」「日/月」兩種讀法，不用數字） */
export const monthDay = (m, d) => isEn ? `${MON[m - 1]} ${d}` : `${m}/${d}`
/** 2026-11-30 → 11/30 */
export const md = (s) => { const m = /^\d{4}-(\d{2})-(\d{2})/.exec(String(s || '')); return m ? monthDay(+m[1], +m[2]) : '' }
const WEEK = isEn ? ['Sun', 'Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat'] : keep(['日', '一', '二', '三', '四', '五', '六'])
export const mdw = (s) => {
  const m = /^(\d{4})-(\d{2})-(\d{2})/.exec(String(s || ''))
  if (!m) return ''
  const w = WEEK[new Date(+m[1], +m[2] - 1, +m[3]).getDay()]
  return isEn ? `${w}, ${monthDay(+m[2], +m[3])}` : keep(`${+m[2]}/${+m[3]}（${w}）`)
}
export const leftText = (d) => d == null ? '' : d < 0 ? '已截止' : d === 0 ? '今天截止' : `剩 ${d} 天`
const NUM = keep(['', '一', '二', '三', '四', '五', '六', '七'])
/** 學士三年級 → 三年級；碩士一年級 → 碩一；博士三年級 → 博三。英文：Year 3、Master's Y1、PhD Y3 */
export const grade = (degree, year) => isEn ? (degree === 'MASTER' ? `Master's Y${year}` : degree === 'PHD' ? `PhD Y${year}` : `Year ${year}`)
  : keep(degree === 'MASTER' ? '碩' + (NUM[year] || year) : degree === 'PHD' ? '博' + (NUM[year] || year) : (NUM[year] || year) + '年級')
/** 訊息列表右邊的時間：今天顯示時分，昨天顯示「昨天」，更早顯示月日 */
export const shortTime = (s) => {
  if (!s) return ''
  const d = new Date(s), now = new Date(serverNow()), day = (x) => new Date(x.getFullYear(), x.getMonth(), x.getDate()).getTime()
  const diff = Math.round((day(now) - day(d)) / 864e5)
  if (diff === 0) return clock(d)
  return diff === 1 ? '昨天' : monthDay(d.getMonth() + 1, d.getDate())
}
export const clock = (s) => s ? new Date(s).toLocaleTimeString(isEn ? 'en-GB' : 'zh-TW', { hour12: false, hour: '2-digit', minute: '2-digit' }) : ''      // 兩種語言都是 24 小時制
export const teamSizeText = (min, max) => max === 1 ? '個人賽' : min && max ? (min === max ? `${max} 人` : `${min}–${max} 人`) : max ? `最多 ${max} 人` : min ? `至少 ${min} 人` : '未公告'

/**
 * 語言和帳號對齊（D113）。帳號裡存的語言決定通知信用哪一種語言寫。
 *   這一頁的語言是本人剛剛選的，或帳號還沒存過 → 把這一頁的語言存進帳號；
 *   帳號已經存過、而且和這一頁不同 → 照帳號的，重新載入一次。
 */
function syncLocale(user) {
  if (chosenHere() || !user.locale) {
    clearChosen()
    if (user.locale !== locale) put('/me/locale', { locale }).then(() => { user.locale = locale }).catch(() => { /* 存不進去不影響使用，下次登入再試 */ })
  } else if (user.locale !== locale) adoptLocale(user.locale)
}

// ---- 履歷與合作偏好（個人頁、找同學共用）----
export const PREF = {
  prefTeam: { label: '合作形式', options: { TEAM: '喜歡團隊合作', SOLO: '偏好獨立作業', BOTH: '兩者都可以' } },
  prefComm: { label: '溝通方式', options: { TEXT: '偏好文字溝通', VOICE: '偏好語音溝通', BOTH: '兩者都可以' } },
  prefPlan: { label: '規劃習慣', options: { PLAN: '喜歡先規劃', FLEX: '偏好彈性調整', BOTH: '兩者都可以' } },
}
export const DAYS = ['週一', '週二', '週三', '週四', '週五', '週六', '週日'], PERIODS = ['上午', '中午', '下午', '晚上']
/** 可合作時段的一句話摘要。slots 是「星期-時段」的清單（星期 0–6 一到日、時段 0–3 上午到晚上） */
export function slotSummary(slots) {
  const has = new Set(slots || [])
  if (!has.size) return '尚未設定'
  const take = (keys) => keys.every(k => has.has(k)) && (keys.forEach(k => has.delete(k)), true)
  const parts = []
  if (take([5, 6].flatMap(d => PERIODS.map((_, t) => `${d}-${t}`)))) parts.push('週末整天')
  PERIODS.forEach((name, t) => { if (take([0, 1, 2, 3, 4].map(d => `${d}-${t}`))) parts.push('平日' + name) })
  PERIODS.forEach((name, t) => { if (take([5, 6].map(d => `${d}-${t}`))) parts.push('週末' + name) })
  DAYS.forEach((day, d) => { const ps = PERIODS.filter((_, t) => has.has(`${d}-${t}`)); if (ps.length) parts.push(isEn ? `${day} ${ps.join(', ')}` : keep(day + ps.join('、'))) })
  return parts.length > 4 ? parts.slice(0, 4).join('；') + ` 等 ${(slots || []).length} 個時段` : parts.join('；')
}
/** 系所遠近的白話 */
export const relationText = { CROSS_COLLEGE: '跨學院', CROSS_DEPT: '同學院不同系', SAME_DEPT: '與你同系', SAME_COLLEGE: '與你同學院', OTHER: '跨學院' }
export const medalText = { 1: '金牌推薦', 2: '銀牌推薦', 3: '銅牌推薦' }

