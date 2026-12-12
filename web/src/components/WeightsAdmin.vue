<template>
  <div class="card" id="weights-tuner">
    <div class="row between"><h3 style="margin:0">排序權重調整器 <span class="sub small">五項加起來固定 100%；先預覽名次怎麼變，寫下原因再儲存</span></h3>
      <span class="pill" :class="sum === 100 ? 'green' : 'red'">合計 {{ sum }}%</span></div>
    <div v-if="!st" class="empty">載入中…</div>
    <template v-else>
      <div class="row" style="margin-top:10px;gap:6px;flex-wrap:wrap">
        <span class="small strong">套用組合：</span>
        <button v-for="p in st.presets" :key="p.key" type="button" class="btn tiny white" @click="apply(p.weights)">{{ p.label }}</button>
      </div>
      <table style="margin-top:10px">
        <tr><th>項目</th><th style="width:45%">權重</th><th>%</th><th>鎖定</th></tr>
        <tr v-for="w in st.weights" :key="w.key">
          <td class="small">{{ w.label }}（{{ w.key }}）</td>
          <td><input type="range" min="0" max="100" step="1" :value="next[w.key]" :disabled="locked[w.key]" :aria-label="w.label + ' 的權重'" @input="set(w.key, +$event.target.value)" /></td>
          <td><input type="number" min="0" max="100" step="1" :value="next[w.key]" :disabled="locked[w.key]" style="max-width:70px" :aria-label="w.label + ' 的百分比'" @change="set(w.key, +$event.target.value)" /></td>
          <td><input v-model="locked[w.key]" type="checkbox" :aria-label="'鎖定 ' + w.label" /></td>
        </tr>
      </table>
      <p class="hint small">調一項時，沒有鎖定的其他項目依原本的比例自動補足或扣掉，總和維持 100%。目前存的是：{{ fmt(current) }}。</p>
      <ul v-if="pv && pv.warnings.length" class="small urgent" style="margin:6px 0 0 18px">
        <li v-for="x in pv.warnings" :key="x">{{ x }}</li>
      </ul>

      <div class="row" style="margin-top:12px;gap:8px;flex-wrap:wrap">
        <label class="small" style="margin:0">預覽哪一隊
          <select v-model="roleId" style="max-width:320px" @change="preview">
            <option :value="null">最近的三個招募中職缺</option>
            <option v-for="r in st.roles" :key="r.roleId" :value="r.roleId">{{ r.title }} · {{ r.roleName }}（缺 {{ r.seats }}）</option>
          </select></label>
        <button type="button" class="btn sm secondary" :disabled="busy || sum !== 100" @click="preview">重新預覽</button>
      </div>
      <p v-if="pvError" class="small urgent">{{ pvError }}</p>

      <template v-if="pv">
        <div v-for="r in pv.roles" :key="r.roleId" style="margin-top:12px">
          <div class="row" style="gap:6px;flex-wrap:wrap"><b>{{ r.title }}</b><span class="sub small">{{ r.roleName }} · 通過門檻 {{ r.candidates }} 位</span>
            <span class="pill" :class="r.top1Changed ? 'orange' : 'green'">{{ r.top1Changed ? '第一名換人' : '第一名不變' }}</span>
            <span class="pill">前三名重疊 {{ r.top3Overlap }}／3</span><span class="pill">前十名變動 {{ r.changedTop10 }} 位</span></div>
          <div style="max-height:260px;overflow:auto;margin-top:6px"><table class="small">
            <tr><th>新名次</th><th>原名次</th><th>同學</th><th>新分數</th><th>原分數</th><th v-for="k in KEYS" :key="k">{{ k }}</th></tr>
            <tr v-for="x in r.people" :key="x.userId"><td>{{ x.newRank }}</td><td>{{ x.oldRank }} <span :class="x.oldRank > x.newRank ? 'good' : x.oldRank < x.newRank ? 'urgent' : 'sub'">{{ arrow(x) }}</span></td>
              <td>{{ x.name }} <span class="sub">{{ x.department }}</span></td><td>{{ x.newScore }}</td><td class="sub">{{ x.oldScore }}</td>
              <td v-for="k in KEYS" :key="k" class="sub">{{ x.parts[k].toFixed(2) }}</td></tr>
          </table></div>
        </div>
        <h4 style="margin:14px 0 4px">實際影響力 <span class="sub small">權重 × 這一項在候選人之間的差距（標準差）；大家都一樣的項目，權重再高也拉不開名次</span></h4>
        <table class="small"><tr><th>項目</th><th>標準差</th><th>目前占比</th><th>調整後占比</th></tr>
          <tr v-for="k in KEYS" :key="k"><td>{{ label(k) }}</td><td>{{ pv.influence.next[k].stdev }}</td><td>{{ pct(pv.influence.current[k].share) }}</td><td><b>{{ pct(pv.influence.next[k].share) }}</b></td></tr></table>
        <p v-if="!pv.replay.accepted" class="small sub" style="margin-top:8px">回放：還沒有被核准、而且有推薦快照的同學（這個版本之後的申請與邀請才有快照）。</p>
        <p v-else class="small" style="margin-top:8px">回放：最近 {{ pv.replay.accepted }} 位被核准的同學，在他們那一份推薦快照裡的平均名次
          {{ pv.replay.currentAvgRank ?? '—' }} → <b>{{ pv.replay.nextAvgRank ?? '—' }}</b>；排在前五名的 {{ pv.replay.currentTop5 }} → <b>{{ pv.replay.nextTop5 }}</b> 位。
          <span class="sub">快照只存前 20 名，是近似值。</span></p>
      </template>

      <label class="small" style="margin-top:12px">調整原因（必填，會寫進變更紀錄）<textarea v-model="reason" rows="2" maxlength="300" placeholder="例如：期中評估發現跨系加分太高"></textarea></label>
      <div class="row" style="margin-top:8px;gap:8px">
        <button id="btn-save-weights" type="button" class="btn sm" :disabled="busy || sum !== 100 || !reason.trim() || same" @click="save">儲存權重</button>
        <button type="button" class="btn sm white" :disabled="busy" @click="apply(st.defaults)">還原預設值（{{ fmt(st.defaults) }}）</button>
        <span v-if="same" class="sub small">和目前存的一樣</span>
      </div>

      <h4 style="margin:16px 0 4px">變更紀錄</h4>
      <p v-if="!st.history.length" class="sub small">還沒有調整過。</p>
      <table v-else class="small"><tr><th>時間</th><th>管理員</th><th>調整</th><th>原因</th></tr>
        <tr v-for="h in st.history" :key="h.id"><td>{{ fmtTime(h.createdAt) }}</td><td>{{ h.admin }}</td><td>{{ fmt(JSON.parse(h.old)) }} → {{ fmt(JSON.parse(h.new)) }}</td><td>{{ h.reason }}</td></tr></table>

      <h4 style="margin:16px 0 4px">推薦快照 <span class="sub small">隊長看名單（名單有變才存）、申請、邀請的當下各存一份，只新增不覆蓋</span></h4>
      <p v-if="!st.snapshots.length" class="sub small">還沒有快照。</p>
      <table v-else class="small"><tr><th>時間</th><th>隊伍</th><th>時機</th><th>通過門檻</th><th></th></tr>
        <template v-for="s in st.snapshots" :key="s.id">
          <tr><td>{{ fmtTime(s.createdAt) }}</td><td>{{ s.title }} · {{ s.roleName }}</td><td>{{ TRIGGER[s.trigger] }}</td><td>{{ s.candidates }} 位（存 {{ s.items }} 位）</td>
            <td><button type="button" class="btn tiny white" @click="toggle(s)">{{ open?.id === s.id ? '收起' : '明細' }}</button></td></tr>
          <tr v-if="open?.id === s.id"><td colspan="5">
            <div class="sub small">當時的權重：{{ fmt(pctOf(JSON.parse(open.weights))) }}</div>
            <table class="small"><tr><th>名次</th><th>同學</th><th>分數</th><th v-for="k in KEYS" :key="k">{{ k }}</th></tr>
              <tr v-for="i in open.items" :key="i.userId"><td>{{ i.rank }}</td><td>{{ i.name }} <span class="sub">{{ i.department }}</span></td><td>{{ i.score }}</td>
                <td v-for="k in KEYS" :key="k" class="sub">{{ (JSON.parse(i.breakdown)[k] ?? 0).toFixed(2) }}</td></tr></table>
          </td></tr>
        </template>
      </table>
    </template>
  </div>
</template>
<script setup>
// 權重調整器（FR-26）與推薦快照（FR-23）。規則在伺服器（ranking/WeightTuner.java）：範圍檢查、警告、預覽與存檔都以伺服器為準
import { ref, computed, onMounted } from 'vue'
import { get, post, put } from '../api'
import { store, fmtTime } from '../store'

const KEYS = ['S', 'T', 'R', 'P', 'C']
const TRIGGER = { VIEW: '隊長看名單', APPLY: '申請', INVITE: '邀請' }
const st = ref(null), next = ref({}), locked = ref({}), pv = ref(null), pvError = ref(''), roleId = ref(null), reason = ref(''), busy = ref(false), open = ref(null)
const current = computed(() => Object.fromEntries((st.value?.weights || []).map(w => [w.key, w.percent])))
const sum = computed(() => KEYS.reduce((n, k) => n + (+next.value[k] || 0), 0))
const same = computed(() => KEYS.every(k => next.value[k] === current.value[k]))
const label = (k) => st.value?.weights.find(w => w.key === k)?.label || k
const fmt = (w) => KEYS.map(k => `${k} ${w[k]}`).join('・')
const pct = (x) => Math.round(x * 1000) / 10 + '%'
const pctOf = (w) => Object.fromEntries(KEYS.map(k => [k, Math.round((+w[k] || 0) * 100)]))
const arrow = (x) => x.oldRank > x.newRank ? '↑' + (x.oldRank - x.newRank) : x.oldRank < x.newRank ? '↓' + (x.newRank - x.oldRank) : '—'

/** 調一項：其他沒鎖定的依原本的比例分掉剩下的百分比（整數，最大餘數法），總和維持 100 */
function set(key, value) {
  const others = KEYS.filter(k => k !== key && !locked.value[k])
  const lockedSum = KEYS.filter(k => k !== key && locked.value[k]).reduce((n, k) => n + next.value[k], 0)
  let v = Math.max(0, Math.min(100 - lockedSum, Math.round(+value || 0)))
  if (!others.length) v = 100 - lockedSum
  const rest = 100 - lockedSum - v, base = others.reduce((n, k) => n + next.value[k], 0)
  const raw = others.map(k => base > 0 ? rest * next.value[k] / base : rest / others.length)
  const out = { ...next.value, [key]: v }
  const floors = raw.map(Math.floor)
  let left = rest - floors.reduce((a, b) => a + b, 0)
  others.map((k, i) => [i, raw[i] - floors[i]]).sort((a, b) => b[1] - a[1]).forEach(([i]) => { if (left > 0) { floors[i]++; left-- } })
  others.forEach((k, i) => { out[k] = floors[i] })
  next.value = out
  schedule()
}
function apply(w) { next.value = { ...w }; schedule() }
let timer = null
function schedule() { clearTimeout(timer); timer = setTimeout(preview, 350) }
async function preview() {
  if (sum.value !== 100) return
  pvError.value = ''
  try { pv.value = await post('/admin/weights/preview', { weights: next.value, roleId: roleId.value }) } catch (e) { pvError.value = e.message }
}
async function save() {
  busy.value = true
  try {
    st.value = await put('/admin/weights', { weights: next.value, reason: reason.value.trim() })
    reason.value = ''; store.notify('權重已儲存，推薦名單下次查詢就套用', 'success'); await preview()
  } catch (e) { store.notify(e.message, 'error') } finally { busy.value = false }
}
async function toggle(s) { open.value = open.value?.id === s.id ? null : await get('/admin/snapshots/' + s.id) }
async function load() {
  st.value = await get('/admin/weights')
  next.value = { ...current.value }
  KEYS.forEach(k => { locked.value[k] = false })
  await preview()
}
defineExpose({ load })
onMounted(load)
</script>
