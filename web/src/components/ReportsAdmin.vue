<template>
  <div class="card" id="reports-admin">
    <div class="row between"><h3 style="margin:0">檢舉處理 <span class="sub small">只看得到被檢舉的那一則訊息，看不到整段對話；處理、停權都會寫進操作紀錄</span></h3>
      <div class="segment"><button v-for="f in FILTERS" :key="f.key" :class="{ on: filter === f.key }" @click="filter = f.key; load()">{{ f.label }}</button></div></div>
    <p v-if="!reports.length" class="sub small" style="margin-top:10px">{{ filter === 'OPEN' ? '沒有待處理的檢舉。' : '沒有資料。' }}</p>
    <div v-for="r in reports" :key="r.id" class="nitem" style="margin-top:10px;align-items:flex-start">
      <div class="body" style="min-width:0">
        <div class="row" style="gap:6px;flex-wrap:wrap"><span class="pill" :class="r.status === 'OPEN' ? 'orange' : ''">{{ STATUS[r.status] }}{{ r.action ? '・' + ACTION[r.action] : '' }}</span>
          <b>{{ REASON[r.reason] }}</b><span class="sub small">{{ fmtTime(r.createdAt) }} · 檢舉人 {{ r.reporter }}</span></div>
        <div class="small" style="margin-top:4px">傳訊息的人：<b>{{ r.sender || '（已刪除帳號）' }}</b> <span class="sub">{{ r.senderDepartment }}</span>
          <span v-if="r.senderSuspended" class="pill red">停權中</span>
          <span class="sub"> · 被檢舉 {{ r.senderReports }} 次、成立 {{ r.senderActioned }} 次{{ r.sameMessageReports > 1 ? ` · 這一則有 ${r.sameMessageReports} 人檢舉` : '' }}</span></div>
        <p class="bubble small" style="margin:6px 0;white-space:pre-wrap">{{ r.messageBody || '（內容已清除）' }}</p>
        <div class="sub small">訊息時間 {{ fmtTime(r.messageAt) }}{{ r.messageRemoved ? ' · 已從對話移除' : '' }}{{ r.note ? ' · 補充說明：' + r.note : '' }}</div>
        <div v-if="r.status !== 'OPEN'" class="sub small">{{ r.handler }} 於 {{ fmtTime(r.handledAt) }} 處理{{ r.handlerNote ? '：' + r.handlerNote : '' }}</div>
        <div v-else class="row" style="margin-top:8px;gap:6px;flex-wrap:wrap">
          <input v-model="notes[r.id]" placeholder="處理說明（停權時必填，會寄給對方）" maxlength="200" style="max-width:320px" />
          <button type="button" class="btn sm white" :disabled="busy" @click="resolve(r, 'DISMISS')">不成立</button>
          <button type="button" class="btn sm" :disabled="busy" @click="resolve(r, 'REMOVE')">移除訊息</button>
          <button type="button" class="btn sm danger" :disabled="busy || !(notes[r.id] || '').trim()" @click="resolve(r, 'SUSPEND')">移除並停權</button>
        </div>
      </div>
    </div>

    <h4 style="margin:18px 0 6px">停權名單</h4>
    <p v-if="!suspended.length" class="sub small">沒有停權中的帳號。</p>
    <table v-else class="small"><tr><th>同學</th><th>停權時間</th><th>原因</th><th>處理人</th><th></th></tr>
      <tr v-for="u in suspended" :key="u.id"><td>{{ u.name }} <span class="sub">{{ u.studentNo }} · {{ u.department }}</span></td><td>{{ fmtTime(u.suspendedAt) }}</td><td>{{ u.suspendReason }}</td><td>{{ u.suspendedBy }}</td>
        <td><button type="button" class="btn tiny white" :disabled="busy" @click="unsuspend(u)">解除停權</button></td></tr></table>

    <h4 style="margin:18px 0 6px">直接停權 <span class="sub small">用姓名、學號或信箱找人；停權要寫原因，會寄到對方的信箱</span></h4>
    <div class="row" style="gap:6px"><input v-model="q" placeholder="姓名、學號或信箱" style="max-width:240px" @keyup.enter="search" /><button type="button" class="btn sm secondary" @click="search">搜尋</button></div>
    <table v-if="found.length" class="small" style="margin-top:6px"><tr><th>同學</th><th>信箱</th><th></th></tr>
      <tr v-for="u in found" :key="u.id"><td>{{ u.name }} <span class="sub">{{ u.studentNo }} · {{ u.department }}</span>{{ u.emailVerified ? '' : '（信箱未驗證）' }}</td><td>{{ u.email }}</td>
        <td><span v-if="u.role === 'ADMIN'" class="sub">管理員</span><span v-else-if="u.suspendedAt" class="pill red">停權中</span>
          <template v-else><input v-model="reasons[u.id]" placeholder="停權原因" maxlength="200" style="max-width:200px" />
            <button type="button" class="btn tiny danger" :disabled="busy || !(reasons[u.id] || '').trim()" @click="suspend(u)">停權</button></template></td></tr></table>
  </div>
</template>
<script setup>
// 檢舉處理與停權（FR-24）。管理員只拿得到被檢舉的那一則（伺服器在檢舉當下複製一份），沒有瀏覽對話的 API
import { ref, onMounted } from 'vue'
import { get, post } from '../api'
import { store, fmtTime } from '../store'

const FILTERS = [{ key: 'OPEN', label: '待處理' }, { key: 'ACTIONED', label: '已處理' }, { key: 'DISMISSED', label: '不成立' }, { key: 'ALL', label: '全部' }]
const STATUS = { OPEN: '待處理', ACTIONED: '已處理', DISMISSED: '不成立' }
const ACTION = { DISMISS: '不成立', REMOVE: '移除訊息', SUSPEND: '移除並停權' }
const REASON = { HARASSMENT: '騷擾或攻擊', SPAM: '廣告或洗版', INAPPROPRIATE: '不當內容', OTHER: '其他' }
const filter = ref('OPEN'), reports = ref([]), suspended = ref([]), notes = ref({}), reasons = ref({}), q = ref(''), found = ref([]), busy = ref(false)

async function load() { [reports.value, suspended.value] = await Promise.all([get('/admin/reports?status=' + filter.value), get('/admin/users/suspended')]) }
async function run(fn, done) {
  busy.value = true
  try { await fn(); store.notify(done, 'success'); await load(); if (q.value.trim()) await search() } catch (e) { store.notify(e.message, 'error') } finally { busy.value = false }
}
const resolve = (r, action) => run(() => post(`/admin/reports/${r.id}/resolve`, { action, note: (notes.value[r.id] || '').trim() }), { DISMISS: '已標成不成立', REMOVE: '已移除訊息', SUSPEND: '已移除訊息並停權' }[action])
const unsuspend = (u) => run(() => post(`/admin/users/${u.id}/unsuspend`, { reason: '' }), `已解除 ${u.name} 的停權`)
const suspend = (u) => run(() => post(`/admin/users/${u.id}/suspend`, { reason: reasons.value[u.id].trim() }), `已停權 ${u.name}`)
async function search() { found.value = q.value.trim() ? await get('/admin/users?q=' + encodeURIComponent(q.value.trim())) : [] }
defineExpose({ load })
onMounted(load)
</script>
