// Fomo鬆 網頁測試（Playwright）：五格選單（找比賽、找隊友、找老師、訊息、個人頁）加上通知中心、個人管理中心、AI 助理浮動視窗。
// 兩個瀏覽器分別當隊長與被邀請的同學，把主線走一遍：找比賽 → 開隊 → 找同學並邀請 → 洽談（即時收到對方訊息）→ 接受 → 隊伍群組 → 標記已報名 → 互評。
// 每一頁都看框框式與表列式、手機寬度有沒有水平捲動；檢查沒有 console／頁面／API 錯誤，畫面上沒有 undefined、NaN、[object Object]，
// 學生看得到的畫面沒有「閘門、契合度、Agent、Skill Profile、權重」這些詞，圖片（橫幅與松鼠）都有載到；並輸出截圖。
// 一開始與結束都會重置示範資料（中間會快轉時鐘讓隊伍結束），只能對 Demo 模式的環境執行。
//   node web/tools/fomo_ui.cjs [baseURL] [截圖資料夾]       密碼讀 APP_DEMO_PASSWORD；SHOT_SCALE=2 可輸出兩倍解析度
const { chromium } = require('playwright');
const fs = require('fs');
const BASE = process.argv[2] || 'http://localhost:8080';
const OUT = process.argv[3] || 'docs/screenshots';
const PW = process.env.APP_DEMO_PASSWORD || 'demo1234';
const SCALE = Number(process.env.SHOT_SCALE || 1);
fs.mkdirSync(OUT, { recursive: true });
const errors = [], passed = [];
const BAD = [/undefined/, /\bNaN\b/, /\[object Object\]/, /Invalid Date/, /\b20\d\d,\d{1,2},\d{1,2}\b/, /\bnull\b/];
const JARGON = /閘門|契合度|媒合分數|(?<![A-Za-z])Agent(?![A-Za-z])|Skill Profile|權重|規則模式/;      // 規格書「友善」第 4 點：學生端不出現這些詞（比賽名稱裡的 Agentic 不算）
const DECIMAL = /\d\.\d/;                                                    // 「友善」第 4 點：學生端不出現小數分數（用在 AI 助理的回覆與卡片）
const ok = (name, cond, detail = '') => { if (!cond) { console.log(`FAIL ${name} ${detail}`); process.exitCode = 1; throw new Error(name); } passed.push(name); console.log(`  ✓ ${name}${detail ? '　' + detail : ''}`); };
const account = (id) => `student${String(id).padStart(3, '0')}@example.edu`;

async function api(method, path, token, body) {
  const r = await fetch(BASE + '/api/v1' + path, { method, headers: { 'Content-Type': 'application/json', ...(token ? { Authorization: 'Bearer ' + token } : {}) }, body: body ? JSON.stringify(body) : undefined });
  return r.json();
}

(async () => {
  const admin = (await api('POST', '/auth/login', null, { account: 'admin@example.edu', password: PW })).token;
  await api('POST', '/admin/reset', admin, {});
  const browser = await chromium.launch();

  async function open(who, viewport = { width: 1280, height: 900 }, mobile = false) {
    const ctx = await browser.newContext({ viewport, deviceScaleFactor: SCALE, locale: 'zh-TW', timezoneId: 'Asia/Taipei', isMobile: mobile, hasTouch: mobile });
    const page = await ctx.newPage();
    page.student = !who.startsWith('admin');
    page.on('console', m => { if (m.type() === 'error') errors.push(who + ' console: ' + m.text()); });
    page.on('pageerror', e => errors.push(who + ' pageerror: ' + e.message));
    page.on('response', r => { if (r.status() >= 400 && r.url().includes('/api/')) errors.push(who + ' http ' + r.status() + ' ' + r.url()); });
    await page.goto(BASE + '/#/login');
    await page.fill('#acc', who); await page.fill('#pw', PW);
    await page.click('form button.btn');
    await page.waitForSelector('.top .logo');
    return page;
  }
  /** 檢查這個畫面（文字、圖片、水平捲動、用語）並截圖；檔名依拍的順序自動編號 */
  let shots = 0;
  async function shot(page, label, full = true) {
    const name = String(++shots).padStart(2, '0') + '-' + label;
    await page.waitForFunction(() => !document.querySelector('.toast'), null, { timeout: 8000 }).catch(() => {});      // 等提示訊息消失再截圖
    if (full) await page.evaluate(() => window.scrollTo(0, 0));
    await page.mouse.move(2, 2);                                                                       // 滑鼠移開，截圖不帶著上一步留下的 hover 樣式
    const broken = await page.evaluate(async () => {
      const imgs = [...document.images];
      await Promise.all(imgs.map(i => i.complete ? 0 : new Promise(r => { i.onload = i.onerror = r; })));
      return imgs.filter(i => !i.naturalWidth).map(i => i.src.split('/').pop());
    });
    if (broken.length) errors.push(`${name} 有圖片沒載到：${broken.join('、')}`);
    const text = await page.evaluate(() => document.body.innerText);
    for (const re of BAD) if (re.test(text)) errors.push(`${name} 畫面出現 ${re}：…${text.slice(Math.max(0, text.search(re) - 30), text.search(re) + 30).replace(/\n/g, ' ')}…`);
    if (page.student && JARGON.test(text)) errors.push(`${name} 出現不該給學生看的用語：…${text.slice(Math.max(0, text.search(JARGON) - 20), text.search(JARGON) + 20).replace(/\n/g, ' ')}…`);
    const over = await page.evaluate(() => document.documentElement.scrollWidth - window.innerWidth);
    if (over > 0) errors.push(`${name} 有水平捲動（多出 ${over}px）`);
    await page.screenshot({ path: `${OUT}/${name}.png`, fullPage: full });
  }
  const nav = (page, label) => page.click(`.mainnav a:has-text("${label}")`);
  const view = async (page, label, wait) => { await page.click(`.vt button:has-text("${label}")`); await page.waitForSelector(wait); };
  // 指定的圖片有幾張、是不是都載到了（沒載到回傳 -1）
  const pics = (page, sel) => page.evaluate(async (sel) => {
    const imgs = [...document.querySelectorAll(sel)];
    await Promise.all(imgs.map(i => i.complete ? 0 : new Promise(r => { i.onload = i.onerror = r; })));
    return imgs.every(i => i.naturalWidth > 0) ? imgs.length : -1;
  }, sel);
  const count = (page, sel, n) => page.waitForFunction(([sel, n]) => document.querySelectorAll(sel).length === n, [sel, n]);
  const columns = (page, sel) => page.evaluate((sel) => getComputedStyle(document.querySelector(sel)).gridTemplateColumns.split(' ').length, sel);

  console.log('\n=== 登入頁');
  const L = await (await browser.newContext({ viewport: { width: 1280, height: 900 }, deviceScaleFactor: SCALE, locale: 'zh-TW' })).newPage();
  await L.goto(BASE + '/#/login'); await L.waitForSelector('.login-brand .mascot');
  ok('登入頁有松鼠', await pics(L, '.login-brand img') === 1);
  await L.click('.segment button:has-text("註冊")'); await L.waitForSelector('input[name=r-open]');
  ok('註冊時要選「開放被邀請」或「先不要」，沒有預設值', await L.locator('input[name=r-open]').count() === 2 && await L.locator('input[name=r-open]:checked').count() === 0);
  await L.click('.segment button:has-text("登入")');
  await L.screenshot({ path: `${OUT}/00-登入.png` });
  await L.context().close();

  console.log('\n=== 示範帳號：五格選單、找比賽');
  const A = await open(account(1));
  await A.waitForSelector('.tiles3 .tcard');
  const tabs = await A.locator('.mainnav a').allInnerTexts();
  ok('主選單五格：找比賽、找隊友、找老師、訊息、個人頁', tabs.map(t => t.replace(/\s*\d+$/, '').trim()).join('、') === '找比賽、找隊友、找老師、訊息、個人頁', tabs.join(' | ').replace(/\n/g, ''));
  ok('登入後先到「找比賽」', A.url().endsWith('#/competitions') && await A.locator('h1').innerText() === '找比賽');
  ok('訊息分頁有未讀紅點，鈴鐺有未讀數', (await A.locator('.mainnav a:has-text("訊息") .badge').innerText()) === '2' && (await A.locator('a.round.bell .badge').innerText()) === '2');      // 鈴鐺 2 則：一筆邀請、一則請她給隊友回饋
  const open0 = (await api('GET', '/competitions?status=open', await A.evaluate(() => localStorage.getItem('token')))).length;
  ok('找比賽預設列出還能報名的比賽，每列 3 張卡片', await A.locator('.tcard').count() === Math.min(open0, 12) && await columns(A, '.tiles3') === 3, `${open0} 場`);
  ok('找比賽的標題旁有松鼠', await pics(A, '.head.art img') === 1);
  await shot(A, '找比賽');
  await view(A, '表列式', '.ltable');
  ok('切到表列式：同樣的比賽改成一列一筆', await A.locator('.ltable tbody tr').count() === Math.min(open0, 20) && await A.locator('.tcard').count() === 0);
  await shot(A, '找比賽-表列式');
  await A.reload(); await A.waitForSelector('.ltable');
  ok('重新整理後記得上次選的表列式', await A.locator('.vt button.on').innerText() === '表列式');
  await view(A, '框框式', '.tcard');
  await A.selectOption('select[aria-label="報名狀態"]', 'closed'); await A.waitForSelector('.tcard .tag.grey');
  ok('可以改看已截止的比賽，已截止的不能開隊', await A.locator('.tcard button:has-text("我要開隊")').count() === 0 && await A.locator('.tcard').count() > 0);
  await A.selectOption('select[aria-label="報名狀態"]', 'open'); await A.waitForSelector('.tcard button:has-text("我要開隊")');
  await A.click('.tcard:has-text("FITI") button:has-text("我要開隊")'); await A.waitForSelector('.modal #tname');
  ok('卡片上的「我要開隊」開彈窗，比賽已經帶好', await A.locator('#tcomp option:checked').innerText().then(t => t.includes('FITI')));
  await shot(A, '找比賽-我要開隊', false);
  // 比賽資料沒有每隊人數時，隊長依官方公告自己填上下限再確認（待改進事項 題 5-a）
  const noSize = await A.locator('#tcomp option', { hasText: '技嘉' }).getAttribute('value');
  await A.selectOption('#tcomp', noSize); await A.waitForSelector('#tmin');
  ok('比賽沒有每隊人數的資料：表單改成自己填上下限，填好之前不能按「人數確認」', (await A.locator('#size-rule').innerText()).includes('還沒有每隊人數的資料')
    && await A.locator('#size-confirm').isDisabled() && await A.locator('#tneed').isDisabled());
  await A.fill('#tmin', '2'); await A.fill('#tmax', '4');
  ok('填了每隊 2 到 4 人：可以按「人數確認」，還缺幾人的範圍跟著變成 1 到 3', await A.locator('#size-confirm').isEnabled() && (await A.locator('.modal form').innerText()).includes('可以填 1 到 3'));
  await A.fill('#thours', '9'); await A.waitForSelector('#thours-short');
  ok('這支隊伍每週需要的時數比自己還能投入的多：送出前就用紅字提醒', (await A.locator('#thours-short').innerText()).includes('你每週還能投入 8 小時，不夠開這支隊伍'), await A.locator('#thours-short').innerText());
  await A.keyboard.press('Escape'); await A.waitForSelector('.modal', { state: 'detached' });
  ok('按 Esc 關掉彈窗', true);
  await A.click('.tcard:has-text("FITI") a:has-text("看這場比賽")'); await A.waitForSelector('aside button:has-text("＋ 我要開隊")');
  ok('比賽頁有比賽資訊、官方連結、找人的隊伍、開隊入口，還有連到「找老師」的入口', await A.locator('a:has-text("官方網站與報名")').count() === 1 && await A.locator('h2:has-text("正在找人的隊伍")').count() === 1
    && await A.locator('#tname').count() === 0 && await A.locator('a:has-text("找專長相符的老師")').getAttribute('href').then(h => /#\/teachers\?competition=\d+$/.test(h)));
  await shot(A, '比賽頁');
  await A.click('aside button:has-text("＋ 我要開隊")'); await A.waitForSelector('.modal #tname');
  ok('比賽頁的「＋ 我要開隊」開同一個彈窗，比賽已經帶好', await A.locator('#tcomp option:checked').innerText().then(t => t.includes('FITI')));
  await A.keyboard.press('Escape'); await A.waitForSelector('.modal', { state: 'detached' });

  // 示範資料預放一支已經結束的隊伍：Demo 互評不必快轉時鐘（待改進事項 題 2）。隊長已經先送出回饋，她一送出，兩邊就同時公開
  console.log('\n=== 等互評的示範隊伍（不用快轉時鐘）');
  await A.click('a.round.bell'); await A.waitForSelector('.hub-main .nitem');
  await A.click('.hub-side button:has-text("待處理")'); await A.waitForSelector('.nitem a:has-text("給回饋")');
  ok('通知中心的「待處理」列出一支已經結束、等她給回饋的隊伍', (await A.locator('.nitem:has(a:has-text("給回饋")) h3').first().innerText()).includes('跨系三人組'));
  await A.click('.nitem a:has-text("給回饋")'); await A.waitForSelector('.choices');
  ok('互評頁列出兩位隊友，每位六個標籤加一題相符度', await A.locator('section.panel h2').count() === 2 && await A.locator('.choices label').count() === 12
    && await A.locator('.stars button').count() === 10 && (await A.locator('section.panel h2').allInnerTexts()).filter(t => t.includes('隊長')).length === 1);
  const capPanel = A.locator('section.panel:has(h2:has-text("隊長"))'), matePanel = A.locator('section.panel:not(:has(h2:has-text("隊長")))');
  await capPanel.locator('.choices label:has-text("準時可靠")').click(); await capPanel.locator('.choices label:has-text("團隊合作")').click(); await capPanel.locator('.stars button >> nth=4').click();
  await matePanel.locator('.choices label:has-text("積極主動")').click(); await matePanel.locator('.stars button >> nth=3').click();
  await A.click('button:has-text("送出回饋")'); await A.waitForURL('**/#/teams/*');
  await A.waitForSelector('text=隊伍成員');
  ok('送出後回到隊伍頁：隊伍已經結束，沒有還沒給的回饋', (await A.locator('main').innerText()).includes('比賽結束了') && await A.locator('a:has-text("給隊友回饋")').count() === 0);
  await A.goto(BASE + '/#/profile'); await A.waitForSelector('.cv-sheet .peer-tag');
  ok('隊長已經先送出回饋：她一送出就同時公開，履歷多了隊長給的三個合作標籤', (await A.locator('.cv-sheet .peer-tag').allInnerTexts()).join('、') === '熱心助人 ×1、善於溝通 ×1、準時可靠 ×1',
    (await A.locator('.cv-sheet .peer-tag').allInnerTexts()).join('、'));
  ok('履歷的參賽紀錄多了這支隊伍', (await A.locator('.cv-section:has-text("參賽紀錄")').innerText()).includes('跨系三人組'));

  console.log('\n=== 訊息中心、找隊友（找隊伍）');
  await nav(A, '訊息'); await A.waitForSelector('.im-head');
  ok('訊息中心有「全部、洽談、隊伍群組」三個類別', (await A.locator('.im-cats .fpill').allInnerTexts()).map(t => t.replace(/\s*\d+$/, '').trim()).join('、') === '全部、洽談、隊伍群組');
  ok('寬螢幕直接打開有未讀的對話，可以接受或婉拒邀請', await A.locator('.im-head button:has-text("接受")').count() === 1 && await A.locator('.im-msg .bubble').count() === 1);
  await A.waitForFunction(() => !document.querySelector('.mainnav .badge'));
  ok('打開對話後未讀歸零', true);
  ok('訊息頁不放 AI 助理的浮動按鈕', await A.locator('button.fab').count() === 0);
  await shot(A, '訊息中心-收到邀請', false);

  await nav(A, '找隊友'); await A.waitForSelector('.tiles4 .tcard');
  const wall = await api('GET', '/cases/wall', await A.evaluate(() => localStorage.getItem('token')));
  ok('找隊友列出招募中的隊伍，每列 4 張卡片', await A.locator('.tcard').count() === wall.length && wall.length >= 6 && await columns(A, '.tiles4') === 4, `${wall.length} 支`);
  ok('找隊友頂端有橫幅；標題下面沒有流程列', await pics(A, '.banner img') === 1 && await A.locator('.steps').count() === 0 && !/選比賽\s*→/.test(await A.locator('main').innerText()));
  ok('有「找隊伍、找同學」兩個子分頁', (await A.locator('.subtabs a').allInnerTexts()).join('、') === '找隊伍、找同學');
  ok('頁首標誌與 AI 助理按鈕有松鼠', await pics(A, '.top .logo img') === 1 && await pics(A, 'button.fab img') === 1);
  await shot(A, '找隊友-找隊伍');
  await A.fill('input[type=search]', '找不到的關鍵字'); await A.press('input[type=search]', 'Enter'); await A.waitForSelector('.card.soft.empty .mascot');
  ok('找不到隊伍時有松鼠和下一步', await pics(A, '.empty img') === 1 && await A.locator('.empty .btn').count() === 2);
  await A.click('.empty button:has-text("看全部隊伍")'); await A.waitForSelector('.tcard');
  const fits = wall.filter(t => t.fit && t.fit.passed).length;
  await A.click('.fpill:has-text("適合我")'); await A.waitForFunction((n) => document.querySelectorAll('.tcard').length === n, fits);
  ok('「適合我」只留適合的隊伍，卡片上有白話理由', fits >= 2 && await A.locator('.tcard .tag.green').count() >= fits, (await A.locator('.tcard .tag.green').allInnerTexts()).join('、'));
  await A.click('.fpill:has-text("全部")'); await A.waitForFunction((n) => document.querySelectorAll('.tcard').length === n, wall.length);
  await view(A, '表列式', '.ltable');
  ok('找隊伍的表列式：一列一支隊伍', await A.locator('.ltable tbody tr').count() === wall.length);
  await shot(A, '找隊友-表列式');
  await view(A, '框框式', '.tcard');
  const fitTitle = wall.find(t => t.fit && t.fit.passed).title;
  await A.click(`.tcard:has-text("${fitTitle}") h3`); await A.waitForSelector('.modal #peek-note');
  ok('還不是成員：點卡片先開彈窗，可以直接申請', await A.locator('.modal h2').innerText() === fitTitle && await A.locator('.modal button:has-text("申請加入")').count() === 1, fitTitle);
  await A.waitForSelector('.modal .avatar');
  await shot(A, '找隊友-隊伍彈窗', false);
  await A.fill('#peek-note', '我做過兩次提案簡報，週末都有空。'); await A.click('.modal button:has-text("申請加入")');
  await A.waitForSelector('.im-head button:has-text("取消申請")');
  ok('從隊伍牆到送出申請只要兩次點按，送出後進到和隊長的對話', A.url().includes('#/messages/') && (await A.locator('.im-msg.mine .bubble').innerText()).includes('提案簡報'));

  console.log('\n=== 開隊、找同學、邀請');
  await nav(A, '找隊友'); await A.waitForSelector('.tcard');
  await A.click('button:has-text("＋ 我要開隊")'); await A.waitForSelector('.modal #tcomp');
  ok('「＋ 我要開隊」先選比賽', await A.locator('.modal #tname').count() === 0);
  const fiti = await A.locator('#tcomp option', { hasText: 'FITI' }).getAttribute('value');
  await A.selectOption('#tcomp', fiti); await A.waitForSelector('.modal #tname');
  await A.waitForFunction(() => document.querySelector('.modal form').innerText.includes('你每週可投入'));
  // 人數規定以官方報名公告為準：表單帶出比賽資料與公告連結，隊長按過「人數確認」才能開隊（待改進事項 題 5）
  ok('開隊表單帶出這場比賽的每隊人數與官方公告連結，還沒按「人數確認」不能開隊', (await A.locator('#size-rule').innerText()).includes('2–5 人')
    && await A.locator('#size-rule a:has-text("看官方公告")').count() === 1 && await A.locator('.modal form button:has-text("開隊")').isDisabled());
  ok('每週需要投入幾小時預設 4 小時，旁邊寫出自己每週可投入幾小時', await A.inputValue('#thours') === '4' && (await A.locator('.modal form').innerText()).includes('你每週可投入 8 小時'));
  await A.fill('#tname', '創業一號'); await A.fill('#tneed', '3');
  await A.click('#size-confirm');
  ok('按了「人數確認」才能送出', (await A.locator('#size-confirm').innerText()).includes('人數已確認') && await A.locator('.modal form button:has-text("開隊")').isEnabled());
  const picks = A.locator('.modal form label.pick'); await picks.nth(0).click(); await picks.nth(1).click();
  await A.fill('#tintro', '想做校園二手教科書平台，缺會做簡報和介面的隊友。');
  ok('開隊表單六欄：隊名、每隊人數、還缺幾人、每週時數、想找的技能、一句話介紹', await A.locator('.modal form .field').count() === 7);      // 第 7 個是選了技能才出現的「一定要會」
  await A.locator('#tname').scrollIntoViewIfNeeded();                                                    // 表單比視窗高：截圖取上半段（隊名、每隊人數、還缺幾人、每週時數）
  await shot(A, '找隊友-我要開隊', false);
  await A.click('.modal form button:has-text("開隊")'); await A.waitForURL('**/#/teams/*');
  await A.waitForSelector('text=推薦的隊友'); await A.waitForSelector('button:has-text("邀請")');
  const teamUrl = A.url(), teamId = +teamUrl.split('/').pop();
  ok('開隊後到隊伍頁，直接看到推薦的隊友', await A.locator('button:has-text("邀請")').count() >= 3);
  // 一隊可以多邀、報名前可以調整還缺幾人（待改進事項 題 5、6-d）
  const teamText = () => A.locator('main').innerText();
  ok('隊伍頁寫出每週時數；等待回覆的邀請上限是缺額的 3 倍', (await teamText()).includes('每週 4 小時') && (await teamText()).includes('等待回覆的邀請最多 9 位'));
  await A.fill('#rc-need', '2'); await A.click('#recruit-form button:has-text("儲存調整")');
  await A.waitForFunction(() => document.querySelector('main').innerText.includes('目前 1／3 人'));
  ok('隊長把還缺幾人從 3 調成 2：人數與邀請上限跟著變', (await teamText()).includes('等待回覆的邀請最多 6 位') && await A.inputValue('#rc-need') === '2');
  await A.waitForFunction(() => !document.querySelector('.toast'));
  ok('推薦名單不顯示分數', !/\d+\.\d 分|S_weighted/.test(await A.locator('main').innerText()));
  await shot(A, '隊伍頁-隊長');

  await nav(A, '找隊友'); await A.click('.subtabs a:has-text("找同學")'); await A.waitForSelector('.pcard .rank.m1');
  ok('找同學依我的隊伍排序，前三名有金、銀、銅牌', await A.locator('.rank.m1').count() === 1 && await A.locator('.rank.m2').count() === 1 && await A.locator('.rank.m3').count() === 1
    && (await A.locator('.hintbar').innerText()).includes('創業一號'), (await A.locator('.pcard .rank').first().innerText()));
  ok('找同學每列 4 張卡片，一頁 12 位', await columns(A, '.tiles4') === 4 && await A.locator('.pcard').count() === 12 && await A.locator('.pager .pg').count() >= 4);
  ok('卡片上有合作互評的標籤，沒有分數', await A.locator('.pcard .peer').count() === 12 && !/\d+\.\d/.test(await A.locator('.tiles4').innerText()));
  await shot(A, '找隊友-找同學');
  await view(A, '表列式', '.ltable'); await count(A, '.ltable tbody tr', 20);                               // 換顯示方式會重新向伺服器要一頁，等新的一頁回來
  ok('找同學的表列式一頁 20 位', await A.locator('.ltable tbody tr').count() === 20);
  await shot(A, '找同學-表列式');
  await view(A, '框框式', '.pcard'); await count(A, '.pcard', 12);
  const gold = A.locator('.pcard:has(.rank.m1)');
  const inviteeName = await gold.locator('h3').innerText(), inviteeId = +(await gold.locator('a:has-text("看履歷")').getAttribute('href')).split('/').pop();
  await gold.locator('button:has-text("邀請")').click(); await A.waitForSelector('.modal #inv-note');
  await A.fill('#inv-note', '看到你的專長很適合，想邀請你一起打這場比賽。');
  await shot(A, '找同學-邀請', false);
  await A.click('.modal button:has-text("送出邀請")'); await A.waitForSelector(`.pcard:has-text("${inviteeName}") a:has-text("去聊聊")`);
  ok('送出邀請後，卡片改成「已邀請，去聊聊」', true, inviteeName);

  console.log('\n=== 被邀請的同學：通知中心、洽談、即時訊息、接受');
  const B = await open(account(inviteeId));
  await B.waitForSelector('a.round.bell .badge', { timeout: 8000 }).catch(() => {});                    // 紅點在登入後才載入：等它出現再檢查（沒出現就由下一行報失敗）
  await B.waitForSelector('.mainnav a:has-text("訊息") .badge', { timeout: 8000 }).catch(() => {});
  ok('被邀請的同學看到通知與訊息的紅點', await B.locator('a.round.bell .badge').count() === 1 && await B.locator('.mainnav a:has-text("訊息") .badge').count() === 1);
  await B.click('a.round.bell'); await B.waitForSelector('.hub-main .nitem');
  ok('鈴鐺進通知中心整頁，左邊是類別，最下面連到通知設定', B.url().endsWith('#/notifications') && await B.locator('.hub-side button').count() === 6
    && await B.getAttribute('.hub-side a:has-text("通知設定")', 'href') === '#/account?tab=settings');
  await B.click('.hub-side button:has-text("待處理")'); await B.waitForSelector('.nitem button:has-text("接受")');
  ok('「待處理」列出等我回覆的邀請，可以直接接受或婉拒', (await B.locator('.nitem h3').first().innerText()).includes('創業一號'));
  await shot(B, '通知中心-待處理');
  await B.click('.hub-side button:has-text("全部通知")'); await B.waitForSelector('.nitem button:has-text("標為已讀")');
  await B.click('.nitem button:has-text("標為已讀")'); await B.waitForFunction(() => !document.querySelector('a.round.bell .badge'));
  ok('通知可以單則標成已讀，鈴鐺的數字跟著變', await B.locator('.nitem.unread').count() === 0);
  await nav(B, '訊息'); await B.waitForSelector('.im-head button:has-text("接受")');
  await A.click(`.pcard:has-text("${inviteeName}") a:has-text("去聊聊")`); await A.waitForSelector('.im-foot textarea');
  const t0 = Date.now();
  await B.fill('.im-foot textarea', '好啊，可以先說一下題目方向嗎？'); await B.press('.im-foot textarea', 'Enter');
  await A.waitForSelector('.im-msg:not(.mine) .bubble:has-text("題目方向")', { timeout: 3000 });
  ok('對方送出的訊息即時出現，不用重新整理', true, `${Date.now() - t0} 毫秒（含輸入）`);
  await A.fill('.im-foot textarea', '做校園二手教科書平台，想請你負責簡報和訪談。'); await A.click('.im-foot button:has-text("傳送")');
  await B.waitForSelector('.im-msg:not(.mine) .bubble:has-text("二手教科書")', { timeout: 3000 });
  await shot(B, '訊息中心-洽談', false);
  await B.click('.im-head button:has-text("接受")'); await B.waitForSelector('.im-sys:has-text("已經是隊友了")');
  await B.waitForSelector('.im-item:has-text("創業一號") .s:has-text("人")');
  ok('接受後成為隊友，隊伍群組出現在列表', true);
  await A.waitForSelector('.im-sys:has-text("已經是隊友了")', { timeout: 3000 });
  ok('隊長那邊即時看到對方已接受', await A.locator('.im-head button:has-text("取消邀請")').count() === 0);
  await B.click('.im-cats .fpill:has-text("隊伍群組")');
  ok('類別切到「隊伍群組」只剩群組', await B.locator('.im-item').count() === 1 && (await B.locator('.im-item .t').innerText()) === '創業一號');
  await B.click('.im-cats .fpill:has-text("全部")');

  console.log('\n=== 隊伍群組、報名追蹤');
  await A.goto(teamUrl); await A.click('button:has-text("進入隊伍群組")'); await A.waitForSelector('.track');
  await A.fill('.im-foot textarea', '歡迎加入！我今天晚上去官網報名。'); await A.press('.im-foot textarea', 'Enter');
  await B.click('.im-item:has-text("創業一號") >> nth=0'); await B.waitForSelector('.track');
  await B.waitForSelector('.im-msg:not(.mine) .bubble:has-text("歡迎加入")', { timeout: 3000 });
  ok('新成員只看到加入之後的訊息', await B.locator('.im-sys:has-text("隊伍群組開好了")').count() === 0 && await B.locator(`.im-sys:has-text("加入了隊伍")`).count() === 1);
  await shot(A, '隊伍群組-報名追蹤', false);
  // 報名追蹤的三列改成狀態標籤；指導老師那一列隊長可以自己勾（待改進事項 題 4）
  const tagOf = (page, row) => page.locator(`#row-${row} .tag.state`).innerText();
  ok('報名追蹤三列都有狀態標籤：人數完成、指導老師待辦、官方報名待辦', await tagOf(A, 'size') === '完成' && await tagOf(A, 'advisor') === '待辦' && await tagOf(A, 'registered') === '待辦');
  await A.check('#advisor-found'); await A.waitForSelector('#row-advisor .tag.state:has-text("完成")');
  await B.waitForSelector('#row-advisor .tag.state:has-text("完成")', { timeout: 3000 });
  ok('隊長勾「已找到指導老師」：這一列變成完成，隊友的畫面即時更新，隊友沒有這一格', (await A.locator('#row-advisor').innerText()).includes('已找到指導老師')
    && await A.locator('#row-advisor.ok').count() === 1 && await B.locator('#advisor-found').count() === 0 && await A.locator('.im-sys:has-text("已找到指導老師")').count() === 1);
  ok('報名追蹤寫出每隊人數是隊長對照官方公告確認過的，隊長可以更正', (await A.locator('.track').innerText()).includes('對照官方公告確認') && (await A.locator('#size-confirm-btn').innerText()) === '更正每隊人數');
  await A.click('#size-confirm-btn'); await A.waitForSelector('#size-form');
  ok('按「更正每隊人數」出現上下限兩格，帶著目前的 2 和 5', await A.inputValue('#sz-min') === '2' && await A.inputValue('#sz-max') === '5');
  await A.click('#size-form button:has-text("先不要")'); await A.waitForSelector('#size-form', { state: 'detached' });
  ok('隊友看得到報名追蹤，但沒有標記按鈕，也不能改人數規定', await B.locator('.track button:has-text("標記已報名")').count() === 0 && await B.locator('#size-confirm-btn').count() === 0
    && (await B.locator('.track').innerText()).includes('對照官方公告確認'));
  await A.click('.track button:has-text("標記已報名")'); await A.click('.track button:has-text("標記已報名")');
  await A.waitForSelector('.track .big:has-text("已報名")');
  await B.waitForSelector('.track .big:has-text("已報名")', { timeout: 3000 });
  ok('隊長標記已報名，隊友的畫面即時更新、名單鎖定', await A.locator('.im-sys:has-text("名單鎖定")').count() === 1);
  ok('已報名後三列都是完成，指導老師那一列鎖定不能再改', await tagOf(A, 'size') === '完成' && await tagOf(A, 'advisor') === '完成' && await tagOf(A, 'registered') === '完成'
    && await A.locator('#advisor-found').count() === 0);
  ok('已報名後，報名追蹤出現歡呼的松鼠', await pics(A, '.track .sticker') === 1 && await pics(B, '.track .sticker') === 1);
  await shot(A, '隊伍群組-已報名', false);
  await B.click('a:has-text("成員與邀請")'); await B.waitForSelector('text=隊伍成員');
  ok('名單鎖定後隊友沒有退出按鈕', await B.locator('button:has-text("退出隊伍")').count() === 0);
  await nav(B, '找隊友'); await B.waitForSelector('.tcard');
  await B.click('.fpill:has-text("我的隊伍")'); await B.waitForSelector('.tcard:has-text("創業一號")');
  await B.click('.tcard:has-text("創業一號") h3'); await B.waitForURL('**/#/teams/' + teamId);
  ok('成員點自己隊伍的卡片直接進隊伍頁，不開彈窗', await B.locator('.modal').count() === 0);

  console.log('\n=== 個人管理中心、找老師');
  await A.click('a.round.me'); await A.waitForSelector('.hub-main .nitem');
  ok('頭像進個人管理中心整頁：我的找隊友列出我的隊伍、申請與邀請', A.url().endsWith('#/account') && await A.locator('.nitem:has-text("創業一號") .tag:has-text("我是隊長")').count() === 1
    && await A.locator('.nitem:has-text("Imagine 提案組")').count() === 1 && await A.locator(`.nitem:has-text("${fitTitle}")`).count() === 1);
  await shot(A, '個人管理中心');
  await A.click('.hub-side button:has-text("帳號設定")'); await A.waitForSelector('.kvlist');
  ok('帳號設定有基本資料、通知的兩個開關、AI 助理的同意開關、登出', await A.locator('.switch[role=switch]').count() === 3 && await A.locator('.hub-main button:has-text("登出這台裝置")').count() === 1);
  const tokA0 = await A.evaluate(() => localStorage.getItem('token'));
  await A.waitForFunction(() => document.querySelector('.hub-main').innerText.includes('這台伺服器'), null, { timeout: 8000 }).catch(() => {});   // 通知會送到哪裡要等 /meta 回來（沒等到就由下一行報失敗）
  const settings = await A.locator('.hub-main').innerText();
  ok('通知：「隊伍動態」「新訊息」兩個開關預設開啟，並寫明哪些通知固定開著、通知會送到哪裡', await A.getAttribute('#sw-notify-team', 'aria-checked') === 'true'
    && await A.getAttribute('#sw-notify-message', 'aria-checked') === 'true' && settings.includes('固定會通知、不能關的：收到申請或邀請') && settings.includes('報名截止提醒')
    && settings.includes('通知會出現在站內的通知中心。這台伺服器還沒有設定寄信與手機推播，目前只有站內通知。'));
  await shot(A, '個人管理中心-帳號設定');
  await A.click('#sw-notify-team'); await A.waitForFunction(() => document.querySelector('#sw-notify-team').getAttribute('aria-checked') === 'false');
  await A.waitForSelector('.toast.success');
  ok('關掉「隊伍動態」：開關變灰、有提示，伺服器也記住了', (await A.locator('.toast').innerText()).includes('有人加入、退出隊伍時不再通知')
    && (await api('GET', '/me', tokA0)).profile.notifyTeam === false && (await api('GET', '/me', tokA0)).profile.notifyMessage === true);
  await A.waitForFunction(() => !document.querySelector('.toast'));
  await A.click('#sw-notify-message'); await A.waitForFunction(() => document.querySelector('#sw-notify-message').getAttribute('aria-checked') === 'false');
  await A.reload(); await A.waitForSelector('#sw-notify-team');
  ok('重新整理後兩個開關都還是關的', await A.getAttribute('#sw-notify-team', 'aria-checked') === 'false' && await A.getAttribute('#sw-notify-message', 'aria-checked') === 'false');
  await A.click('#sw-notify-team'); await A.waitForFunction(() => document.querySelector('#sw-notify-team').getAttribute('aria-checked') === 'true');
  await A.waitForFunction(() => !document.querySelector('.toast'));
  await A.click('#sw-notify-message'); await A.waitForFunction(() => document.querySelector('#sw-notify-message').getAttribute('aria-checked') === 'true');
  ok('再打開就回到預設', (await api('GET', '/me', tokA0)).profile.notifyTeam === true && (await api('GET', '/me', tokA0)).profile.notifyMessage === true);
  await A.waitForFunction(() => !document.querySelector('.toast'));

  await nav(A, '找老師'); await A.waitForSelector('.ltable tbody tr.sec');
  const teachersAll = (await api('GET', '/teachers', await A.evaluate(() => localStorage.getItem('token')))).length;
  ok('找老師預設是表列式，依我的隊伍的比賽排序', await A.locator('.vt button.on').innerText() === '表列式' && (await A.locator('.filterbar select').first().locator('option:checked').innerText()).includes('我的隊伍的比賽'));
  ok('列出全部老師：說明寫出總人數，分成專長相符與其他老師', (await A.locator('.hintbar').innerText()).includes(`共 ${teachersAll} 位老師`) && (await A.locator('.ltable tr.sec').first().innerText()).startsWith('專長相符'), `${teachersAll} 位`);
  ok('表列式一頁 20 位，沒有名次與分數', await A.locator('.ltable tbody tr:not(.sec)').count() === 20 && !/\d+\.\d|第 \d+ 名/.test(await A.locator('.ltable').innerText()));
  ok('每位老師只有系所網頁的連結，沒有 Email 與電話', await A.locator('.ltable a[target=_blank]').count() === 20 && !/@|分機|\(0\d\)/.test(await A.locator('.ltable').innerText()));
  await shot(A, '找老師-表列式');
  const lastPage = await A.locator('.pager .pg').nth(-2).innerText();
  await A.click(`.pager .pg:has-text("${lastPage}")`); await A.waitForFunction((p) => document.querySelector('.pager .pg.on')?.innerText === p, lastPage);
  await A.waitForSelector('.ltable tr.sec:has-text("其他老師")');
  ok('最後一頁是「其他老師」：專長不相符的老師也排進去', (await A.locator('.listbar').innerText()).includes(`–${teachersAll} 位`), `第 ${lastPage} 頁`);
  await A.click('.pager .pg:has-text("1") >> nth=0'); await A.waitForSelector('.ltable tr.sec:has-text("專長相符")');
  await view(A, '框框式', '.tiles3 .tcard'); await count(A, '.tiles3 .tcard', 12);
  ok('找老師的框框式一頁 12 位', await A.locator('.tcard').count() === 12 && await columns(A, '.tiles3') === 3);
  await shot(A, '找老師-框框式');
  await A.selectOption('.filterbar select >> nth=0', 'dept'); await A.waitForFunction(() => document.querySelector('.hintbar')?.innerText.includes('同系'));
  ok('排序依據可以改成「我的系所優先」', (await A.locator('.tcard .tag.yellow').first().innerText()) === '企業管理學系');
  await A.fill('input[type=search]', '行銷'); await A.waitForFunction((n) => { const t = document.querySelector('.listbar h2')?.innerText || ''; return /全部老師（\d+ 位）/.test(t) && !t.includes(`（${n} 位）`); }, teachersAll);
  ok('可以搜尋姓名、系所、專長', await A.locator('.tcard').count() > 0, await A.locator('.listbar h2').innerText());
  await view(A, '表列式', '.ltable');

  console.log('\n=== 個人頁：履歷總覽、編輯履歷、成長方向');
  await nav(A, '個人頁'); await A.waitForSelector('.cv-sheet');
  ok('個人頁三個分頁：履歷總覽、編輯履歷、成長方向', (await A.locator('.subtabs a').allInnerTexts()).join('、') === '履歷總覽、編輯履歷、成長方向');
  ok('履歷總覽有技能、合作偏好、合作互評、參賽紀錄；沒有成績與分數', (await A.locator('.cv-section h2').allInnerTexts()).join('、').includes('專業技能、合作偏好、合作互評、參賽紀錄')
    && !/\d+ 分（|\d+\.\d/.test(await A.locator('.cv-sheet').innerText()));                 // 佐證的分數長得像「92 分（進階）」；證照名稱裡的「750 分以上」不算
  await shot(A, '個人頁-履歷總覽');
  const section = async (page, label, wait) => { await page.click(`.edit-hub .hub-side button:has-text("${label}")`); await page.waitForSelector(wait); };
  await A.click('.subtabs a:has-text("編輯履歷")'); await A.waitForSelector('#sw-open');
  ok('編輯履歷左邊分七段，先開「基本資料」', (await A.locator('.edit-hub .hub-side button > span:first-child').allInnerTexts()).join('、') === '基本資料、專業技能、證照與作品集、得獎紀錄、合作偏好、修課成績、合作互評'
    && await A.getAttribute('.edit-hub .hub-side button.on', 'aria-pressed') === 'true' && (await A.locator('.edit-hub .hub-side button.on > span:first-child').innerText()) === '基本資料');
  ok('編輯履歷有「開放找隊友與 AI 媒合」「公開證照、作品與得獎的名稱」兩個開關，都預設開啟', await A.getAttribute('#sw-open', 'aria-checked') === 'true'
    && await A.getAttribute('#sw-records', 'aria-checked') === 'true' && (await A.locator('.switchrow:has(#sw-records)').innerText()).includes('預設公開'));
  await A.click('.avapick button >> nth=2'); await A.fill('#pf-intro', '想把課堂上學的企劃和財務分析用在真的題目上，正在找會做介面和簡報的隊友。');
  await A.click('section:has(#pf-intro) button:has-text("儲存")'); await A.waitForSelector('.toast.success');
  ok('選了松鼠頭像之後，右上角的頭像也換成那一張', await pics(A, '.top .round.me img') === 1);
  await section(A, '專業技能', '#pf-skill');
  ok('一次只顯示選到的那一段', (await A.locator('.edit-main section.panel h2').allInnerTexts()).map(t => t.trim()).join('、') === '專業技能' && A.url().endsWith('tab=edit&sec=skills'));
  await section(A, '合作偏好', '.time-grid');
  await A.selectOption('#pf-prefTeam', 'TEAM'); await A.selectOption('#pf-prefComm', 'BOTH'); await A.selectOption('#pf-prefPlan', 'PLAN');
  ok('每週時數旁邊寫出隊伍已經佔用幾小時，而且不能調到比它低', (await A.locator('#pf-hours-note').innerText()).includes('已經佔用每週 4 小時') && await A.getAttribute('#pf-hours', 'min') === '4',
    await A.locator('#pf-hours-note').innerText());
  await A.fill('#pf-roles', '企劃、簡報主講'); await A.fill('#pf-hours', '10');
  await A.click('button:has-text("平日晚上")'); await A.click('.time-slot >> nth=20');                    // 再加週六上午
  ok('時段表：按「平日晚上」勾 5 格，再點一格共 6 格', await A.locator('.time-slot.on').count() === 6);
  await A.waitForFunction(() => !document.querySelector('.toast'));
  await A.click('button:has-text("儲存合作偏好")'); await A.waitForSelector('.toast.success');
  await shot(A, '個人頁-編輯履歷');
  await section(A, '基本資料', '#sw-open');
  ok('換段再回來，儲存過的自我介紹還在', (await A.inputValue('#pf-intro')).includes('財務分析'));
  await A.click('#sw-open'); await A.waitForFunction(() => document.querySelector('#sw-open').getAttribute('aria-checked') === 'false');
  const openList = (tok) => api('GET', '/people?size=50', tok);
  const tokB = await B.evaluate(() => localStorage.getItem('token'));
  ok('關掉開放之後，別人的「找同學」找不到我', !(await openList(tokB)).items.some(x => x.name === '江筱涵'));
  await A.waitForFunction(() => !document.querySelector('.toast'));
  await A.click('#sw-open'); await A.waitForFunction(() => document.querySelector('#sw-open').getAttribute('aria-checked') === 'true');
  ok('再打開就回到名單', (await openList(tokB)).items.some(x => x.name === '江筱涵'));
  await A.click('.subtabs a:has-text("履歷總覽")'); await A.waitForSelector('.cv-intro');
  ok('儲存的自我介紹、頭像、合作偏好、時段出現在履歷上', (await A.locator('.cv-intro').innerText()).includes('財務分析') && await pics(A, '.cv-header .ava img') === 1
    && (await A.locator('.cv-sheet').innerText()).includes('喜歡團隊合作') && (await A.locator('.cv-sheet').innerText()).includes('平日晚上；週六上午'));
  await B.goto(BASE + '/#/users/1'); await B.waitForSelector('.cv-sheet');
  const records = B.locator('.cv-section:has(h2:has-text("證照"))');
  ok('別人看我的履歷：看得到合作偏好；證照、作品與得獎預設公開，只有名稱與日期，沒有連結、成績與分數', (await B.locator('.cv-sheet').innerText()).includes('企劃、簡報主講')
    && await records.count() === 1 && await records.locator('.cv-entry').count() >= 1 && await records.locator('a').count() === 0 && await records.locator('.hintbar').count() === 0
    && !/https?:|\d+ 分（|\d+\.\d/.test(await records.innerText()), `${await records.locator('.cv-entry').count()} 筆`);
  await shot(B, '看履歷');
  ok('本人在自己的履歷上看得到「這一區登入的同學都看得到」的說明', (await A.locator('.cv-section:has(h2:has-text("證照")) .hintbar').innerText()).includes('這一區登入的同學都看得到'));
  await A.click('.subtabs a:has-text("編輯履歷")'); await section(A, '基本資料', '#sw-records');
  await A.waitForFunction(() => !document.querySelector('.toast'));
  await A.click('#sw-records'); await A.waitForFunction(() => document.querySelector('#sw-records').getAttribute('aria-checked') === 'false');
  await B.reload(); await B.waitForSelector('.cv-sheet');
  ok('本人關掉公開之後，別人的履歷上沒有這一區', !(await B.locator('.cv-section h2').allInnerTexts()).some(t => t.includes('證照')));
  await A.click('.subtabs a:has-text("履歷總覽")'); await A.waitForSelector('.cv-intro');
  ok('本人仍然看得到這一區，說明改成「目前只有你看得到」', (await A.locator('.cv-section:has(h2:has-text("證照")) .hintbar').innerText()).includes('這一區目前只有你看得到'));
  await A.click('.subtabs a:has-text("編輯履歷")'); await section(A, '基本資料', '#sw-records');
  await A.waitForFunction(() => !document.querySelector('.toast'));
  await A.click('#sw-records'); await A.waitForFunction(() => document.querySelector('#sw-records').getAttribute('aria-checked') === 'true');     // 改回預設
  await A.click('.subtabs a:has-text("成長方向")'); await A.waitForSelector('.gap-item');
  ok('成長方向寫出推薦比賽的排序依據', (await A.locator('#gap-order').innerText()).startsWith('排序依據：') && (await A.locator('#gap-order').innerText()).includes('報名截止日近的在前'));
  ok('成長方向列出想參加的比賽還缺哪些技能，不顯示分數', await A.locator('.gap-item').count() >= 2 && !/\d+\.\d/.test(await A.locator('main').innerText()));
  ok('兩格都填之前不能產生 Prompt', await A.locator('button:has-text("產生 Prompt")').isDisabled());
  await A.fill('#gp-goal', '畢業後做產品企劃'); await A.fill('#gp-q', '下學期該補什麼能力、適合參加哪種比賽？');
  await A.click('button:has-text("產生 Prompt")'); await A.waitForSelector('#gp-text');
  ok('成長方向可以產生 AI 成長建議 Prompt', (await A.inputValue('#gp-text')).length > 100);
  await shot(A, '個人頁-成長方向');

  console.log('\n=== AI 助理浮動視窗、管理頁');
  await nav(A, '找比賽'); await A.waitForSelector('.tcard');
  await A.click('button.fab'); await A.waitForSelector('.ai-pop .suggest');
  ok('右下角的 AI 助理開成浮動視窗，停在同一頁', A.url().endsWith('#/competitions') && await A.locator('.ai-pop').isVisible() && await A.locator('button.fab').count() === 0 && await pics(A, '.ai-pop img') >= 1);
  await shot(A, 'AI助理-浮動視窗', false);
  ok('視窗有「對話」「紀錄」兩個分頁，先開對話', (await A.locator('.ai-pop-tabs button').allInnerTexts()).join('、') === '對話、紀錄' && await A.getAttribute('.ai-pop-tabs button.on', 'aria-selected') === 'true');
  await A.click('.ai-pop-tabs button:has-text("紀錄")'); await A.waitForSelector('.ai-hist');
  ok('還沒問過問題時，紀錄是空的', await A.locator('.hist-row').count() === 0 && (await A.locator('.ai-hist').innerText()).includes('還沒有對話紀錄'));
  await A.click('.ai-pop-tabs button:has-text("對話")'); await A.waitForSelector('.ai-pop .suggest');
  await A.click('.ai-pop .suggest button:has-text("誰可以指導")'); await A.waitForSelector('.ai-pop .answer', { timeout: 30000 });
  await A.waitForFunction(() => !document.querySelector('.ai-pop .spin'), null, { timeout: 30000 });
  await A.click('.ai-pop-tabs button:has-text("紀錄")'); await A.waitForSelector('.hist-row');
  ok('問過之後，紀錄列出這一則對話', await A.locator('.hist-row').count() === 1 && (await A.locator('.hist-open b').innerText()).includes('誰可以指導') && await A.locator('.ai-pop .answer').isHidden());
  await shot(A, 'AI助理-紀錄', false);
  await A.click('.ai-pop-head button:has-text("新對話")'); await A.waitForSelector('.ai-pop .suggest');
  ok('按「新對話」回到對話分頁，是空的新對話', await A.getAttribute('.ai-pop-tabs button.on', 'aria-selected') === 'true' && (await A.locator('.ai-pop-tabs button.on').innerText()) === '對話' && await A.locator('.ai-pop .answer').count() === 0);
  await A.click('.ai-pop-tabs button:has-text("紀錄")'); await A.click('.hist-open');
  await A.waitForSelector('.ai-pop .answer');
  ok('點紀錄裡的一則，回到對話分頁接著看', (await A.locator('.ai-pop-tabs button.on').innerText()) === '對話' && await A.locator('.ai-pop .bubble').first().isVisible());
  const said = await A.locator('.ai-pop .card:has(.answer)').last().innerText();
  ok('老師卡片依優先順序排列，不顯示分數', said.includes('越前面越優先') && said.includes('要先確認') && !JARGON.test(said) && !DECIMAL.test(said) && await A.locator('.ai-pop .fit').count() === 0);
  await A.click('.ai-pop-head button:has-text("新對話")'); await A.waitForSelector('.ai-pop .suggest');

  // 一句話做完整件事：整理技能 → 找比賽 → 找隊友 → 找老師 → 擬開隊草稿。回覆、步驟、卡片都用白話，沒有分數
  await A.click('.ai-pop .suggest button:has-text("我想參加比賽")'); await A.waitForSelector('.ai-pop .answer', { timeout: 30000 });
  await A.waitForFunction(() => !document.querySelector('.ai-pop .spin'), null, { timeout: 30000 });
  const reply = A.locator('.ai-pop .card:has(.answer)').last();
  const answer = await reply.locator('.answer').innerText();
  ok('回覆分成五段', ['【我的技能】', '【推薦的比賽】', '【互補的隊友】', '【指導老師】', '【要你確認的動作】'].every(h => answer.includes(h)), answer.split('\n')[1].slice(0, 40));
  ok('AI 助理的比賽卡片寫出排序依據', await reply.locator('.order-note').count() === 1 && (await reply.locator('.order-note').innerText()).startsWith('排序依據：'));
  ok('五張卡片：技能、比賽、隊友、老師、開隊草稿', await reply.locator('.acard').count() === 5 && (await reply.locator('.acard h4 .pill').allInnerTexts()).slice(0, 4).join('、') === '整理技能、找比賽、找隊友、找老師');
  const whole = await reply.innerText();
  ok('回覆與卡片沒有分數（小數）與系統內部用語', !JARGON.test(whole) && !DECIMAL.test(whole) && !/tokens|\bms\b|白名單|執行軌跡|輸出檢核/.test(whole) && await reply.locator('.fit').count() === 0,
    (whole.match(JARGON) || whole.match(DECIMAL) || whole.match(/tokens|\bms\b|白名單|執行軌跡|輸出檢核/) || [''])[0]);
  ok('比賽卡片講已具備與還缺的技能，隊友卡片講補上哪些技能', whole.includes('已具備') && whole.includes('越前面越適合你') && whole.includes('越前面越推薦') && whole.includes('每週還能投入'));
  ok('做完之後步驟收起來，只留一行', await reply.locator('.trace .st').count() === 0 && (await reply.locator('.trace').innerText()).includes('我做了 5 個步驟')
    && await reply.locator('.steps-toggle').getAttribute('aria-expanded') === 'false');
  await reply.locator('.steps-toggle').click();
  const steps = await reply.locator('.trace .st').allInnerTexts();
  ok('按「看步驟」列出每一步做了什麼，沒有程式名稱與毫秒', steps.length === 5 && await reply.locator('.trace code').count() === 0 && !/_|\bms\b|\{/.test(steps.join(' '))
    && steps[0].includes('整理技能') && steps[4].includes('擬開隊草稿'), steps[1].replace(/\s+/g, ' ').slice(0, 50));
  await shot(A, 'AI助理-一句話規劃', false);
  await reply.locator('.steps-toggle').click();
  ok('再按一次收起來', await reply.locator('.trace .st').count() === 0);
  ok('開隊只是草稿，要按確認才會做', (await reply.locator('.acard.confirm').innerText()).includes('等你確認') && await reply.locator('.acard.confirm button:has-text("確認，開隊")').count() === 1);
  await A.click('.ai-pop-head button:has-text("新對話")'); await A.waitForSelector('.ai-pop .suggest');
  await nav(A, '找隊友'); await A.waitForSelector('.tcard');
  ok('換頁之後浮動視窗還開著', await A.locator('.ai-pop').isVisible());
  await A.click('.ai-pop .close'); await A.waitForSelector('button.fab');
  ok('關掉後回到右下角的按鈕', !(await A.locator('.ai-pop').isVisible()));
  const M = await open('admin@example.edu'); await M.waitForSelector('.mainnav a:has-text("管理")');
  ok('管理員的第五格是「管理」，沒有 AI 助理按鈕', (await M.locator('.mainnav a').allInnerTexts()).pop().trim() === '管理' && await M.locator('button.fab').count() === 0);
  await M.goto(BASE + '/#/admin'); await M.waitForSelector('.card');
  await M.waitForFunction(() => document.querySelectorAll('canvas[style*="display"]').length >= 2);      // 兩張圖表畫好
  await M.waitForSelector('text=最近的對話');                                                            // 最後一批資料回來
  ok('管理頁有 Email 通知的狀態：沒有設定寄信主機時寫明只有站內通知', (await M.locator('#mail-status').innerText()).includes('未設定寄信主機：只有站內通知'));
  await shot(M, '管理頁', false);
  await M.goto(BASE + '/#/messages'); await M.waitForSelector('text=還沒有對話');
  ok('管理員的訊息頁是空的，空白處有松鼠', await pics(M, '.im-main .sticker') === 1);
  await M.goto(BASE + '/#/teams?tab=people'); await M.waitForSelector('.tcard');
  ok('管理員沒有「找同學」，留在找隊伍', await M.locator('.pcard').count() === 0);

  console.log('\n=== 想參加的比賽、投稿比賽、管理員的比賽表單與審核、AI 總開關');
  await nav(A, '找比賽'); await A.waitForSelector('.vt');
  await view(A, '框框式', '.tcard');
  const wantName = (await A.locator('.tcard h3').first().innerText()).trim();
  ok('每張比賽卡片都有「想參加」按鈕，一開始都沒選', await A.locator('.tcard .wantbtn').count() === await A.locator('.tcard').count() && await A.locator('.wantbtn.on').count() === 0);
  await A.locator('.tcard .wantbtn').first().click(); await A.waitForSelector('.tcard .wantbtn.on');
  ok('按一下就加入，按鈕變成已選，人留在找比賽', (await A.locator('.tcard .wantbtn').first().innerText()).includes('★') && await A.locator('.tcard .wantbtn').first().getAttribute('aria-pressed') === 'true'
    && A.url().endsWith('#/competitions') && (await A.locator('.toast').innerText()).includes('個人頁的成長方向會先列這幾場'));
  await shot(A, '找比賽-想參加', false);
  await view(A, '表列式', '.ltable');
  ok('表列式也有「想參加」，狀態一致', await A.locator('.ltable .wantbtn').count() === await A.locator('.ltable tbody tr').count() && await A.locator('.ltable .wantbtn.on').count() === 1);
  await view(A, '框框式', '.tcard');
  await nav(A, '個人頁'); await A.click('.subtabs a:has-text("成長方向")'); await A.waitForSelector('.gap-item.mine');
  ok('成長方向先列自己選的比賽，寫明照報名截止日排', await A.locator('.gap-item.mine').count() === 1 && (await A.locator('.gap-item.mine h3').innerText()).trim() === wantName
    && (await A.locator('#want-order').innerText()).includes('照報名截止日排') && await A.locator('.gap-item.rec').count() === 0);
  await A.click('#rec-toggle'); await A.waitForSelector('.gap-item.rec');
  ok('系統推薦的比賽收在按鈕後面，展開後不重複列已經選的', await A.getAttribute('#rec-toggle', 'aria-expanded') === 'true'
    && !(await A.locator('.gap-item.rec h3').allInnerTexts()).map(t => t.trim()).includes(wantName) && (await A.locator('#gap-order').innerText()).startsWith('排序依據：'));
  await A.locator('.gap-item.rec button.want').first().click(); await count(A, '.gap-item.mine', 2);
  ok('在推薦清單按「想參加」，馬上移到自己選的那一區', await A.locator('.gap-item.mine').count() === 2 && !/\d+\.\d/.test(await A.locator('main').innerText()));
  await shot(A, '個人頁-成長方向-想參加的比賽');
  await A.locator('.gap-item.mine button.unwant').first().click(); await count(A, '.gap-item.mine', 1);
  await A.waitForFunction(() => !document.querySelector('.gap-item.mine button.unwant').disabled);
  await A.locator('.gap-item.mine button.unwant').first().click(); await A.waitForSelector('#want-empty');
  ok('兩場都移除後，回到直接列系統推薦', await A.locator('.gap-item.mine').count() === 0 && await A.locator('.gap-item.rec').count() >= 2 && await A.locator('#rec-toggle').count() === 0);
  ok('沒有接上 AI 的環境：成長建議的方式一寫明只能自己複製去貼，沒有「請 AI 回答」按鈕', (await A.locator('#ga-off').innerText()).includes('這個環境沒有接上 AI')
    && await A.locator('#ga-ask').count() === 0 && await A.locator('#gp-gen').count() === 1);

  // 投稿比賽：送出後等待審核，管理員核准才上架
  const soon = new Date(Date.parse((await api('GET', '/meta')).now) + 60 * 864e5).toISOString().slice(0, 10);
  await nav(A, '找比賽'); await A.waitForSelector('.tcard');
  await A.click('#submit-open'); await A.waitForSelector('#sc-none');
  ok('「找不到比賽？投稿一場」開出表單，寫明核准之後才上架、不要填聯絡人', (await A.locator('.modal').innerText()).includes('核准之後') && (await A.locator('.modal').innerText()).includes('不要填聯絡人'));
  await A.fill('#sc-name', '全國智慧校園創意競賽'); await A.fill('#sc-url', 'https://contest.example.org/smart-campus'); await A.fill('#sc-org', '智慧校園推動協會');
  await A.fill('#sc-deadline', soon); await A.fill('#sc-min', '2'); await A.fill('#sc-max', '5'); await A.selectOption('#sc-adv', 'yes');
  await A.click('#sc-send'); await A.waitForSelector('.sub-row');
  ok('送出後列在「我投稿的比賽」，狀態是等待審核，表單清空', (await A.locator('.sub-row').innerText()).includes('全國智慧校園創意競賽') && (await A.locator('.sub-row .tag.state').innerText()) === '等待審核'
    && (await A.locator('#sc-quota').innerText()).includes('1／3') && await A.inputValue('#sc-name') === '');
  await shot(A, '找比賽-投稿比賽', false);
  await A.click('.modal .close'); await A.waitForSelector('.modal', { state: 'detached' });
  await A.fill('.filterbar input[type=search]', '智慧校園'); await A.waitForSelector('text=沒有符合條件的比賽');
  ok('核准之前，找比賽搜尋不到這場', await A.locator('.tcard').count() === 0);
  await A.fill('.filterbar input[type=search]', ''); await A.waitForSelector('.tcard');

  await M.goto(BASE + '/#/admin'); await M.waitForSelector('#comp-pending'); await M.waitForSelector('#ai-switch');
  const pend = M.locator('#comp-admin tr.sub-pending');
  ok('管理頁提示有 1 筆學生投稿等待審核，排在清單最上面，看得到投稿人', (await M.locator('#comp-pending').innerText()).includes('有 1 筆學生投稿等待審核')
    && await pend.count() === 1 && (await M.locator('#comp-admin tr').nth(1).innerText()).includes('全國智慧校園創意競賽') && (await pend.innerText()).includes('學生投稿') && (await pend.innerText()).includes('等待審核'));
  await pend.locator('.comp-edit').click(); await M.waitForSelector('#cf-form');
  ok('編輯表單帶入學生填的內容，預設不上架', await M.inputValue('#cf-name') === '全國智慧校園創意競賽' && await M.inputValue('#cf-url') === 'https://contest.example.org/smart-campus'
    && await M.inputValue('#cf-max') === '5' && await M.inputValue('#cf-adv') === 'yes' && await M.getAttribute('#cf-approved', 'aria-checked') === 'false' && (await M.locator('#cf-pending').innerText()).includes('學生投稿'));
  await M.click('#cf-save'); await M.waitForSelector('.toast.error');
  ok('還沒補核心技能不能儲存', (await M.locator('.toast').innerText()).includes('至少要有一項核心技能') && await M.locator('#cf-form').count() === 1);
  await M.fill('#cf-short', '智慧校園賽'); await M.click('#cf-skill-add');
  await M.locator('#cf-form .skills tr').first().locator('select').first().selectOption({ label: '簡報設計' });
  await M.click('#cf-approved');
  await shot(M, '管理頁-比賽表單', false);
  await M.click('#cf-save'); await M.waitForSelector('#cf-form', { state: 'detached' }); await M.waitForSelector('#comp-pending', { state: 'detached' });
  const rowDone = M.locator('#comp-admin tr:has-text("智慧校園賽")');
  ok('補上技能、打開上架後儲存：不再列為等待審核，來源仍標示學生投稿', await M.locator('#comp-admin tr.sub-pending').count() === 0 && (await rowDone.innerText()).includes('學生投稿') && (await rowDone.innerText()).includes('1 項')
    && (await rowDone.locator('button:has-text("停用")').count()) === 1);
  await A.reload(); await A.waitForSelector('.tcard');
  await A.fill('.filterbar input[type=search]', '智慧校園'); await count(A, '.tcard', 1);
  ok('核准後學生在找比賽看得到，可以用它開隊', (await A.locator('.tcard h3').innerText()).includes('智慧校園賽') && await A.locator('.tcard button:has-text("我要開隊")').count() === 1);
  const noteA = (await api('GET', '/me/notifications', await A.evaluate(() => localStorage.getItem('token')))).items.filter(n => n.type === 'COMP_REVIEW');
  ok('投稿的同學收到上架通知', noteA.length === 1 && noteA[0].title === '你投稿的比賽上架了');
  await A.click('#submit-open'); await A.waitForSelector('.sub-row');
  ok('「我投稿的比賽」變成已上架，可以直接去看', (await A.locator('.sub-row .tag.state').innerText()) === '已上架' && await A.locator('.sub-row a:has-text("看這場比賽")').count() === 1);
  // 再投一場，讓管理員退回
  await A.fill('#sc-name', '某某盃創意提案賽'); await A.fill('#sc-url', 'https://unknown.example.org/contest'); await A.click('#sc-send'); await count(A, '.sub-row', 2);
  await A.click('.modal .close'); await A.fill('.filterbar input[type=search]', '');
  await M.reload(); await M.waitForSelector('#comp-pending');
  await M.locator('#comp-admin tr.sub-pending .comp-reject').click(); await M.waitForSelector('#comp-admin form input');
  await M.fill('#comp-admin form input', '官方網址打不開，請確認後再投'); await M.click('#comp-admin form button:has-text("確定退回")');
  await M.waitForSelector('#comp-pending', { state: 'detached' });
  ok('退回要寫原因；退回後清單標示已退回與原因', (await M.locator('#comp-admin tr:has-text("某某盃創意提案賽")').innerText()).includes('已退回') && (await M.locator('#comp-admin tr:has-text("某某盃創意提案賽")').innerText()).includes('官方網址打不開'));
  await A.click('#submit-open'); await count(A, '.sub-row', 2);
  const rejected = A.locator('.sub-row:has-text("某某盃創意提案賽")');
  ok('投稿的同學看得到沒有通過的原因，可以改好再投', (await rejected.locator('.tag.state').innerText()) === '沒有通過' && (await rejected.innerText()).includes('官方網址打不開，請確認後再投')
    && await rejected.locator('button:has-text("改好再投")').count() === 1);
  await rejected.locator('button:has-text("改好再投")').click();
  ok('按「改好再投」把原本填的帶回表單', await A.inputValue('#sc-name') === '某某盃創意提案賽' && await A.inputValue('#sc-url') === 'https://unknown.example.org/contest');
  await A.click('.modal .close'); await A.waitForSelector('.modal', { state: 'detached' });
  // 管理員手動新增
  await M.click('#comp-add'); await M.waitForSelector('#cf-form');
  ok('「新增比賽」是空白表單，預設上架', await M.inputValue('#cf-name') === '' && await M.getAttribute('#cf-approved', 'aria-checked') === 'true' && await M.locator('#cf-pending').count() === 0);
  await M.fill('#cf-name', '校內程式設計週賽'); await M.fill('#cf-cat', 'AI 與資料'); await M.selectOption('#cf-level', 'CAMPUS'); await M.fill('#cf-url', 'https://campus.example.edu/weekly');
  await M.fill('#cf-deadline', soon); await M.fill('#cf-min', '1'); await M.fill('#cf-max', '3'); await M.click('#cf-skill-add');
  await M.locator('#cf-form .skills tr').first().locator('select').first().selectOption({ label: 'Python' });
  await M.click('#cf-save'); await M.waitForSelector('#cf-form', { state: 'detached' });
  await M.waitForSelector('#comp-admin tr:has-text("校內程式設計週賽")');
  ok('管理員手動新增的比賽出現在清單，來源是人工、已上架', (await M.locator('#comp-admin tr:has-text("校內程式設計週賽")').innerText()).includes('人工')
    && await M.locator('#comp-admin tr:has-text("校內程式設計週賽") button:has-text("停用")').count() === 1);
  // AI 功能總開關（這個環境沒有金鑰）
  ok('AI 功能總開關：沒有金鑰時寫明不會呼叫外部模型，畫面上沒有金鑰', (await M.locator('#ai-switch-row').innerText()).includes('沒有設定金鑰')
    && (await M.locator('#ai-note').innerText()).includes('APP_ANTHROPIC_API_KEY') && await M.getAttribute('#ai-switch', 'aria-checked') === 'true');
  await M.click('#ai-switch'); await M.waitForFunction(() => document.querySelector('#ai-switch').getAttribute('aria-checked') === 'false');
  await M.waitForFunction(() => !document.querySelector('#ai-switch').disabled);
  await M.click('#ai-switch'); await M.waitForFunction(() => document.querySelector('#ai-switch').getAttribute('aria-checked') === 'true');
  await M.waitForSelector('.toast:has-text("AI 功能已開啟")');
  ok('總開關可以關掉再打開，不用重新啟動', await M.getAttribute('#ai-switch', 'aria-checked') === 'true');
  // 比賽來源（這個環境沒有設定對外抓取的聯絡方式；完整的操作在 crawl_ui.cjs，接本機的假來源站）
  ok('比賽來源：預設全部關閉；沒有設定聯絡方式時寫明不會對外連線，總開關、立即抓取、貼網址都不能按', (await M.locator('#crawl-switch-row').innerText()).includes('還不能使用')
    && (await M.locator('#crawl-note').innerText()).includes('APP_CRAWL_CONTACT') && await M.locator('#crawl-switch').isDisabled() && await M.getAttribute('#crawl-switch', 'aria-checked') === 'false'
    && await M.locator('#crawl-panel .src').count() === 2 && await M.locator('#crawl-panel .crawl-fetch:not([disabled])').count() === 0 && await M.locator('#crawl-paste').isDisabled()
    && (await M.locator('#crawl-panel .src .state').allInnerTexts()).every(t => t === '已關閉') && (await M.locator('#cand-empty').innerText()).includes('目前沒有待處理的候選'));
  await shot(M, '管理頁-競賽資料庫與AI總開關', false);

  console.log('\n=== 手機版');
  const P = await open(account(inviteeId), { width: 390, height: 844 }, true);
  await P.waitForSelector('.tcard');
  ok('手機版用底部分頁（五格），頁首的選單收起來', await P.locator('.tabbar').isVisible() && !(await P.locator('.mainnav').isVisible()) && await P.locator('.tabbar a').count() === 5);
  ok('手機版的 AI 助理入口在頁首，右下角不放浮動按鈕', await P.locator('.round.ai').isVisible() && await P.locator('button.fab').isHidden() && await pics(P, '.round.ai img') === 1);
  await shot(P, '手機-找比賽', false);
  await view(P, '表列式', '.ltable');
  ok('手機版的表列式改成一筆一列，表頭收起來', !(await P.locator('.ltable thead').isVisible()) && await P.locator('.ltable tbody tr').count() > 0);
  await shot(P, '手機-找比賽-表列式', false);
  await view(P, '框框式', '.tcard');
  await P.click('.tabbar a:has-text("找隊友")'); await P.waitForSelector('.tcard');
  await shot(P, '手機-找隊友', false);
  await P.click('.subtabs a:has-text("找同學")'); await P.waitForSelector('.pcard');
  await shot(P, '手機-找同學', false);
  await P.click('.tabbar a:has-text("找老師")'); await P.waitForSelector('.ltable tr.sec');
  await shot(P, '手機-找老師', false);
  await P.click('.tabbar a:has-text("訊息")'); await P.waitForSelector('.im-item');
  ok('手機版訊息先看列表', await P.locator('.im-list').isVisible() && !(await P.locator('.im-main').isVisible()));
  await shot(P, '手機-訊息列表', false);
  await P.click('.im-item:has-text("創業一號") >> nth=0'); await P.waitForSelector('.track');
  ok('點進對話後只顯示對話，有返回鈕', await P.locator('.im-back').isVisible() && !(await P.locator('.im-list').isVisible()));
  ok('手機版的報名追蹤先收成一行，訊息區看得到', await P.locator('.track.folded').count() === 1 && await P.locator('.im-sys').first().isVisible());
  const box = await P.locator('.im-foot').boundingBox(), bar = await P.locator('.tabbar').boundingBox();
  ok('輸入列在底部分頁上方，沒有被蓋住', box.y + box.height <= bar.y + 1, `輸入列底 ${Math.round(box.y + box.height)}、分頁頂 ${Math.round(bar.y)}`);
  await shot(P, '手機-隊伍群組', false);
  await P.click('.track .toggle'); await P.waitForSelector('.track .checks');
  await P.click('.tabbar a:has-text("個人頁")'); await P.waitForSelector('.cv-sheet');
  await shot(P, '手機-個人頁', true);
  await P.click('.subtabs a:has-text("編輯履歷")'); await P.waitForSelector('#sw-open');
  await shot(P, '手機-編輯履歷', false);
  await P.click('a.round.bell'); await P.waitForSelector('.hub-main');
  await P.click('a.round.me'); await P.waitForSelector('.hub-main h3');
  await shot(P, '手機-個人管理中心', true);
  await P.click('.round.ai'); await P.waitForSelector('text=說出你的目標');
  ok('手機版的 AI 助理是整頁', P.url().endsWith('#/assistant'));
  await P.click('.suggest button:has-text("推薦我可以參加的比賽")'); await P.waitForSelector('.answer', { timeout: 30000 });
  await P.waitForFunction(() => !document.querySelector('.spin'), null, { timeout: 30000 });
  const ptext = await P.locator('.card:has(.answer)').last().innerText();
  ok('手機版的回覆與比賽卡片同樣沒有分數與內部用語', ptext.includes('【推薦的比賽】') && !JARGON.test(ptext) && !DECIMAL.test(ptext) && await P.locator('.fit').count() === 0);
  await shot(P, '手機-AI助理', true);
  ok('手機版每一頁都沒有水平捲動', !errors.some(e => e.includes('水平捲動')));

  console.log('\n=== 比賽結束後的互評（快轉時鐘）');
  const tokA = await A.evaluate(() => localStorage.getItem('token'));
  const team = await api('GET', '/cases/' + teamId, tokA);
  const sysNow = Date.parse((await api('GET', '/admin/clock', admin)).now);                              // 伺服器的系統時間：示範模式的日期是固定的，不一定是今天
  const days = Math.ceil((new Date(team.endDate) - sysNow) / 864e5) + 9;                                  // 比賽結束後 7 天自動結束
  await api('POST', '/admin/clock', admin, { hours: days * 24 });
  ok('比賽結束後隊伍自動結束', (await api('GET', '/cases/' + teamId, tokA)).status === 'CLOSED', `快轉 ${days} 天`);
  await B.goto(BASE + '/#/notifications'); await B.waitForSelector('.hub-main');
  await B.click('.hub-side button:has-text("待處理")'); await B.waitForSelector('.nitem a:has-text("給回饋")');
  await B.click('.nitem a:has-text("給回饋")'); await B.waitForSelector('.choices');
  ok('互評：六個標籤加一題相符度', await B.locator('.choices label').count() === 6 && await B.locator('.stars button').count() === 5);
  for (const t of ['準時可靠', '善於溝通', '團隊合作']) await B.click(`.choices label:has-text("${t}")`);
  ok('選滿 3 個標籤之後，其他的不能再選', await B.locator('.choices input:disabled').count() === 3);
  await B.click('.stars button >> nth=3');
  await shot(B, '互評');
  await B.click('button:has-text("送出回饋")'); await B.waitForURL('**/#/teams/' + teamId);
  await A.goto(BASE + `/#/cases/${teamId}/review`); await A.waitForSelector('.choices');
  await A.click('.choices label:has-text("積極主動")'); await A.click('.stars button >> nth=4');
  await A.click('button:has-text("送出回饋")'); await A.waitForURL('**/#/teams/' + teamId);
  await A.goto(BASE + '/#/profile'); await A.waitForSelector('.cv-sheet .peer-tag');
  // 前面示範隊伍的隊長給過三個標籤（熱心助人、善於溝通、準時可靠），這裡隊友再給三個，累計在一起
  ok('雙方都送出後，收到的標籤累計在履歷的合作互評', (await A.locator('.cv-sheet .peer-tag').allInnerTexts()).join('、') === '善於溝通 ×2、準時可靠 ×2、熱心助人 ×1、團隊合作 ×1'
    && (await A.locator('.cv-section:has-text("參賽紀錄")').innerText()).includes('創業一號'), (await A.locator('.cv-sheet .peer-tag').allInnerTexts()).join('、'));

  await browser.close();
  await api('POST', '/admin/reset', admin, {});
  if (errors.length) { console.log('\n發現問題：\n' + [...new Set(errors)].join('\n')); process.exit(1); }
  console.log(`\n全部通過：${passed.length} 項；截圖在 ${OUT}`);
})().catch(e => { console.error(e.message.split('\n')[0]); if (errors.length) console.log([...new Set(errors)].join('\n')); process.exit(1); });
