// 語言切換（3.1 第 5 批，D112–D114）：繁體中文與英文。
//
// 語言在頁面載入時決定，這一次載入期間不變；切換語言會存下選擇並重新載入頁面。
// 畫面上的中文在建置時由 build/auto-i18n.mjs 自動包成 __ft("中文", [參數])，這裡負責查字典：
//   - 繁體中文：把參數填回去，和原本的字逐字相同。
//   - 英文：用中文原文當鍵查 locales/en.json；查不到就顯示中文（缺翻譯時退回中文）。
// 範本裡 {{ 變數 }} 顯示的值會經過 __fd()：值是固定選項（技能、階級、比賽類別…）或伺服器的系統訊息
// （錯誤、通知、對話裡的系統訊息）時，用伺服器那一份字典（GET /meta/i18n/en）顯示成英文。
// 只影響「顯示」：程式拿來判斷、送回伺服器的值都還是原本的中文。
// 使用者自己寫的內容與比賽、科目、老師的資料不在字典裡，維持原文；聊天訊息另外用 asIs() 標記，一定不翻。
const STORE_KEY = 'fomo.lang', CHOSEN_KEY = 'fomo.lang.chosen'
export const LOCALES = [{ code: 'zh-TW', label: '繁體中文' }, { code: 'en', label: 'English' }]
const HAN = /[㐀-鿿]/
const EDGE = /^(\s*)([\s\S]*?)(\s*)$/
const known = (code) => LOCALES.some(l => l.code === code)

function detect() {
  try { const saved = localStorage.getItem(STORE_KEY); if (known(saved)) return saved } catch { /* 讀不到就照瀏覽器 */ }
  const langs = navigator.languages && navigator.languages.length ? navigator.languages : [navigator.language || 'zh-TW']
  return langs.some(l => /^zh/i.test(l)) ? 'zh-TW' : 'en'          // 瀏覽器的偏好語言裡有中文就用中文，其餘用英文
}
/** 這一次載入頁面用的語言 */
export const locale = detect()
export const isEn = locale === 'en'

let ui = null, server = null, patterns = null, forceZh = 0
const cache = new Map()

/** 啟動時呼叫一次：英文才去載字典；載不到就退回中文（介面字典載不到整個退回，伺服器字典載不到只有系統訊息是中文） */
export async function initLocale() {
  document.documentElement.lang = isEn ? 'en' : 'zh-Hant'
  if (!isEn) return
  let u = null, s = {}
  try { u = (await import('./locales/en.json')).default } catch { return }
  document.title = 'Fomo鬆 | Find teammates for competitions'
  try {
    const ctl = new AbortController(), timer = setTimeout(() => ctl.abort(), 4000)
    const base = ((import.meta.env && import.meta.env.VITE_API_BASE) || '') + '/api/v1'
    const res = await fetch(base + '/meta/i18n/en', { signal: ctl.signal })
    clearTimeout(timer)
    if (res.ok) s = await res.json()
  } catch { /* 拿不到伺服器那一份：介面還是英文，只有系統訊息維持中文 */ }
  useDictionaries(u, s)
}
/** 換上字典（啟動時由 initLocale 呼叫；tools/i18n_parity.mjs 用它直接測比對規則） */
export function useDictionaries(uiDict, serverDict) { ui = uiDict; server = serverDict; patterns = null; cache.clear() }
/** 使用者自己切換：存下選擇、記得「這次是本人選的」（登入後要存進帳號），然後重新載入 */
export function setLocale(code) {
  if (!known(code) || code === locale) return
  try { localStorage.setItem(STORE_KEY, code); sessionStorage.setItem(CHOSEN_KEY, '1') } catch { /* 存不了就不切換，避免重新載入後又跳回來 */ return }
  location.reload()
}
/** 帳號裡存的語言和這一頁不同：照帳號的，重新載入 */
export function adoptLocale(code) {
  if (!known(code) || code === locale) return false
  try { localStorage.setItem(STORE_KEY, code) } catch { return false }
  location.reload()
  return true
}
/** 這一頁的語言是不是本人剛剛選的（還沒存進帳號） */
export const chosenHere = () => { try { return sessionStorage.getItem(CHOSEN_KEY) === '1' } catch { return false } }
export const clearChosen = () => { try { sessionStorage.removeItem(CHOSEN_KEY) } catch { /* 略過 */ } }

/** 這段執行期間一律顯示中文原文（同意條款的「查看中文原文」用，見 components/ZhText.vue） */
export function withChinese(fn) { forceZh++; try { return fn() } finally { forceZh-- } }

/** 寫程式時的記號：這個中文是拿來判斷、當鍵或送給伺服器的，建置時不要包成翻譯（見 build/auto-i18n.mjs） */
export const keep = (x) => x
/** 顯示時的記號：這段是使用者自己寫的內容（聊天訊息），不論語言都照原文顯示 */
class Raw { constructor(s) { this.s = s } toString() { return this.s } }
export const asIs = (s) => typeof s === 'string' ? new Raw(s) : s

/** {0} 換成參數；英文可以寫 {0|team|teams}：參數是 1 用前面的字，否則用後面的 */
function fill(tpl, params) {
  if (!params) return tpl
  return tpl.replace(/\{(\d+)(?:\|([^|}]*)\|([^}]*))?\}/g, (m, i, one, many) => one !== undefined ? (Number(params[+i]) === 1 ? one : many) : String(params[+i]))
}
// 只有全形標點、沒有中文字的片段（例如「：」「（」）不用進字典，直接換成半形
const PUNCT = { '：': ': ', '，': ', ', '、': ', ', '。': '. ', '；': '; ', '（': ' (', '）': ')', '／': '/', '！': '! ', '？': '? ', '「': '“', '」': '”', '｜': ' | ', '　': ' ', '～': '–', '＋': '+', '・': ' · ' }
const punct = (s) => s.replace(/[：，、。；（）／！？「」｜　～＋・]/g, c => PUNCT[c]).replace(/ {2,}/g, ' ')

/** 建置時包上的：寫死在程式裡的中文 */
export function __ft(raw, params) {
  if (ui && !forceZh) {
    const m = EDGE.exec(raw), key = m[2]
    let hit = ui[key]
    if (hit === undefined && !HAN.test(key)) hit = punct(key)
    if (hit !== undefined) return m[1] + fill(hit, params && params.map(p => typeof p === 'string' ? __fd(p) : p)) + m[3]      // 帶進句子的值如果是固定選項或系統訊息，一起顯示成英文
  }
  return params ? fill(raw, params) : raw
}
/** 手動使用：t('還缺 {0} 人', [n]) */
export const t = __ft

function buildPatterns() {
  patterns = []
  for (const [key, en] of Object.entries(server)) {
    if (!/\{\d+\}/.test(key)) continue
    const parts = key.split(/\{\d+\}/), order = [...key.matchAll(/\{(\d+)\}/g)].map(x => +x[1])
    const longest = parts.reduce((a, b) => b.length > a.length ? b : a, '')
    if (longest.length < 2) continue                                  // 文字太少的句型容易誤判，不用
    const re = new RegExp('^' + parts.map(p => p.replace(/[.*+?^${}()|[\]\\]/g, '\\$&')).join('([^\\n]*?)') + '$')
    patterns.push({ re, en, order, longest, size: key.length - order.length * 3 })
  }
  patterns.sort((a, b) => b.size - a.size)                            // 文字多的句型先比，比較不會被籠統的句型搶走
}
const exact = (s) => server[s] ?? (ui ? ui[s] : undefined)
// 括號、引號要成對：句型對到的值如果括號不成對，表示切錯位置，換下一個句型
const OPEN = '（「(', CLOSE = '）」)'
function balanced(s) { let d = 0; for (const c of s) { if (OPEN.includes(c)) d++; else if (CLOSE.includes(c) && --d < 0) return false } return d === 0 }
/** 用「、」切開，但括號裡的「、」不切（「甲（補 A、B）、乙（補 C）」是兩項，不是三項） */
function splitTop(s, sep) {
  const out = []; let d = 0, cur = ''
  for (const c of s) { if (OPEN.includes(c)) d++; else if (CLOSE.includes(c)) d--; if (c === sep && d <= 0) { out.push(cur); cur = '' } else cur += c }
  out.push(cur); return out
}
/** 句子裡帶的值：固定選項、另一個句型、用「、」列出的幾項，或「名稱（階級・狀態）」這種用括號與間隔號隔開的小段 */
function part(v, depth) {
  const m = EDGE.exec(v), s = m[2]
  if (!s || !HAN.test(s)) return v
  const hit = exact(s) ?? (depth < 3 ? match(s, depth + 1) : null) ?? words(s)
  if (hit != null) return m[1] + hit + m[3]
  if (depth < 4 && s.includes('、')) { const items = splitTop(s, '、'); if (items.length > 1) return m[1] + items.map(x => part(x, depth + 1)).join(', ') + m[3] }
  const toks = s.split(/([（）・：])/)
  if (toks.length > 1) {
    let changed = false
    const out = toks.map(tk => { const e = EDGE.exec(tk), h = e[2] && HAN.test(e[2]) ? exact(e[2]) : undefined; if (h === undefined) return tk; changed = true; return e[1] + h + e[3] })
    if (changed) return m[1] + punct(out.join('')) + m[3]
  }
  return v
}
function match(s, depth) {
  if (!patterns) buildPatterns()
  for (const p of patterns) {
    if (!s.includes(p.longest)) continue
    const m = p.re.exec(s)
    if (!m || m.slice(1).some(g => !balanced(g))) continue
    const args = []
    p.order.forEach((idx, k) => { args[idx] = part(m[k + 1], depth) })
    return fill(p.en, args)
  }
  return null
}
const one = (s) => exact(s) ?? match(s, 0)
/** 用空白隔開的幾個詞（「中階 1」）：每個有中文的詞字典裡都有，才一起換；有一個查不到就整段不動，免得把資料翻一半 */
function words(s) {
  const w = s.split(' ')
  if (w.length < 2) return null
  const out = w.map(x => HAN.test(x) ? exact(x) : x)
  return out.some(x => x === undefined) ? null : out.join(' ')
}
/** 用「、」列出的幾項（「專案管理、英文溝通」）：每一項都查得到，才一起換 */
function listAll(s) {
  if (s.length > 200 || !s.includes('、')) return null
  const out = splitTop(s, '、').map(x => { const t = x.trim(); return HAN.test(t) ? (one(t) ?? words(t)) : t })
  return out.some(x => x == null) ? null : out.join(', ')
}
const loose = (s) => listAll(s) ?? words(s)
/** 一行字：整行 → 句型 → 用「 · 」或「｜」隔開的幾段各自查 → 整行是一串固定選項 */
function line(s) {
  const hit = one(s)
  if (hit != null) return hit
  for (const [sep, join] of [[' · ', ' · '], ['｜', ' | ']]) {
    if (!s.includes(sep)) continue
    const segs = s.split(sep), out = segs.map(x => { const e = EDGE.exec(x), r = e[2] && HAN.test(e[2]) ? (one(e[2]) ?? loose(e[2])) : null; return r == null ? x : e[1] + r + e[3] })
    if (out.some((x, i) => x !== segs[i])) return out.join(join)
  }
  return loose(s)
}

/** 建置時包在 {{ 變數 }} 外面的：顯示用的值查一次字典，查不到就原樣顯示 */
export function __fd(v) {
  if (!server || forceZh || typeof v !== 'string' || !HAN.test(v) || v.length > 1200) return v
  let hit = cache.get(v)
  if (hit === undefined) {
    const m = EDGE.exec(v)
    hit = line(m[2])
    if (hit == null && m[2].includes('\n')) {                         // 好幾行的訊息：一行一行查
      const lines = m[2].split('\n').map(l => { const e = EDGE.exec(l), r = e[2] && HAN.test(e[2]) ? line(e[2]) : null; return r == null ? l : e[1] + r + e[3] })
      if (lines.join('\n') !== m[2]) hit = lines.join('\n')
    }
    hit = hit == null ? null : m[1] + hit + m[3]
    if (cache.size > 5000) cache.clear()
    cache.set(v, hit)
  }
  return hit === null ? v : hit
}
/** 手動使用：把伺服器回來的系統訊息或固定選項顯示成目前的語言 */
export const td = __fd
/** 建置時把 xs.join('、') 換成這個：每一項各自查字典，再用這個語言的標點接起來（中文和原本的 join 完全一樣）。
 *  先接起來再查的話，英文的分隔符號已經是「, 」，整串（「課程, 自評」）對不到字典裡用「、」列出的寫法。 */
export function __fj(xs, sep) {
  if (xs == null) return xs
  if (!ui || forceZh) return xs.join(sep)
  return xs.map(x => typeof x === 'string' ? __fd(x) : x).join(punct(sep))
}
