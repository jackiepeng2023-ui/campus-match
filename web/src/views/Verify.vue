<template>
  <div class="verify-page">
    <div class="card" style="max-width:520px;margin:40px auto;text-align:center;padding:28px 22px">
      <Squirrel :pose="state === 'ok' ? 'cheer' : 'stand'" :size="104" />
      <h1 v-if="state === 'busy'">驗證中…</h1>
      <template v-else-if="state === 'ok'">
        <h1>信箱驗證完成</h1>
        <p class="lead">現在可以申請加入隊伍、邀請同學與傳訊息了。</p>
      </template>
      <template v-else>
        <h1>驗證沒有成功</h1>
        <p class="lead" role="alert">{{ error }}</p>
      </template>
      <div style="margin-top:18px"><router-link :to="signedIn ? '/competitions' : '/login'" class="btn">{{ signedIn ? '回到 Fomo鬆' : '去登入' }}</router-link></div>
    </div>
  </div>
</template>
<script setup>
// 驗證信裡的連結（FR-01）：#/verify?token=…。不用登入；成功之後已登入的人重新載入帳號，橫幅就會消失
import { ref, watch } from 'vue'
import { useRoute } from 'vue-router'
import { post, token } from '../api'
import { store } from '../store'
import { td } from '../i18n'
import Squirrel from '../components/Squirrel.vue'

const route = useRoute()
const state = ref('busy'), error = ref(''), signedIn = !!token()
async function run(code) {
  state.value = 'busy'; error.value = ''
  try {
    await post('/auth/verify-email', { token: String(code || '') })
    state.value = 'ok'
    if (signedIn) store.loadMe()
  } catch (e) { state.value = 'failed'; error.value = [e.message, ...(e.reasons || []).map(td)].join(' ') }
}
watch(() => route.query.token, run, { immediate: true })          // 同一頁換了連結（例如先點了舊的信）也會重新驗證
</script>
