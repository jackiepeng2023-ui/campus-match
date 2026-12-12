<template>
  <div>
    <header class="top" v-if="store.user">
      <div class="top-in">
        <router-link to="/" class="logo" aria-label="Fomo鬆 首頁"><Squirrel pose="head" :size="40" /><span>FOMO<b>鬆</b></span></router-link>
        <nav class="mainnav" aria-label="主選單">
          <router-link v-for="t in tabs" :key="t.to" :to="t.to" :class="{ on: t.on }" :aria-current="t.on ? 'page' : null">{{ t.label }}<span v-if="t.badge" class="badge">{{ t.badge }}</span></router-link>
        </nav>
        <div class="tools">
          <router-link v-if="student" to="/assistant" class="round ai" aria-label="AI 助理"><Squirrel pose="wink" :size="40" /></router-link>
          <router-link to="/notifications" class="round bell" :class="{ on: route.path === '/notifications' }" :aria-label="store.unread ? `通知中心，${store.unread} 則未讀` : '通知中心'" title="通知中心">
            <Ico name="bell" /><span v-if="store.unread" class="badge">{{ store.unread > 99 ? '99+' : store.unread }}</span>
          </router-link>
          <router-link to="/account" class="round me" :class="{ on: route.path === '/account' }" :aria-label="`個人管理中心（${store.user.name}）`" title="個人管理中心"><img v-if="myAvatar" :src="myAvatar" alt="" /><template v-else>{{ initial(store.user.name) }}</template></router-link>
        </div>
      </div>
    </header>
    <div v-if="store.user && rt.state === 'polling'" class="offline" role="status">即時連線中斷，先改成每 10 秒更新一次，正在重新連線。</div>

    <main :class="store.user ? ['page', { fabpad: showAi }] : ''">
      <p v-if="student && store.user.emailVerified === false && route.path !== '/account'" class="verify-bar small" role="status">還沒驗證信箱：驗證之前不能申請、邀請與傳訊息。<router-link to="/account?tab=settings">去驗證 ›</router-link></p>
      <router-view :key="viewKey" /><SiteFooter v-if="!route.path.startsWith('/messages')" /></main>

    <nav class="tabbar" v-if="store.user" aria-label="主選單">
      <router-link v-for="t in tabs" :key="t.to" :to="t.to" :class="{ on: t.on }"><Ico :name="t.icon" :size="22" />{{ t.label }}<span v-if="t.badge" class="badge">{{ t.badge }}</span></router-link>
    </nav>

    <!-- AI 助理：桌機是右下角的浮動視窗（訊息頁的右下角是「傳送」，不放）；手機從頁首的按鈕進整頁 -->
    <button v-if="showAi && !ai" type="button" class="fab" aria-label="打開 AI 助理" aria-haspopup="dialog" @click="openAi"><Squirrel pose="wink" :size="42" /><span class="lbl">AI 助理</span></button>
    <aside v-if="aiMounted && student && route.path !== '/assistant'" v-show="ai && showAi" class="ai-pop" role="dialog" aria-label="AI 助理" @keydown.esc="ai = false">
      <div class="ai-pop-head">
        <Squirrel pose="wink" :size="36" /><b>AI 助理</b>
        <button type="button" class="btn sm white" @click="panel?.newSession(); aiPane = 'chat'">新對話</button>
        <router-link to="/assistant" class="btn sm white" aria-label="開成整頁" title="開成整頁" @click="ai = false"><Ico name="expand" :size="16" /></router-link>
        <button type="button" class="close" aria-label="關閉 AI 助理" @click="ai = false">×</button>
      </div>
      <div class="ai-pop-tabs" role="tablist" aria-label="AI 助理的分頁">
        <button type="button" role="tab" :aria-selected="aiPane === 'chat'" :class="{ on: aiPane === 'chat' }" @click="aiPane = 'chat'">對話</button>
        <button type="button" role="tab" :aria-selected="aiPane === 'history'" :class="{ on: aiPane === 'history' }" @click="aiPane = 'history'">紀錄</button>
      </div>
      <div class="ai-pop-body"><Assistant ref="panel" :pane="aiPane" @opened="aiPane = 'chat'" /></div>
    </aside>
    <div v-if="store.toast" class="toast" :class="store.toast.kind" role="status">{{ store.toast.message }}</div>
  </div>
</template>
<script setup>
import { ref, computed, watch, onMounted, defineAsyncComponent } from 'vue'
import { useRoute } from 'vue-router'
import { store, initial } from './store'
import { rt, connect, disconnect, onEvent } from './realtime'
import Ico from './components/Ico.vue'
import Squirrel from './components/Squirrel.vue'
import SiteFooter from './components/SiteFooter.vue'
import { AVATARS } from './components/Avatar.vue'
const Assistant = defineAsyncComponent(() => import('./views/Assistant.vue'))

const route = useRoute()
const ai = ref(false), aiMounted = ref(false), panel = ref(null), aiPane = ref('chat')     // aiPane：浮動視窗的分頁，'chat' 或 'history'
const student = computed(() => store.user && store.user.role !== 'ADMIN')
const myAvatar = computed(() => AVATARS[store.user?.profile?.avatar] || null)      // 在個人頁選了松鼠頭像，右上角就換成那一張；沒選用姓名第一個字

// 主選單五格：找比賽、找隊友、找老師、訊息、個人頁（管理員沒有個人頁，最後一格是「管理」）
const tabs = computed(() => {
  const p = route.path
  return [
    { to: '/competitions', label: '找比賽', icon: 'trophy', on: p.startsWith('/competitions') },
    { to: '/teams', label: '找隊友', icon: 'team', on: p.startsWith('/teams') || /^\/cases\/\d+/.test(p) },
    { to: '/teachers', label: '找老師', icon: 'cap', on: p.startsWith('/teachers') },
    { to: '/messages', label: '訊息', icon: 'chat', on: p.startsWith('/messages'), badge: store.unreadMessages || null },
    student.value ? { to: '/profile', label: '個人頁', icon: 'me', on: p === '/profile' || p.startsWith('/users') } : { to: '/admin', label: '管理', icon: 'gear', on: p === '/admin' },
  ]
})
// 同一頁只換查詢參數（找隊友的子分頁、個人頁的分頁、訊息頁切換對話）不重建整頁；換頁才重新載入
const viewKey = computed(() => route.path.startsWith('/messages') ? 'messages' : route.path)
const showAi = computed(() => student.value && route.path !== '/assistant' && !route.path.startsWith('/messages'))
function openAi() { aiMounted.value = true; ai.value = true }

// 登入後連上即時通道、載入對話列表；登出就斷線，浮動視窗也收掉
watch(() => store.user?.id, (id) => { if (id) { connect(); store.loadConversations() } else { disconnect(); ai.value = aiMounted.value = false } }, { immediate: true })
onMounted(() => onEvent((ev) => store.onRealtime(ev)))
</script>
