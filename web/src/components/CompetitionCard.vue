<template>
  <div class="item-row">
    <div><router-link :to="'/competitions/' + c.id"><strong>{{ c.shortName || c.name }}</strong></router-link>
      <span class="pill" style="margin-left:6px">{{ c.category }}</span> <span class="pill">{{ labels.level[c.level] }}</span>
      <span class="pill" :class="c.status === 'OPEN' ? (c.daysLeft <= 14 ? 'orange' : 'green') : c.status === 'CLOSED' ? 'red' : ''" style="margin-left:4px">{{ c.status === 'OPEN' ? '報名截止 ' + c.applyDeadline + '（剩 ' + c.daysLeft + ' 天）' : c.status === 'CLOSED' ? '報名已截止 ' + c.applyDeadline : '報名日期未公告' }}</span></div>
    <div class="sub small" style="margin-top:2px">{{ c.organizer }} · {{ c.teamMax === 1 ? '個人賽' : '每隊 ' + teamSizeText(c.teamMin, c.teamMax) }}{{ c.advisorRequired ? ' · 需要指導老師' : '' }}</div>
    <!-- 比對過我的技能：只講已具備、還不夠、還缺；適合程度用清單的先後表示，不顯示分數 -->
    <template v-if="c.rated">
      <div class="kv" style="margin-top:8px">
        <span>已具備</span><span><span v-for="s in c.strengths" :key="s.skillId" class="chip" style="margin:0 4px 4px 0">{{ s.name }}<span v-if="s.core" class="tag-req">核心</span> <span class="lv">{{ s.mine }}</span> <span class="pill" :class="trustColor(s.trust)">{{ s.trust }}</span></span><span v-if="!c.strengths.length" class="muted">還沒有</span></span>
        <template v-if="c.weaknesses.length"><span>還不夠</span><span><span v-for="s in c.weaknesses" :key="s.skillId" class="chip" style="margin:0 4px 4px 0">{{ s.name }}<span v-if="s.core" class="tag-req">核心</span> <span class="muted">目前{{ s.mine }}，需要{{ s.required }}</span></span></span></template>
        <template v-if="c.gaps.length"><span>還缺</span><span><span v-for="s in c.gaps" :key="s.skillId" class="chip" style="margin:0 4px 4px 0;background:var(--red-bg)">{{ s.name }}<span v-if="s.core" class="tag-req">核心</span> <span class="muted">需要{{ s.required }}</span></span></span></template>
      </div>
      <ul class="tight" v-if="c.blockedBy && c.blockedBy.length" style="color:var(--red)"><li v-for="b in c.blockedBy" :key="b">不能報名：{{ b }}</li></ul>
      <ul class="tight" v-if="showReasons && c.notes"><li v-for="r in c.notes" :key="r">{{ r }}</li></ul>
    </template>
    <div v-else class="row" style="margin-top:6px"><span v-for="s in c.skills" :key="s.skillId" class="chip">{{ s.name }} <span class="lv">{{ s.tier }}</span> <span :class="s.importance === 'CORE' ? 'tag-req' : 'tag-opt'">{{ labels.importance[s.importance] }}</span></span></div>
    <slot></slot>
  </div>
</template>
<script setup>
// AI 助理的比賽卡片
import { labels, trustColor, teamSizeText } from '../store'
defineProps({ c: Object, showReasons: Boolean })
</script>
