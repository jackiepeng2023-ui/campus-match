// 信箱驗證、檢舉與封鎖、檢舉處理與停權、權重調整器的網頁測試（Playwright；FR-01、FR-19、FR-24、FR-26）。
// 後端要有寄信設定（指到 backend/tools/mail_sink.py，並設定 APP_BASE_URL），新帳號才會要求驗證信箱；見 backend/tools/safety_e2e.py 的說明。
// 一開始與結束都會重置示範資料，只能對 Demo 模式的環境執行。
//   node web/tools/safety_ui.cjs [baseURL] [截圖資料夾] [收信替身網址]     密碼讀 APP_DEMO_PASSWORD
const { chromium } = require('playwright');
const fs = require('fs');
const BASE = process.argv[2] || 'http://localhost:8080';
const OUT = process.argv[3] || '/tmp/safety-ui';
const SINK = process.argv[4] || 'http://localhost:8026';
const PW = process.env.APP_DEMO_PASSWORD;
if (!PW) { console.log('請先設定 APP_DEMO_PASSWORD'); process.exit(2); }
fs.mkdirSync(OUT, { recursive: true });
const errors = [], passed = [];
const BAD = [/undefined/, /\bNaN\b/, /\[object Object\]/, /Invalid Date/, /\bnull\b/];
const ok = (name, cond, detail = '') => { if (!cond) { console.log(`FAIL ${name} ${detail}`); process.exitCode = 1; throw new Error(name); } passed.push(name); console.log(`  ✓ ${name}${detail ? '　' + detail : ''}`); };
const account = (id) => `student${String(id).padStart(3, '0')}@example.edu`;
async function api(method, path, token, body) {
  const r = await fetch(BASE + '/api/v1' + path, { method, headers: { 'Content-Type': 'application/json', ...(token ? { Authorization: 'Bearer ' + token } : {}) }, body: body ? JSON.stringify(body) : undefined });
  const t = await r.text(); return t ? JSON.parse(t) : null;
}

(async () => {
  const admin = (await api('POST', '/auth/login', null, { account: 'admin@example.edu', password: PW })).token;
  await api('POST', '/admin/reset', admin, {});
  const mail = await api('GET', '/admin/mail', admin);
  if (!mail.enabled || !mail.linksInMail) { console.log('FAIL 後端要有寄信設定與 APP_BASE_URL'); process.exit(1); }
  const browser = await chromium.launch();
  async function open(who, { password = PW } = {}) {
    const ctx = await browser.newContext({ viewport: { width: 1280, height: 900 }, locale: 'zh-TW', timezoneId: 'Asia/Taipei' });
    const page = await ctx.newPage();
    page.on('console', m => { if (m.type() === 'error' && !/status of 4\d\d/.test(m.text())) errors.push(who + ' console: ' + m.text()); });
    page.on('pageerror', e => errors.push(who + ' pageerror: ' + e.message));
    page.on('response', r => { if (r.status() >= 400 && r.url().includes('/api/') && !page.allow4xx) errors.push(who + ' http ' + r.status() + ' ' + r.url()); });     // 停權之後被擋下是預期的
    await page.goto(BASE + '/#/login');
    await page.fill('#acc', who); await page.fill('#pw', password);
    await page.click('form button.btn');
    await page.waitForSelector('.top .logo');
    return page;
  }
  let shots = 0;
  async function shot(page, label) {
    const name = String(++shots).padStart(2, '0') + '-' + label;
    await page.waitForFunction(() => !document.querySelector('.toast'), null, { timeout: 8000 }).catch(() => {});
    const text = await page.evaluate(() => document.body.innerText);
    for (const re of BAD) if (re.test(text)) errors.push(`${name} 畫面出現 ${re}`);
    const over = await page.evaluate(() => document.documentElement.scrollWidth - window.innerWidth);
    if (over > 0) errors.push(`${name} 有水平捲動（多出 ${over}px）`);
    await page.screenshot({ path: `${OUT}/${name}.png`, fullPage: true });
  }

  // ---------- 準備：A 開隊，B 申請並傳一則訊息 ----------
  const tok = async (n) => (await api('POST', '/auth/login', null, { account: account(n), password: PW })).token;
  const A = await tok(1), meA = await api('GET', '/me', A);
  const meta = await api('GET', '/meta', null), skills = Object.fromEntries(meta.skills.map(s => [s.name, s.id]));
  const comp = (await api('GET', '/competitions?status=open', A)).find(c => c.name.includes('FITI'));
  const team = await api('POST', '/cases', A, { competitionId: comp.id, title: '網頁安全測試隊', need: 4, intro: '網頁測試用。', sizeConfirmed: true,
    skills: [{ skillId: skills['簡報設計'], required: false, minLevel: 1 }] });
  let B, meB, eng;
  for (let n = 10; n < 61 && !eng; n++) {
    const t = await tok(n), r = await api('POST', `/roles/${team.roles[0].id}/engagements`, t, { direction: 'APPLY', message: '想加入' });
    if (r && r.id) { B = t; meB = await api('GET', '/me', t); eng = r; }
  }
  const talk = (await api('GET', '/conversations', A)).find(c => c.kind === 'TALK' && c.engagement.id === eng.id).id;
  const msg = await api('POST', `/conversations/${talk}/messages`, B, { body: '網頁測試：這一則要被檢舉' });

  console.log('\n=== 訊息：檢舉一則訊息（FR-19）');
  const PA = await open(account(1));
  await PA.goto(BASE + `/#/messages/${talk}`); await PA.waitForSelector('.im-msg .msg-report');
  ok('別人的訊息有「檢舉」按鈕，自己的沒有', await PA.locator('.im-msg:not(.mine) .msg-report').count() >= 1 && await PA.locator('.im-msg.mine .msg-report').count() === 0);
  await PA.click('.im-msg:not(.mine):has-text("網頁測試：這一則要被檢舉") .msg-report');
  await PA.waitForSelector('.modal:has-text("檢舉這則訊息")');
  ok('檢舉視窗：四個原因、補充說明、同時封鎖的選項', await PA.locator('.modal input[name=report-reason]').count() === 4 && await PA.locator('.modal textarea').count() === 1
    && await PA.locator('.modal input[type=checkbox]').count() === 1);
  ok('沒選原因不能送出', await PA.locator('#btn-send-report').isDisabled());
  await PA.check('.modal input[value=HARASSMENT]'); await PA.fill('.modal textarea', '網頁測試的補充說明');
  await shot(PA, '檢舉視窗');
  await PA.click('#btn-send-report'); await PA.waitForSelector('.toast:has-text("已送出檢舉")');
  ok('送出後顯示「已送出檢舉」', true);

  console.log('\n=== 訊息：封鎖與解除（FR-19）');
  await PA.click('#btn-block'); await PA.click('.im-head button.danger:has-text("封鎖")');
  await PA.waitForSelector('.im-note:has-text("你已封鎖對方")');
  ok('封鎖之後：輸入框不見了、顯示「你已封鎖對方」、出現「解除封鎖」', await PA.locator('.im-foot').count() === 0 && await PA.locator('#btn-unblock').count() === 1);
  await shot(PA, '封鎖之後');
  const PB = await open(meB.email);
  await PB.goto(BASE + `/#/messages/${talk}`); await PB.waitForSelector('.im-note');
  ok('被封鎖的一方：不能傳訊息，畫面不說是被封鎖', await PB.locator('.im-foot').count() === 0 && !(await PB.locator('.im-note').innerText()).includes('封鎖'), await PB.locator('.im-note').innerText());
  await PA.goto(BASE + '/#/account?tab=settings'); await PA.waitForSelector('#block-settings');
  ok('帳號設定的封鎖名單列出他', (await PA.locator('#block-settings ~ .nlist').innerText()).includes(meB.name));
  await shot(PA, '封鎖名單');
  await PA.click('#block-settings ~ .nlist button:has-text("解除封鎖")'); await PA.waitForSelector('#block-settings ~ .empty');
  ok('解除封鎖之後名單是空的', (await PA.locator('#block-settings ~ .empty').innerText()).includes('你沒有封鎖任何人'));

  console.log('\n=== 管理後台：檢舉處理與停權（FR-24）、權重調整器（FR-26）');
  const PM = await open('admin@example.edu');
  await PM.goto(BASE + '/#/admin'); await PM.waitForSelector('#reports-admin .nitem');
  const card = PM.locator('#reports-admin .nitem').first();
  ok('檢舉清單：被檢舉的那一則、原因、補充說明', (await card.innerText()).includes('網頁測試：這一則要被檢舉') && (await card.innerText()).includes('騷擾或攻擊') && (await card.innerText()).includes('網頁測試的補充說明'));
  ok('沒寫說明時「移除並停權」不能按', await card.locator('button:has-text("移除並停權")').isDisabled());
  await card.locator('input').fill('網頁測試：騷擾訊息');
  await PM.locator('#reports-admin').screenshot({ path: `${OUT}/${String(++shots).padStart(2, '0')}-檢舉處理.png` });
  PB.allow4xx = true;
  await card.locator('button:has-text("移除並停權")').click();
  await PM.waitForSelector('#reports-admin table:has-text("網頁測試：騷擾訊息")');
  ok('處理後：待處理清單清空、停權名單出現他', await PM.locator('#reports-admin .nitem').count() === 0 && (await PM.locator('#reports-admin table').first().innerText()).includes(meB.name));
  await PB.goto(BASE + '/#/teams'); await PB.waitForURL('**/#/login');
  await PB.waitForSelector('[role=alert]');
  ok('被停權的一方：下一個動作就回到登入頁，並看到原因', (await PB.locator('[role=alert]').innerText()).includes('停權') && (await PB.locator('[role=alert]').innerText()).includes('網頁測試：騷擾訊息'),
    await PB.locator('[role=alert]').innerText());
  await shot(PB, '停權後的登入頁');
  await PA.goto(BASE + `/#/messages/${talk}`); await PA.waitForSelector('.im-msg');
  ok('對話裡那一則顯示「已被管理員移除」', (await PA.locator('.im-body').innerText()).includes('這則訊息已被管理員移除'));
  await PM.locator('#reports-admin table button:has-text("解除停權")').click();
  await PM.waitForSelector('#reports-admin p:has-text("沒有停權中的帳號")');
  ok('解除停權', true);

  await PM.waitForSelector('#weights-tuner input[type=range]');
  ok('權重調整器：五個滑桿與鎖定', await PM.locator('#weights-tuner input[type=range]').count() === 5 && await PM.locator('#weights-tuner input[type=checkbox]').count() === 5);
  await PM.locator('#weights-tuner input[type=number]').first().fill('60'); await PM.locator('#weights-tuner input[type=number]').first().press('Enter');
  await PM.waitForFunction(() => document.querySelector('#weights-tuner .pill')?.textContent.includes('100%'));
  ok('改技能到 60%：其他項目自動調整，總和仍是 100%', true, await PM.locator('#weights-tuner input[type=number]').evaluateAll(xs => xs.map(x => x.value).join('/')));
  await PM.waitForSelector('#weights-tuner :text("前三名重疊")');
  ok('預覽：第一名、前三名重疊、前十名變動、實際影響力、回放', (await PM.locator('#weights-tuner').innerText()).includes('實際影響力') && (await PM.locator('#weights-tuner').innerText()).includes('回放'));
  ok('沒寫原因不能儲存', await PM.locator('#btn-save-weights').isDisabled());
  await PM.fill('#weights-tuner textarea', '網頁測試：技能優先'); await PM.click('#btn-save-weights');
  await PM.waitForSelector('#weights-tuner td:has-text("網頁測試：技能優先")');
  ok('儲存後變更紀錄出現這一筆', true);
  await PM.locator('#weights-tuner').screenshot({ path: `${OUT}/${String(++shots).padStart(2, '0')}-權重調整器.png` });
  await PM.locator('#weights-tuner tr:has-text("申請") button:has-text("明細")').first().click();
  await PM.waitForSelector('#weights-tuner td[colspan] table');
  ok('推薦快照：申請當下的那一份可以看明細', (await PM.locator('#weights-tuner td[colspan]').innerText()).includes(meB.name));

  console.log('\n=== 信箱驗證（FR-01）');
  await fetch(SINK + '/__mails', { method: 'DELETE' });
  const reg = { studentNo: 'D9990201', name: '網頁驗證生', email: 'web.verify@mail.test', password: 'Web-Verify-1', degree: 'BACHELOR', year: 2,
    departmentId: meta.departments[0].id, expectedGraduation: '2029-06-30', hoursPerWeek: 8, consent: true, openToInvite: true };
  const PN = await (await browser.newContext({ viewport: { width: 1280, height: 900 }, locale: 'zh-TW' })).newPage();
  PN.on('pageerror', e => errors.push('N pageerror: ' + e.message));
  await PN.goto(BASE + '/#/login'); await PN.click('.segment button:has-text("註冊")'); await PN.waitForSelector('input[name=r-open]');
  await PN.evaluate(async (reg) => {
    const r = await fetch('/api/v1/auth/register', { method: 'POST', headers: { 'Content-Type': 'application/json' }, body: JSON.stringify(reg) });
    localStorage.setItem('token', (await r.json()).token);
  }, reg);
  await PN.goto(BASE + '/#/competitions'); await PN.waitForSelector('.verify-bar');
  ok('還沒驗證：每一頁上方有提醒，連到帳號設定', (await PN.locator('.verify-bar').innerText()).includes('還沒驗證信箱'));
  await shot(PN, '未驗證的提醒');
  await PN.click('.verify-bar a'); await PN.waitForSelector('#btn-resend-verify');
  ok('帳號設定有「重新寄驗證信」', true);
  let mails = []; for (let i = 0; i < 40 && !mails.length; i++) { mails = await (await fetch(SINK + '/__mails')).json(); if (!mails.length) await new Promise(r => setTimeout(r, 250)); }
  const link = /http:\/\/\S+\/#\/verify\?token=[A-Za-z0-9_-]+/.exec(mails[0]?.text || '');
  ok('收到驗證信', !!link);
  await PN.goto(BASE + '/#/verify?token=wrong-token-wrong-token-1234'); await PN.waitForSelector('h1:has-text("驗證沒有成功")');
  ok('代碼不對：顯示「驗證沒有成功」與怎麼辦', (await PN.locator('[role=alert]').innerText()).includes('重新寄一封'));
  await PN.goto(link[0].replace(/^http:\/\/[^/]+/, BASE)); await PN.waitForSelector('h1:has-text("信箱驗證完成")');
  await shot(PN, '驗證完成');
  await PN.goto(BASE + '/#/competitions'); await PN.waitForSelector('.top .logo');
  await PN.waitForTimeout(300);
  ok('驗證完成之後，提醒消失', await PN.locator('.verify-bar').count() === 0);

  await browser.close();
  await api('PUT', '/admin/weights', admin, { weights: { S: 40, T: 20, R: 20, P: 10, C: 10 }, reason: '網頁測試結束，還原' });
  await api('POST', '/admin/reset', admin, {});
  if (errors.length) { console.log('\n發現問題：\n' + [...new Set(errors)].join('\n')); process.exit(1); }
  console.log(`\n全部通過：${passed.length} 項；截圖在 ${OUT}`);
})().catch(e => { console.error(e.message.split('\n')[0]); if (errors.length) console.log([...new Set(errors)].join('\n')); process.exit(1); });
