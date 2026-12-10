<template>
  <div v-if="o" id="crawl-panel" class="card" style="margin-top:16px">
    <h3>比賽來源 <span class="sub small">系統到公開網頁找比賽公告。抓到的先放進候選清單（只存標題、連結、日期）；按「轉成草稿」才讀那一頁；草稿核准之後才會出現在「找比賽」</span></h3>

    <!-- 第一層：總開關 -->
    <div id="crawl-switch-row" class="switchrow">
      <div><b>總開關：{{ !o.hasContact && !o.enabled ? '還不能使用' : o.enabled ? '開啟中' : '已關閉' }}</b>
        <div id="crawl-note" class="sub small">{{ note }}</div></div>
      <button id="crawl-switch" type="button" class="switch" role="switch" :aria-checked="!!o.enabled" aria-label="比賽抓取總開關" :disabled="!!busy || (!o.hasContact && !o.enabled)" @click="setSwitch(!o.enabled)"></button>
    </div>

    <!-- 貼網址：只讀一頁，任何網站都可以 -->
    <form id="crawl-paste-form" class="paste" @submit.prevent="paste">
      <label for="crawl-paste-url">貼網址：只讀這一頁</label>
      <div class="row"><input id="crawl-paste-url" v-model="pasteUrl" type="url" required maxlength="2000" placeholder="https://…（比賽公告或簡章的網頁）" style="flex:1 1 280px" :disabled="!o.enabled" />
        <button id="crawl-paste" class="btn sm" :disabled="!o.enabled || !!busy">{{ busy === 'paste' ? '讀取中…' : '讀這一頁' }}</button></div>
      <div class="hint">任何網站都可以用，包括還沒取得同意的彙整平台：系統只讀你貼的這一頁。{{ o.aiEnabled ? 'AI 會整理成還沒上架的草稿。' : 'AI 功能沒有開：會把標題與連結帶進人工表單。' }}PDF、圖片與要登入的頁面讀不到。</div>
    </form>

    <!-- 第二層：各來源 -->
    <div class="row between" style="margin-top:20px"><h3 style="margin:0">來源 <span class="sub small">{{ o.sources.length }} 個；每個來源都預設關閉，啟用前要填授權依據</span></h3>
      <button id="crawl-add" type="button" class="btn sm" @click="openForm(null)">新增來源</button></div>

    <div v-for="s in o.sources" :key="s.id" class="src" :data-source="s.name">
      <div class="src-head">
        <div style="min-width:0;flex:1 1 300px">
          <div class="row" style="gap:6px"><b>{{ s.name }}</b><span class="pill">{{ CAT[s.category] }}</span><span class="pill">{{ s.kind === 'RSS' ? 'RSS' : '列表頁' }}</span><span v-if="s.builtin" class="pill">內建</span>
            <span v-if="s.autoFetch" class="pill blue auto-on">每 {{ o.autoHours }} 小時自動抓取</span></div>
          <div class="sub small wrap"><a :href="s.listUrl" target="_blank" rel="noopener">{{ pretty(s.listUrl) }}</a></div>
          <div class="sub small">關鍵字：{{ s.keywords || '不篩選，全部都收' }}<template v-if="s.linkFilter">　連結要含：{{ s.linkFilter }}</template></div>
        </div>
        <div class="src-on"><span class="small strong state">{{ s.enabled ? '啟用中' : '已關閉' }}</span>
          <button type="button" class="switch crawl-enable" role="switch" :aria-checked="!!s.enabled" :aria-label="'啟用來源：' + s.name" :disabled="!!busy || (!s.enabled && !s.canEnable)" @click="setEnabled(s, !s.enabled)"></button></div>
      </div>
      <p class="small line auth" :class="{ urgent: !s.authBasis }">授權依據：{{ s.authBasis ? BASIS[s.authBasis] : '還沒填' }}<template v-if="s.authNote">｜{{ s.authNote }}</template></p>
      <p v-if="s.authBasis === 'CONSENT'" class="small line consent-state">{{ s.consentConfirmedAt ? `已確認取得平台同意：${s.consentBy || '管理員'}，${fmtTime(s.consentConfirmedAt)}` : '還沒按「確認已取得平台同意」' }}</p>
      <p v-if="s.autoFetch" class="small line auto-state">已開啟自動抓取：{{ s.autoFetchBy || '管理員' }}，{{ fmtTime(s.autoFetchAt) }}</p>
      <p v-if="!s.enabled && s.enableBlockedBy" class="small line urgent blocked">不能啟用：{{ s.enableBlockedBy }}</p>
      <p v-if="s.lastFetchAt" class="small line last" :class="{ bad: s.lastStatus !== 'OK' }">上次抓取 {{ fmtTime(s.lastFetchAt) }}：{{ s.lastMessage }}</p>
      <div class="row acts">
        <!-- 兩顆按鈕：先確認取得同意，才能開啟自動抓取 -->
        <button v-if="s.authBasis === 'CONSENT' || !s.authBasis" type="button" class="btn sm white crawl-consent" :disabled="!!busy || !s.canConfirmConsent" @click="consent(s)">{{ s.consentConfirmedAt ? '已確認取得平台同意' : '確認已取得平台同意' }}</button>
        <button type="button" class="btn sm white crawl-auto" :disabled="!!busy || (!s.autoFetch && !s.canAuto)" @click="setAuto(s, !s.autoFetch)">{{ s.autoFetch ? '關閉自動抓取' : '開啟自動抓取' }}</button>
        <!-- 第三層：立即抓取 -->
        <button type="button" class="btn sm crawl-fetch" :disabled="!!busy || !o.enabled || !s.enabled" @click="fetchNow(s)">{{ busy === 'fetch-' + s.id ? '抓取中…' : '立即抓取' }}</button>
        <button type="button" class="btn sm ghost crawl-edit" :disabled="!!busy" @click="openForm(s)">編輯</button>
        <ConfirmButton v-if="!s.builtin" class="crawl-delete" question="刪除這個來源和它的候選清單？" yes="刪除" danger :disabled="!!busy" @confirm="remove(s)">刪除</ConfirmButton>
      </div>
      <p v-if="hintOf(s)" class="hint why">{{ hintOf(s) }}</p>
    </div>

    <!-- 候選清單 -->
    <div class="row between" style="margin-top:22px"><h3 style="margin:0">候選清單 <span class="sub small">只有標題、連結與公告日，還沒讀內文</span></h3>
      <div class="segment"><button id="cand-tab-new" type="button" :class="{ on: tab === 'NEW' }" @click="setTab('NEW')">待處理 {{ o.newCandidates }}</button>
        <button id="cand-tab-drafted" type="button" :class="{ on: tab === 'DRAFTED' }" @click="setTab('DRAFTED')">已轉草稿</button>
        <button id="cand-tab-skipped" type="button" :class="{ on: tab === 'SKIPPED' }" @click="setTab('SKIPPED')">已略過</button></div></div>
    <p v-if="!cands.length" id="cand-empty" class="sub small" style="margin-top:10px">{{ tab === 'NEW' ? '目前沒有待處理的候選。' + (o.enabled ? '到上面啟用中的來源按「立即抓取」。' : '') : '沒有資料。' }}</p>
    <div v-else class="cands">
      <div v-for="c in cands" :key="c.id" class="cand">
        <div class="cand-body"><a :href="c.url" target="_blank" rel="noopener">{{ c.title }}</a>
          <div class="sub small">{{ c.sourceName }}<template v-if="c.publishedOn">　公告日 {{ c.publishedOn }}</template></div></div>
        <div class="row cand-acts">
          <template v-if="c.status === 'NEW'">
            <button type="button" class="btn sm cand-draft" :disabled="!!busy || !o.enabled" @click="draft(c)">{{ busy === 'draft-' + c.id ? '讀取中…' : '轉成草稿' }}</button>
            <button type="button" class="btn sm ghost cand-skip" :disabled="!!busy" @click="decide(c, 'SKIPPED')">略過</button></template>
          <span v-else-if="c.status === 'DRAFTED'" class="pill green">{{ c.competitionId ? '已轉成草稿' : '草稿已刪除' }}</span>
          <button v-else type="button" class="btn sm white cand-restore" :disabled="!!busy" @click="decide(c, 'NEW')">放回待處理</button>
        </div>
      </div>
    </div>

    <!-- 新增、編輯來源 -->
    <Modal v-if="form" :title="form.id ? '編輯來源' : '新增來源'" wide @close="form = null">
      <p class="sub small" style="margin-top:0">通用的讀法：讀這個列表頁（或 RSS），挑出標題含關鍵字的連結放進候選清單。啟用之前要填授權依據；彙整平台要先取得對方同意，沒取得之前只能用「貼網址」。</p>
      <p v-if="form.id" id="cs-reset-note" class="small urgent">改了列表網址、類別或授權依據，先前的同意確認會作廢，來源和自動抓取會一起關掉，要重新確認後再啟用。</p>
      <form id="cs-form" class="formgrid" @submit.prevent="saveSource">
        <div class="field full"><label for="cs-name">來源名稱（必填）</label><input id="cs-name" v-model="form.name" minlength="2" maxlength="80" required placeholder="例：○○大學課外活動組公告" /></div>
        <div class="field"><label for="cs-category">類別</label>
          <select id="cs-category" v-model="form.category" @change="onCategory"><option v-for="(label, k) in CAT" :key="k" :value="k">{{ label }}</option></select></div>
        <div class="field"><label for="cs-kind">讀法</label>
          <select id="cs-kind" v-model="form.kind"><option value="HTML_LIST">列表頁：挑出頁面上的連結</option><option value="RSS">RSS／Atom</option></select></div>
        <div class="field full"><label for="cs-url">{{ form.kind === 'RSS' ? 'RSS 網址' : '列表頁網址' }}（必填）</label><input id="cs-url" v-model="form.listUrl" type="url" maxlength="2000" required placeholder="https://…" /></div>
        <div class="field"><label for="cs-keywords">關鍵字</label><input id="cs-keywords" v-model="form.keywords" maxlength="200" placeholder="競賽,比賽,徵件,徵選,黑客松" />
          <div class="hint">用逗號分開，標題含其中一個才收；留空表示全部都收。</div></div>
        <div v-if="form.kind === 'HTML_LIST'" class="field"><label for="cs-filter">連結要含的文字</label><input id="cs-filter" v-model="form.linkFilter" maxlength="120" placeholder="例：events-list/?id=" />
          <div class="hint">只收網址含這段文字的連結，用來排除選單與頁尾；留空表示同一個網站的連結都算。</div></div>
        <div class="field full"><label for="cs-basis">授權依據</label>
          <select id="cs-basis" v-model="form.authBasis">
            <option value="">還沒確認（不能啟用）</option>
            <option value="OPEN_LICENSE" :disabled="form.category === 'AGGREGATOR'">官方開放宣告（例：政府資料開放授權條款）</option>
            <option value="CONSENT">已取得對方同意</option>
            <option value="TERMS_OK" :disabled="form.category === 'AGGREGATOR'">條款與 robots.txt 檢查通過</option></select>
          <div v-if="form.category === 'AGGREGATOR'" class="hint">彙整平台只接受「已取得對方同意」。</div></div>
        <div class="field full"><label for="cs-note">授權依據的說明{{ form.authBasis ? '（必填）' : '' }}</label>
          <textarea id="cs-note" v-model="form.authNote" maxlength="300" rows="2" :required="!!form.authBasis" :placeholder="NOTE_HINT[form.authBasis || '']"></textarea>
          <div class="hint">寫下日期與對象的單位就好，方便日後查核；不用寫個人的電話或 Email。</div></div>
        <div class="field full"><label for="cs-attr">資料來源標示</label><input id="cs-attr" v-model="form.attribution" maxlength="200" placeholder="例：資料來源：○○大學課外活動組" />
          <div class="hint">從這個來源轉成的比賽，上架後會在比賽頁顯示這一行；寫 {年份} 會換成那一則公告的年份。採政府資料開放授權條款的網站要照條款附件的格式寫：提供機關、年份、資料名稱，加上聲明文字與條款網址。</div></div>
        <div class="full row"><button id="cs-save" class="btn" :disabled="!!busy">儲存</button><button type="button" class="btn white" @click="form = null">取消</button></div>
      </form>
    </Modal>

    <!-- AI 沒有開，或這一頁整理不出來：標題與連結帶進人工表單 -->
    <CompetitionForm v-if="prefill" :comp="prefill.comp" :categories="categories" :tiers="tiers" :hint="prefill.hint" :excerpt="prefill.excerpt" @close="prefill = null" @saved="onPrefillSaved" />
  </div>
</template>
<script setup>
// 比賽抓取（D108 至 D111）：三層按鈕（總開關 → 各來源的開關 → 立即抓取）、兩顆按鈕（確認已取得平台同意 → 開啟自動抓取）、
// 候選清單、貼網址。每顆按鈕能不能按由伺服器決定（canEnable、canAuto…），這裡只照著顯示，並把原因寫在旁邊。
import { ref, computed, onMounted } from 'vue'
import { get, put, post, del } from '../api'
import { store, fmtTime } from '../store'
import { keep } from '../i18n'
import Modal from './Modal.vue'
import ConfirmButton from './ConfirmButton.vue'
import CompetitionForm from './CompetitionForm.vue'
defineProps({ categories: { type: Array, default: () => [] }, tiers: { type: Array, default: () => ['初階', '中階', '進階'] } })
const emit = defineEmits(['changed', 'edit'])
const CAT = { GOV: '政府機關', SCHOOL: '大專校院', PRIVATE: '民間單位', AGGREGATOR: '彙整平台' }
const BASIS = { OPEN_LICENSE: '官方開放宣告', CONSENT: '已取得對方同意', TERMS_OK: '條款與 robots.txt 檢查通過' }
const NOTE_HINT = {
  '': '選了授權依據之後，在這裡寫下根據是什麼',
  OPEN_LICENSE: '例：官網的〈政府網站資料開放宣告〉採政府資料開放授權條款第 1 版，2026-12-10 查閱',
  CONSENT: '例：2026-12-15 以 Email 取得○○大學課外活動組同意，信件留存',
  TERMS_OK: '例：2026-12-10 檢查使用條款沒有禁止自動讀取，robots.txt 沒有排除列表頁',
}
const o = ref(null), cands = ref([]), tab = ref('NEW'), busy = ref(''), pasteUrl = ref(''), form = ref(null), prefill = ref(null)
const note = computed(() => {
  const v = o.value
  if (!v) return ''
  if (!v.hasContact) return '伺服器還沒設定對外抓取的聯絡方式（環境變數 APP_CRAWL_CONTACT）。沒有設定之前，不論開關如何，系統都不會對外讀取任何網站。'
  return v.enabled
    ? `系統會照下面每個來源的設定去讀公開網頁，自我介紹是「${v.userAgent}」：遵守對方的 robots.txt、放慢速度、被拒絕就停，不登入也不處理驗證碼。關掉之後馬上停止所有對外讀取，包括自動抓取。`
    : '系統不會對外讀取任何網站：「立即抓取」「轉成草稿」「貼網址」和自動抓取都停用。已經在候選清單與競賽資料庫裡的資料不受影響。'
})
/** 網址裡的 %XX 還原成中文再顯示（連結本身不變） */
const pretty = (url) => { try { return decodeURI(url) } catch { return url } }
/** 兩顆按鈕為什麼還不能按 */
function hintOf(s) {
  if (!s.authBasis) return '「確認已取得平台同意」：先按「編輯」填授權依據；依據是「已取得對方同意」的來源才需要按這一顆。'
  if (s.authBasis === 'CONSENT' && !s.consentConfirmedAt && !s.canConfirmConsent) return '「確認已取得平台同意」：先按「編輯」寫下哪一天、用什麼方式、取得哪個單位的同意。'
  if (!s.autoFetch && s.autoBlockedBy) return '「開啟自動抓取」：' + s.autoBlockedBy + '。'
  return ''
}
async function load() { o.value = await get('/admin/crawl'); await loadCands() }
async function loadCands() { cands.value = await get('/admin/crawl/candidates?status=' + tab.value) }
async function setTab(t) { tab.value = t; await loadCands() }
/** 一次只做一件事；失敗時重新讀一次狀態（例如來源被自動停用） */
async function run(key, fn) {
  if (busy.value) return
  busy.value = key
  try { await fn() } catch (e) { store.notify(e.message, 'error'); await load().catch(() => {}) } finally { busy.value = '' }
}
const setSwitch = (on) => run('switch', async () => { o.value = await put('/admin/crawl/switch', { on }); store.notify(on ? '比賽抓取已開啟：只有啟用中的來源會被讀取' : '比賽抓取已關閉，系統不再對外讀取', 'success') })
const setEnabled = (s, on) => run('enable-' + s.id, async () => { await put(`/admin/crawl/sources/${s.id}/enabled`, { on }); store.notify(on ? `已啟用：${s.name}` : `已關閉：${s.name}（自動抓取一起關掉）`, 'success'); await load() })
const consent = (s) => run('consent-' + s.id, async () => { const r = await post(`/admin/crawl/sources/${s.id}/consent`); store.notify(`已記錄：${r.consentBy || '你'}確認已取得「${s.name}」的同意。現在可以啟用這個來源`, 'success'); await load() })
const setAuto = (s, on) => run('auto-' + s.id, async () => { await put(`/admin/crawl/sources/${s.id}/auto`, { on }); store.notify(on ? `已開啟自動抓取：${s.name}，每 ${o.value.autoHours} 小時一次` : `已關閉自動抓取：${s.name}`, 'success'); await load() })
const fetchNow = (s) => run('fetch-' + s.id, async () => { const r = await post(`/admin/crawl/sources/${s.id}/fetch`); store.notify(`${s.name}：${r.message}`, 'success'); tab.value = 'NEW'; await load() })
const remove = (s) => run('delete-' + s.id, async () => { await del('/admin/crawl/sources/' + s.id); store.notify(`已刪除：${s.name}`, 'success'); await load() })
const decide = (c, status) => run('cand-' + c.id, async () => { await put('/admin/crawl/candidates/' + c.id, { status }); await load() })
const draft = (c) => run('draft-' + c.id, async () => { await handle(await post(`/admin/crawl/candidates/${c.id}/draft`)) })
const paste = () => run('paste', async () => { await handle(await post('/admin/crawl/paste', { url: pasteUrl.value })); pasteUrl.value = '' })
/** 讀完一頁之後：AI 整理出草稿就打開它讓管理員核對；整理不出來就把標題與連結帶進人工表單 */
async function handle(r) {
  await load()
  if (r.mode === 'DRAFT') {
    store.notify(`已建立草稿「${r.competition.shortName || r.competition.name}」：還沒上架，請對照官方頁面核對後再上架`, 'success')
    emit('changed'); emit('edit', r.competition, { excerpt: r.excerpt, hint: 'AI 從這一頁整理出下面的內容，可能有錯或有漏：請打開官方頁面逐欄核對，再決定要不要上架。' })
  } else prefill.value = { comp: { ...r.prefill, draft: true }, excerpt: r.excerpt, candidateId: r.candidateId ?? null,
    hint: `${r.reason}：標題與連結已經帶入${r.publishedOn ? '（這一則的公告日是 ' + r.publishedOn + '）' : ''}，其餘欄位請打開官方頁面對照填寫；存檔後是還沒上架的草稿。` }
}
async function onPrefillSaved(saved) {
  const cid = prefill.value?.candidateId
  prefill.value = null
  try { if (cid) await put('/admin/crawl/candidates/' + cid, { status: 'DRAFTED', competitionId: saved.id }) } catch (e) { store.notify(e.message, 'error') }
  emit('changed'); await load()
}
function openForm(s) {
  form.value = s ? { id: s.id, name: s.name, category: s.category, kind: s.kind, listUrl: s.listUrl, keywords: s.keywords || '', linkFilter: s.linkFilter || '', authBasis: s.authBasis || '', authNote: s.authNote || '', attribution: s.attribution || '', wasEnabled: s.enabled }
    : { id: null, name: '', category: 'SCHOOL', kind: 'HTML_LIST', listUrl: '', keywords: keep('競賽,比賽,徵件,徵選,黑客松'), linkFilter: '', authBasis: '', authNote: '', attribution: '' }
}
function onCategory() { if (form.value.category === 'AGGREGATOR' && form.value.authBasis && form.value.authBasis !== 'CONSENT') form.value.authBasis = '' }
const saveSource = () => run('save', async () => {
  const f = form.value
  const body = { name: f.name, category: f.category, kind: f.kind, listUrl: f.listUrl, keywords: f.keywords, linkFilter: f.kind === 'HTML_LIST' ? f.linkFilter : null,
    authBasis: f.authBasis || null, authNote: f.authNote, attribution: f.attribution }
  const r = f.id ? await put('/admin/crawl/sources/' + f.id, body) : await post('/admin/crawl/sources', body)
  store.notify(f.id ? (f.wasEnabled && !r.enabled ? `已儲存：${r.name}。列表網址或授權依據改了，來源已經關閉，要重新確認後再啟用` : `已儲存：${r.name}`) : `已新增：${r.name}（預設關閉）`, 'success')
  form.value = null; await load()
})
defineExpose({ load })
onMounted(load)
</script>
<style scoped>
.paste { margin-top: 14px; }
.src { border: 1.5px solid var(--line); border-radius: 15px; padding: 14px 15px; margin-top: 10px; background: var(--paper); }
.src-head { display: flex; flex-wrap: wrap; justify-content: space-between; align-items: flex-start; gap: 10px 16px; }
.src-on { display: flex; align-items: center; gap: 10px; flex: 0 0 auto; min-height: 44px; }
.wrap { overflow-wrap: anywhere; }
.line { margin: 6px 0 0; line-height: 1.6; overflow-wrap: anywhere; }
.last.bad { color: var(--red); font-weight: 700; }
.acts { margin-top: 10px; gap: 8px; }
.why { margin-top: 8px; }
.cands { max-height: 460px; overflow: auto; margin-top: 8px; border-top: 1px solid var(--line); }
.cand { display: flex; flex-wrap: wrap; align-items: center; justify-content: space-between; gap: 8px 14px; padding: 10px 2px; border-bottom: 1px solid var(--line); }
.cand-body { flex: 1 1 260px; min-width: 0; overflow-wrap: anywhere; line-height: 1.6; }
.cand-acts { gap: 6px; flex-wrap: nowrap; }
</style>
