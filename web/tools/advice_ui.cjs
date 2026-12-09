// 成長建議「請 AI 回答」的網頁測試（Playwright）：每一次送出前的確認視窗、同意才送、取消不送、失敗退回複製的方式，以及管理頁的 AI 功能總開關。
// 後端要接本機的 Claude API 測試替身（不是真的 AI，也不需要真的金鑰）：
//   python3 backend/tools/mock_anthropic.py 8089 &
//   APP_ANTHROPIC_BASE_URL=http://localhost:8089 APP_ANTHROPIC_API_KEY=test-key java -jar backend/target/campus-match-1.0.0.jar &
//   node web/tools/advice_ui.cjs [baseURL] [測試替身的網址] [截圖資料夾]       密碼讀 APP_DEMO_PASSWORD
// 一開始與結束都會重置示範資料，只能對 Demo 模式的環境執行。
const { chromium } = require('playwright');
const fs = require('fs');
const BASE = process.argv[2] || 'http://localhost:8080';
const MOCK = process.argv[3] || 'http://localhost:8089';
const OUT = process.argv[4] || 'docs/3.1/screenshots';
const PW = process.env.APP_DEMO_PASSWORD || 'demo1234';
fs.mkdirSync(OUT, { recursive: true });
const errors = [], passed = [], expected = [];
const ok = (name, cond, detail = '') => { if (!cond) { console.log(`FAIL ${name} ${detail}`); process.exitCode = 1; throw new Error(name); } passed.push(name); console.log(`  ✓ ${name}${detail ? '　' + detail : ''}`); };
async function api(method, path, token, body) {
  const r = await fetch(BASE + '/api/v1' + path, { method, headers: { 'Content-Type': 'application/json', ...(token ? { Authorization: 'Bearer ' + token } : {}) }, body: body ? JSON.stringify(body) : undefined });
  return r.json();
}
const mockRequests = async () => (await fetch(MOCK + '/__requests')).json();

(async () => {
  const admin = (await api('POST', '/auth/login', null, { account: 'admin@example.edu', password: PW })).token;
  await api('POST', '/admin/reset', admin, {});
  await fetch(MOCK + '/__reset', { method: 'POST', body: '{}' });
  const ai = await api('GET', '/admin/ai', admin);
  if (!ai.hasKey) { console.log('這支測試要對接了測試替身的後端跑（見檔案開頭的說明）；目前的後端沒有設定金鑰。'); process.exit(1); }
  const browser = await chromium.launch();
  async function open(who, viewport = { width: 1280, height: 900 }, mobile = false) {
    const ctx = await browser.newContext({ viewport, locale: 'zh-TW', timezoneId: 'Asia/Taipei', isMobile: mobile, hasTouch: mobile });
    const page = await ctx.newPage();
    page.on('console', m => { if (m.type() === 'error' && !expected.some(x => m.text().includes(x))) errors.push(who + ' console: ' + m.text()); });
    page.on('pageerror', e => errors.push(who + ' pageerror: ' + e.message));
    page.on('response', r => { if (r.status() >= 400 && r.url().includes('/api/') && !expected.some(x => (r.status() + ' ' + r.url()).includes(x))) errors.push(who + ' http ' + r.status() + ' ' + r.url()); });
    await page.goto(BASE + '/#/login');
    await page.fill('#acc', who); await page.fill('#pw', PW);
    await page.click('form button.btn');
    await page.waitForSelector('.top .logo');
    await page.waitForURL(u => !u.hash.includes('login'));                     // 等登入後的換頁做完，接下來自己換頁才不會被蓋掉
    return page;
  }
  let shots = 0;
  async function shot(page, label, full = false) {
    const name = 'AI' + (++shots) + '-' + label;
    await page.waitForFunction(() => !document.querySelector('.toast'), null, { timeout: 8000 }).catch(() => {});
    if (full) await page.evaluate(() => window.scrollTo(0, 0));
    const text = await page.evaluate(() => document.body.innerText);
    for (const re of [/undefined/, /\bNaN\b/, /\[object Object\]/, /\bnull\b/]) if (re.test(text)) errors.push(`${name} 畫面出現 ${re}`);
    const over = await page.evaluate(() => document.documentElement.scrollWidth - window.innerWidth);
    if (over > 0) errors.push(`${name} 有水平捲動（多出 ${over}px）`);
    await page.screenshot({ path: `${OUT}/${name}.png`, fullPage: full });
  }
  // 進個人頁的成長方向並重新載入（已經在同一頁時，只換網址不會重新向後端問 AI 的狀態）
  const growth = async (page) => {
    await page.goto(BASE + '/#/profile?tab=growth'); await page.waitForSelector('#ga-box');
    await page.reload(); await page.waitForSelector('#ga-box');
    await page.waitForFunction(() => !document.querySelector('#ga-box').innerText.includes('確認中'));
  };

  console.log('\n=== 成長建議：兩種方式並存，「請 AI 回答」每一次送出前都要確認');
  const A = await open('student001@example.edu');
  const meA = await api('GET', '/me', await A.evaluate(() => localStorage.getItem('token')));
  const mate = (await api('GET', '/users/3', admin)).name;                     // 示範資料：和 student001 同一支已結束的隊伍
  await growth(A);
  ok('個人頁的成長建議有兩種方式：請 AI 回答、自己複製去貼', (await A.locator('#ga-box h4').innerText()).includes('方式一：請 AI 回答') && await A.locator('#gp-gen').count() === 1
    && (await A.locator('#ga-left').innerText()) === '今天還能問 5 次');
  ok('目標與問題還沒填之前，兩種方式都不能按', await A.locator('#ga-ask').isDisabled() && await A.locator('#gp-gen').isDisabled());
  ok('可以勾選要帶哪幾段，預設四段都帶', await A.locator('.picks input[type=checkbox]').count() === 4 && await A.locator('.picks input:checked').count() === 4);
  await A.fill('#gp-goal', `我是${meA.name}，畢業後想做產品企劃`); await A.fill('#gp-q', `之前和${mate}同一隊，下學期該補什麼能力？`);
  await A.uncheck('#ga-sec-AWARDS');
  const n0 = (await mockRequests()).length;
  await A.click('#ga-ask'); await A.waitForSelector('#ga-confirm');
  const content = await A.locator('#ga-content').innerText();
  const modal = await A.locator('.modal').innerText();
  ok('按「請 AI 回答」先跳出確認視窗，此時還沒有任何東西送到模型', (await A.locator('.modal h2').innerText()) === '送出前請確認' && (await mockRequests()).length === n0);
  ok('視窗寫明送給誰、會送什麼、不會送什麼、平台保存什麼', modal.includes('Anthropic 的 Claude API') && modal.includes('會送：學制、年級、系所、各技能的階級與可信狀態、參賽次數、你寫的成長目標與問題')
    && modal.includes('不會送：姓名、學號、Email、技能分數與修課成績') && modal.includes('平台不保存這段內容與 AI 的回答') && modal.includes('今天還能問 5 次'));
  ok('列出這一次會送出的全文：有勾的三段與目標、問題；沒勾的得獎不在裡面', ['【基本資料】', '【技能階級】', '【參賽次數】', '【成長目標】', '【我想問的問題】'].every(h => content.includes(h)) && !content.includes('【得獎紀錄】'));
  ok('自己和隊友的姓名已經換成代號，並告知換了幾處', !content.includes(meA.name) && !content.includes(mate) && content.includes('[本人]') && content.includes('[同學1]')
    && (await A.locator('#ga-masked').innerText()).includes('2 處'));
  ok('內容裡沒有分數', !/\d+ ?分/.test(content));
  ok('有「同意並送出」與「取消」兩個按鈕', (await A.locator('#ga-agree').innerText()) === '同意並送出' && (await A.locator('#ga-cancel').innerText()) === '取消');
  await shot(A, '成長建議-送出前確認');
  await A.click('#ga-cancel'); await A.waitForSelector('#ga-confirm', { state: 'detached' });
  ok('按取消：視窗關掉，什麼都沒有送出，也沒有回答', (await mockRequests()).length === n0 && await A.locator('#ga-answer').count() === 0 && (await A.locator('#ga-left').innerText()) === '今天還能問 5 次');
  await A.click('#ga-ask'); await A.waitForSelector('#ga-confirm');
  await A.keyboard.press('Escape'); await A.waitForSelector('#ga-confirm', { state: 'detached' });
  ok('按 Esc 等於取消，也不會送出', (await mockRequests()).length === n0);
  await A.click('#ga-ask'); await A.waitForSelector('#ga-confirm');
  const shown = await A.locator('#ga-content').innerText();
  await A.click('#ga-agree'); await A.waitForSelector('#ga-answer', { timeout: 30000 });
  const reqs = await mockRequests();
  ok('按「同意並送出」才送：只送一個請求，內容和視窗上看到的一字不差', reqs.length === n0 + 1 && reqs[reqs.length - 1].body.messages.length === 1 && reqs[reqs.length - 1].body.messages[0].content === shown
    && !JSON.stringify(reqs[reqs.length - 1].body).includes(meA.name));
  const ans = await A.locator('#ga-answer').innerText();
  ok('回答顯示在個人頁，標示「AI 產生，僅供參考」，並說明沒有保存', ans.includes('AI 產生，僅供參考') && ans.includes('1. 落差') && ans.includes('這段回答沒有保存') && await A.locator('#ga-confirm').count() === 0);
  ok('今天的剩餘次數少一次', (await A.locator('#ga-left').innerText()) === '今天還能問 4 次');
  await shot(A, '成長建議-AI回答', true);
  await A.click('#ga-ask'); await A.waitForSelector('#ga-confirm');
  ok('再問一次，還是先跳出確認視窗（每一次都要確認）', (await mockRequests()).length === n0 + 1 && (await A.locator('.modal').innerText()).includes('今天還能問 4 次'));
  await A.click('#ga-cancel'); await A.waitForSelector('#ga-confirm', { state: 'detached' });
  await A.reload(); await A.waitForSelector('#ga-box');
  ok('重新整理後回答不見了（沒有保存）', await A.locator('#ga-answer').count() === 0);

  console.log('\n=== AI 沒有回答時，退回自己複製去貼');
  expected.push('502');
  await A.fill('#gp-goal', '畢業後想做產品企劃'); await A.fill('#gp-q', '500-test 下學期該補什麼能力？');
  await A.waitForFunction(() => !document.querySelector('#ga-ask').disabled);
  await A.click('#ga-ask'); await A.waitForSelector('#ga-confirm'); await A.click('#ga-agree');
  await A.waitForSelector('#gp-fallback', { timeout: 30000 }); await A.waitForSelector('#gp-text');
  ok('模型沒有回應：說明原因，並自動把可以複製的 Prompt 產生好', (await A.locator('#gp-fallback').innerText()).includes('AI 這一次沒有回答') && (await A.locator('#gp-fallback').innerText()).includes('已經幫你把 Prompt 產生好了')
    && (await A.inputValue('#gp-text')).length > 100 && await A.locator('#ga-confirm').count() === 0 && await A.locator('#ga-answer').count() === 0);
  ok('失敗的這一次不算次數', (await A.locator('#ga-left').innerText()) === '今天還能問 4 次');
  await shot(A, '成長建議-退回複製', true);

  console.log('\n=== 手機寬度');
  const P = await open('student002@example.edu', { width: 390, height: 844 }, true);
  await growth(P);
  await P.fill('#gp-goal', '成為前端工程師'); await P.fill('#gp-q', '該參加哪種比賽？');
  await P.click('#ga-ask'); await P.waitForSelector('#ga-confirm');
  const box = await P.locator('.modal').boundingBox(), btn = await P.locator('#ga-agree').boundingBox();
  ok('手機上確認視窗不超出畫面；內容很長，但兩個按鈕固定在視窗底部，不用捲就按得到', box.width <= 390 && btn.y + btn.height <= box.y + box.height + 1 && btn.y > box.y + box.height / 2
    && await P.evaluate(() => { const m = document.querySelector('.modal'); return m.scrollHeight > m.clientHeight + 50; }), `按鈕底 ${Math.round(btn.y + btn.height)}、視窗底 ${Math.round(box.y + box.height)}`);
  await shot(P, '手機-成長建議-送出前確認');
  await P.evaluate(() => { const m = document.querySelector('.modal'); m.scrollTop = m.scrollHeight; });
  ok('捲到最後看得到自己寫的目標與問題', await P.evaluate(() => { const r = document.querySelector('#ga-content').getBoundingClientRect(), m = document.querySelector('.modal').getBoundingClientRect(); return r.bottom <= m.bottom; }));
  await P.click('#ga-cancel'); await P.waitForSelector('#ga-confirm', { state: 'detached' });

  console.log('\n=== 沒有同意 AI 用途的同學、管理員關掉 AI');
  const C = await open('student050@example.edu');
  await growth(C);
  ok('沒有同意過 AI 用途：沒有「請 AI 回答」按鈕，指到帳號設定；方式二照常', (await C.locator('#ga-off').innerText()).includes('還沒開啟「AI 助理使用外部語言模型」的同意') && await C.locator('#ga-off a[href="#/account?tab=settings"]').count() === 1
    && await C.locator('#ga-ask').count() === 0 && await C.locator('#gp-gen').count() === 1);
  await C.click('#ga-off a'); await C.waitForSelector('.switch[aria-label="AI 助理使用外部語言模型"]');
  ok('帳號設定的同意文字寫到成長建議', (await C.locator('.switchrow:has(.switch[aria-label="AI 助理使用外部語言模型"])').innerText()).includes('每一次送出前都會再列出要送的內容'));
  const M = await open('admin@example.edu');
  await M.goto(BASE + '/#/admin'); await M.waitForSelector('#ai-switch');
  ok('管理頁的 AI 功能總開關：有金鑰、開啟中，寫明哪三個功能會用到；畫面上沒有金鑰', (await M.locator('#ai-switch-row').innerText()).includes('開啟中') && (await M.locator('#ai-note').innerText()).includes('AI 助理、AI 擷取（包括比賽來源的「轉成草稿」與「貼網址」）、成長建議')
    && await M.getAttribute('#ai-switch', 'aria-checked') === 'true' && !(await M.locator('body').innerText()).includes('test-key'));
  await M.click('#ai-switch'); await M.waitForSelector('.toast:has-text("AI 功能已關閉")');
  ok('關掉之後，說明三個功能各自改成什麼', (await M.locator('#ai-switch-row').innerText()).includes('已關閉') && (await M.locator('#ai-note').innerText()).includes('不會有任何資料送到外部模型')
    && (await M.locator('h3:has-text("AI 擷取") .pill').innerText()).includes('AI 已關閉'));
  await shot(M, '管理頁-AI總開關-關閉');
  const n1 = (await mockRequests()).length;
  await growth(A);
  ok('學生端馬上生效：方式一說明管理員把 AI 功能關掉了，沒有按鈕', (await A.locator('#ga-off').innerText()).includes('管理員把 AI 功能關掉了') && await A.locator('#ga-ask').count() === 0);
  await A.fill('#gp-goal', '畢業後想做產品企劃'); await A.fill('#gp-q', '下學期該補什麼能力？'); await A.click('#gp-gen'); await A.waitForSelector('#gp-text');
  ok('自己複製去貼的方式不受影響；關閉期間沒有請求送到模型', (await A.inputValue('#gp-text')).length > 100 && (await mockRequests()).length === n1);
  await M.click('#ai-switch'); await M.waitForSelector('.toast:has-text("AI 功能已開啟")');
  await growth(A);
  ok('重新開啟後，學生端的「請 AI 回答」回來了', await A.locator('#ga-ask').count() === 1 && (await A.locator('#ga-left').innerText()) === '今天還能問 4 次');

  await browser.close();
  await api('POST', '/admin/reset', admin, {});
  if (errors.length) { console.log('\n發現問題：\n' + [...new Set(errors)].join('\n')); process.exit(1); }
  console.log(`\n全部通過：${passed.length} 項；截圖在 ${OUT}`);
})().catch(e => { console.error(e.message.split('\n')[0]); if (errors.length) console.log([...new Set(errors)].join('\n')); process.exit(1); });
