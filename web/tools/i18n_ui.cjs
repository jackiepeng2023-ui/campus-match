// 英文介面的網頁測試（Playwright，3.1 第 5 批）：語言怎麼決定與切換、存進帳號、每一頁有沒有漏翻、手機寬度有沒有溢出、
// 英文介面下功能照常（送給伺服器的值不能被翻譯影響）、聊天訊息維持原文、同意條款可以切回中文原文。
//   node web/tools/i18n_ui.cjs [baseURL] [截圖資料夾] [漏翻清單要寫到哪個檔案]       密碼讀 APP_DEMO_PASSWORD
// 「漏翻」的判斷：畫面上看得到的字（含 placeholder、title、aria-label、手機版表格的欄名）如果還有中文，
// 扣掉資料（比賽、隊伍、同學、老師、科目、聊天訊息這些從 API 拿到、字典裡本來就沒有的內容）之後還剩中文，就算漏翻。
// 一開始與結束都會重置示範資料，只能對 Demo 模式的環境執行。這支測試不檢查管理後台（管理後台的英文另外處理）。
const { chromium } = require('playwright');
const fs = require('fs');
const path = require('path');
const { pathToFileURL } = require('url');
const BASE = process.argv[2] || 'http://localhost:8080';
const OUT = process.argv[3] || 'docs/3.1/screenshots';
const REPORT = process.argv[4] || '';
const PW = process.env.APP_DEMO_PASSWORD || 'demo1234';
fs.mkdirSync(OUT, { recursive: true });
const HAN = /[㐀-鿿]/;
const errors = [], passed = [], expected = [], left = [], kept = new Map();
const ok = (name, cond, detail = '') => { if (!cond) { console.log(`FAIL ${name} ${detail}`); process.exitCode = 1; throw new Error(name); } passed.push(name); console.log(`  ✓ ${name}${detail ? '　' + detail : ''}`); };
async function api(method, p, token, body) {
  const r = await fetch(BASE + '/api/v1' + p, { method, headers: { 'Content-Type': 'application/json', ...(token ? { Authorization: 'Bearer ' + token } : {}) }, body: body ? JSON.stringify(body) : undefined });
  return r.status === 204 ? null : r.json().catch(() => null);
}
const login = async (account) => (await api('POST', '/auth/login', null, { account, password: PW })).token;

// 資料欄位：這些欄位的內容是比賽、隊伍、人、老師、科目本身的資料，字典查不到的就當作「本來就該是原文」
const DATA_KEYS = new Set(['name', 'shortName', 'title', 'organizer', 'description', 'summary', 'intro', 'body', 'content', 'department', 'college', 'expertise', 'research', 'researchAreas',
  'desiredRoles', 'eligibility', 'attribution', 'course', 'issuer', 'competition', 'competitionName', 'teamTitle', 'senderName', 'userName', 'leaderName', 'ownerName', 'peerName', 'roleName',
  'coaching', 'label', 'display', 'eligibilityNote', 'scheduleNote', 'source', 'notes', 'award', 'prize', 'venue', 'student', 'skills', 'pendingSkills', 'goal', 'question', 'officialName', 'studentNo']);

(async () => {
  // 字典與比對規則：直接用網頁那一份程式（和畫面上用的是同一套）
  const store = new Map();
  globalThis.localStorage = { getItem: k => store.get(k) ?? null, setItem: (k, v) => store.set(k, v), removeItem: k => store.delete(k) };
  globalThis.sessionStorage = globalThis.localStorage;
  Object.defineProperty(globalThis, 'navigator', { value: { languages: ['en-US'], language: 'en-US' }, configurable: true });
  globalThis.document = { documentElement: {}, title: '' };
  const i18n = await import(pathToFileURL(path.join(__dirname, '../src/i18n.js')).href);
  const uiDict = JSON.parse(fs.readFileSync(path.join(__dirname, '../src/locales/en.json'), 'utf8'));
  const srvDict = await api('GET', '/meta/i18n/en');
  i18n.useDictionaries(uiDict, srvDict);

  const admin = await login('admin@example.edu');
  await api('POST', '/admin/reset', admin, {});
  const A = 'student001@example.edu', L = 'student038@example.edu';             // A：一般同學；L：有隊伍的隊長
  const tA = await login(A), tL = await login(L);
  ok('伺服器的英文字典拿得到，不用登入', srvDict && Object.keys(srvDict).length > 500 && srvDict['請先登入'] === 'Please sign in first', `${Object.keys(srvDict).length} 句`);
  ok('帳號一開始沒有選過語言', (await api('GET', '/me', tA)).locale === null && (await api('GET', '/me', tL)).locale === null);

  // ---- 資料內容（不該翻的字）----
  const data = new Set();
  const collect = (v, key) => {
    if (typeof v === 'string') { if (DATA_KEYS.has(key) && HAN.test(v)) for (const s of v.split(/[\n]/)) { const t = s.trim(); if (t && HAN.test(t) && i18n.__fd(t) === t) data.add(t); } }
    else if (Array.isArray(v)) v.forEach(x => collect(x, key));
    else if (v && typeof v === 'object') for (const [k, x] of Object.entries(v)) collect(x, k);
  };
  const meta = await api('GET', '/meta');
  collect(meta.departments, ''); collect(meta.colleges, '');
  const comps = await api('GET', '/competitions', tA), compList = Array.isArray(comps) ? comps : comps.items;
  collect(comps, '');
  for (const c of compList.slice(0, 40)) collect(await api('GET', '/competitions/' + c.id, tA), '');
  const teamList = await api('GET', '/cases/wall', tA);                     // 「找隊友」用的隊伍清單
  collect(teamList, ''); collect(await api('GET', '/cases', tA), '');
  for (const t of teamList.slice(0, 30)) collect(await api('GET', '/cases/' + t.id, tA), '');
  for (const tk of [tA, tL]) for (const p of ['/me', '/cases?member=true', '/conversations', '/people?size=50', '/teachers/ranking?size=50', '/teachers/ranking?size=50&page=2', '/me/competition-submissions', '/me/engagements', '/me/reviews'])
    collect(await api('GET', p, tk).catch(() => null), '');
  const me = await api('GET', '/me', tA), meL = await api('GET', '/me', tL);
  collect(await api('GET', `/courses?departmentId=${me.departmentId}&degree=${me.degree}&entryYear=${me.entryYear || meta.currentAcademicYear}`, tA).catch(() => null), '');
  for (const u of (await api('GET', '/people?size=50', tL)).items || []) collect(await api('GET', `/users/${u.id}/resume`, tL).catch(() => null), '');
  const DATA = [...data].sort((a, b) => b.length - a.length);
  const ALLOW = /FOMO鬆|Fomo鬆|鬆|繁體中文|查看中文原文|語言 \/ Language|企管三・江筱涵|外文四・張俊傑|創設二・王子軒|資工博三・蕭婉婷|統計三・郭昱辰|已婉拒/g;      // 最後一個是這支測試自己傳的聊天訊息
  const initials = new Set([...data].map(d => d.trim()[0]));                 // 頭像上的字：姓名的第一個字
  console.log(`  資料內容（不翻的字）${DATA.length} 段`);
  /** 扣掉資料內容之後還有沒有中文 */
  const residue = (text) => { if (text.length === 1 && initials.has(text)) return ''; let r = text.replace(ALLOW, ' '); for (const d of DATA) if (r.includes(d)) r = r.split(d).join(' '); return r; };

  const browser = await chromium.launch();
  const watch = (page, who) => {
    page.on('console', m => { if (m.type() === 'error' && !expected.some(x => m.text().includes(x))) errors.push(who + ' console: ' + m.text()); });
    page.on('pageerror', e => errors.push(who + ' pageerror: ' + e.message));
    page.on('response', r => { if (r.status() >= 400 && r.url().includes('/api/') && !expected.some(x => (r.status() + ' ' + r.url()).includes(x))) errors.push(who + ' http ' + r.status() + ' ' + r.url()); });
  };
  async function context(locale, viewport = { width: 1280, height: 900 }, mobile = false) {
    return browser.newContext({ viewport, locale, timezoneId: 'Asia/Taipei', isMobile: mobile, hasTouch: mobile });
  }
  async function signIn(ctx, who) {
    const page = await ctx.newPage(); watch(page, who);
    await page.goto(BASE + '/#/login');
    await page.fill('#acc', who); await page.fill('#pw', PW);
    await page.click('form button.btn');
    await page.waitForSelector('.top .logo');
    await page.waitForURL(u => !u.hash.includes('login'));
    return page;
  }
  /** 畫面上看得到的字：文字節點（含下拉選單的選項）與會顯示出來的屬性 */
  const visibleText = (page) => page.evaluate(() => {
    const out = [], seen = new Set();
    const shown = (el) => { for (let e = el; e && e !== document.body; e = e.parentElement) { if (e.tagName === 'OPTION' || e.tagName === 'OPTGROUP') continue; if (e.getClientRects().length === 0) return false; } return true; };
    const where = (el) => { const p = []; for (let e = el, i = 0; e && e !== document.body && i < 3; e = e.parentElement, i++) p.unshift(e.tagName.toLowerCase() + (e.id ? '#' + e.id : '') + (typeof e.className === 'string' && e.className ? '.' + e.className.trim().split(/\s+/).slice(0, 2).join('.') : '')); return p.join('>'); };
    const add = (text, el, kind) => { const t = (text || '').replace(/\s+/g, ' ').trim(); if (!t || !/[㐀-鿿]/.test(t)) return; const k = kind + '|' + t; if (seen.has(k)) return; seen.add(k); out.push({ text: t, at: where(el), kind }); };
    const walker = document.createTreeWalker(document.body, NodeFilter.SHOW_TEXT);
    for (let n = walker.nextNode(); n; n = walker.nextNode()) { const el = n.parentElement; if (!el || ['SCRIPT', 'STYLE', 'TEXTAREA'].includes(el.tagName)) continue; if (shown(el)) add(n.nodeValue, el, 'text'); }
    for (const el of document.querySelectorAll('[placeholder],[title],[aria-label],[alt],[data-label],optgroup[label]')) {
      if (!shown(el)) continue;
      for (const a of ['placeholder', 'title', 'aria-label', 'alt', 'data-label', 'label']) if (el.hasAttribute(a)) add(el.getAttribute(a), el, a);
    }
    return out;
  });
  /** 檢查這一頁：漏翻、橫向溢出、按鈕文字被切掉 */
  async function sweep(page, name, { overflow = true } = {}) {
    await page.waitForTimeout(350);
    const all = await visibleText(page);
    for (const it of all) kept.set(it.text, name);                             // 畫面上留著的中文（多半是資料）：全部記下來，方便人工抽查
    const bad = all.filter(it => HAN.test(residue(it.text)));
    for (const b of bad) left.push({ page: name, ...b });
    const m = await page.evaluate(() => ({
      wide: document.documentElement.scrollWidth - document.documentElement.clientWidth,
      clipped: [...document.querySelectorAll('.btn, .tabbar a, .mainnav a, .segment button, .fpill, .pill, .tag, .langsw button')].filter(e => e.getClientRects().length && (e.scrollWidth > e.clientWidth + 1) && getComputedStyle(e).overflowX !== 'visible').map(e => e.textContent.trim().slice(0, 30)),
    }));
    return { name, bad: bad.length, wide: overflow ? m.wide : 0, clipped: m.clipped };
  }
  const results = [];
  let shots = 0;
  const shot = async (page, file) => { await page.evaluate(() => window.scrollTo(0, 0)); await page.screenshot({ path: path.join(OUT, file), fullPage: false }); shots++; };

  // ================= 語言怎麼決定 =================
  console.log('\n=== 語言怎麼決定');
  const enCtx = await context('en-US'), zhCtx = await context('zh-TW');
  const g = await enCtx.newPage(); watch(g, 'guest-en');
  await g.goto(BASE + '/#/login');
  await g.waitForSelector('#acc');
  ok('瀏覽器語言是英文：登入頁是英文，網頁標示語言 en', await g.evaluate(() => document.documentElement.lang) === 'en' && (await g.locator('form button.btn').textContent()).trim() === 'Sign in' && (await g.title()).includes('Find teammates'));
  ok('登入頁右上角有語言切換，兩個選項用各自的寫法', (await g.locator('.login-lang .langsw button').allTextContents()).join('|') === '繁體中文|English' && await g.locator('.langsw button.on').getAttribute('data-lang') === 'en');
  const z = await zhCtx.newPage(); watch(z, 'guest-zh');
  await z.goto(BASE + '/#/login'); await z.waitForSelector('#acc');
  ok('瀏覽器語言是中文：登入頁是中文，和以前一樣', await z.evaluate(() => document.documentElement.lang) === 'zh-Hant' && (await z.locator('form button.btn').textContent()).trim() === '登入' && await z.title() === 'Fomo鬆｜找隊友打比賽');
  await z.close();
  results.push(await sweep(g, 'login'));
  await shot(g, 'L1-英文介面-登入頁.png');

  console.log('\n=== 登入頁的錯誤訊息');
  expected.push('401 ');
  await g.fill('#acc', A); await g.fill('#pw', 'wrong-password-123'); await g.click('form button.btn');
  await g.waitForSelector('.alert, .error, [role="alert"]', { timeout: 5000 }).catch(() => {});
  const errText = await g.evaluate(() => document.body.innerText);
  ok('密碼錯：伺服器的錯誤訊息顯示成英文', errText.includes('Wrong account or password') && !errText.includes('帳號或密碼錯誤'));
  expected.pop();

  console.log('\n=== 註冊的同意內容：英文是參考翻譯，可以在原地切回中文原文');
  await g.reload(); await g.waitForSelector('#acc');                        // 清掉上一段留在畫面上的錯誤訊息，截圖才乾淨
  await g.locator('.card .segment button').nth(1).click();
  await g.waitForSelector('#terms');
  const termsEn = await g.locator('#terms').innerText();
  ok('同意內容是英文，下面註明以繁體中文版為準', /I agree that the platform collects/.test(termsEn) && !HAN.test(termsEn.replace(/v[\d.]+/g, '')) && (await g.locator('#terms-note').innerText()).includes('The Traditional Chinese version prevails'));
  results.push(await sweep(g, 'register'));
  await shot(g, 'L2-英文介面-註冊的同意內容.png');
  await g.locator('#r-no').fill('D9990001');
  await g.click('#terms-zh');
  const termsZh = await g.locator('#terms').innerText();
  ok('按「查看中文原文」：兩段同意內容在原地換成中文，已經填的欄位不受影響', termsZh.includes('我同意平台為了「幫我找隊友」蒐集') && termsZh.includes('個人資料保護法第 19、20 條') && await g.locator('#r-no').inputValue() === 'D9990001'
    && (await g.locator('#terms-zh').textContent()).trim() === 'Show the English translation' && (await g.locator('label[for="r-no"]').textContent()).trim() === 'Student ID');
  await g.locator('#terms').scrollIntoViewIfNeeded();
  await g.screenshot({ path: path.join(OUT, 'L3-英文介面-同意內容切回中文原文.png') }); shots++;
  await g.click('#terms-zh');
  ok('再按一次換回英文', /I agree that the platform collects/.test(await g.locator('#terms').innerText()));

  console.log('\n=== 在登入頁切換語言');
  await Promise.all([g.waitForEvent('load'), g.locator('.langsw button[data-lang="zh-TW"]').click()]);
  await g.waitForSelector('#acc');
  ok('按「繁體中文」：重新載入後是中文，選擇記在這個瀏覽器', (await g.locator('form button.btn').textContent()).trim() === '登入' && await g.evaluate(() => localStorage.getItem('fomo.lang')) === 'zh-TW');
  await Promise.all([g.waitForEvent('load'), g.locator('.langsw button[data-lang="en"]').click()]);
  await g.waitForSelector('#acc');
  ok('按「English」換回英文', (await g.locator('form button.btn').textContent()).trim() === 'Sign in');
  await g.close();

  // ================= 登入：語言存進帳號 =================
  console.log('\n=== 語言存進帳號');
  const S = await signIn(enCtx, A);
  await S.waitForTimeout(400);
  ok('用英文介面登入：帳號的語言存成 en', (await api('GET', '/me', tA)).locale === 'en');
  const zhCtx2 = await context('zh-TW');
  const S2 = await zhCtx2.newPage(); watch(S2, 'A-zh-browser');
  await S2.goto(BASE + '/#/login'); await S2.fill('#acc', A); await S2.fill('#pw', PW); await S2.click('form button.btn');
  await S2.waitForSelector('.top .logo');
  await S2.waitForFunction(() => document.documentElement.lang === 'en', null, { timeout: 8000 });
  ok('同一個帳號換到中文的瀏覽器登入：照帳號存的語言，自動換成英文', (await S2.locator('.mainnav a').first().textContent()).trim().startsWith('Competitions'));
  await S2.goto(BASE + '/#/account?tab=settings'); await S2.waitForSelector('#lang-switch');
  await Promise.all([S2.waitForEvent('load'), S2.locator('#lang-switch button[data-lang="zh-TW"]').click()]);
  await S2.waitForSelector('.top .logo'); await S2.waitForTimeout(500);
  ok('在帳號設定改成繁體中文：畫面換成中文，帳號的語言也跟著改', (await S2.locator('.mainnav a').first().textContent()).trim().startsWith('找比賽') && (await api('GET', '/me', tA)).locale === 'zh-TW');
  await Promise.all([S2.waitForEvent('load'), (async () => { await S2.goto(BASE + '/#/account?tab=settings'); await S2.waitForSelector('#lang-switch'); await S2.locator('#lang-switch button[data-lang="en"]').click(); })()]);
  await S2.waitForSelector('.top .logo'); await S2.waitForTimeout(500);
  ok('再改回 English', (await api('GET', '/me', tA)).locale === 'en');
  await zhCtx2.close();

  // ================= 英文介面逐頁檢查（桌機）=================
  console.log('\n=== 英文介面逐頁檢查（1280 寬）');
  const go = async (page, hash, wait) => {
    await page.goto(BASE + '/#' + hash); if (wait) await page.waitForSelector(wait, { timeout: 10000 });
    await page.waitForLoadState('networkidle').catch(() => {});
    await page.waitForFunction(() => !/Loading…|載入中/.test(document.body.innerText), null, { timeout: 15000 }).catch(() => {});      // 等資料出來再檢查，不然只檢查到「載入中」
  };
  const firstComp = compList.find(c => c.status !== 'CLOSED') || compList[0];
  const myTeams = await api('GET', '/cases?member=true', tL), ownTeam = (Array.isArray(myTeams) ? myTeams : myTeams.items).find(t => t.status === 'OPEN') || (Array.isArray(myTeams) ? myTeams : myTeams.items)[0];
  const otherTeam = teamList.find(t => t.id !== ownTeam.id && !t.my.isMember) || teamList[0];
  const pagesFor = (comp, own, other) => [
    ['competitions', '/competitions', '.page'], ['competition', '/competitions/' + comp.id, '.page h1'], ['teams', '/teams', '.page'], ['people', '/teams?tab=people', '.page'],
    ['team-other', '/teams/' + other.id, '.page h1'], ['teachers', '/teachers', '.page'], ['messages', '/messages', '.page'], ['profile', '/profile', '.page'], ['profile-edit', '/profile?tab=edit', '.page'],
    ['profile-edit-skills', '/profile?tab=edit&sec=skills', '.page'], ['profile-edit-records', '/profile?tab=edit&sec=records', '.page'], ['profile-edit-awards', '/profile?tab=edit&sec=awards', '.page'],
    ['profile-edit-prefs', '/profile?tab=edit&sec=prefs', '.page'], ['profile-edit-grades', '/profile?tab=edit&sec=grades', '.page'], ['profile-edit-reviews', '/profile?tab=edit&sec=reviews', '.page'],
    ['profile-growth', '/profile?tab=growth', '.page'], ['notifications', '/notifications', '.page'], ['account', '/account', '.page'], ['account-settings', '/account?tab=settings', '#lang-switch'], ['assistant', '/assistant', '.page'],
  ];
  for (const [name, hash, wait] of pagesFor(firstComp, ownTeam, otherTeam)) { await go(S, hash, wait); results.push(await sweep(S, name)); }
  await go(S, '/competitions', '.page'); await shot(S, 'L4-英文介面-找比賽.png');
  await go(S, '/account?tab=settings', '#lang-switch'); await S.locator('#lang-settings').scrollIntoViewIfNeeded(); await S.screenshot({ path: path.join(OUT, 'L5-英文介面-帳號設定的語言.png') }); shots++;

  console.log('\n=== 隊長的畫面（自己的隊伍、推薦的隊友、對話）');
  const enCtxL = await context('en-US');                               // 另一個瀏覽器：同一個瀏覽器裡登入第二個帳號會蓋掉第一個的登入狀態
  const LP = await signIn(enCtxL, L);
  await LP.waitForTimeout(300);
  for (const [name, hash, wait] of [['team-own', '/teams/' + ownTeam.id, '.page h1'], ['people-leader', '/teams?tab=people', '.page'], ['messages-leader', '/messages', '.page'], ['account-leader', '/account', '.page'], ['notifications-leader', '/notifications', '.page'], ['user', '/users/' + me.id, '.page']]) {
    await go(LP, hash, wait); results.push(await sweep(LP, name));
  }
  await go(LP, '/teams/' + ownTeam.id, '.page h1'); await shot(LP, 'L6-英文介面-隊伍頁（隊長）.png');

  // ================= 英文介面下功能照常 =================
  console.log('\n=== 英文介面下功能照常');
  await go(S, '/competitions/' + firstComp.id, '.page h1');
  const wantBtn = S.locator('button', { hasText: /want to join|Want to join|want-to-join/i }).first();
  await wantBtn.click();
  await S.waitForSelector('.toast');
  const toast1 = (await S.locator('.toast').textContent()).trim();
  ok('按「想參加」：伺服器收到、提示是英文', /Added to your want-to-join list \(\d+\/\d+\)/.test(toast1) && !HAN.test(toast1), toast1);
  ok('伺服器那一邊真的記下來了', (await api('GET', '/competitions/' + firstComp.id, tA)).wanted === true);

  // 申請加入別人的隊伍 → 開出對話 → 系統訊息是英文、自己打的中文訊息照原文
  const cand = { t: teamList.find(t => t.fit && t.fit.passed && t.fit.roleId && !t.my.isMember && !t.my.isOwner && !t.my.pending) };
  if (cand.t) {
    const e = await api('POST', `/roles/${cand.t.fit.roleId}/engagements`, tA, { direction: 'APPLY', message: '' });
    ok('（準備）用 API 申請加入一支隊伍', e && e.id, cand.t.title);
    await go(S, '/messages?e=' + e.id, '.im-sys');
    await S.waitForFunction(() => [...document.querySelectorAll('.im-sys')].some(e => /join/.test(e.textContent)), null, { timeout: 8000 }).catch(() => {});
    const sys = ((await S.locator('.im-sys').allInnerTexts()).find(x => /join/.test(x)) || (await S.locator('.im-sys').allInnerTexts()).join(' / ')).trim();
    ok('對話裡的系統訊息顯示成英文，隊名照原文', /wants to join “.+”\. You can chat here first/.test(sys) && sys.includes(cand.t.title), sys.slice(0, 80));
    await S.locator('textarea, input[aria-label="Type a message"]').first().fill('已婉拒');
    await S.keyboard.press('Enter');
    await S.waitForFunction(() => [...document.querySelectorAll('.bubble')].some(b => b.textContent.trim() === '已婉拒'), null, { timeout: 8000 });
    ok('自己打的聊天訊息照原文顯示：就算內容剛好和系統用語一樣（已婉拒），也不會被換成英文', true);
    results.push(await sweep(S, 'conversation'));
    await shot(S, 'L7-英文介面-對話（系統訊息英文、聊天訊息原文）.png');
    const stored = await api('GET', `/conversations/${e.conversationId || (await api('GET', '/conversations', tA)).find(c => c.engagement && c.engagement.id === e.id).id}/messages?limit=50`, tA);
    ok('資料庫裡存的還是中文（系統訊息與聊天訊息都沒有被改）', stored.some(m => m.kind === 'SYSTEM' && HAN.test(m.body)) && stored.some(m => m.body === '已婉拒'));
    await go(LP, '/notifications', '.page');
    const note = await LP.evaluate(() => document.querySelector('.page').innerText);
    ok('隊長收到的通知顯示成英文', /Someone wants to join your team|applied to join/.test(note), '');
    results.push(await sweep(LP, 'notifications-after'));
  } else console.log('  （示範資料裡沒有可以申請的隊伍，略過對話的檢查）');

  console.log('\n=== AI 助理：用英文問，固定流程照樣看得懂，回覆顯示成英文');
  await go(S, '/assistant', '.suggest button');
  const starters = await S.locator('.suggest button').allTextContents();
  ok('建議的問題是英文', starters.length === 5 && starters.every(s => !HAN.test(s)), starters[1]);
  await S.locator('.suggest button').nth(1).click();                       // What are my strong and weak skills?
  await S.waitForFunction(() => { const a = document.querySelectorAll('.answer'); return a.length && !document.body.innerText.includes('Working…'); }, null, { timeout: 30000 });
  await S.waitForTimeout(600);
  const ans1 = (await S.locator('.answer').last().innerText()).trim();
  ok('問技能：走的是「整理技能」，不是看不懂的預設說明', /\[My skills\]/.test(ans1) && !ans1.includes('Here is what I can do'), ans1.replace(/\s+/g, ' ').slice(0, 90));
  results.push(await sweep(S, 'assistant-answer'));
  await shot(S, 'L8-英文介面-AI助理的固定流程回覆.png');

  // ================= 手機寬度 =================
  console.log('\n=== 手機寬度（390）：底部分頁、按鈕、有沒有橫向溢出');
  const mCtx = await context('en-US', { width: 390, height: 844 }, true);
  const M = await signIn(mCtx, A);
  const tabs = await M.evaluate(() => [...document.querySelectorAll('.tabbar a')].map(a => ({ t: a.textContent.trim(), top: Math.round(a.getBoundingClientRect().top), h: Math.round(a.getBoundingClientRect().height), over: a.scrollWidth > a.clientWidth + 1 })));
  ok('底部五個分頁是英文、排成一列、字沒有被切掉', tabs.length === 5 && tabs.every(t => !HAN.test(t.t)) && new Set(tabs.map(t => t.top)).size === 1 && new Set(tabs.map(t => t.h)).size === 1 && tabs.every(t => !t.over), tabs.map(t => t.t).join(' / '));
  const mres = [];
  for (const [name, hash, wait] of pagesFor(firstComp, ownTeam, otherTeam)) { await go(M, hash, wait); mres.push(await sweep(M, 'm-' + name)); }
  await go(M, '/competitions', '.page'); await shot(M, 'L9-英文介面-手機寬度-找比賽.png');
  await go(M, '/teams/' + otherTeam.id, '.page h1'); await shot(M, 'L10-英文介面-手機寬度-隊伍頁.png');
  const mg = await mCtx.newPage(); watch(mg, 'm-guest'); await mg.goto(BASE + '/#/login'); await mg.waitForSelector('#acc'); await mg.evaluate(() => localStorage.removeItem('token')); await mg.reload(); await mg.waitForSelector('#acc');
  mres.push(await sweep(mg, 'm-login'));
  // 漏翻清單先寫出來（就算下面的檢查沒過，也看得到清單）
  const uniq = [...new Map(left.map(l => [l.kind + '|' + l.text, l])).values()];
  if (REPORT) { fs.writeFileSync(REPORT, uniq.map(l => `${l.page}\t${l.kind}\t${l.at}\t${l.text}`).join('\n') + '\n'); fs.writeFileSync(REPORT + '.kept', [...kept].map(([t, pg]) => pg + '\t' + t).join('\n') + '\n'); }
  const wide = [...results, ...mres].filter(r => r.wide > 1), clipped = [...results, ...mres].filter(r => r.clipped.length);
  ok('每一頁都沒有橫向溢出（桌機與手機寬度）', wide.length === 0, wide.map(r => `${r.name}+${r.wide}px`).join('、'));
  ok('按鈕、分頁、標籤的字沒有被切掉', clipped.length === 0, clipped.map(r => `${r.name}：${r.clipped.join('|')}`).join('；'));

  // ================= 漏翻 =================
  console.log('\n=== 有沒有漏翻');
  if (uniq.length) for (const l of uniq.slice(0, 40)) console.log(`    漏翻？ [${l.page}] ${l.kind} ${l.text.slice(0, 90)}`);
  ok(`檢查了 ${results.length + mres.length} 個畫面：扣掉資料內容，沒有殘留的中文介面文字`, uniq.length === 0, `${uniq.length} 處；畫面上留著的中文（資料）${kept.size} 段`);

  await browser.close();
  await api('POST', '/admin/reset', admin, {});
  ok('（收尾）示範資料重置後，帳號的語言回到沒選過', (await api('GET', '/me', await login(A))).locale === null);
  if (errors.length) { console.log('\n發現問題：\n' + [...new Set(errors)].join('\n')); process.exit(1); }
  console.log(`\n全部通過：${passed.length} 項；截圖 ${shots} 張在 ${OUT}`);
})().catch(e => { console.error(e.message.split('\n')[0]); if (errors.length) console.log([...new Set(errors)].join('\n')); process.exit(1); });
