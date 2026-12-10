import { defineConfig } from 'vite'
import vue from '@vitejs/plugin-vue'
import autoI18n from './build/auto-i18n.mjs'

// 開發時把 /api 與 /ws 轉給後端；後端不在 8080 時用 VITE_PROXY_TARGET 指定
const target = process.env.VITE_PROXY_TARGET || 'http://localhost:8080'
export default defineConfig({
  plugins: [
    vue({ template: { compilerOptions: { hoistStatic: false } } }),      // 不把靜態內容先做成 HTML 字串：auto-i18n 要看得到每一段文字
    autoI18n({ report: process.env.I18N_REPORT || null }),               // 把寫死的中文包起來，英文時查字典（build/auto-i18n.mjs）
  ],
  server: {
    port: 5173,
    proxy: { '/api': { target, changeOrigin: true }, '/ws': { target: target.replace(/^http/, 'ws'), ws: true } }
  }
})
