<template>
  <article class="cv-sheet">
    <header class="cv-header">
      <Avatar :name="r.name" :avatar="r.avatar" :size="104" />
      <div style="min-width:0">
        <h1>{{ r.name }}</h1>
        <div class="cv-subtitle">{{ r.college }}　／　{{ r.department }}　／　{{ grade(r.degree, r.year) }}</div>
        <div class="cv-pillrow">
          <span class="cv-pill" :class="{ off: !r.openToInvite }">{{ r.openToInvite ? '開放被邀請' : '目前不接受邀請' }}</span>
          <span v-if="r.hoursPerWeek != null" class="cv-pill">每週可投入 {{ r.hoursPerWeek }} 小時</span>
        </div>
      </div>
    </header>

    <div class="cv-body">
      <section class="cv-section cv-wide">
        <h2>關於我</h2>
        <p v-if="r.intro" class="cv-intro">{{ r.intro }}</p>
        <p v-else class="cv-empty">{{ r.isMe ? '還沒寫自我介紹。到「編輯履歷」寫一段話，讓隊長知道你想做什麼。' : '還沒寫自我介紹。' }}</p>
      </section>

      <section class="cv-section">
        <h2>專業技能</h2>
        <div v-for="s in r.skills" :key="s.skillId" class="cv-entry">
          <strong>{{ s.name }}</strong>
          <small>{{ s.tier }} · {{ s.trustLabel }}{{ s.evidenceTypes.length ? '（' + s.evidenceTypes.join('、') + '）' : '' }}</small>
          <p v-if="s.note">{{ s.note }}</p>
        </div>
        <p v-if="!r.skills.length" class="cv-empty">{{ r.isMe ? '還沒有技能。到「編輯履歷」做技能自評，只填這一項就能申請與被推薦。' : '還沒有達到初階的技能。' }}</p>
      </section>

      <section class="cv-section">
        <h2>合作偏好</h2>
        <div class="cv-detail"><span>合作形式</span><strong>{{ PREF.prefTeam.options[r.prefTeam] || '未填' }}</strong></div>
        <div class="cv-detail"><span>溝通方式</span><strong>{{ PREF.prefComm.options[r.prefComm] || '未填' }}</strong></div>
        <div class="cv-detail"><span>規劃習慣</span><strong>{{ PREF.prefPlan.options[r.prefPlan] || '未填' }}</strong></div>
        <div class="cv-detail"><span>每週可投入</span><strong>{{ r.hoursPerWeek != null ? r.hoursPerWeek + ' 小時' : '未填' }}</strong></div>
        <div class="cv-detail"><span>可合作時間</span><strong>{{ slotSummary(r.timeSlots) }}</strong></div>
        <div class="cv-detail"><span>希望角色</span><strong>{{ r.desiredRoles || '未填' }}</strong></div>
      </section>

      <section class="cv-section">
        <h2>合作互評</h2>
        <div v-if="r.tags.length" class="peer-tags"><span v-for="t in r.tags" :key="t.code" class="peer-tag">{{ t.label }} ×{{ t.count }}</span></div>
        <p class="cv-empty" :style="r.tags.length ? 'margin-top:10px' : ''">{{ r.reviewCount ? `來自 ${r.reviewCount} 則隊友的互評。雙方都送出後才會計入。` : '還沒有互評。比賽結束後，隊友給的標籤會累計在這裡。' }}</p>
      </section>

      <section class="cv-section">
        <h2>參賽紀錄</h2>
        <div v-for="t in r.teams" :key="t.id" class="cv-entry">
          <strong>{{ t.competition }}</strong><small>隊伍「{{ t.title }}」{{ t.isOwner ? ' · 隊長' : '' }} · {{ fmtDate(t.closedAt) }} 結束</small>
        </div>
        <p v-if="!r.teams.length" class="cv-empty">還沒有紀錄。在平台上成隊、完成報名的比賽結束後，會出現在這裡。</p>
      </section>

      <section v-if="r.showRecords || r.isMe" class="cv-section cv-wide">
        <h2>證照、作品與得獎</h2>
        <p v-if="r.isMe" class="hintbar" style="margin-bottom:14px">{{ r.showRecords
          ? '這一區登入的同學都看得到：名稱、發證單位或獎項名次、日期、相關技能與是否已驗證；沒有證明連結、成績與分數。不想公開的話，到「編輯履歷」關掉「公開證照、作品與得獎的名稱」。'
          : '你關掉了公開，這一區目前只有你看得到。到「編輯履歷」打開「公開證照、作品與得獎的名稱」，別人就看得到。' }}</p>
        <div class="grid grid-2" style="gap:0 55px">
          <div>
            <div v-for="c in r.credentials" :key="'c' + c.id" class="cv-entry">
              <strong>{{ c.title }}</strong>
              <small>{{ c.type === 'CERTIFICATE' ? '證照' : '作品集' }}{{ c.issuer ? ' · ' + c.issuer : '' }}{{ c.obtainedOn ? ' · ' + c.obtainedOn : '' }} · {{ c.verified ? '已驗證' : '自述' }}</small>
              <p v-if="c.skills">相關技能：{{ c.skills }}</p>
            </div>
            <p v-if="!r.credentials.length" class="cv-empty">還沒有證照或作品集。</p>
          </div>
          <div>
            <div v-for="a in r.awards" :key="'a' + a.id" class="cv-entry">
              <strong>{{ a.competition }}</strong>
              <small>{{ labels.level[a.level] }} · {{ labels.rank[a.rank] }} · {{ a.awardDate }} · {{ a.verified ? '已驗證' : '自述' }}</small>
              <p v-if="a.skills">相關技能：{{ a.skills }}</p>
            </div>
            <p v-if="!r.awards.length" class="cv-empty">還沒有得獎紀錄。</p>
          </div>
        </div>
      </section>
    </div>
    <div class="cv-endline"></div>
  </article>
</template>
<script setup>
// 履歷（別人看到的樣子）：個人頁的「履歷總覽」和「看履歷」共用。只放技能階級與可信狀態、合作偏好、合作標籤、參賽紀錄；沒有成績與分數。
import { labels, grade, fmtDate, slotSummary, PREF } from '../store'
import Avatar from './Avatar.vue'
defineProps({ r: { type: Object, required: true } })
</script>
