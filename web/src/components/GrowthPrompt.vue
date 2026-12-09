<template>
  <section class="card">
    <h3>AI 成長建議</h3>
    <p class="sub small">先填成長目標與想問的問題，再選一種方式。兩種方式平台都不保存內容與回答。</p>
    <div class="grid grid-2" style="gap:12px">
      <div class="field" style="margin:0"><label for="gp-goal">成長目標</label><input id="gp-goal" v-model="goal" :maxlength="st ? st.maxGoal : 200" placeholder="例：畢業後成為前端工程師" /></div>
      <div class="field" style="margin:0"><label for="gp-q">我想問的問題</label><input id="gp-q" v-model="question" :maxlength="st ? st.maxQuestion : 500" placeholder="例：下學期該補什麼、該參加哪種比賽？" /></div>
    </div>
    <p v-if="!ready" class="hint">兩格都填了才能繼續。請不要寫別人的姓名或聯絡方式。</p>

    <!-- 方式一：請 AI 回答（系統代送階級版；每一次送出前都要本人確認） -->
    <div id="ga-box" class="way">
      <div class="row between"><h4 style="margin:0">方式一：請 AI 回答</h4>
        <span v-if="st && st.available" id="ga-left" class="tag">今天還能問 {{ st.left }} 次</span></div>
      <p v-if="!st" class="sub small">確認中…</p>
      <p v-else-if="st.reason === 'NO_CONSENT'" id="ga-off" class="sub small">你還沒開啟「AI 助理使用外部語言模型」的同意，所以這裡不會把資料送到外部的 AI。要用的話先到<router-link to="/account?tab=settings">帳號設定</router-link>開啟；不開啟也可以用方式二自己複製去貼。</p>
      <p v-else-if="!st.available" id="ga-off" class="sub small">{{ st.reason === 'SWITCH_OFF' ? '管理員把 AI 功能關掉了' : '這個環境沒有接上 AI' }}，請用方式二自己複製去貼。</p>
      <template v-else>
        <p class="sub small">系統只送「階級版」的資料：不含姓名、學號、Email、技能分數與修課成績。按下按鈕後會先列出這一次要送出的全部內容，你按「同意並送出」才會送。</p>
        <fieldset class="picks"><legend class="small strong">要帶哪些資料（目標與問題一定會帶）</legend>
          <label v-for="s in st.sections" :key="s.key" class="pick"><input :id="'ga-sec-' + s.key" v-model="picked" type="checkbox" :value="s.key" /> {{ s.label }}</label>
        </fieldset>
        <div class="row" style="margin-top:10px"><button id="ga-ask" type="button" class="btn sm" :disabled="busy || !ready || st.left <= 0" @click="ask">請 AI 回答</button>
          <span v-if="st.left <= 0" class="hint" style="margin:0">今天的 {{ st.dailyLimit }} 次用完了，明天再問；現在可以用方式二。</span></div>
      </template>
      <div v-if="answer" id="ga-answer" class="answer-box" role="status">
        <div class="row between"><span class="tag yellow">{{ answer.label }}</span><button type="button" class="btn sm white" @click="copyText(answer.answer, '回答已複製')">複製回答</button></div>
        <div class="answer" style="margin-top:8px">{{ answer.answer }}</div>
        <p v-if="answer.truncated" class="small urgent" style="margin:8px 0 0">回答太長，後面被截斷了。可以把問題問得更具體再問一次。</p>
        <p class="sub small" style="margin:8px 0 0">這段回答沒有保存，離開這一頁就不見了；需要的話先複製起來。AI 不會更動你的任何資料。</p>
      </div>
    </div>

    <!-- 方式二：自己複製去貼（完整版；平台不送出） -->
    <div class="way">
      <h4 style="margin:0">方式二：自己複製去貼</h4>
      <p class="sub small">由系統從你的資料組出完整的 Prompt（含分數與修課成績，只有你自己看得到），預覽、刪改後貼到你自己選的 AI。平台不會替你送出。</p>
      <p v-if="fallback" id="gp-fallback" class="small urgent">{{ fallback }}</p>
      <div class="row"><button id="gp-gen" type="button" class="btn sm white" :disabled="busy || !ready" @click="gen">產生 Prompt</button></div>
      <div v-if="prompt" style="margin-top:14px">
        <p class="small urgent">{{ notice }}</p>
        <label for="gp-text">Prompt（可以直接改）</label>
        <textarea id="gp-text" v-model="prompt" rows="14" style="font-family:ui-monospace,Menlo,monospace;font-size:12.5px"></textarea>
        <div class="row" style="margin-top:10px"><button type="button" class="btn sm" @click="copyText(prompt, '已複製，貼到你選的 AI 就可以')">複製到剪貼簿</button>
          <span class="sub small">貼到：</span>
          <a v-for="a in targets" :key="a.name" class="btn tiny white" :href="a.url" target="_blank" rel="noopener">{{ a.name }}</a></div>
      </div>
    </div>

    <!-- 每一次送出前的確認：列出這一次會送出的內容，同意才送 -->
    <Modal v-if="confirm" title="送出前請確認" wide @close="cancel">
      <div id="ga-confirm">
        <p style="margin-top:0">按「同意並送出」之後，下面這段內容會傳到 <b>{{ confirm.recipient }}</b>，由模型 {{ confirm.model }} 回答。這是這一次要送出的全部內容。</p>
        <ul class="tight small">
          <li>會送：{{ [...confirm.sections.map(s => s.label), '你寫的成長目標與問題'].join('、') }}。</li>
          <li>不會送：{{ confirm.notSent.join('、') }}。</li>
          <li v-if="confirm.masked" id="ga-masked">你寫的文字裡有 {{ confirm.masked }} 處姓名或聯絡方式，已經換成代號。</li>
          <li>平台不保存這段內容與 AI 的回答，只記錄你這一次同意的時間、帶了哪幾段，以及用量。</li>
          <li>今天還能問 {{ confirm.left }} 次（每天 {{ confirm.dailyLimit }} 次）。</li>
        </ul>
        <label for="ga-content" style="margin-top:12px">這一次會送出的內容</label>
        <pre id="ga-content" class="prompt whole">{{ confirm.text }}</pre>
        <details class="small" style="margin-top:8px"><summary>另外固定附上的指示（不含你的資料）</summary><pre class="prompt whole" style="margin-top:6px">{{ confirm.system }}</pre></details>
        <p class="sub small" style="margin-top:12px">不同意就按「取消」：什麼都不會送出，你還是可以用方式二自己複製去貼。</p>
        <div class="row ga-actions">
          <button id="ga-agree" type="button" class="btn" :disabled="sending" @click="send">{{ sending ? 'AI 回答中，請稍等…' : '同意並送出' }}</button>
          <button id="ga-cancel" type="button" class="btn white" :disabled="sending" @click="cancel">取消</button>
        </div>
      </div>
    </Modal>
  </section>
</template>
<script setup>
// AI 成長建議（D103）：兩種方式並存。
// 方式一「請 AI 回答」：要先有「AI 助理使用外部語言模型」的同意；後端只送階級版，每一次送出前都先預覽內容、本人按「同意並送出」才送；
// AI 關閉、沒有金鑰、沒有同意或呼叫失敗時退回方式二。
// 方式二「自己複製去貼」：後端只組字串，不呼叫任何外部服務（原本的 D84）。兩種方式都不保存內容。
import { ref, computed, onMounted } from 'vue'
import { get, post } from '../api'
import { store } from '../store'
import Modal from './Modal.vue'
const goal = ref(''), question = ref(''), prompt = ref(''), notice = ref(''), busy = ref(false), fallback = ref('')
const st = ref(null), picked = ref([]), confirm = ref(null), sending = ref(false), answer = ref(null)
const ready = computed(() => !!goal.value.trim() && !!question.value.trim())
const targets = [{ name: 'Claude', url: 'https://claude.ai/new' }, { name: 'ChatGPT', url: 'https://chatgpt.com/' }, { name: 'Gemini', url: 'https://gemini.google.com/' },
  { name: 'Grok', url: 'https://grok.com/' }, { name: 'Perplexity', url: 'https://www.perplexity.ai/' }]
const body = () => ({ goal: goal.value, question: question.value, sections: picked.value })

async function loadStatus(first) {
  try { st.value = await get('/me/growth-advice/status'); if (first) picked.value = st.value.sections.map(s => s.key) }
  catch { st.value = { available: false, reason: 'NO_KEY', sections: [] } }
}
/** 第一步：只向後端要「這一次會送出的內容」，還沒有任何東西送到外部 */
async function ask() {
  busy.value = true; fallback.value = ''
  try { confirm.value = await post('/me/growth-advice/preview', body()) }
  catch (e) { store.notify(e.message, 'error'); if (['LLM_DISABLED', 'NO_CONSENT'].includes(e.code)) await loadStatus() }
  finally { busy.value = false }
}
function cancel() { if (!sending.value) confirm.value = null }
/** 第二步：本人按了「同意並送出」。帶回預覽時的指紋，後端確認內容沒有變才送 */
async function send() {
  sending.value = true
  try {
    const r = await post('/me/growth-advice', { ...body(), digest: confirm.value.digest })
    answer.value = r; confirm.value = null
    st.value = { ...st.value, left: r.left, usedToday: r.usedToday }
  } catch (e) {
    if (e.code === 'CONTENT_CHANGED') {          // 資料在這中間更新了：換上新的內容，請本人再看一次
      store.notify(e.message, 'error')
      try { confirm.value = await post('/me/growth-advice/preview', body()) } catch { confirm.value = null }
    } else {
      confirm.value = null; store.notify(e.message, 'error')
      await loadStatus()
      if (['LLM_DISABLED', 'NO_CONSENT', 'LLM_FAILED', 'LLM_NO_ANSWER', 'DAILY_LIMIT'].includes(e.code)) {      // 退回複製的方式：先把 Prompt 產生好
        fallback.value = e.message + '已經幫你把 Prompt 產生好了。'
        await gen()
      }
    }
  } finally { sending.value = false }
}
async function gen() {
  busy.value = true
  try { const r = await post('/me/growth-prompt', { goal: goal.value, question: question.value }); prompt.value = r.prompt; notice.value = r.notice }
  catch (e) { store.notify(e.message, 'error') } finally { busy.value = false }
}
async function copyText(text, done) {
  try { await navigator.clipboard.writeText(text); store.notify(done, 'success') }
  catch { store.notify('瀏覽器不允許自動複製，請手動選取文字複製', 'error') }
}
onMounted(() => loadStatus(true))
</script>
<style scoped>
.way { margin-top: 18px; padding-top: 16px; border-top: 1.5px solid var(--line); display: grid; gap: 8px; }
.way p { margin: 0; }
.picks { border: 0; padding: 0; margin: 4px 0 0; display: flex; flex-wrap: wrap; gap: 6px 18px; align-items: center; }
.picks legend { padding: 0; margin-bottom: 6px; }
.pick { display: inline-flex; align-items: center; gap: 6px; margin: 0; font-weight: 600; min-height: 32px; cursor: pointer; }
.pick input { width: 18px; height: 18px; min-height: 0; flex: 0 0 18px; }
/* 確認視窗：內容整段列出來（不另外捲），兩個按鈕固定在視窗底部，捲到哪裡都按得到 */
.prompt.whole { max-height: none; overflow: visible; overflow-wrap: anywhere; }
.ga-actions { position: sticky; bottom: -25px; background: #fff; padding: 12px 0 25px; margin: 4px 0 -25px; border-top: 1.5px solid var(--line); }      /* 25px 是視窗的內距：按鈕列要蓋到視窗底 */
@media (max-width: 760px) { .ga-actions { bottom: -18px; padding-bottom: 18px; margin-bottom: -18px; } }
.answer-box { margin-top: 8px; border: 1.5px solid var(--line); border-radius: 15px; padding: 14px 16px; background: var(--paper); }
</style>
