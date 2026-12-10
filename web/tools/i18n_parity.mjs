// 網頁與後端用同一套規則把伺服器的中文換成英文（web/src/i18n.js 的 __fd、後端的 Messages.show）。
// 這支程式用同一份案例（backend/src/test/resources/i18n-cases.json）測網頁這一邊；後端那一邊是 MessagesTest。
// 用法：在 web/ 底下  node tools/i18n_parity.mjs        加 --print 只印出目前的結果，不比對
import fs from 'node:fs'
const store = new Map()
globalThis.localStorage = { getItem: (k) => store.get(k) ?? null, setItem: (k, v) => store.set(k, v), removeItem: (k) => store.delete(k) }
globalThis.sessionStorage = globalThis.localStorage
Object.defineProperty(globalThis, 'navigator', { value: { languages: ['en-US'], language: 'en-US' }, configurable: true })
globalThis.document = { documentElement: {}, title: '' }
const root = new URL('../../', import.meta.url)
const { useDictionaries, __fd } = await import(new URL('web/src/i18n.js', root))
useDictionaries({}, JSON.parse(fs.readFileSync(new URL('backend/src/main/resources/i18n/messages_en.json', root), 'utf8')))
const cases = JSON.parse(fs.readFileSync(new URL('backend/src/test/resources/i18n-cases.json', root), 'utf8'))
let bad = 0
for (const c of cases) {
  const got = __fd(c.zh)
  if (process.argv.includes('--print')) { console.log(JSON.stringify({ zh: c.zh, en: got }) + ','); continue }
  if (got !== c.en) { bad++; console.log('✗ ' + JSON.stringify(c.zh) + '\n   應該是 ' + JSON.stringify(c.en) + '\n   得到   ' + JSON.stringify(got)) }
}
if (!process.argv.includes('--print')) console.log(`${cases.length} 個案例，${bad} 個不符`)
process.exit(bad ? 1 : 0)
