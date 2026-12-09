<template>
  <Modal title="投稿比賽" wide @close="$emit('close')">
    <p class="sub small" style="margin-top:0">清單裡沒有的比賽可以投稿。管理員會對照官方公告、補上需要的技能，<b>核准之後</b>才會出現在「找比賽」，也才能用它開隊。只填比賽的公開資訊與官方網址，不要填聯絡人的姓名、電話或 Email。</p>
    <form id="sc-form" class="formgrid" @submit.prevent="send">
      <div class="field full"><label for="sc-name">比賽名稱（必填）</label><input id="sc-name" v-model="f.name" maxlength="160" required placeholder="照官方公告的全名" /></div>
      <div class="field full"><label for="sc-url">官方網址（必填）</label><input id="sc-url" v-model="f.url" type="url" maxlength="500" required placeholder="https://…" />
        <div class="hint">主辦單位公告或報名頁的網址，管理員要用它核對。</div></div>
      <div class="field"><label for="sc-org">主辦單位</label><input id="sc-org" v-model="f.organizer" maxlength="200" /></div>
      <div class="field"><label for="sc-deadline">報名截止日</label><input id="sc-deadline" v-model="f.applyDeadline" type="date" /></div>
      <div class="field"><label for="sc-min">每隊人數下限</label><input id="sc-min" v-model.number="f.teamMin" type="number" min="1" max="50" placeholder="公告沒寫就留空" /></div>
      <div class="field"><label for="sc-max">每隊人數上限</label><input id="sc-max" v-model.number="f.teamMax" type="number" min="1" max="50" placeholder="公告沒寫就留空" /></div>
      <div class="field"><label for="sc-adv">指導老師</label>
        <select id="sc-adv" v-model="f.advisor"><option value="">公告沒有註明</option><option value="yes">需要</option><option value="no">不需要</option></select></div>
      <div class="field"><label for="sc-cat">領域</label>
        <select id="sc-cat" v-model="f.category"><option value="">不確定，請管理員判斷</option><option v-for="c in categories" :key="c" :value="c">{{ c }}</option></select></div>
      <div class="field full"><label for="sc-desc">簡介（選填）</label><textarea id="sc-desc" v-model="f.description" maxlength="600" rows="3" placeholder="這場比賽在比什麼、適合誰參加。"></textarea></div>
      <div class="full row">
        <button id="sc-send" class="btn" :disabled="busy || atLimit">送出投稿</button>
        <span v-if="mine" id="sc-quota" class="hint" style="margin:0">{{ atLimit ? `你有 ${mine.pending} 筆投稿還在等審核（最多 ${mine.limit} 筆），等管理員處理完再投。` : `等審核中 ${mine.pending}／${mine.limit} 筆。` }}</span>
      </div>
    </form>

    <h3 style="margin:22px 0 8px">我投稿的比賽</h3>
    <p v-if="!mine" class="sub small">載入中…</p>
    <p v-else-if="!mine.items.length" id="sc-none" class="sub small">還沒有投稿過。</p>
    <div v-for="s in mine ? mine.items : []" :key="s.id" class="listrow sub-row">
      <div class="body">
        <div><span class="strong">{{ s.name }}</span> <span class="tag state" :class="tagOf(s.status)">{{ labelOf(s.status) }}</span></div>
        <div class="sub small">{{ fmtTime(s.submittedAt) }} 投稿<template v-if="s.applyDeadline"> · 報名截止 {{ md(s.applyDeadline) }}</template> · <a :href="s.url" target="_blank" rel="noopener">官方網址</a></div>
        <p v-if="s.status === 'REJECTED' && s.note" class="small urgent" style="margin:4px 0 0">沒有通過的原因：{{ s.note }}</p>
      </div>
      <router-link v-if="s.status === 'APPROVED'" :to="'/competitions/' + s.id" class="btn sm white" @click="$emit('close')">看這場比賽</router-link>
      <ConfirmButton v-else-if="s.status === 'PENDING'" question="收回這筆投稿？" yes="收回" :disabled="busy" @confirm="withdraw(s)">收回</ConfirmButton>
      <button v-else-if="s.status === 'REJECTED'" type="button" class="btn sm white" @click="refill(s)">改好再投</button>
    </div>
  </Modal>
</template>
<script setup>
// 學生投稿比賽（D105）：送出後是「等待審核」，管理員核准才上架、才能開隊；退回時這裡看得到原因，可以改好再投。
import { ref, reactive, computed, onMounted } from 'vue'
import { get, post, del } from '../api'
import { store, md, fmtTime } from '../store'
import Modal from './Modal.vue'
import ConfirmButton from './ConfirmButton.vue'
defineProps({ categories: { type: Array, default: () => [] } })
defineEmits(['close'])
const blank = () => ({ name: '', url: '', organizer: '', applyDeadline: '', teamMin: null, teamMax: null, advisor: '', category: '', description: '' })
const f = reactive(blank()), mine = ref(null), busy = ref(false)
const atLimit = computed(() => !!mine.value && mine.value.pending >= mine.value.limit)
const labelOf = (s) => ({ PENDING: '等待審核', APPROVED: '已上架', REJECTED: '沒有通過', OFF: '已下架' }[s] || s)
const tagOf = (s) => ({ PENDING: 'yellow', APPROVED: 'green', REJECTED: 'red', OFF: 'grey' }[s] || '')
const num = (v) => v === '' || v == null || Number.isNaN(v) ? null : v
async function load() { try { mine.value = await get('/me/competition-submissions') } catch (e) { store.notify(e.message, 'error') } }
async function send() {
  busy.value = true
  try {
    await post('/me/competition-submissions', { name: f.name, url: f.url, organizer: f.organizer, applyDeadline: f.applyDeadline || null, teamMin: num(f.teamMin), teamMax: num(f.teamMax),
      advisorRequired: f.advisor === 'yes' ? true : f.advisor === 'no' ? false : null, category: f.category || null, description: f.description })
    Object.assign(f, blank()); await load()
    store.notify('投稿送出了，管理員審核後會通知你', 'success')
  } catch (e) { store.notify(e.message, 'error') } finally { busy.value = false }
}
async function withdraw(s) {
  busy.value = true
  try { await del('/me/competition-submissions/' + s.id); await load(); store.notify('已收回投稿', 'success') }
  catch (e) { store.notify(e.message, 'error') } finally { busy.value = false }
}
/** 退回過的投稿：把原本填的帶回表單，改好再送一次 */
function refill(s) {
  Object.assign(f, blank(), { name: s.name, url: s.url, organizer: s.organizer || '', applyDeadline: s.applyDeadline || '', teamMin: s.teamMin, teamMax: s.teamMax })
  document.getElementById('sc-name')?.focus()
}
onMounted(load)
</script>
