<template>
  <!-- 每一頁最下面：營運者、聯絡方式、隱私權政策、服務條款、開源授權（營運者與 Email 和 /privacy 那一份是同一個來源） -->
  <footer class="sitefoot">
    <span v-if="legal">Fomo鬆 由 {{ legal.operator.name }} 個人營運</span>
    <span v-if="legal">聯絡 <span class="select">{{ legal.operator.email }}</span></span>
    <router-link to="/privacy">隱私權政策</router-link>
    <router-link to="/terms">服務條款</router-link>
    <router-link to="/licenses">開源授權與素材來源</router-link>
  </footer>
</template>
<script setup>
import { onMounted } from 'vue'
import { legal, loadLegal } from '../legal/legal'
onMounted(() => loadLegal().catch(() => { /* 讀不到就只留三個連結 */ }))
</script>
