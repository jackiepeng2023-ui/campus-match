import { createApp } from 'vue'
import { createRouter, createWebHashHistory } from 'vue-router'
import App from './App.vue'
import './style.css'
import { token } from './api'
import { store } from './store'

// 主線：找比賽 → 開隊或找隊（找隊友）→ 申請／邀請 → 洽談（訊息）→ 成隊 → 報名追蹤；找老師與個人頁是旁邊的兩格
const routes = [
  { path: '/', redirect: '/competitions' },                                        // 首頁是「找比賽」
  { path: '/login', component: () => import('./views/Login.vue'), meta: { public: true } },
  { path: '/privacy', component: () => import('./views/Legal.vue'), meta: { public: true, legal: true } },      // 隱私權政策、服務條款、開源授權：不用登入就能看
  { path: '/terms', component: () => import('./views/Legal.vue'), meta: { public: true, legal: true } },
  { path: '/licenses', component: () => import('./views/Legal.vue'), meta: { public: true, legal: true } },
  { path: '/verify', component: () => import('./views/Verify.vue'), meta: { public: true, legal: true } },      // 驗證信裡的連結（FR-01）：不用登入
  { path: '/competitions', component: () => import('./views/Competitions.vue') },
  { path: '/competitions/:id', component: () => import('./views/CompetitionDetail.vue') },
  { path: '/teams', component: () => import('./views/Teams.vue') },               // ?tab=people 是「找同學」
  { path: '/teams/:id', component: () => import('./views/Team.vue') },
  { path: '/cases/:id', component: () => import('./views/Team.vue') },            // 通知裡的連結沿用 /cases/…
  { path: '/cases/:id/review', component: () => import('./views/Review.vue') },
  { path: '/teachers', component: () => import('./views/Teachers.vue') },
  { path: '/messages', component: () => import('./views/Messages.vue') },
  { path: '/messages/:id', component: () => import('./views/Messages.vue') },
  { path: '/profile', component: () => import('./views/Profile.vue') },           // ?tab=edit、?tab=growth
  { path: '/users/:id', component: () => import('./views/PublicProfile.vue') },
  { path: '/notifications', component: () => import('./views/Notifications.vue') },
  { path: '/account', component: () => import('./views/Account.vue') },
  { path: '/assistant', component: () => import('./views/Assistant.vue') },
  { path: '/admin', component: () => import('./views/Admin.vue') },
  { path: '/cases', redirect: '/teams' },
  { path: '/growth', redirect: '/profile?tab=growth' },
  { path: '/:rest(.*)*', redirect: '/' },
]
const router = createRouter({ history: createWebHashHistory(), routes, scrollBehavior: (to, from) => to.path === from.path ? undefined : { top: 0 } })
router.beforeEach(async (to) => {
  if (to.meta.public) { if (to.meta.legal && token() && !store.user) await store.loadMe(); return true }     // 登入中的人看條款時，頁首與底部選單照常
  if (!token()) return '/login'
  if (!store.user) await store.loadMe()
  if (!store.user) return '/login'
  return true
})
createApp(App).use(router).mount('#app')
