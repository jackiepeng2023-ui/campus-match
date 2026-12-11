<template>
  <div :class="{ container: !store.user }" class="legal">
    <p v-if="!store.user" style="margin:0 0 14px"><router-link to="/login" class="small strong">← 回登入頁</router-link></p>
    <div v-if="error" class="empty">讀不到這一頁的內容，請稍後再試。</div>
    <div v-else-if="!doc" class="empty">載入中…</div>
    <article v-else class="panel" :lang="zh ? 'zh-Hant' : 'en'">
      <h1 style="margin-top:0">{{ asIs(doc.title) }}</h1>
      <p class="sub small">最後更新：{{ legal.version }}</p>
      <!-- 英文介面：英文是參考用的翻譯，以繁體中文版為準；按一下換成中文原文（和註冊頁的同意內容相同的做法） -->
      <p v-if="isEn" class="hint">英文版是參考用的翻譯，以繁體中文版為準。
        <button type="button" class="linkbtn" @click="showZh = !showZh">{{ asIs(showZh ? 'Show the English translation' : keep('查看中文原文')) }}</button></p>
      <p v-for="(p, i) in doc.intro" :key="'i' + i">{{ asIs(p) }}</p>
      <section v-for="s in doc.sections" :key="s.h">
        <h2>{{ asIs(s.h) }}</h2>
        <template v-for="(b, i) in s.body" :key="i">
          <!-- 一段可以是文字、清單或連結。先判斷是不是文字：字串本身就有 .link（舊的 String.prototype.link），不能拿 b.link 判斷 -->
          <p v-if="typeof b === 'string'">{{ asIs(b) }}</p>
          <ul v-else-if="b.list"><li v-for="x in b.list" :key="x">{{ asIs(x) }}</li></ul>
          <p v-else-if="b.link"><a :href="b.link.url" target="_blank" rel="noopener">{{ asIs(b.link.text) }}</a></p>
        </template>
      </section>
      <!-- 開源授權那一頁：元件清單與授權全文 -->
      <template v-if="kind === 'licenses'">
        <div class="tablewrap"><table>
          <tr><th>元件</th><th>授權</th><th>用在哪裡</th></tr>
          <tr v-for="c in legal.components" :key="c.name"><td><a :href="c.url" target="_blank" rel="noopener">{{ c.name }}</a> <span class="sub small">{{ c.version }}</span><div class="sub small">{{ c.copyright }}</div></td>
            <td>{{ c.license }}</td><td class="small">{{ asIs(zh ? c.zh : c.en) }}</td></tr>
        </table></div>
        <h2>授權全文</h2>
        <section v-for="(text, name) in legal.licenseTexts" :key="name" lang="en">
          <h3>{{ name }}</h3><pre class="prompt">{{ text }}</pre>
        </section>
      </template>
      <p class="sub small" style="margin-top:22px">營運者：{{ legal.operator.name }}　聯絡：<span class="select">{{ legal.operator.email }}</span></p>
    </article>
  </div>
</template>
<script setup>
// /privacy、/terms、/licenses：不用登入就能看。文字從伺服器拿（legal/legal.js），App 的「關於」用的是同一份
import { ref, computed, onMounted } from 'vue'
import { useRoute } from 'vue-router'
import { store } from '../store'
import { isEn, asIs, keep } from '../i18n'
import { legal, loadLegal } from '../legal/legal'
const route = useRoute()
const kind = computed(() => route.path.slice(1))
const showZh = ref(false), error = ref(false)
const zh = computed(() => !isEn || showZh.value)
const doc = computed(() => legal.value && legal.value.docs[kind.value] && legal.value.docs[kind.value][zh.value ? 'zh' : 'en'])
onMounted(() => loadLegal().catch(() => { error.value = true }))
</script>
<style scoped>
.legal { max-width: 860px; margin: 0 auto; }
.legal h2 { font-size: 19px; margin: 26px 0 8px; }
.legal h3 { font-size: 15px; margin: 16px 0 6px; }
.legal p, .legal li { line-height: 1.8; }
.legal ul { padding-left: 22px; margin: 6px 0 10px; }
.legal .select { user-select: all; overflow-wrap: anywhere; }
</style>
