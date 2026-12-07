<template>
  <div v-if="p" style="max-width:820px">
    <div class="crumb"><router-link :to="'/teams/' + p.caseId">‹ 回隊伍頁</router-link></div>
    <h1>給隊友回饋</h1>
    <p class="lead" style="margin-bottom:18px">「{{ p.caseTitle }}」結束了。幫每位隊友選最多 {{ p.maxTags }} 個標籤，再回答一題。雙方都送出（或 72 小時到期）才會同時公開；標籤會累計在對方的履歷上，那一題不會公開。</p>

    <div v-if="!todo.length" class="card soft empty"><Squirrel pose="cheer" :size="96" /><b>這支隊伍的回饋你都送出了</b>謝謝你。
      <div style="margin-top:12px"><router-link to="/teams" class="btn sm white">回找隊友</router-link></div></div>
    <form v-else class="stack" @submit.prevent="submit">
      <section v-for="it in todo" :key="it.id" class="panel">
        <h2>{{ it.name }} <span class="sub small">{{ it.department }}{{ it.isOwner ? ' · 隊長' : '' }}</span></h2>
        <fieldset style="border:0;padding:0;margin:0">
          <legend class="strong small">合作起來的感覺（最多選 {{ p.maxTags }} 個，可以不選）</legend>
          <div class="choices">
            <label v-for="t in p.tagOptions" :key="t.code" :class="{ on: it.tags.includes(t.code) }">
              <input type="checkbox" :checked="it.tags.includes(t.code)" :disabled="!it.tags.includes(t.code) && it.tags.length >= p.maxTags" @change="pick(it, t.code)" />{{ t.label }}</label>
          </div>
        </fieldset>
        <fieldset style="border:0;padding:0;margin:14px 0 0">
          <legend class="strong small">實際能力和履歷上寫的相符嗎？（不會公開）</legend>
          <div class="stars" role="radiogroup" :aria-label="it.name + ' 的相符程度'" style="margin-top:8px">
            <button v-for="n in 5" :key="n" type="button" role="radio" :aria-checked="it.matchScore === n" :class="{ on: it.matchScore === n }" :aria-label="n + '，' + MATCH[n]" @click="it.matchScore = n">{{ n }}</button>
          </div>
          <div class="sub small" style="margin-top:6px">{{ it.matchScore ? MATCH[it.matchScore] : '1 是差很多，5 是完全相符。' }}</div>
        </fieldset>
        <div class="field" style="margin:14px 0 0"><label :for="'cm' + it.id">想對他說的話（選填，只有對方看得到）</label>
          <input :id="'cm' + it.id" v-model="it.comment" maxlength="500" placeholder="例：簡報做得很清楚，下次還想一起合作。" /></div>
      </section>
      <div class="row between"><span class="sub small">期限 {{ fmtTime(todo[0].dueAt) }}；逾時沒填會算成沒有回應。</span><button class="btn" :disabled="busy">送出回饋</button></div>
    </form>
    <p v-if="done.length" class="sub small" style="margin-top:16px">已經送出：{{ done.map(d => d.name).join('、') }}</p>
  </div>
  <div v-else class="empty">載入中…</div>
</template>
<script setup>
// 互評（FR-17）：對每位隊友選最多 3 個標籤，加一題「相符度」。標籤累計後公開在履歷上；相符度不公開，只用來調整對自填資料的採信程度。
import { ref, computed, onMounted } from 'vue'
import { useRoute, useRouter } from 'vue-router'
import { get, post } from '../api'
import { store, fmtTime } from '../store'
import Squirrel from '../components/Squirrel.vue'
const route = useRoute(), router = useRouter()
const p = ref(null), busy = ref(false)
const MATCH = { 1: '差很多', 2: '有落差', 3: '大致相符', 4: '相符', 5: '完全相符' }
const todo = computed(() => p.value.items.filter(i => !i.submittedAt && !i.missed))
const done = computed(() => p.value.items.filter(i => i.submittedAt))
function pick(it, code) { it.tags = it.tags.includes(code) ? it.tags.filter(x => x !== code) : it.tags.length < p.value.maxTags ? [...it.tags, code] : it.tags }
async function load() {
  const r = await get('/cases/' + route.params.id + '/reviews/pending')
  for (const i of r.items) { i.tags = i.tags || []; i.matchScore = i.matchScore || 0; i.comment = i.comment || '' }
  p.value = r
}
async function submit() {
  for (const it of todo.value) if (!it.matchScore) return store.notify(`還沒回答 ${it.name} 的「相符嗎」那一題`, 'error')
  busy.value = true
  try {
    await post('/cases/' + route.params.id + '/reviews', todo.value.map(it => ({ revieweeId: it.revieweeId, tags: it.tags, matchScore: it.matchScore, comment: it.comment.trim() || null })))
    store.notify('回饋送出了', 'success'); router.push('/teams/' + route.params.id)
  } catch (e) { store.notify(e.message, 'error') } finally { busy.value = false }
}
onMounted(async () => { try { await load() } catch (e) { store.notify(e.message, 'error'); router.replace('/teams') } })
</script>
