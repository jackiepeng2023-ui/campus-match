// 檢查英文字典有沒有漏（3.1 第 5 批）。用法：在 web/ 底下
//   I18N_REPORT=/tmp/i18n-report.json npx vite build && node tools/i18n_check.mjs /tmp/i18n-report.json
// 建置時 build/auto-i18n.mjs 會把畫面上每一段中文列進報告；這裡逐一核對 src/locales/en.json：
//   1. 每一段都有英文（--allow 檔名,檔名 可以先放過某幾個檔案專用的字，會另外列出數量）
//   2. 英文裡的 {0}、{1} 都是中文那一句有的參數
//   3. 字典裡沒有用不到的舊句子（只提醒，不算失敗）
import fs from 'node:fs'
const [reportPath, ...rest] = process.argv.slice(2)
const allow = (rest.find(a => a.startsWith('--allow=')) || '--allow=').slice(8).split(',').filter(Boolean)
const report = JSON.parse(fs.readFileSync(reportPath, 'utf8'))
const en = JSON.parse(fs.readFileSync(new URL('../src/locales/en.json', import.meta.url), 'utf8'))
const HAN = /[㐀-鿿]/, slots = (s) => new Set([...s.matchAll(/\{(\d+)/g)].map(m => m[1]))
let missing = [], allowed = 0, bad = [], same = []
for (const k of report.keys) {
  if (!HAN.test(k.key)) continue                                    // 只有標點的片段由程式自動換成半形，不用進字典
  if (en[k.key] === undefined) {
    if (k.files.every(f => allow.some(a => f.endsWith(a)))) allowed++
    else missing.push(k)
  } else {
    const a = slots(k.key), b = slots(en[k.key])
    if ([...b].some(x => !a.has(x))) bad.push(k.key)
    if (en[k.key] === k.key) same.push(k.key)
  }
}
const used = new Set(report.keys.map(k => k.key)), stale = Object.keys(en).filter(k => !used.has(k))
for (const k of missing) console.log('缺英文：' + JSON.stringify(k.key).slice(0, 90) + '  ' + k.files.map(f => f.split('/').pop()).join(','))
for (const k of bad) console.log('參數對不上：' + k.slice(0, 80))
console.log(`畫面文字 ${report.keys.length} 段；字典 ${Object.keys(en).length} 句；缺 ${missing.length}；先放過 ${allowed}（${allow.join('、') || '無'}）；參數對不上 ${bad.length}；和中文相同 ${same.length}；字典裡用不到的 ${stale.length}`)
if (process.argv.includes('--stale')) for (const k of stale) console.log('用不到：' + k.slice(0, 80))
process.exit(missing.length || bad.length ? 1 : 0)
