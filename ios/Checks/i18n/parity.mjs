// iOS 和網頁用同一套規則把中文換成英文（web/src/i18n.js ↔ ios/CampusMatch/I18n.swift）。
// 這支程式用網頁那一份算出「應該得到什麼」，寫成一個 JSON 檔；ios/Checks/i18n/main.swift 再用 App 那一份算一次，逐筆比對。
// 用法（由 ios/Checks/i18n.sh 呼叫）：node ios/Checks/i18n/parity.mjs <輸出檔>
import fs from 'node:fs'
const store = new Map()
globalThis.localStorage = { getItem: (k) => store.get(k) ?? null, setItem: (k, v) => store.set(k, v), removeItem: (k) => store.delete(k) }
globalThis.sessionStorage = globalThis.localStorage
Object.defineProperty(globalThis, 'navigator', { value: { languages: ['en-US'], language: 'en-US' }, configurable: true })
globalThis.document = { documentElement: {}, title: '' }
const root = new URL('../../../', import.meta.url)
const read = (p) => JSON.parse(fs.readFileSync(new URL(p, root), 'utf8'))
const { useDictionaries, __fd, __ft } = await import(new URL('web/src/i18n.js', root))
const ui = read('ios/CampusMatch/en.json'), server = read('backend/src/main/resources/i18n/messages_en.json')
useDictionaries(ui, server)

const HAN = /[㐀-鿿]/
const out = []
// 1. 後端與網頁共用的案例
for (const c of read('backend/src/test/resources/i18n-cases.json')) out.push({ kind: 'fd', in: c.zh, out: __fd(c.zh), want: c.en })
// 2. 伺服器字典的每一句：固定的直接查；帶參數的句型填上幾種值再查（數字、固定選項、人名、用「、」列出的幾項）
const fills = [['1', '2', '3', '4', '5', '6'], ['進階', '簡報設計', '王小明', '資料分析、簡報設計', '「創業一號」', '12/30'], ['王小明', '創業一號', '中階', '已驗證', '3', '企業管理學系']]
for (const key of Object.keys(server)) {
  if (!/\{\d+\}/.test(key)) { out.push({ kind: 'fd', in: key, out: __fd(key) }); continue }
  for (const f of fills) { const s = key.replace(/\{(\d+)\}/g, (m, i) => f[+i % f.length]); out.push({ kind: 'fd', in: s, out: __fd(s) }) }
}
// 3. 畫面快照用的示範資料裡，所有含中文的字串（真的會顯示在畫面上的那些：技能、系所、通知、系統訊息、理由…）
const seen = new Set()
const walk = (x) => {
  if (typeof x === 'string') { if (HAN.test(x) && x.length <= 1300 && !seen.has(x)) { seen.add(x); out.push({ kind: 'fd', in: x, out: __fd(x) }) } }
  else if (Array.isArray(x)) x.forEach(walk)
  else if (x && typeof x === 'object') Object.values(x).forEach(walk)
}
const fx = new URL('ios/Checks/shots/fixtures/', root)
for (const d of fs.readdirSync(fx)) for (const f of fs.readdirSync(new URL(d + '/', fx))) if (f.endsWith('.json') && f !== 'index.json') walk(JSON.parse(fs.readFileSync(new URL(d + '/' + f, fx), 'utf8')))
// 4. App 字典的每一句：參數全部是 1、全部不是 1（單複數）、帶固定選項的字（帶進句子的值也要換成英文）
for (const key of Object.keys(ui)) {
  const n = Math.max(-1, ...[...key.matchAll(/\{(\d+)/g)].map(m => +m[1])) + 1
  const sets = n ? [Array(n).fill(1), Array.from({ length: n }, (_, i) => i + 2), Array.from({ length: n }, (_, i) => ['進階', '王小明', '簡報設計', '3'][i % 4])] : [null]
  for (const p of sets) for (const raw of [key, ' ' + key + '\n']) out.push({ kind: 'ft', in: raw, params: p, out: __ft(raw, p) })
}
// 5. 字典裡沒有的：只有標點的片段要換成半形；其他原樣
for (const raw of ['、', '：', '（{0}）', '{0}／{1}', '　／　', ' ～ ', '。', '沒有這一句', 'plain text', '']) out.push({ kind: 'ft', in: raw, params: raw.includes('{') ? [3, 4] : null, out: __ft(raw, raw.includes('{') ? [3, 4] : null) })
fs.writeFileSync(process.argv[2], JSON.stringify(out))
const bad = out.filter(c => c.want !== undefined && c.want !== c.out)
for (const c of bad) console.log('✗ 網頁這一邊就不符：' + JSON.stringify(c.in) + ' → ' + JSON.stringify(c.out))
console.log(`網頁：${out.length} 筆（伺服器文字 ${out.filter(c => c.kind === 'fd').length}、介面文字 ${out.filter(c => c.kind === 'ft').length}）`)
process.exit(bad.length ? 1 : 0)
