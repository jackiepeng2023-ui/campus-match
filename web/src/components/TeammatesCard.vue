<template>
  <div>
    <div class="kv">
      <span>這次要找</span><span>「{{ data.context.title }}」的隊友 · 每週 {{ data.context.hoursPerWeek }} 小時 · {{ data.context.startDate }} ~ {{ data.context.endDate }} · 還可以找 {{ data.context.seats }} 人</span>
      <span>需要的技能</span><span><span v-for="c in data.coverage" :key="c.skillId" class="chip" style="margin:0 4px 4px 0" :style="c.status === 'MET' ? 'background:var(--green-bg)' : 'background:var(--red-bg)'">{{ c.name }}<span v-if="c.importance === 'CORE'" class="tag-req">核心</span>
        <span class="muted">{{ c.status === 'MET' ? c.by.join('、') + ' 會' : c.status === 'BELOW' ? '只到' + c.best + '，需要' + c.required : '還沒人會，需要' + c.required }}</span></span></span>
      <template v-if="data.suggestedTeam.picks.length"><span>建議組合</span><span><span v-for="p in data.suggestedTeam.picks" :key="p.userId" class="chip" style="margin:0 4px 4px 0"><strong>{{ p.name }}</strong>（{{ p.department }}）補 {{ p.fills.join('、') }}</span>
        <span class="sub small">→ {{ data.suggestedTeam.remainingGaps.length ? '補上之後還缺 ' + data.suggestedTeam.remainingGaps.join('、') : '這樣需要的技能就都有人會了' }}</span></span></template>
    </div>
    <!-- 候選人：依推薦順序排列，不顯示分數；理由只講補上哪些技能、跨不跨系、每週可投入的時間 -->
    <div v-if="!data.candidates.length" class="sub small" style="margin-top:8px">目前沒有時間配得上、身分符合，又能補上這些技能的同學。</div>
    <p v-else class="sub small" style="margin:10px 0 0">可以補上的同學，越前面越推薦：</p>
    <div v-for="c in data.candidates.slice(0, limit)" :key="c.userId" class="item-row" style="margin-top:8px">
      <div class="row between">
        <label style="display:flex;gap:8px;align-items:center;margin:0;color:var(--text);font-size:14px"><input v-if="selectable" type="checkbox" style="width:auto" :checked="modelValue.includes(c.userId)" @change="toggle(c.userId)" />
          <router-link :to="'/users/' + c.userId" style="flex:none"><strong>{{ c.name }}</strong></router-link><span class="sub small" style="min-width:0">{{ c.college }} {{ c.department }} · {{ labels.degree[c.degree] }}{{ c.year }}年級</span></label>      <!-- flex:none：旁邊的系所太長時，姓名不跟著縮（縮了會一個字一行） -->
        <span v-if="c.hoursPerWeek" class="sub small">每週還能投入 {{ c.hoursPerWeek }} 小時</span>
      </div>
      <ul class="tight"><li v-for="r in c.why || c.complementReasons || []" :key="r">{{ r }}</li></ul>
    </div>
    <div v-if="data.blocked && data.blocked.length" class="sub small" style="margin-top:8px">技能符合，但現在不能邀請：{{ data.blocked.map(b => b.name + (b.reason ? t('——') + td(b.reason) : '')).join('；') }}</div>
  </div>
</template>
<script setup>
// AI 助理的隊友卡片
import { labels } from '../store'
import { t, td } from '../i18n'                 // 不能邀請的原因是伺服器的訊息：一筆一筆翻（整串接起來之後就對不到字典了）
const props = defineProps({ data: Object, selectable: Boolean, modelValue: { type: Array, default: () => [] }, limit: { type: Number, default: 6 } })
const emit = defineEmits(['update:modelValue'])
const toggle = (id) => emit('update:modelValue', props.modelValue.includes(id) ? props.modelValue.filter(x => x !== id) : [...props.modelValue, id])
</script>
