<template>
  <Modal :title="comp.id ? '編輯比賽' : '新增比賽'" wide @close="$emit('close')">
    <p v-if="pendingSubmission" id="cf-pending" class="small urgent" style="margin-top:0">學生投稿{{ comp.submittedBy ? '（' + comp.submittedBy + '）' : '' }}：請對照官方公告核對每一欄、補上需要的技能，再勾「上架」儲存；投稿的同學會收到通知。</p>
    <p v-else class="sub small" style="margin-top:0">每一欄以主辦單位的官方公告為準。只記比賽的公開資訊與官方連結，不記聯絡人的姓名、電話或 Email。</p>
    <div v-if="hint || excerpt" id="cf-prefill" class="hintbar">
      {{ hint }}
      <details v-if="excerpt" style="margin-top:6px"><summary>這一頁讀到的文字（對照用，不會儲存；Email 與電話已經遮掉）</summary><pre id="cf-excerpt" class="prompt" style="max-height:220px;margin-top:6px">{{ excerpt }}</pre></details>
    </div>
    <form id="cf-form" class="formgrid" @submit.prevent="save">
      <div class="field full"><label for="cf-name">比賽名稱（必填）</label><input id="cf-name" v-model="f.name" maxlength="160" required /></div>
      <div class="field"><label for="cf-short">簡稱</label><input id="cf-short" v-model="f.shortName" maxlength="60" placeholder="清單上顯示的名稱，可留空" /></div>
      <div class="field"><label for="cf-org">主辦單位</label><input id="cf-org" v-model="f.organizer" maxlength="200" /></div>
      <div class="field"><label for="cf-cat">領域</label><input id="cf-cat" v-model="f.category" maxlength="20" list="cf-cats" placeholder="例：AI 與資料" />
        <datalist id="cf-cats"><option v-for="c in categories" :key="c" :value="c" /></datalist></div>
      <div class="field"><label for="cf-level">層級</label>
        <select id="cf-level" v-model="f.level"><option value="CAMPUS">校內</option><option value="NATIONAL">全國</option><option value="INTERNATIONAL">國際</option></select></div>
      <div class="field"><label for="cf-url">官方網站與報名網址</label><input id="cf-url" v-model="f.url" type="url" maxlength="500" placeholder="https://…" /></div>
      <div class="field"><label for="cf-source">資料來源網址（查證用）</label><input id="cf-source" v-model="f.sourceUrl" type="url" maxlength="500" placeholder="https://…" /></div>
      <div class="field full"><label for="cf-attr">資料來源標示</label><input id="cf-attr" v-model="f.attribution" maxlength="200" placeholder="例：資料來源：教育部全球資訊網（政府資料開放授權條款－第 1 版）" />
        <div class="hint">有填的話會顯示在比賽頁。從採開放授權的網站取得的資料要註明出處；自己從官方公告整理的可以留空。</div></div>
      <div class="field full"><label for="cf-desc">簡介</label><textarea id="cf-desc" v-model="f.description" maxlength="600" rows="3"></textarea></div>
      <div class="field"><label for="cf-deadline">報名截止日</label><input id="cf-deadline" v-model="f.applyDeadline" type="date" /></div>
      <div class="field"><label for="cf-event">比賽日</label><input id="cf-event" v-model="f.eventDate" type="date" /></div>
      <div class="field"><label for="cf-min">每隊人數下限</label><input id="cf-min" v-model.number="f.teamMin" type="number" min="1" max="50" placeholder="公告沒寫就留空" /></div>
      <div class="field"><label for="cf-max">每隊人數上限</label><input id="cf-max" v-model.number="f.teamMax" type="number" min="1" max="50" placeholder="公告沒寫就留空" /></div>
      <div class="field"><label for="cf-adv">指導老師</label>
        <select id="cf-adv" v-model="f.advisor"><option value="">公告沒有註明</option><option value="yes">需要</option><option value="no">不需要</option></select></div>
      <div class="field"><span class="lbl">可以報名的學制</span>
        <div class="row" style="gap:6px 16px"><label v-for="d in DEGREES" :key="d.key" class="pick"><input v-model="f.degrees" type="checkbox" :value="d.key" /> {{ d.label }}</label></div></div>
      <div class="field full"><label for="cf-elig">資格說明</label><input id="cf-elig" v-model="f.eligibilityNote" maxlength="300" placeholder="例：限在學學生，每隊至少一位大學部" /></div>
      <div class="field"><label for="cf-sched">時程說明</label><input id="cf-sched" v-model="f.scheduleNote" maxlength="200" /></div>
      <div class="field"><label for="cf-prize">獎項</label><input id="cf-prize" v-model="f.prize" maxlength="300" /></div>

      <div class="field full">
        <span class="lbl">需要的技能（至少一項核心技能）</span>
        <table v-if="f.skills.length" class="skills"><tr v-for="(s, i) in f.skills" :key="i">
          <td><select v-model.number="s.skillId" :aria-label="'第 ' + (i + 1) + ' 項技能'"><option :value="null">選擇技能…</option>
            <optgroup v-for="(list, cat) in groups" :key="cat" :label="cat"><option v-for="sk in list" :key="sk.id" :value="sk.id">{{ sk.name }}</option></optgroup></select></td>
          <td><select v-model.number="s.minLevel" aria-label="最低階級"><option v-for="n in [1, 2, 3]" :key="n" :value="n">至少{{ tiers[n - 1] }}</option></select></td>
          <td><select v-model="s.importance" aria-label="重要性"><option value="CORE">核心</option><option value="SUPPORT">輔助</option></select></td>
          <td><button type="button" class="btn tiny white" @click="f.skills.splice(i, 1)">移除</button></td></tr></table>
        <button id="cf-skill-add" type="button" class="btn sm white" style="margin-top:6px" @click="f.skills.push({ skillId: null, minLevel: 2, importance: 'CORE' })">＋ 加一項技能</button>
      </div>

      <div class="full switchrow">
        <div><b>上架</b><div class="sub small">上架之後，學生在「找比賽」看得到，也可以用它開隊；沒有上架的只有管理員看得到。</div></div>
        <button id="cf-approved" type="button" class="switch" role="switch" :aria-checked="f.approved" aria-label="上架" @click="f.approved = !f.approved"></button>
      </div>
      <div class="full row"><button id="cf-save" class="btn" :disabled="busy">儲存</button><button type="button" class="btn white" @click="$emit('close')">取消</button></div>
    </form>
  </Modal>
</template>
<script setup>
// 管理員手動新增、編輯比賽（D104）；學生投稿的比賽也在這裡核對、補技能後上架（D105）
import { reactive, ref, computed } from 'vue'
import { post, put } from '../api'
import { store } from '../store'
import Modal from './Modal.vue'
const props = defineProps({ comp: { type: Object, required: true }, categories: { type: Array, default: () => [] }, tiers: { type: Array, default: () => ['初階', '中階', '進階'] },
  hint: { type: String, default: '' }, excerpt: { type: String, default: '' } })       // 比賽抓取帶進來的：提醒要對照官方頁面、那一頁讀到的文字（D110）
const emit = defineEmits(['close', 'saved'])
const DEGREES = [{ key: 'BACHELOR', label: '學士' }, { key: 'MASTER', label: '碩士' }, { key: 'PHD', label: '博士' }]
const c = props.comp
const pendingSubmission = c.reviewStatus === 'PENDING'
const f = reactive({
  name: c.name || '', shortName: c.shortName && c.shortName !== c.name ? c.shortName : '', organizer: c.organizer || '', category: c.category || '', level: c.level || 'NATIONAL',
  url: c.url || '', sourceUrl: c.sourceUrl || '', attribution: c.attribution || '', description: c.description || '', applyDeadline: c.applyDeadline || '', eventDate: c.eventDate || '',
  teamMin: c.teamMin ?? null, teamMax: c.teamMax ?? null, advisor: c.advisorRequired === true ? 'yes' : c.advisorRequired === false ? 'no' : '',
  degrees: c.eligibleDegrees ? [...c.eligibleDegrees] : ['BACHELOR', 'MASTER', 'PHD'], eligibilityNote: c.eligibilityNote || '', scheduleNote: c.scheduleNote || '', prize: c.prize || '',
  skills: (c.skills || []).map(s => ({ skillId: s.skillId, minLevel: s.minLevel, importance: s.importance })),
  approved: c.id ? (pendingSubmission ? false : !!c.approved) : !c.draft,      // 等審核的投稿、從網頁帶進來的草稿預設不上架，核對完自己打開
})
const busy = ref(false)
const groups = computed(() => { const g = {}; for (const s of store.meta?.skills || []) (g[s.category] ||= []).push(s); return g })
const num = (v) => v === '' || v == null || Number.isNaN(v) ? null : v
async function save() {
  const skills = f.skills.filter(s => s.skillId)
  if (!skills.some(s => s.importance === 'CORE')) return store.notify('至少要有一項核心技能', 'error')
  busy.value = true
  try {
    const body = { name: f.name, shortName: f.shortName, organizer: f.organizer, category: f.category, level: f.level, url: f.url, sourceUrl: f.sourceUrl, attribution: f.attribution, description: f.description,
      applyDeadline: f.applyDeadline || null, eventDate: f.eventDate || null, teamMin: num(f.teamMin), teamMax: num(f.teamMax),
      advisorRequired: f.advisor === 'yes' ? true : f.advisor === 'no' ? false : null, eligibleDegrees: f.degrees, eligibilityNote: f.eligibilityNote, scheduleNote: f.scheduleNote, prize: f.prize,
      approved: f.approved, skills }
    const r = c.id ? await put('/admin/competitions/' + c.id, body) : await post('/admin/competitions', body)
    store.notify(c.id ? `已儲存：${r.shortName || r.name}${f.approved ? '（上架中）' : '（未上架）'}` : `已新增：${r.shortName || r.name}${f.approved ? '' : '（草稿，還沒上架）'}`, 'success')
    emit('saved', r)
  } catch (e) { store.notify(e.message, 'error') } finally { busy.value = false }
}
</script>
<style scoped>
.lbl { display: block; font-size: 13px; font-weight: 800; margin-bottom: 5px; }
.pick { display: inline-flex; align-items: center; gap: 6px; margin: 0; font-weight: 600; min-height: 32px; cursor: pointer; }
.pick input { width: 18px; height: 18px; min-height: 0; flex: 0 0 18px; }
.skills { width: 100%; border-collapse: collapse; } .skills td { padding: 3px 6px 3px 0; } .skills td:last-child { width: 1%; white-space: nowrap; padding-right: 0; }
</style>
