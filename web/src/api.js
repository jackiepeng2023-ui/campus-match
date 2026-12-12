// REST 客戶端：網頁與 iOS 共用同一套 API（/api/v1）
import { td } from './i18n'

const BASE = (import.meta.env.VITE_API_BASE || '') + '/api/v1'

export function token() { return localStorage.getItem('token') }
export function setToken(t) { t ? localStorage.setItem('token', t) : localStorage.removeItem('token') }

// 伺服器的現在時間：每個 API 回應都帶 X-Server-Time。示範模式的系統日期是固定的、Demo 時還會快轉，
// 所以畫面上的倒數（還有幾小時）與「今天、昨天」要用伺服器的時間算，不能用這台裝置的時間。
let skew = 0                                                       // 伺服器時間 − 裝置時間（毫秒）
export const serverNow = () => Date.now() + skew
function syncClock(res) { const t = Date.parse(res.headers.get('X-Server-Time') || ''); if (!Number.isNaN(t)) skew = t - Date.now() }

export async function api(method, path, body) {
  const headers = { 'Content-Type': 'application/json' }
  const t = token()
  if (t) headers.Authorization = 'Bearer ' + t
  const res = await fetch(BASE + path, { method, headers, body: body === undefined ? undefined : JSON.stringify(body) })
  syncClock(res)
  if (res.status === 204) return null
  const data = await res.json().catch(() => null)
  if (!res.ok) {
    if (res.status === 401 && !path.startsWith('/auth/')) { setToken(null); location.hash = '#/login' }
    if (res.status === 403 && data && data.code === 'ACCOUNT_SUSPENDED' && !path.startsWith('/auth/')) suspended(data.message, data.reasons)
    const err = new Error(td((data && data.message) || `HTTP ${res.status}`))      // 伺服器的錯誤訊息是中文；英文介面在這裡換成英文（查不到就維持原文）
    err.status = res.status; err.code = data && data.code; err.reasons = (data && data.reasons) || []
    throw err
  }
  return data
}
/** 帳號被停權（FR-24）：清掉登入憑證，回登入頁，把原因留給登入頁顯示 */
export function suspended(message, reasons) {
  setToken(null)
  try { sessionStorage.setItem('loginNotice', [td(message || '這個帳號已經停權，暫時不能使用'), ...(reasons || []).map(td)].join(' ')) } catch { /* 存不了就只回登入頁 */ }
  location.hash = '#/login'
}
/** WebSocket 端點：和 API 同一個主機；用 VITE_API_BASE 指到別的主機時跟著換 */
export function wsUrl() {
  const base = import.meta.env.VITE_API_BASE || location.origin
  return base.replace(/^http/, 'ws').replace(/\/$/, '') + '/ws'
}
export const get = (p) => api('GET', p)
export const post = (p, b = {}) => api('POST', p, b)
export const put = (p, b) => api('PUT', p, b)
export const del = (p) => api('DELETE', p)

/** 下載檔案（帶 JWT）：檔名優先採用回應的 filename*=UTF-8'' */
export async function download(path, fallbackName) {
  const res = await fetch(BASE + path, { headers: token() ? { Authorization: 'Bearer ' + token() } : {} })
  if (!res.ok) throw new Error('HTTP ' + res.status)
  const m = /filename\*=UTF-8''([^;]+)/.exec(res.headers.get('Content-Disposition') || '')
  const url = URL.createObjectURL(await res.blob())
  const a = document.createElement('a'); a.href = url; a.download = m ? decodeURIComponent(m[1]) : fallbackName; document.body.appendChild(a); a.click(); a.remove()
  setTimeout(() => URL.revokeObjectURL(url), 2000)
}
