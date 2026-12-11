// 建置時自動把寫死在程式裡的中文抽出來（3.1 第 5 批，D112）。
//
// 做法：Vue 把每個元件編成 JavaScript 之後，這個外掛找出含中文的字串，包成 __ft("中文", [參數])。
//   - 執行時語言是繁體中文：__ft 把參數填回去，畫面上的字和原本逐字相同。
//   - 語言是英文：用中文原文當鍵去查 src/locales/en.json；查不到就退回中文。
//   - "目前 " + a + "／" + b + " 人" 這種接起來的句子，整句當成一個鍵「目前 {0}／{1} 人」，英文可以調整語序。
//   - xs.join('、') 改成 __fj(xs, '、')：每一項各自查字典，再用該語言的標點接起來。
//   - 範本裡 {{ 變數 }} 顯示的內容多包一層 __fd()：變數的值剛好是固定選項（技能名稱、階級…）或伺服器的系統訊息時，顯示成英文。
//     只影響「顯示」，程式拿來判斷或送回伺服器的值不變。
//
// 不包的字串（拿來判斷或當資料用的，包了英文模式會出錯）：比較（===、switch）、includes／startsWith 這類方法的參數、
// 物件的鍵、option 的 value、呼叫 API 時送出去的內容。這些會列在報告裡給人檢查。
import { parse } from '@babel/parser'
import MagicString from 'magic-string'
import fs from 'node:fs'
import path from 'node:path'

const CJK = /[⺀-〿・㐀-鿿豈-﫿＀-￯]/                                              // 「・」（U+30FB）不在前後這幾段範圍裡，另外列：'・' + 日期 這種接起來的字，英文要換成「 · 」
const HAN = /[㐀-鿿]/
const STRING_METHODS = new Set(['includes', 'startsWith', 'endsWith', 'indexOf', 'lastIndexOf', 'split', 'replace', 'replaceAll', 'match', 'matchAll', 'test', 'search', 'localeCompare', 'has', 'getItem', 'setItem', 'removeItem'])
const API_CALLS = new Set(['get', 'post', 'put', 'del', 'api', 'download'])
const JOINERS = /^[、；，\u30fb／]$/                                                   // xs.join('、') 這幾種全形的分隔符號：改成逐項查字典再接（見下面 __fj）
const KEEP_CALLS = new Set(['keep'])                                               // keep('中文')：刻意保留原文（拿來判斷、當鍵、或送給伺服器）
const SKIP_PROPS = new Set(['value', 'key', 'id', 'class', 'name', 'type', 'to', 'href', 'src', 'for', 'role', 'ref', 'style', 'modelValue', 'path', 'icon', 'pose', 'kind'])
const SHOW_PROPS = new Set(['title', 'placeholder', 'aria-label', 'alt', 'label'])          // 動態綁定時也當成顯示用
const OWN = new Set(['__ft', '__fd', '__fj', 't', 'td'])                                      // 已經手動包過的

export default function autoI18n({ report = null, runtime = '/src/i18n.js' } = {}) {
  const catalog = new Map(), skipped = []
  return {
    name: 'fomo-auto-i18n',
    enforce: 'post',
    transform(code, id) {
      const file = id.split('?')[0]
      if (!/\/src\/.+\.(vue|js)$/.test(file) || file.includes('/node_modules/') || file.endsWith('/src/i18n.js') || file.includes('/src/locales/')) return null
      if (/[?&]type=style/.test(id) || !(CJK.test(code) || /toDisplayString/.test(code))) return null
      const rel = file.slice(file.indexOf('/src/') + 1)
      let ast
      try { ast = parse(code, { sourceType: 'module' }) } catch (e) { this.warn(`auto-i18n：${rel} 解析失敗，這個檔案沒有處理（${e.message}）`); return null }
      const s = new MagicString(code)
      let touched = false, inRender = false
      const note = (key, n, ctx) => { const k = key.trim(); if (!k) return; const e = catalog.get(k) || { n, files: new Set(), ctx: new Set(), where: new Set() }; e.files.add(rel); e.ctx.add(ctx); e.where.add(inRender ? 'template' : rel + ':script'); catalog.set(k, e) }
      const isStr = (n) => n && (n.type === 'StringLiteral' || n.type === 'TemplateLiteral' || isConcat(n))
      const isConcat = (n) => n && n.type === 'BinaryExpression' && n.operator === '+' && (isStr(n.left) || isStr(n.right))
      /** 把接起來的句子攤平成一段一段：文字或運算式 */
      const flatten = (n, out = []) => {
        if (isConcat(n)) { flatten(n.left, out); flatten(n.right, out) }
        else if (n.type === 'StringLiteral') out.push({ text: n.value, node: n })
        else if (n.type === 'TemplateLiteral') n.quasis.forEach((q, i) => { if (q.value.cooked) out.push({ text: q.value.cooked, node: q }); if (n.expressions[i]) out.push({ expr: n.expressions[i] }) })
        else out.push({ expr: n })
        return out
      }
      const escape = (t) => JSON.stringify(t)
      /** root 是一整句（單一字串、樣板字串或用 + 接起來的）；回傳 true 表示已經改寫 */
      const rewrite = (root, ctx) => {
        const parts = flatten(root)
        if (!parts.some(p => p.text !== undefined && CJK.test(p.text))) return false
        const exprs = parts.filter(p => p.expr)
        if (exprs.some(p => p.expr.type === 'SequenceExpression' || p.expr.type === 'SpreadElement')) return false      // 放進陣列會變成兩個元素，不處理
        let i = 0
        const key = parts.map(p => p.text !== undefined ? p.text : `{${i++}}`).join('')
        if (!HAN.test(key) && exprs.length === 0 && key.trim().length <= 1 && !/[：，、。（）／；！？「」・]/.test(key)) return false      // 單一個符號（例如 ★）不處理
        note(key, exprs.length, ctx)
        // 插入的順序：語法樹由外往內走，所以同一個位置上，開頭用 appendLeft（後插的在後面＝比較內層），
        // 結尾用 prependRight（後插的在前面＝比較內層）；取代用 update，不會清掉同位置已經插入的字。
        if (!exprs.length) s.update(root.start, root.end, `__ft(${escape(key)})`)
        else {
          const first = exprs[0].expr, last = exprs[exprs.length - 1].expr
          if (root.start === first.start) s.appendLeft(root.start, `__ft(${escape(key)}, [`)          // 句子以變數開頭：沒有可以蓋掉的字，改成插入
          else s.update(root.start, first.start, `__ft(${escape(key)}, [`)
          for (let k = 0; k + 1 < exprs.length; k++) s.update(exprs[k].expr.end, exprs[k + 1].expr.start, ', ')
          if (last.end === root.end) s.prependRight(root.end, '])')
          else s.update(last.end, root.end, '])')
        }
        touched = true
        return true
      }
      const skip = (root, why) => { const parts = flatten(root); if (parts.some(p => p.text !== undefined && HAN.test(p.text))) skipped.push({ file: rel, why, text: parts.map(p => p.text ?? '{}').join('').slice(0, 80), where: inRender ? 'template' : 'script' }) }
      // 範本裡用到的函式會被編成 _unref(keep)(…)，所以要拆開來看
      const calleeName = (c) => c.type === 'Identifier' ? c.name : c.type === 'MemberExpression' && !c.computed && c.property.type === 'Identifier' ? c.property.name
        : c.type === 'CallExpression' && c.callee.type === 'Identifier' && /^_?unref$/.test(c.callee.name) && c.arguments[0]?.type === 'Identifier' ? c.arguments[0].name : ''
      const plainCallee = (c) => c.type === 'Identifier' ? c.name : c.type === 'CallExpression' ? calleeName(c) : ''
      const propName = (p) => p.key.type === 'Identifier' ? p.key.name : p.key.type === 'StringLiteral' ? p.key.value : ''

      /** zone：目前所在的「不翻譯區」（呼叫 API 的參數、已經手動包過的 t(...)）；ctx：這個節點在父節點裡的角色 */
      const walk = (node, parent, role, zone) => {
        if (!node || typeof node.type !== 'string') return
        // 一整句的起點：字串、樣板字串、或接起來的句子（而且不是更大一句的一部分）
        if (isStr(node) && !(parent && isConcat(parent))) {
          let why = zone
          if (!why && parent) {
            if (parent.type === 'TaggedTemplateExpression') why = 'tagged'
            else if (parent.type === 'ImportDeclaration' || parent.type === 'ExportNamedDeclaration' || parent.type === 'ExportAllDeclaration' || parent.type === 'ImportExpression') why = 'import'
            else if (parent.type === 'BinaryExpression' && ['===', '==', '!==', '!='].includes(parent.operator)) why = '比較'
            else if (parent.type === 'SwitchCase' && role === 'test') why = '比較'
            else if ((parent.type === 'ObjectProperty' || parent.type === 'ObjectMethod' || parent.type === 'ClassProperty') && role === 'key' && !parent.computed) why = '物件的鍵'
            else if (parent.type === 'MemberExpression' && role === 'property') why = '物件的鍵'
            else if (parent.type === 'ObjectProperty' && role === 'value' && (SKIP_PROPS.has(propName(parent)) || (propName(parent).startsWith('data-') && propName(parent) !== 'data-label'))) why = '屬性 ' + propName(parent)
            else if ((parent.type === 'CallExpression' || parent.type === 'OptionalCallExpression' || parent.type === 'NewExpression') && role === 'arguments') {
              const name = calleeName(parent.callee)
              if (STRING_METHODS.has(name) || name === 'RegExp') why = '方法 ' + name
              else if (OWN.has(name)) { why = '已經包過'; const parts = flatten(node); let i = 0; note(parts.map(p => p.text !== undefined ? p.text : `{${i++}}`).join(''), 0, 'manual') }
            }
            else if (parent.type === 'ExpressionStatement' && parent.directive) why = 'directive'
            else if (parent.type === 'Directive') why = 'directive'
          }
          if (why) { if (!['import', 'directive', '已經包過', 'keep', 'tagged'].includes(why)) skip(node, why); if (why.startsWith('屬性 name')) { const parts = flatten(node); if (parts.length === 1 && HAN.test(parts[0].text || '')) note(parts[0].text, 0, 'display-prop') } }
          else {
            const ctx = parent?.type === 'ObjectProperty' ? 'prop:' + propName(parent) : (parent?.type === 'CallExpression' ? 'call:' + calleeName(parent.callee) : (parent?.type || ''))
            rewrite(node, ctx)
          }
          // 句子裡的運算式照樣往下走（裡面可能還有字串）
          for (const p of flatten(node)) if (p.expr) walk(p.expr, node, 'expr', zone)
          return
        }
        // xs.join('、')：改成 __fj(xs, '、')——每一項各自查字典，再用該語言的標點接起來。
        // 原本是先把「、」換成「, 」再接，接好的整串（「課程, 自評」）拿去查字典會查不到，英文介面就留著中文。
        if (!zone && (node.type === 'CallExpression' || node.type === 'OptionalCallExpression') && node.callee.type === 'MemberExpression' && !node.callee.computed
            && node.callee.property.type === 'Identifier' && node.callee.property.name === 'join' && node.arguments.length === 1
            && node.arguments[0].type === 'StringLiteral' && JOINERS.test(node.arguments[0].value)) {
          s.appendLeft(node.start, '__fj(')
          s.update(node.callee.object.end, node.end, `, ${JSON.stringify(node.arguments[0].value)})`)
          touched = true
          walk(node.callee.object, node.callee, 'object', zone)
          return
        }
        // {{ 變數 }}：顯示的值多查一次字典
        if (node.type === 'CallExpression' && node.callee.type === 'Identifier' && /^_?toDisplayString$/.test(node.callee.name) && node.arguments.length === 1 && !zone) {
          const a = node.arguments[0]
          if (!isStr(a)) { s.appendLeft(a.start, '__fd('); s.prependRight(a.end, ')'); touched = true }
        }
        // 動態綁定的顯示用屬性（:title="x" 這類）
        if (inRender && node.type === 'ObjectProperty' && !node.computed && SHOW_PROPS.has(propName(node)) && !isStr(node.value) && !zone
            && !['NumericLiteral', 'BooleanLiteral', 'NullLiteral', 'ArrowFunctionExpression', 'FunctionExpression', 'ObjectExpression', 'ArrayExpression'].includes(node.value.type)) {
          s.appendLeft(node.value.start, '__fd('); s.prependRight(node.value.end, ')'); touched = true
        }
        let inner = zone
        if (node.type === 'CallExpression' || node.type === 'OptionalCallExpression') {
          const name = plainCallee(node.callee)
          if (API_CALLS.has(name)) inner = inner || '送給伺服器'
          else if (KEEP_CALLS.has(name)) inner = inner || 'keep'
        }
        // [ '甲', '乙' ].includes(x) 這種查表：陣列裡的字是拿來比對的
        if ((node.type === 'CallExpression' || node.type === 'OptionalCallExpression') && node.callee.type === 'MemberExpression' && STRING_METHODS.has(calleeName(node.callee))
            && (node.callee.object.type === 'ArrayExpression' || node.callee.object.type === 'ObjectExpression')) { walk(node.callee.object, node.callee, 'object', zone || '方法 ' + calleeName(node.callee)); node.arguments.forEach(c => walk(c, node, 'arguments', zone)); return }
        const wasRender = inRender
        if ((node.type === 'ArrowFunctionExpression' || node.type === 'FunctionExpression' || node.type === 'FunctionDeclaration') && (node.params[0]?.name === '_ctx' || node.id?.name === '_sfc_render')) inRender = true
        for (const k of Object.keys(node)) {
          if (k === 'loc' || k === 'extra' || k === 'leadingComments' || k === 'trailingComments' || k === 'innerComments' || k === 'start' || k === 'end' || k === 'type') continue
          const v = node[k]
          const z = (k === 'arguments') ? inner : zone                                    // 只有參數在不翻譯區，callee 不算
          if (Array.isArray(v)) v.forEach(c => walk(c, node, k, z))
          else if (v && typeof v.type === 'string') walk(v, node, k, z)
        }
        inRender = wasRender
      }
      walk(ast.program, null, null, null)
      if (!touched) return null
      s.prepend(`import { __ft, __fd, __fj } from ${JSON.stringify(runtime)};\n`)
      return { code: s.toString(), map: s.generateMap({ hires: true }) }
    },
    buildEnd() {
      if (!report) return
      const keys = [...catalog.entries()].sort((a, b) => a[0].localeCompare(b[0], 'zh-Hant')).map(([key, e]) => ({ key, params: e.n, files: [...e.files].sort(), ctx: [...e.ctx].sort(), where: [...e.where].sort() }))
      fs.mkdirSync(path.dirname(report), { recursive: true })
      fs.writeFileSync(report, JSON.stringify({ keys, skipped }, null, 1))
    },
  }
}
