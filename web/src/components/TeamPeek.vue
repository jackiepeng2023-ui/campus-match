<template>
  <Modal :title="t.title" @close="$emit('close')">
    <template #head>
      <div class="tags" style="margin-bottom:8px">
        <span class="tag yellow">{{ t.competition.category }}</span>
        <span class="tag" :class="statusTag(t.status)">{{ labels.status[t.status] }}{{ t.status === 'OPEN' ? ' · 還缺 ' + t.need + ' 人' : '' }}</span>
        <span v-if="t.competition.advisorRequired" class="tag blue">需指導老師</span>
      </div>
      <h2>{{ t.title }}</h2>
    </template>

    <p class="sub" style="margin-bottom:10px">
      <router-link :to="'/competitions/' + t.competition.id" class="strong" @click="$emit('close')">{{ t.competition.name }}</router-link>
      · 報名截止 {{ md(t.competition.applyDeadline) }}（<span :class="{ urgent: t.competition.daysLeft <= 7 }">{{ leftText(t.competition.daysLeft) }}</span>）
      <template v-if="t.hoursPerWeek"> · 每週需要投入 {{ t.hoursPerWeek }} 小時</template>
    </p>
    <p v-if="t.intro" style="font-size:16px;line-height:1.75">{{ t.intro }}</p>

    <h4 style="margin-top:14px">想找的人</h4>
    <div class="tags">
      <span v-for="s in skills" :key="s.skillId" class="tag" :class="{ green: s.mine }">{{ s.mine ? '✓ ' : '' }}{{ s.name }}{{ s.minLevel > 1 ? ' ' + labels.tier[s.minLevel] + '以上' : '' }}<span v-if="s.required" class="tag-req">一定要會</span></span>
    </div>

    <h4 style="margin-top:16px">隊伍成員（{{ t.members }}／{{ t.teamSize }} 人）</h4>
    <div v-if="members" class="tags">
      <span v-for="m in members" :key="m.userId" class="row" style="gap:8px;flex-wrap:nowrap"><span class="avatar sm">{{ initial(m.name) }}</span>
        <span class="small"><b>{{ m.name }}</b>{{ m.isOwner ? '（隊長）' : '' }}<br /><span class="sub small">{{ m.department }} {{ grade(m.degree, m.year) }}</span></span></span>
    </div>
    <p v-else class="sub small">隊長 {{ t.owner.name }}（{{ t.owner.department }} {{ grade(t.owner.degree, t.owner.year) }}）</p>

    <div style="margin-top:18px;padding-top:16px;border-top:1.5px solid var(--line)">
      <p v-if="admin" class="sub small" style="margin:0">管理員只能檢視隊伍，不能申請。</p>
      <template v-else-if="t.my.pending">
        <p class="strong" style="margin-bottom:8px">{{ t.my.pending.direction === 'INVITE' ? '隊長邀請你加入' : '申請送出了，等隊長回覆' }}</p>
        <div class="row">
          <router-link :to="'/messages?e=' + t.my.pending.id" class="btn" @click="$emit('close')">去聊聊</router-link>
          <template v-if="t.my.pending.direction === 'INVITE'"><button class="btn white" :disabled="busy" @click="respond('accept')">接受邀請</button><button class="btn white" :disabled="busy" @click="respond('decline')">婉拒</button></template>
          <ConfirmButton v-else size="" question="要取消這筆申請嗎？" yes="取消申請" :disabled="busy" @confirm="respond('withdraw')">取消申請</ConfirmButton>
        </div>
      </template>
      <form v-else-if="t.status === 'OPEN' && t.fit && t.fit.passed" @submit.prevent="apply">
        <div class="tags" style="margin-bottom:10px"><span v-for="g in t.fit.tags" :key="g" class="tag green">{{ g }}</span></div>
        <label for="peek-note">想跟隊長說的話（選填）</label>
        <textarea id="peek-note" v-model="note" maxlength="300" placeholder="例：我做過兩次提案簡報，週末都有空。"></textarea>
        <div class="row" style="margin-top:10px"><button class="btn" :disabled="busy">申請加入</button>
          <router-link :to="'/teams/' + t.id" class="btn white" @click="$emit('close')">開啟隊伍頁</router-link></div>
        <p class="hint">送出後會開一個和隊長的對話，可以先聊再決定。隊長 72 小時內沒回覆會自動失效。</p>
      </form>
      <template v-else-if="t.status === 'OPEN' && t.fit">
        <p class="strong" style="margin-bottom:6px">目前還不能申請這一隊</p>
        <ul class="tight" style="font-size:14px;color:var(--ink)"><li v-for="b in t.fit.blocked" :key="b">{{ b }}</li></ul>
        <p class="hint" style="margin-top:10px">技能是從個人頁的修課、證照、作品與得獎整理出來的。<router-link to="/profile?tab=edit&sec=skills" @click="$emit('close')">到個人頁補上經驗</router-link></p>
        <router-link :to="'/teams/' + t.id" class="btn white" style="margin-top:10px" @click="$emit('close')">開啟隊伍頁</router-link>
      </template>
      <router-link v-else :to="'/teams/' + t.id" class="btn white" @click="$emit('close')">開啟隊伍頁</router-link>
    </div>
  </Modal>
</template>
<script setup>
// 隊伍卡片的彈窗：還不是成員的人點卡片先看這裡，可以直接申請（從隊伍牆到送出申請兩次點按）。隊長與成員點卡片是進隊伍頁。
import { ref, computed, onMounted } from 'vue'
import { useRouter } from 'vue-router'
import { get, post } from '../api'
import { store, labels, md, leftText, grade, initial, statusTag } from '../store'
import Modal from './Modal.vue'
import ConfirmButton from './ConfirmButton.vue'

const props = defineProps({ t: { type: Object, required: true } })
const emit = defineEmits(['close', 'changed'])
const router = useRouter()
const admin = store.user.role === 'ADMIN'
const members = ref(null), note = ref(''), busy = ref(false)
const skills = computed(() => props.t.roles.flatMap(r => r.skills))

async function guard(fn) { busy.value = true; try { return await fn() } catch (e) { store.notify(e.reasons?.length ? `${e.message}：${e.reasons.join('；')}` : e.message, 'error') } finally { busy.value = false } }
const apply = () => guard(async () => {
  const e = await post(`/roles/${props.t.fit.roleId}/engagements`, { direction: 'APPLY', message: note.value.trim() })
  store.notify('申請送出了，可以先和隊長聊聊', 'success'); emit('close'); router.push('/messages?e=' + e.id)
})
const respond = (what) => guard(async () => {
  await post(`/engagements/${props.t.my.pending.id}/${what}`)
  store.notify({ accept: '成為隊友了，隊伍群組已經加好', decline: '已婉拒', withdraw: '已取消' }[what], 'success'); emit('changed'); emit('close')
  if (what === 'accept') router.push('/teams/' + props.t.id)
})
onMounted(async () => { try { members.value = (await get('/cases/' + props.t.id)).members } catch { /* 成員名單載不到時，仍顯示隊長 */ } })
</script>
