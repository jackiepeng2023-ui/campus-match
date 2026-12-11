<template>
  <div v-if="me">
    <div class="head art" style="margin-bottom:14px">
      <div><h1>我的個人履歷</h1><p class="lead">「履歷總覽」是別人看到的樣子。成績與分數只有你自己看得到。</p></div>
      <Squirrel pose="head" :size="96" />
    </div>
    <div class="subtabs" role="tablist" aria-label="個人頁">
      <router-link to="/profile" role="tab" :class="{ on: tab === 'view' }" :aria-selected="tab === 'view'">履歷總覽</router-link>
      <router-link to="/profile?tab=edit" role="tab" :class="{ on: tab === 'edit' }" :aria-selected="tab === 'edit'">編輯履歷</router-link>
      <router-link to="/profile?tab=growth" role="tab" :class="{ on: tab === 'growth' }" :aria-selected="tab === 'growth'">成長方向</router-link>
    </div>

    <!-- ========== 履歷總覽 ========== -->
    <template v-if="tab === 'view'">
      <ResumeSheet v-if="resume" :r="resume" />
      <div v-else class="empty">載入中…</div>
    </template>

    <!-- ========== 編輯履歷 ========== -->
    <!-- 左邊分段、右邊只放選到的那一段；各段的表單內容留在這個元件裡，換段不會掉 -->
    <div v-else-if="tab === 'edit'" class="hub edit-hub">
      <nav class="hub-side" aria-label="編輯履歷的分段">
        <button v-for="s in sections" :key="s.key" type="button" :class="{ on: sec === s.key }" :aria-pressed="sec === s.key" @click="goSec(s.key)"><span>{{ s.label }}</span><span v-if="s.note" class="sub small">{{ s.note }}</span></button>
      </nav>
      <div class="edit-main">
      <section v-if="sec === 'basic'" class="panel">
        <h2>開放找隊友</h2>
        <div class="switchrow">
          <div><b>開放找隊友與 AI 媒合</b>
            <div class="sub small">開啟時，你會出現在「找同學」、隊長的推薦名單和 AI 助理的隊友建議，隊長可以邀請你。關閉後不會被列出、也不會收到邀請；你仍然可以自己申請加入隊伍。</div></div>
          <button id="sw-open" type="button" class="switch" role="switch" :aria-checked="!!p.openToInvite" aria-label="開放找隊友與 AI 媒合" :disabled="busy" @click="toggle('openToInvite')"></button>
        </div>
        <div class="switchrow">
          <div><b>公開證照、作品與得獎的名稱</b>
            <div class="sub small">預設公開：登入的同學在你的履歷上看得到證照與作品的名稱、發證單位、日期，得獎的比賽、等級、名次、日期，以及相關技能與是否已驗證。關閉後，別人只看得到你的技能階級與「已驗證／修課成績／自述」。不論開或關，證明連結、成績與分數一律不公開。</div></div>
          <button id="sw-records" type="button" class="switch" role="switch" :aria-checked="!!p.showRecords" aria-label="公開證照、作品與得獎的名稱" :disabled="busy" @click="toggle('showRecords')"></button>
        </div>
      </section>

      <section v-if="sec === 'basic'" class="panel">
        <h2>頭像與自我介紹</h2>
        <form @submit.prevent="saveBasic">
          <div class="field"><label>頭像</label>
            <div class="avapick" role="radiogroup" aria-label="頭像">
              <button type="button" role="radio" :aria-checked="!f.avatar" :class="{ on: !f.avatar }" aria-label="用姓名的第一個字" @click="f.avatar = null"><Avatar :name="me.name" :size="52" /></button>
              <button v-for="k in AVATAR_KEYS" :key="k" type="button" role="radio" :aria-checked="f.avatar === k" :class="{ on: f.avatar === k }" :aria-label="'松鼠頭像 ' + k" @click="f.avatar = k"><Avatar :name="me.name" :avatar="k" :size="52" /></button>
            </div>
            <div class="hint">頭像只能從這幾張選，不開放上傳照片。</div></div>
          <div class="field"><label for="pf-intro">關於我（選填，最多 300 個字）</label>
            <textarea id="pf-intro" v-model="f.intro" maxlength="300" rows="3" placeholder="例：想把課堂上學的企劃和財務分析用在真的題目上，正在找會做介面和簡報的隊友。"></textarea></div>
          <button class="btn sm" :disabled="busy">儲存</button>
        </form>
      </section>

      <section v-if="sec === 'prefs'" class="panel">
        <h2>合作偏好</h2>
        <p class="sub small">這些會顯示在履歷上，幫隊長判斷合不合得來；都可以不填。</p>
        <form @submit.prevent="savePrefs">
          <div class="formgrid" style="margin-top:12px">
            <div v-for="(def, key) in PREF" :key="key" class="field"><label :for="'pf-' + key">{{ def.label }}</label>
              <select :id="'pf-' + key" v-model="f[key]"><option value="">未填</option><option v-for="(text, code) in def.options" :key="code" :value="code">{{ text }}</option></select></div>
            <div class="field"><label for="pf-hours">每週可以投入幾小時</label><input id="pf-hours" v-model.number="f.hoursPerWeek" type="number" :min="committed" max="80" required aria-describedby="pf-hours-note" />
              <div id="pf-hours-note" class="hint">{{ hoursNote }}</div></div>
            <div class="field full"><label for="pf-roles">希望擔任的角色（選填）</label><input id="pf-roles" v-model="f.desiredRoles" maxlength="60" placeholder="例：企劃、簡報主講" /></div>
          </div>
          <h3 style="margin:18px 0 4px">可合作時間（選填）</h3>
          <p class="sub small">勾可以討論的時段。只會顯示在履歷上，不影響推薦順序。</p>
          <div class="row" style="margin-top:8px">
            <button type="button" class="btn sm white" @click="quick('weekday')">平日晚上</button><button type="button" class="btn sm white" @click="quick('weekend')">週末整天</button>
            <button type="button" class="btn sm white" @click="quick('all')">全部選取</button><button type="button" class="btn sm white" @click="quick('clear')">清除</button>
          </div>
          <div class="time-grid" role="group" aria-label="可合作時段">
            <div class="time-head">星期</div><div v-for="pd in PERIODS" :key="pd" class="time-head">{{ pd }}</div>
            <template v-for="(day, d) in DAYS" :key="day">
              <div class="time-day">{{ day }}</div>
              <label v-for="(pd, t) in PERIODS" :key="pd" class="time-slot" :class="{ on: f.slots.has(`${d}-${t}`) }">
                <input type="checkbox" :checked="f.slots.has(`${d}-${t}`)" :aria-label="day + pd" @change="flip(`${d}-${t}`)" />{{ f.slots.has(`${d}-${t}`) ? '✓' : '' }}<span class="sr">{{ day }}{{ pd }}</span></label>
            </template>
          </div>
          <p class="sub small">目前：{{ slotSummary([...f.slots]) }}</p>
          <button class="btn sm" style="margin-top:10px" :disabled="busy">儲存合作偏好</button>
        </form>
      </section>

      <section v-if="sec === 'skills'" class="panel">
        <h2>專業技能</h2>
        <p class="sub small">只做技能自評就能申請與被推薦。修課成績、證照、作品、得獎是選填的佐證：同一項技能有多筆佐證時取最高的一筆，不會加總。階級：{{ bandsText(me.levelBands) }}。</p>
        <form class="row" style="margin:12px 0 4px;align-items:flex-end" @submit.prevent="addSkill">
          <div style="flex:1 1 220px"><label for="pf-skill">技能自評</label>
            <select id="pf-skill" v-model.number="ns.skillId"><option :value="null">選擇技能…</option>
              <optgroup v-for="(list, cat) in skillGroups" :key="cat" :label="cat"><option v-for="s in list" :key="s.id" :value="s.id">{{ s.name }}</option></optgroup></select></div>
          <div style="flex:0 0 120px"><label for="pf-tier">我認為達到</label>
            <select id="pf-tier" v-model.number="ns.level"><option v-for="n in 3" :key="n" :value="n">{{ labels.tier[n] }}</option></select></div>
          <div style="flex:2 1 260px"><label for="pf-note">一句佐證（選填）</label><input id="pf-note" v-model="ns.note" maxlength="100" placeholder="例：做過兩次課堂提案簡報" /></div>
          <button class="btn sm" :disabled="busy || !ns.skillId">加入</button>
        </form>
        <div v-if="!me.skills.length" class="empty">還沒有技能。先做一項技能自評。</div>
        <!-- 手機上（760px 以下）一項技能排成一塊：名稱一行，階級、可信狀態、佐證、移除自評一行（style.css 的 .skilltable） -->
        <div v-else class="tablewrap"><table class="skilltable" style="margin-top:8px">
          <tr class="sk-head"><th>技能</th><th style="width:80px">階級</th><th style="width:100px">可信狀態</th><th>佐證（只有你看得到明細）</th><th></th></tr>
          <template v-for="s in me.skills" :key="s.skillId">
            <tr class="sk-row"><td>{{ s.name }} <span class="sub small">{{ s.category }}</span><div v-if="selfNote[s.name]" class="sub small">{{ selfNote[s.name] }}</div></td>
              <td><span class="pill" :class="tierColor(s.tier)">{{ s.tier }}</span></td><td><span class="pill" :class="trustColor(s.trust)">{{ s.trustLabel }}</span></td>
              <td class="small"><button type="button" class="btn ghost sm" :aria-expanded="!!open[s.skillId]" @click="open[s.skillId] = !open[s.skillId]">{{ s.evidenceCount }} 筆：{{ [...new Set(s.evidence.map(e => e.typeLabel))].join('、') }} {{ open[s.skillId] ? '▴' : '▾' }}</button></td>
              <td><button v-if="s.evidence.some(e => e.type === 'SELF')" type="button" class="btn ghost sm" :disabled="busy" :aria-label="'移除 ' + s.name + ' 的自評'" @click="run(() => del('/me/skills/' + s.skillId))">移除自評</button></td></tr>
            <tr v-if="open[s.skillId]" class="sk-detail"><td colspan="5" style="background:var(--bg)">
              <div v-for="e in s.evidence" :key="e.id" class="row small" style="padding:3px 0"><span class="pill">{{ e.typeLabel }}</span><strong>{{ e.title }}</strong><span>{{ e.score }} 分（{{ e.tier }}）</span>
                <span class="pill" :class="e.verified ? 'green' : e.type === 'COURSE' ? 'blue' : 'orange'">{{ e.verified ? '已驗證' : e.type === 'COURSE' ? '成績自填' : '自述' }}</span>
                <span class="sub">{{ e.detail }}{{ e.occurredOn ? '・' + e.occurredOn : '' }}</span><a v-if="e.proofUrl" :href="e.proofUrl" target="_blank" rel="noopener">證明連結</a></div>
            </td></tr>
          </template></table></div>
      </section>

      <section v-if="sec === 'grades'" class="panel">
        <div class="row between"><h2 style="margin:0">修課成績<span class="sub small">選填，只有你看得到</span></h2>
          <button class="btn sm" :class="{ white: picker }" @click="picker = !picker">{{ picker ? '收起科目清單' : '從科目清單填分數' }}</button></div>
        <p class="sub small" style="margin:8px 0 0">科目清單來自學校公告的科目表，每門課對到 1–{{ max }} 個技能。別人看不到成績，只看得到由成績換算的技能階級。</p>
        <CoursePicker v-if="picker" :me="me" style="margin-top:10px" @saved="reload" />
        <div v-if="me.grades.length" class="tablewrap"><table style="margin-top:10px"><tr><th>科目</th><th>學期</th><th>分數</th><th>對應技能</th><th></th></tr>
          <tr v-for="g in me.grades" :key="g.id"><td>{{ g.course }} <span v-if="g.requirement" class="pill" :class="{ REQUIRED: 'blue', GENERAL: 'purple' }[g.requirement] || ''">{{ { REQUIRED: '必修', ELECTIVE: '選修', GENERAL: '通識' }[g.requirement] }}</span><div v-if="g.department && g.department !== me.department" class="sub small">{{ g.department }}</div></td>
            <td class="small">{{ g.semester }}</td><td><strong>{{ g.score }}</strong></td><td class="sub small">{{ g.skills }}<span v-if="g.pendingSkills" class="sub">（待核准：{{ g.pendingSkills }}）</span></td>
            <td><button type="button" class="btn ghost sm" :aria-label="'刪除 ' + g.course" @click="run(() => del('/me/grades/' + g.id))">刪除</button></td></tr></table></div>
        <p v-else class="sub small" style="margin-top:10px">還沒有填成績。</p>
      </section>

      <section v-if="sec === 'records'" class="panel">
        <h2>證照與作品集<span class="sub small">選填</span></h2>
        <p class="sub small">自己填的先標「自述」；附上證明連結，管理員審核後變成「已驗證」。</p>
        <div v-if="records.length" class="tablewrap"><table style="margin-top:8px"><tr v-for="c in records" :key="c.id"><td><span class="pill">{{ labels.evidence[c.type] }}</span> {{ c.title }}<div class="sub small">{{ c.skills }}{{ c.issuer ? '・' + c.issuer : '' }}{{ c.obtainedOn ? '・' + c.obtainedOn : '' }}</div></td>
          <td class="small nowrap"><span class="pill" :class="c.verified ? 'green' : 'orange'">{{ c.verified ? '已驗證' : '自述' }}</span></td>
          <td class="small nowrap"><a v-if="c.proofUrl" :href="c.proofUrl" target="_blank" rel="noopener">證明</a></td>
          <td><button type="button" class="btn ghost sm" :aria-label="'刪除 ' + c.title" @click="run(() => del('/me/credentials/' + c.id))">刪除</button></td></tr></table></div>
        <div class="segment" style="margin:12px 0 10px"><button v-for="(l, k) in { CERTIFICATE: '證照', PORTFOLIO: '作品集' }" :key="k" type="button" :class="{ on: nc.type === k }" @click="nc.type = k">{{ l }}</button></div>
        <form class="stack" style="gap:8px" @submit.prevent="addCredential">
          <template v-if="nc.type === 'CERTIFICATE'">
            <select v-model="nc.catalogId" aria-label="證照"><option :value="null">不在對照表內（自行填寫）</option><option v-for="c in store.meta?.certificateCatalog" :key="c.id" :value="c.id">{{ c.name }}｜{{ c.skills }}</option></select>
            <p v-if="nc.catalogId" class="sub small" style="margin:0">對照表內的證照：對應的技能由對照表決定，不用自己選。</p>
          </template>
          <template v-if="!(nc.type === 'CERTIFICATE' && nc.catalogId)">
            <input v-model="nc.title" :placeholder="nc.type === 'CERTIFICATE' ? '證照名稱' : '作品名稱，例如：社團活動報名前台'" :aria-label="nc.type === 'CERTIFICATE' ? '證照名稱' : '作品名稱'" required />
            <input v-if="nc.type === 'CERTIFICATE'" v-model="nc.issuer" placeholder="發證單位（選填）" aria-label="發證單位" />
            <div class="row"><span class="sub small">我認為達到</span><select v-model.number="nc.tier" style="max-width:120px" aria-label="階級"><option v-for="n in 3" :key="n" :value="n">{{ labels.tier[n] }}</option></select></div>
            <SkillPicker v-model="nc.skillIds" :max="max" />
          </template>
          <div class="row"><input v-model="nc.obtainedOn" type="date" style="max-width:170px" aria-label="取得日期" /><input v-model="nc.proofUrl" placeholder="證明連結（選填，https://…）" aria-label="證明連結" style="flex:1;min-width:200px" /></div>
          <div><button class="btn sm" :disabled="busy || (!(nc.type === 'CERTIFICATE' && nc.catalogId) && !nc.skillIds.length)">新增{{ { CERTIFICATE: '證照', PORTFOLIO: '作品集' }[nc.type] }}</button></div>
        </form>
      </section>

      <section v-if="sec === 'awards'" class="panel">
        <h2>得獎紀錄<span class="sub small">選填</span></h2>
        <p class="sub small">同一場比賽不重複計算；每筆對應 1–{{ max }} 個技能，附證明連結可以送審。</p>
        <div v-if="me.awards.length" class="tablewrap"><table style="margin-top:8px"><tr v-for="a in me.awards" :key="a.id"><td>{{ a.competition }}<div class="sub small">{{ a.skills }}</div></td>
          <td class="small">{{ labels.level[a.level] }}・{{ labels.rank[a.rank] }} <span class="pill" :class="a.verified ? 'green' : 'orange'">{{ a.verified ? '已驗證' : '自述' }}</span></td><td class="small">{{ a.awardDate }}</td>
          <td><button type="button" class="btn ghost sm" :aria-label="'刪除 ' + a.competition" @click="run(() => del('/me/awards/' + a.id))">刪除</button></td></tr></table></div>
        <form class="formgrid" style="gap:8px;margin-top:10px" @submit.prevent="addAward">
          <input v-model="na.competition" placeholder="比賽名稱" aria-label="比賽名稱" required />
          <input v-model="na.awardDate" type="date" aria-label="得獎日期" required />
          <select v-model="na.level" aria-label="層級"><option v-for="(l, k) in labels.level" :key="k" :value="k">{{ l }}</option></select>
          <select v-model="na.rank" aria-label="名次"><option v-for="(l, k) in labels.rank" :key="k" :value="k">{{ l }}</option></select>
          <input v-model="na.proofUrl" class="full" placeholder="證明連結（選填，https://…）" aria-label="證明連結" />
          <SkillPicker v-model="na.skillIds" :max="max" class="full" />
          <div class="full"><button class="btn sm" :disabled="busy || !na.skillIds.length">新增得獎</button></div>
        </form>
      </section>

      <section v-if="sec === 'reviews'" class="panel">
        <h2>收到的合作互評</h2>
        <p class="sub small">比賽結束後，隊友可以給你最多 3 個標籤；雙方都送出才會計入。另外一題「實際能力和履歷相符嗎」不會公開，只用來調整推薦時對自填資料的採信程度。</p>
        <template v-if="reviews">
          <div v-if="reviews.overall.tags.length" class="peer-tags" style="margin-top:10px"><span v-for="t in reviews.overall.tags" :key="t.code" class="peer-tag">{{ t.label }} ×{{ t.count }}</span></div>
          <p class="sub small" style="margin-top:8px">{{ reviews.overall.n ? `累計 ${reviews.overall.n} 則互評。` : '還沒有互評。' }}</p>
          <div v-for="c in reviews.cases" :key="c.caseId" style="padding:10px 0;border-top:1px solid var(--line)">
            <b>{{ c.title }}</b> <span class="sub small">{{ fmtDate(c.closedAt) }} 結束 · {{ c.n }} 則</span>
            <div v-if="c.hidden" class="sub small">{{ c.note }}</div>
            <template v-else>
              <div class="peer-tags" style="margin-top:6px"><span v-for="t in c.tags" :key="t.code" class="peer-tag">{{ t.label }} ×{{ t.count }}</span><span v-if="!c.tags.length" class="sub small">這次沒有收到標籤</span></div>
              <p v-for="(cm, i) in c.comments" :key="i" class="small" style="margin:6px 0 0;background:var(--grey-bg);border-radius:12px;padding:8px 12px">{{ cm }}</p>
            </template>
          </div>
        </template>
      </section>
      <p v-if="sec === 'basic'" class="hint" style="margin-top:16px">AI 助理的同意、畢業與刪除帳號在<router-link to="/account?tab=settings">個人管理中心的「帳號設定」</router-link>。</p>
      </div>
    </div>

    <!-- ========== 成長方向 ========== -->
    <template v-else>
      <section class="panel">
        <h2>想參加的比賽，還缺哪些技能</h2>
        <p class="sub small">拿比賽需要的技能和你的技能階級比對，由固定規則計算，不經過 AI。先列你自己選的比賽；還沒選的時候，列系統推薦的幾場。</p>
        <div v-if="!wanted || !gaps" class="empty">整理中…</div>
        <template v-else>
          <!-- 我自己選的：照報名截止日排 -->
          <template v-if="wanted.length">
            <p id="want-order" class="sub small">這 {{ wanted.length }} 場是你自己選的（最多 {{ wantLimit }} 場），照報名截止日排，近的在前；已經截止的排最後。在「找比賽」或比賽頁按「想參加」可以再加。</p>
            <div v-for="c in wanted" :key="'w' + c.id" class="gap-item mine">
              <div class="row between"><h3 style="margin:0">{{ c.shortName || c.name }}</h3><span class="sub small">{{ c.applyDeadline ? '報名截止 ' + md(c.applyDeadline) + '（' + leftText(c.daysLeft) + '）' : '報名日期未公告' }}</span></div>
              <p v-if="c.blockedBy && c.blockedBy.length" class="small urgent" style="margin:0">注意：{{ c.blockedBy.join('；') }}</p>
              <div class="tags"><span class="sub small">已具備</span><span v-for="s in c.strengths" :key="s.skillId" class="tag green">{{ s.name }}</span><span v-if="!c.strengths.length" class="sub small">還沒有</span></div>
              <div class="tags"><span class="sub small">還缺</span><span v-for="s in lacking(c)" :key="s.skillId" class="tag peach">{{ s.name }}{{ s.mine ? '（目前' + s.mine + '，要' + s.required + '）' : '' }}</span><span v-if="!lacking(c).length" class="sub small">都具備了</span></div>
              <div class="row">
                <router-link v-if="lacking(c).length" :to="'/teams?tab=people&skill=' + lacking(c)[0].skillId" class="btn sm">找會「{{ lacking(c)[0].name }}」的隊友</router-link>
                <router-link :to="'/competitions/' + c.id" class="btn sm white">看這場比賽</router-link>
                <button type="button" class="btn sm ghost unwant" :disabled="busy" @click="setWant(c, false)">不想參加了</button>
              </div>
            </div>
            <div class="row" style="margin-top:14px"><button id="rec-toggle" type="button" class="btn sm white" :aria-expanded="showRec" @click="showRec = !showRec">{{ showRec ? '收起系統推薦的比賽' : '看系統推薦的比賽' }}</button></div>
          </template>
          <p v-else id="want-empty" class="sub small">你還沒有選想參加的比賽，所以先列系統推薦的。看到想參加的按「想參加」，之後這裡就先列你選的。</p>
          <!-- 系統推薦的：還沒選的時候直接列；選了之後收在按鈕後面 -->
          <template v-if="!wanted.length || showRec">
            <h3 v-if="wanted.length" style="margin:18px 0 0">系統推薦的比賽</h3>
            <p id="gap-order" class="sub small">排序依據：和你的技能越相符的排越前面；一樣相符的，報名截止日近的在前；再一樣就照名稱。學制不符、報名已截止、和你的技能沒有重疊的比賽不列。</p>
            <div v-if="!recs.length" class="empty"><b>{{ gaps.length ? '推薦的幾場你都選了' : '目前沒有可以比對的比賽' }}</b>{{ gaps.length ? '到「找比賽」可以看全部的比賽。' : '先到「編輯履歷」做技能自評，或到「找比賽」看看。' }}</div>
            <div v-for="c in recs" :key="c.id" class="gap-item rec">
              <div class="row between"><h3 style="margin:0">{{ c.shortName || c.name }}</h3><span class="sub small">{{ c.applyDeadline ? '報名截止 ' + md(c.applyDeadline) + '（' + leftText(c.daysLeft) + '）' : '報名日期未公告' }}</span></div>
              <div class="tags"><span class="sub small">已具備</span><span v-for="s in c.strengths" :key="s.skillId" class="tag green">{{ s.name }}</span><span v-if="!c.strengths.length" class="sub small">還沒有</span></div>
              <div class="tags"><span class="sub small">還缺</span><span v-for="s in lacking(c)" :key="s.skillId" class="tag peach">{{ s.name }}{{ s.mine ? '（目前' + s.mine + '，要' + s.required + '）' : '' }}</span><span v-if="!lacking(c).length" class="sub small">都具備了</span></div>
              <div class="row">
                <button type="button" class="btn sm want" :disabled="busy" @click="setWant(c, true)">想參加</button>
                <router-link v-if="lacking(c).length" :to="'/teams?tab=people&skill=' + lacking(c)[0].skillId" class="btn sm white">找會「{{ lacking(c)[0].name }}」的隊友</router-link>
                <router-link :to="'/competitions/' + c.id" class="btn sm white">看這場比賽</router-link>
              </div>
            </div>
          </template>
        </template>
      </section>
      <GrowthPrompt style="margin-top:22px" />
    </template>
  </div>
  <div v-else class="empty">載入中…</div>
</template>
<script setup>
// 個人頁：履歷總覽（別人看到的樣子）、編輯履歷（左邊七段：基本資料、專業技能、證照與作品集、得獎紀錄、合作偏好、修課成績、合作互評）、
// 成長方向（缺口與 AI 成長建議 Prompt）
import { ref, reactive, computed, watch, onMounted } from 'vue'
import { useRoute, useRouter } from 'vue-router'
import { get, put, post, del } from '../api'
import { store, labels, tierColor, trustColor, bandsText, fmtDate, md, leftText, slotSummary, PREF, DAYS, PERIODS } from '../store'
import Squirrel from '../components/Squirrel.vue'
import Avatar, { AVATARS } from '../components/Avatar.vue'
import ResumeSheet from '../components/ResumeSheet.vue'
import CoursePicker from '../components/CoursePicker.vue'
import SkillPicker from '../components/SkillPicker.vue'
import GrowthPrompt from '../components/GrowthPrompt.vue'

const route = useRoute(), router = useRouter()
const tab = computed(() => route.query.tab === 'edit' ? 'edit' : route.query.tab === 'growth' ? 'growth' : 'view')
// 編輯履歷的分段（?sec=）。順序照同學版：先是別人最先看到的，選填的佐證放後面
const SECS = ['basic', 'skills', 'records', 'awards', 'prefs', 'grades', 'reviews']
const sec = computed(() => SECS.includes(route.query.sec) ? route.query.sec : 'basic')
const goSec = (k) => router.replace({ path: '/profile', query: k === 'basic' ? { tab: 'edit' } : { tab: 'edit', sec: k } })
const me = ref(null), resume = ref(null), reviews = ref(null), gaps = ref(null), picker = ref(false), busy = ref(false), open = reactive({})
// 成長方向：我自己選的「想參加的比賽」先列；系統推薦的（gaps）在還沒選的時候才直接列出
const wanted = ref(null), wantLimit = ref(20), showRec = ref(false)
const recs = computed(() => (gaps.value || []).filter(c => !(wanted.value || []).some(w => w.id === c.id)))
const AVATAR_KEYS = Object.keys(AVATARS)
const p = computed(() => me.value?.profile || {})
const max = computed(() => store.meta?.maxSkillsPerEvidence || 5)
const skillGroups = computed(() => { const g = {}; for (const s of store.meta?.skills || []) (g[s.category] ||= []).push(s); return g })
const records = computed(() => (me.value?.credentials || []).filter(c => c.type !== 'SELF'))
// 技能自評時寫的一句佐證：技能名稱 → 那句話
const selfNote = computed(() => Object.fromEntries((me.value?.credentials || []).filter(c => c.type === 'SELF' && c.note).map(c => [c.skills, c.note])))
const lacking = (c) => [...c.gaps, ...c.weaknesses]
const count = (n, text, empty = '') => n ? text : empty
const sections = computed(() => [
  { key: 'basic', label: '基本資料' },
  { key: 'skills', label: '專業技能', note: count(me.value.skills.length, `${me.value.skills.length} 項`, '還沒填') },
  { key: 'records', label: '證照與作品集', note: count(records.value.length, `${records.value.length} 筆`, '選填') },
  { key: 'awards', label: '得獎紀錄', note: count(me.value.awards.length, `${me.value.awards.length} 筆`, '選填') },
  { key: 'prefs', label: '合作偏好' },
  { key: 'grades', label: '修課成績', note: count(me.value.grades.length, `${me.value.grades.length} 科`, '選填') },
  { key: 'reviews', label: '合作互評', note: count(reviews.value?.overall.n, `${reviews.value?.overall.n} 則`) },
])

const f = reactive({ intro: '', avatar: null, prefTeam: '', prefComm: '', prefPlan: '', desiredRoles: '', hoursPerWeek: 8, slots: new Set() })
// 每週時數會被隊伍佔用（待改進事項 6-b）：加入或開隊就扣掉那支隊伍每週需要的時數，不夠就不能再加入；這一格不能低於已經答應的時數
const committed = computed(() => me.value?.committedHours || 0)
const hoursNote = computed(() => committed.value
  ? `你的隊伍已經佔用每週 ${committed.value} 小時，還能投入 ${Math.max(0, (f.hoursPerWeek || 0) - committed.value)} 小時。這一格不能低於 ${committed.value}；要調低，先退出其中一支隊伍。`
  : '加入隊伍或自己開隊，會佔用這裡的時數；剩下的時數不夠，就不能再加入新的隊伍。')
const ns = reactive({ skillId: null, level: 2, note: '' })
const blankAward = () => ({ competition: '', level: 'CAMPUS', rank: 'TOP3', awardDate: '', proofUrl: '', skillIds: [] })
const blankCred = (type = 'CERTIFICATE') => ({ type, catalogId: null, title: '', issuer: '', tier: 2, obtainedOn: '', proofUrl: '', skillIds: [] })
const na = ref(blankAward()), nc = ref(blankCred())

function fill() {
  const x = p.value
  Object.assign(f, { intro: x.intro || '', avatar: x.avatar || null, prefTeam: x.prefTeam || '', prefComm: x.prefComm || '', prefPlan: x.prefPlan || '',
    desiredRoles: x.desiredRoles || '', hoursPerWeek: me.value.availability?.hoursPerWeek ?? 8, slots: new Set(x.timeSlots || []) })
}
/** 後端每次修改都回傳整份 /me：直接換上去，其他分頁的資料下次切過去再重新載入 */
function apply(data) { me.value = data; store.user = data; resume.value = null }      // 表單裡還沒儲存的內容不動
async function reload() { apply(await get('/me')); loadTab() }
async function loadTab() {
  try {
    if (tab.value === 'view' && !resume.value) resume.value = await get(`/users/${me.value.id}/resume`)
    else if (tab.value === 'edit' && !reviews.value) reviews.value = await get('/me/reviews')
    else if (tab.value === 'growth' && (!gaps.value || !wanted.value)) await loadGrowth()
  } catch (e) { store.notify(e.message, 'error') }
}
async function loadGrowth() {
  const [w, r] = await Promise.all([get('/me/wanted-competitions'), get('/agents/competitions?limit=6')])
  wanted.value = w.items; wantLimit.value = w.limit; gaps.value = r.recommended
}
/** 加入或移除「想參加的比賽」，做完重新整理這一頁的兩份清單 */
async function setWant(c, on) {
  busy.value = true
  try {
    await (on ? put('/me/wanted-competitions/' + c.id) : del('/me/wanted-competitions/' + c.id))
    await loadGrowth(); store.notify(on ? `已加入想參加的比賽：${c.shortName || c.name}` : `已移除：${c.shortName || c.name}`, 'success')
  } catch (e) { store.notify(e.message, 'error') } finally { busy.value = false }
}
async function run(fn, done = '已更新') {
  busy.value = true
  try { const r = await fn(); if (r && r.id) apply(r); else await reload(); gaps.value = null; wanted.value = null; store.notify(done, 'success'); return true }
  catch (e) { store.notify(e.message, 'error'); return false } finally { busy.value = false }
}
const toggle = (key) => run(() => put('/me/profile', { [key]: !p.value[key] }),
  key === 'openToInvite' ? (p.value.openToInvite ? '已關閉：不會被列出，也不會收到邀請' : '已開放：隊長可以找到你、邀請你') : (p.value.showRecords ? '已改成不公開' : '已公開名稱與日期'))
const saveBasic = () => run(() => put('/me/profile', { intro: f.intro, avatar: f.avatar || '' }), '已儲存')
const savePrefs = () => run(() => put('/me/profile', { prefTeam: f.prefTeam, prefComm: f.prefComm, prefPlan: f.prefPlan, desiredRoles: f.desiredRoles, hoursPerWeek: f.hoursPerWeek, timeSlots: [...f.slots] }), '合作偏好已儲存')
function flip(k) { const s = new Set(f.slots); s.has(k) ? s.delete(k) : s.add(k); f.slots = s }
function quick(mode) {
  const s = new Set()
  for (let d = 0; d < 7; d++) for (let t = 0; t < 4; t++) if (mode === 'all' || (mode === 'weekday' && d < 5 && t === 3) || (mode === 'weekend' && d >= 5)) s.add(`${d}-${t}`)
  f.slots = s
}
async function addSkill() { if (await run(() => put('/me/skills', [{ skillId: ns.skillId, level: ns.level, note: ns.note.trim() }]), '技能已更新')) Object.assign(ns, { skillId: null, note: '' }) }
async function addAward() { if (await run(() => post('/me/awards', na.value), '已新增')) na.value = blankAward() }
async function addCredential() {
  const c = nc.value
  const body = { type: c.type, title: c.title, issuer: c.issuer, obtainedOn: c.obtainedOn, catalogId: c.type === 'CERTIFICATE' ? c.catalogId : null, tier: c.tier, proofUrl: c.proofUrl, skillIds: c.skillIds }
  if (await run(() => post('/me/credentials', body), '已新增')) nc.value = blankCred(c.type)
}
watch(tab, loadTab)
onMounted(async () => { try { await store.loadMeta(); apply(await get('/me')); fill(); await loadTab() } catch (e) { store.notify(e.message, 'error') } })
</script>
