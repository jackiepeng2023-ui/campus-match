<template>
  <section class="track" :class="{ plain, folded: !open }" aria-label="報名追蹤">
    <template v-if="open">
      <div class="with-art">
        <Squirrel v-if="team.registeredAt" pose="cheer" :size="68" />
        <div>
          <div class="small strong">報名追蹤</div>
          <div class="big">{{ headline }}</div>
          <div class="sub small">報名截止 {{ mdw(team.competitionDeadline) }}</div>
        </div>
      </div>
      <ul class="checks">
        <li :class="sizeOk && confirmed ? 'ok' : 'todo'"><span class="mark">{{ sizeOk && confirmed ? '✓' : '' }}</span>
          <span>隊伍 {{ team.members.length }} 人，{{ sizeRule }}
            <span class="sub small">{{ confirmed ? `（隊長 ${md(String(team.sizeConfirmedAt).slice(0, 10))} 對照官方公告確認）` : '（每隊人數還沒對照官方公告確認）' }}</span></span></li>
        <li :class="team.competitionAdvisorRequired === false ? 'ok' : ''"><span class="mark">{{ team.competitionAdvisorRequired === false ? '✓' : '' }}</span>
          <span>{{ team.competitionAdvisorRequired === true ? '這場需要指導老師，記得先找好' : team.competitionAdvisorRequired === false ? '這場不需要指導老師' : '指導老師：簡章沒有註明，請看官方公告' }}
            <router-link v-if="team.competitionAdvisorRequired !== false && team.competitionId" :to="'/teachers?competition=' + team.competitionId" class="strong">去找老師</router-link></span></li>
        <li :class="team.registeredAt ? 'ok' : 'todo'"><span class="mark">{{ team.registeredAt ? '✓' : '' }}</span>
          <span>{{ team.registeredAt ? `官方報名已完成（隊長在 ${md(String(team.registeredAt).slice(0, 10))} 標記）` : '官方報名還沒完成' }}</span></li>
      </ul>
      <div class="acts">
        <a v-if="team.competitionUrl" :href="team.competitionUrl" target="_blank" rel="noopener" class="btn sm white">到官方網站報名 <Ico name="out" :size="15" /></a>
        <template v-if="team.isOwner">
          <button v-if="canConfirm && !sizing" type="button" id="size-confirm-btn" class="btn sm" :class="{ white: confirmed }" :disabled="busy" @click="startSize">{{ confirmed ? '更正每隊人數' : '人數確認' }}</button>
          <ConfirmButton v-if="!team.registeredAt && ['OPEN', 'FORMED'].includes(team.status)" variant="" :disabled="busy || !sizeOk || !confirmed"
                         :title="!confirmed ? '先對照官方公告，按「人數確認」' : sizeOk ? '' : '人數還不符合這場比賽的規定'"
                         question="已經在官方網站報好了？標記後名單會鎖定。" yes="標記已報名" @confirm="mark">標記已報名</ConfirmButton>
          <ConfirmButton v-else-if="team.registeredAt && team.status === 'IN_PROGRESS'" :disabled="busy" question="取消標記後名單可以再調整。" yes="取消標記" @confirm="unmark">按錯了，取消標記</ConfirmButton>
        </template>
      </div>
      <form v-if="sizing" id="size-form" class="size-form" @submit.prevent="confirmSize">
        <span class="small strong">對照官方公告，每隊</span>
        <label for="sz-min" class="small">至少</label><input id="sz-min" v-model.number="sz.min" type="number" min="1" max="50" required />
        <label for="sz-max" class="small">最多</label><input id="sz-max" v-model.number="sz.max" type="number" min="1" max="50" required /><span class="small">人</span>
        <button class="btn sm" :disabled="busy">確認</button><button type="button" class="btn sm white" @click="sizing = false">先不要</button>
        <span class="hint" style="margin:0;flex-basis:100%">和比賽資料不一樣也照公告填，系統會通知管理員核對。</span>
      </form>
      <div class="foot">{{ team.registeredAt ? '名單已鎖定，不能再加人或退出。' : '截止前 7、3、1 天會提醒全隊。報名是在比賽官網做的；只有隊長能標記，標記後名單鎖定。' }}
        <button v-if="!plain" type="button" class="btn tiny white toggle" style="margin-top:8px" @click="open = false">收起來</button></div>
    </template>
    <template v-else>
      <span class="small strong">報名追蹤</span><span class="small" :class="{ urgent: !team.registeredAt && team.daysLeft <= 7 }">{{ headline }}{{ team.registeredAt ? '' : '，還沒標記報名' }}</span>
      <button type="button" class="btn tiny white toggle" :aria-expanded="false" @click="open = true">展開</button>
    </template>
  </section>
</template>
<script setup>
// 報名追蹤：隊伍頁與隊伍群組共用。報名本身在主辦單位網站完成，這裡只記錄隊長說「報好了」。
// 手機上的隊伍群組先收成一行，留位置給訊息；隊伍頁（plain）一律展開。
import { ref, computed } from 'vue'
import { post, del } from '../api'
import { store, md, mdw, leftText, teamSizeText } from '../store'
import Ico from './Ico.vue'
import ConfirmButton from './ConfirmButton.vue'
import Squirrel from './Squirrel.vue'
const props = defineProps({ team: { type: Object, required: true }, plain: Boolean })
const emit = defineEmits(['changed'])
const busy = ref(false), open = ref(props.plain || window.innerWidth > 760), sizing = ref(false), sz = ref({ min: null, max: null })
// 人數規定以隊長對照官方公告確認的為準（待改進事項 題 5）；sizeMin／sizeMax 是這支隊伍適用的每隊人數
const confirmed = computed(() => !!props.team.sizeConfirmedAt)
const canConfirm = computed(() => !props.team.registeredAt && ['OPEN', 'FORMED'].includes(props.team.status))
const headline = computed(() => props.team.registeredAt ? '已報名' : leftText(props.team.daysLeft) || '截止日未公告')
const min = computed(() => props.team.sizeMin), max = computed(() => props.team.sizeMax)
const sizeOk = computed(() => { const n = props.team.members.length; return (min.value == null || n >= min.value) && (max.value == null || n <= max.value) })
const sizeRule = computed(() => {
  const n = props.team.members.length
  if (min.value != null && n < min.value) return `這場每隊至少 ${min.value} 人，還差 ${min.value - n} 人`
  if (max.value != null && n > max.value) return `這場每隊最多 ${max.value} 人`
  if (min.value == null && max.value == null) return '這場比賽還沒有每隊人數的資料'
  const text = teamSizeText(min.value, max.value), rule = '這場每隊' + (/^\d/.test(text) ? ' ' : '') + text
  return confirmed.value ? `${rule}，可以報名` : rule          // 還沒確認人數時不寫「可以報名」：要先對照官方公告
})
function startSize() { sz.value = { min: min.value ?? null, max: max.value ?? null }; sizing.value = true }
const confirmSize = async () => { await run(() => post(`/cases/${props.team.id}/size-confirm`, { sizeMin: sz.value.min, sizeMax: sz.value.max }), '每隊人數已確認'); sizing.value = false }
async function run(fn, done) {
  busy.value = true
  try { emit('changed', await fn()); store.notify(done, 'success') } catch (e) { store.notify(e.message, 'error') } finally { busy.value = false }
}
const mark = () => run(() => post(`/cases/${props.team.id}/registration`), '已標記報名，名單鎖定')
const unmark = () => run(() => del(`/cases/${props.team.id}/registration`), '已取消標記')
</script>
<style scoped>
.size-form { display: flex; flex-wrap: wrap; gap: 8px 10px; align-items: center; margin-top: 12px; padding: 12px 14px; border: 2px solid var(--line-strong); border-radius: 14px; background: var(--paper); }
.size-form input { width: 84px; min-height: 44px; }
</style>
