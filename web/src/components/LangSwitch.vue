<template>
  <!-- 語言切換：每個選項用那個語言自己的寫法，不論現在是哪一種語言都看得懂 -->
  <div class="segment langsw" role="group" :aria-label="keep('語言 / Language')">
    <button v-for="l in LOCALES" :key="l.code" type="button" :class="{ on: l.code === locale }" :aria-pressed="l.code === locale" :lang="l.code" :data-lang="l.code" @click="setLocale(l.code)">{{ asIs(l.label) }}</button>
  </div>
</template>
<script setup>
// 3.1 第 5 批（D113）：按下去會存下選擇並重新載入頁面；登入中的帳號會在重新載入後把選擇存進帳號（store.js 的 syncLocale）
import { LOCALES, locale, setLocale, keep, asIs } from '../i18n'
</script>
