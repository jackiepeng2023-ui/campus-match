<template>
  <div v-if="c">
    <div class="crumb"><router-link to="/competitions">找比賽</router-link>　／　{{ c.shortName || c.name }}</div>

    <section class="card">
      <div class="row" style="align-items:flex-start;gap:22px 34px">
        <div style="flex:1 1 420px;min-width:0">
          <div class="tags"><span class="tag yellow">{{ c.category }}</span><span class="tag">{{ labels.level[c.level] }}</span></div>
          <h1 style="margin-top:12px">{{ c.shortName || c.name }}</h1>
          <p v-if="c.shortName && c.shortName !== c.name" class="strong">{{ c.name }}</p>
          <p class="sub small">{{ c.organizer }}</p>
          <p v-if="c.description" style="line-height:1.75">{{ c.description }}</p>
          <h4 style="margin-top:16px">這場比賽需要的能力</h4>
          <div class="tags">
            <span v-for="s in c.skills" :key="s.skillId" class="tag" :class="{ green: have.has(s.skillId) }">{{ have.has(s.skillId) ? '✓ ' : '' }}{{ s.name }}</span>
          </div>
          <p v-if="student" class="sub small" style="margin-top:8px">{{ have.size ? `打勾的 ${have.size} 項你已經會，其餘可以找隊友補。` : '這些你還沒有紀錄也沒關係：可以找會的隊友，或到個人頁補上你的經驗。' }}</p>
          <p v-if="student && c.eligible === false && c.blockedBy.length" class="small urgent" style="margin-top:6px">注意：{{ c.blockedBy.join('；') }}</p>
        </div>
        <div style="flex:0 1 330px;min-width:260px">
          <div class="tiles">
            <div class="tile"><div class="k">報名截止</div><div class="v">{{ c.applyDeadline ? md(c.applyDeadline) : '未公告' }}</div><div class="n" :class="{ urgent: c.daysLeft >= 0 && c.daysLeft <= 7 }">{{ leftText(c.daysLeft) }}</div></div>
            <div class="tile"><div class="k">每隊人數</div><div class="v">{{ teamSizeText(c.teamMin, c.teamMax) }}</div><div class="n">{{ c.teamMin === 1 && c.teamMax > 1 ? '一個人也能報' : '含隊長' }}</div></div>
            <div class="tile"><div class="k">指導老師</div><div class="v">{{ c.advisorRequired === true ? '需要' : c.advisorRequired === false ? '不需要' : '未註明' }}</div><div class="n">{{ c.eventDate ? '比賽 ' + md(c.eventDate) : '比賽日未公告' }}</div></div>
          </div>
          <a v-if="c.url" :href="c.url" target="_blank" rel="noopener" class="btn white block" style="margin-top:14px">官方網站與報名 <Ico name="out" :size="16" /></a>
          <button v-if="student" id="want-toggle" type="button" class="btn block" :class="c.wanted ? 'white' : ''" style="margin-top:10px" :aria-pressed="!!c.wanted" :disabled="busy" @click="toggleWant">{{ c.wanted ? '★ 已加入想參加的比賽（按一下移除）' : '☆ 想參加這場比賽' }}</button>
          <p v-if="student" class="sub small" style="margin-top:6px">加入之後，個人頁的「成長方向」會先列這場比賽還缺哪些技能。</p>
          <p class="sub small" style="margin-top:10px">報名在主辦單位的網站完成。日期與資格以官方公告為準{{ c.checkedAt ? `（資料查證日 ${c.checkedAt}）` : '' }}。</p>
          <p v-if="c.attribution" id="comp-attribution" class="sub small" style="margin-top:4px;overflow-wrap:anywhere"><template v-for="(part, i) in attribution" :key="i"><a v-if="part.url" :href="part.url" target="_blank" rel="noopener">{{ part.text }}</a><template v-else>{{ part.text }}</template></template></p>
        </div>
      </div>
    </section>

    <div class="split" style="margin-top:30px">
      <div>
        <div class="row" style="margin-bottom:14px"><h2 style="margin:0">正在找人的隊伍</h2><span class="tag">{{ teams.length }} 隊</span></div>
        <div v-if="!teams.length" class="card soft empty"><b>這場比賽還沒有隊伍在找人</b>{{ canOpen && !myTeam ? '你可以當第一隊：按右邊的「＋ 我要開隊」。' : '' }}</div>
        <div v-for="t in teams" :key="t.id" class="listrow">
          <div class="body">
            <div><router-link :to="'/teams/' + t.id" class="strong" style="font-size:17px;text-decoration:none">{{ t.title }}</router-link>
              <span class="sub small">　隊長 {{ t.owner.name }}（{{ t.owner.department }} {{ grade(t.owner.degree, t.owner.year) }}）· 目前 {{ t.members }}／{{ t.teamSize }} 人 · 缺 {{ t.need }} 人<template v-if="t.hoursPerWeek"> · 每週 {{ t.hoursPerWeek }} 小時</template></span></div>
            <p v-if="t.intro" style="margin:4px 0 8px">{{ t.intro }}</p>
            <div class="tags">
              <span v-for="s in t.roles.flatMap(r => r.skills)" :key="s.skillId" class="tag">{{ s.name }}<span v-if="s.required" class="tag-req">必</span></span>
              <template v-if="t.fit && t.fit.passed"><span v-for="g in t.fit.tags" :key="g" class="tag green">{{ g }}</span></template>
            </div>
            <form v-if="applying === t.id" style="margin-top:12px" @submit.prevent="apply(t)">
              <label :for="'note' + t.id">想跟隊長說的話（選填）</label>
              <textarea :id="'note' + t.id" v-model="note" maxlength="300" placeholder="例：我做過兩次提案簡報，週末都有空。"></textarea>
              <div class="row" style="margin-top:8px"><button class="btn sm" :disabled="busy">送出申請</button><button type="button" class="btn sm white" @click="applying = null">先不要</button>
                <span class="hint">送出後會開一個和隊長的對話，可以先聊再決定。</span></div>
            </form>
          </div>
          <template v-if="applying !== t.id">
            <router-link v-if="t.my.isOwner || t.my.isMember" :to="'/teams/' + t.id" class="btn sm white">我的隊伍</router-link>
            <router-link v-else-if="t.my.pending" :to="'/messages?e=' + t.my.pending.id" class="btn sm white">{{ t.my.pending.direction === 'INVITE' ? '隊長邀請了你' : '等回覆中' }}</router-link>
            <button v-else-if="t.fit && t.fit.passed && !myTeam" class="btn sm" @click="applying = t.id; note = ''">申請加入</button>
            <span v-else-if="myTeam" class="why">你已經有隊了</span>
            <span v-else-if="t.fit" class="why" style="max-width:190px">{{ t.fit.blocked[0] }}</span>
          </template>
        </div>

        <section v-if="student && c.status !== 'CLOSED'" class="card soft" style="margin-top:22px">
          <div class="row between"><h3 style="margin:0">{{ c.advisorRequired ? '這場比賽需要指導老師' : '想找老師指導？' }}</h3>
            <router-link :to="'/teachers?competition=' + c.id" class="btn sm white">找專長相符的老師</router-link></div>
          <p class="sub small" style="margin:8px 0 0">「找老師」會把全部老師依這場比賽需要的能力排好。老師不是平台使用者，要自己從系所網頁聯絡。</p>
        </section>
      </div>

      <aside>
        <section v-if="myTeam" class="card">
          <h2>你已經有隊了</h2>
          <p>同一場比賽只能參加一隊。你在「{{ myTeam.title }}」（{{ labels.status[myTeam.status] }}）。</p>
          <router-link :to="'/teams/' + myTeam.id" class="btn block">到我的隊伍</router-link>
        </section>
        <section v-else-if="canOpen" class="card">
          <h2>我要開隊</h2>
          <p class="sub small" style="margin:0 0 14px">填隊名、要找幾個人和需要的技能，隊伍就會出現在「找隊友」，可以開始邀請同學。</p>
          <button type="button" class="btn block" @click="opening = true">＋ 我要開隊</button>
        </section>
        <section v-else class="card soft">
          <h3>{{ c.status === 'CLOSED' ? '報名已經截止' : !c.applyDeadline ? '報名日期還沒公告' : c.teamMax === 1 ? '這是個人賽' : '管理員帳號不能開隊' }}</h3>
          <p class="sub small" style="margin:0">{{ c.status === 'CLOSED' ? '這場比賽不能再開隊或申請。' : !c.applyDeadline ? '公告之後就能開隊。' : c.teamMax === 1 ? '個人賽不需要隊友，直接到官方網站報名。' : '請用學生帳號登入。' }}</p>
        </section>
      </aside>
    </div>
    <!-- 和找比賽、找隊友同一個開隊彈窗，比賽已經帶好 -->
    <OpenTeamModal v-if="opening" :competition-id="c.id" @close="opening = false" />
  </div>
  <div v-else class="empty">載入中…</div>
</template>
<script setup>
import { ref, computed, onMounted } from 'vue'
import { useRoute, useRouter } from 'vue-router'
import { get, post, put, del } from '../api'
import { store, labels, md, leftText, grade, teamSizeText } from '../store'
import Ico from '../components/Ico.vue'
import OpenTeamModal from '../components/OpenTeamModal.vue'

const route = useRoute(), router = useRouter(), id = +route.params.id
const student = store.user.role !== 'ADMIN'
const c = ref(null), teams = ref([]), busy = ref(false), applying = ref(null), note = ref(''), opening = ref(false)

const have = computed(() => new Set((c.value?.strengths || []).map(s => s.skillId)))
// 資料來源標示裡的網址（例如授權條款的網址）做成可以點的連結，其餘照原文顯示
const attribution = computed(() => {
  const s = c.value?.attribution || '', parts = []
  let last = 0
  for (const m of s.matchAll(/https?:\/\/[^\s，。；、）)]+/g)) {
    if (m.index > last) parts.push({ text: s.slice(last, m.index) })
    parts.push({ text: m[0], url: m[0] }); last = m.index + m[0].length
  }
  if (last < s.length) parts.push({ text: s.slice(last) })
  return parts
})
const myTeam = computed(() => (c.value?.myCases || []).find(x => ['OPEN', 'FORMED', 'IN_PROGRESS'].includes(x.status)) || null)
const canOpen = computed(() => student && c.value && c.value.status !== 'CLOSED' && !!c.value.applyDeadline && c.value.teamMax !== 1)
async function load() {
  const [comp, wall] = await Promise.all([get('/competitions/' + id), get('/cases/wall?competitionId=' + id)])
  c.value = comp; teams.value = wall
}
async function guard(fn) { busy.value = true; try { return await fn() } catch (e) { store.notify(e.reasons?.length ? `${e.message}：${e.reasons.join('；')}` : e.message, 'error') } finally { busy.value = false } }
const toggleWant = () => guard(async () => {
  const r = await (c.value.wanted ? del('/me/wanted-competitions/' + id) : put('/me/wanted-competitions/' + id))
  c.value.wanted = r.wanted
  store.notify(r.wanted ? `已加入想參加的比賽（${r.count}／${r.limit}）` : '已從想參加的比賽移除', 'success')
})
const apply = (t) => guard(async () => {
  const e = await post(`/roles/${t.fit.roleId}/engagements`, { direction: 'APPLY', message: note.value.trim() })
  store.notify('申請送出了，可以先和隊長聊聊', 'success'); router.push('/messages?e=' + e.id)
})
onMounted(async () => { try { await store.loadMeta(); await load() } catch (e) { store.notify(e.message, 'error'); router.replace('/competitions') } })
</script>
