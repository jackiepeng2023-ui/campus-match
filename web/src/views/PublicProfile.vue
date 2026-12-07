<template>
  <div v-if="r">
    <div class="crumb"><a href="#" @click.prevent="router.back()">‹ 回上一頁</a></div>
    <div class="head" style="margin-bottom:10px">
      <div><h1>{{ r.isMe ? '我的個人履歷' : r.name + ' 的履歷' }}</h1>
        <p class="lead">{{ r.isMe ? '這是別人看到的樣子。' : '列出技能階級、合作偏好、合作互評，以及本人公開的證照、作品與得獎名稱；成績、分數與證明連結只有本人看得到。' }}</p></div>
      <router-link v-if="r.isMe" to="/profile?tab=edit" class="btn">編輯履歷</router-link>
      <router-link v-else-if="r.openToInvite && student" to="/teams?tab=people" class="btn white">到「找同學」邀請</router-link>
    </div>
    <ResumeSheet :r="r" />
  </div>
  <div v-else class="empty">{{ missing ? '找不到這位同學，可能已經刪除帳號。' : '載入中…' }}</div>
</template>
<script setup>
// 看履歷：別人的履歷（/users/:id）。資料來自不含分數的 /users/{id}/resume。
import { ref, onMounted } from 'vue'
import { useRoute, useRouter } from 'vue-router'
import { get } from '../api'
import { store } from '../store'
import ResumeSheet from '../components/ResumeSheet.vue'
const route = useRoute(), router = useRouter(), r = ref(null), missing = ref(false)
const student = store.user.role !== 'ADMIN'
onMounted(async () => { try { r.value = await get(`/users/${route.params.id}/resume`) } catch (e) { missing.value = true; if (e.status !== 404) store.notify(e.message, 'error') } })
</script>
