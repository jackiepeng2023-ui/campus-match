// 管理頁「比賽來源」的網頁測試（Playwright）：三層按鈕、兩顆按鈕（確認已取得平台同意 → 開啟自動抓取）、候選清單、轉成草稿、AI 關閉時的人工表單、貼網址。
// 全部連到本機的假來源站與 Claude API 測試替身，不會連到任何真實網站；內建的兩個真實來源只看畫面，不按它們的按鈕。
//   python3 backend/tools/mock_sources.py 8090 8091 8092 8093 &
//   python3 backend/tools/mock_anthropic.py 8089 &
//   APP_CRAWL_CONTACT=crawl-test@campus.test APP_CRAWL_ALLOW_HOSTS=localhost:8090,localhost:8091,localhost:8092,localhost:8093 APP_CRAWL_GAP_MS=300 \
//     APP_ANTHROPIC_BASE_URL=http://localhost:8089 APP_ANTHROPIC_API_KEY=test-key java -jar backend/target/campus-match-1.0.0.jar &
//   node web/tools/crawl_ui.cjs [baseURL] [假來源站的網址] [測試替身的網址] [截圖資料夾]       密碼讀 APP_DEMO_PASSWORD
// 一開始與結束都會重置示範資料，只能對 Demo 模式的環境執行。
const { chromium } = require('playwright');
const fs = require('fs');
const BASE = process.argv[2] || 'http://localhost:8080';
const SRC = process.argv[3] || 'http://localhost:8090';
const MOCK = process.argv[4] || 'http://localhost:8089';
const OUT = process.argv[5] || 'docs/3.1/screenshots';
const PW = process.env.APP_DEMO_PASSWORD || 'demo1234';
fs.mkdirSync(OUT, { recursive: true });
const ATTR_T = '測試彙整平台 {年份} 比賽公告（已取得同意）。授權說明：https://example.org/license';      // 來源的標示：{年份} 會換成公告的年份
const ATTR = ATTR_T.replace('{年份}', '2026');
const errors = [], passed = [], expected = [];
const ok = (name, cond, detail = '') => { if (!cond) { console.log(`FAIL ${name} ${detail}`); process.exitCode = 1; throw new Error(name); } passed.push(name); console.log(`  ✓ ${name}${detail ? '　' + detail : ''}`); };
async function api(method, path, token, body) {
  const r = await fetch(BASE + '/api/v1' + path, { method, headers: { 'Content-Type': 'application/json', ...(token ? { Authorization: 'Bearer ' + token } : {}) }, body: body ? JSON.stringify(body) : undefined });
  return r.json();
}
const srcPaths = async () => (await (await fetch(SRC + '/__requests')).json()).map(r => r.path);
const llmCount = async () => (await (await fetch(MOCK + '/__requests')).json()).length;

(async () => {
  const admin = (await api('POST', '/auth/login', null, { account: 'admin@example.edu', password: PW })).token;
  await api('POST', '/admin/reset', admin, {});
  await fetch(MOCK + '/__reset', { method: 'POST', body: '{}' }); await fetch(SRC + '/__reset', { method: 'POST', body: '{}' });
  const first = await api('GET', '/admin/crawl', admin);
  if (!first.hasContact || !(await api('GET', '/admin/ai', admin)).hasKey) { console.log('這支測試要對接了假來源站與測試替身的後端跑（見檔案開頭的說明）。'); process.exit(1); }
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
    await page.waitForURL(u => !u.hash.includes('login'));
    return page;
  }
  let shots = 0;
  /** 檢查畫面文字與水平捲動後截圖；給 target 就只截那一塊 */
  async function shot(page, label, target) {
    const name = 'C' + (++shots) + '-' + label;
    await page.waitForFunction(() => !document.querySelector('.toast'), null, { timeout: 8000 }).catch(() => {});
    await page.mouse.move(2, 2);
    const text = await page.evaluate(() => document.body.innerText);
    for (const re of [/undefined/, /\bNaN\b/, /\[object Object\]/, /Invalid Date/, /\bnull\b/]) if (re.test(text)) errors.push(`${name} 畫面出現 ${re}：…${text.slice(Math.max(0, text.search(re) - 30), text.search(re) + 30).replace(/\n/g, ' ')}…`);
    const over = await page.evaluate(() => document.documentElement.scrollWidth - window.innerWidth);
    if (over > 0) errors.push(`${name} 有水平捲動（多出 ${over}px）`);
    if (!target) return page.screenshot({ path: `${OUT}/${name}.png` });
    // 只截一塊：先捲回最上面，再用整頁的座標去裁，固定在上方的導覽列才不會蓋住它
    await page.evaluate(() => window.scrollTo(0, 0)); await page.waitForTimeout(200);
    const clip = await page.locator(target).evaluate(el => { const r = el.getBoundingClientRect(); return { x: Math.max(0, r.x + window.scrollX), y: r.y + window.scrollY, width: r.width, height: r.height }; });
    await page.screenshot({ path: `${OUT}/${name}.png`, fullPage: true, clip });
  }
  const toast = (page, text) => page.waitForSelector(`.toast:has-text("${text}")`);
  const row = (page, name) => page.locator(`#crawl-panel .src[data-source="${name}"]`);
  const idle = (page) => page.waitForFunction(() => !document.querySelector('#crawl-switch').disabled);      // 上一個動作做完（按鈕不再鎖住）

  console.log('\n=== 預設：全部關閉');
  const M = await open('admin@example.edu');
  await M.goto(BASE + '/#/admin'); await M.waitForSelector('#crawl-panel'); await M.waitForSelector('#ai-switch');
  const P = M.locator('#crawl-panel');
  ok('總開關預設關閉，寫明不會對外讀取', (await M.locator('#crawl-switch-row').innerText()).includes('總開關：已關閉') && (await M.locator('#crawl-note').innerText()).includes('不會對外讀取任何網站')
    && await M.getAttribute('#crawl-switch', 'aria-checked') === 'false');
  const gov = row(M, '教育部全球資訊網－即時新聞（RSS）'), fcu = row(M, '逢甲大學校園活動（演講/課程/競賽）');
  ok('內建兩個來源都是已關閉；教育部有預填的授權依據，逢甲寫明還不能啟用', await P.locator('.src').count() === 2 && (await gov.locator('.state').innerText()) === '已關閉' && (await gov.locator('.auth').innerText()).includes('官方開放宣告')
    && (await fcu.locator('.auth').innerText()).includes('還沒填') && (await fcu.locator('.blocked').innerText()).includes('要先填授權依據') && await fcu.locator('.crawl-enable').isDisabled());
  ok('總開關關著：立即抓取、貼網址都不能按', await P.locator('.crawl-fetch:not([disabled])').count() === 0 && await M.locator('#crawl-paste').isDisabled() && await M.locator('#crawl-paste-url').isDisabled()
    && (await M.locator('#cand-empty').innerText()).includes('目前沒有待處理的候選'));
  await P.scrollIntoViewIfNeeded();
  await shot(M, '比賽來源-預設全部關閉', '#crawl-panel');

  console.log('\n=== 第一層：總開關');
  await M.click('#crawl-switch'); await toast(M, '比賽抓取已開啟');
  ok('打開總開關：說明寫出自我介紹（系統名稱與聯絡方式）與守的規矩', (await M.locator('#crawl-switch-row').innerText()).includes('總開關：開啟中') && (await M.locator('#crawl-note').innerText()).includes('CampusMatchBot/3.1')
    && (await M.locator('#crawl-note').innerText()).includes('crawl-test@campus.test') && (await M.locator('#crawl-note').innerText()).includes('robots.txt'));
  ok('來源還關著：立即抓取還是不能按；貼網址可以用了', await P.locator('.crawl-fetch:not([disabled])').count() === 0 && !(await M.locator('#crawl-paste').isDisabled()));

  console.log('\n=== 新增來源：彙整平台要先取得同意；兩顆按鈕');
  await M.click('#crawl-add'); await M.waitForSelector('#cs-form');
  await M.fill('#cs-name', '測試彙整平台'); await M.selectOption('#cs-category', 'AGGREGATOR'); await M.selectOption('#cs-kind', 'RSS');
  ok('彙整平台的授權依據只能選「已取得對方同意」', await M.locator('#cs-basis option[value="OPEN_LICENSE"]').isDisabled() && await M.locator('#cs-basis option[value="TERMS_OK"]').isDisabled()
    && !(await M.locator('#cs-basis option[value="CONSENT"]').isDisabled()) && await M.locator('#cs-filter').count() === 0);
  await M.fill('#cs-url', SRC + '/rss.xml'); await M.fill('#cs-keywords', '競賽,比賽,徵件,徵選,黑客松'); await M.fill('#cs-attr', ATTR_T);
  await M.click('#cs-save'); await toast(M, '已新增：測試彙整平台');
  const agg = row(M, '測試彙整平台');
  ok('沒填授權依據就存：來源是已關閉，啟用的開關與兩顆按鈕都不能按，寫明只能貼網址', (await agg.locator('.state').innerText()) === '已關閉' && await agg.locator('.crawl-enable').isDisabled()
    && await agg.locator('.crawl-consent').isDisabled() && await agg.locator('.crawl-auto').isDisabled() && (await agg.locator('.blocked').innerText()).includes('貼網址')
    && (await agg.locator('.why').innerText()).includes('先按「編輯」填授權依據'));
  await agg.locator('.crawl-edit').click(); await M.waitForSelector('#cs-form');
  await M.selectOption('#cs-basis', 'CONSENT'); await M.fill('#cs-note', '2026-12-15 以 Email 取得測試彙整平台同意，信件留存');
  await shot(M, '比賽來源-新增來源表單');
  await M.click('#cs-save'); await toast(M, '已儲存：測試彙整平台'); await idle(M);
  ok('填了「已取得對方同意」與說明：第一顆按鈕可以按；啟用與第二顆還不能按，原因寫在旁邊', !(await agg.locator('.crawl-consent').isDisabled()) && (await agg.locator('.crawl-consent').innerText()) === '確認已取得平台同意'
    && await agg.locator('.crawl-enable').isDisabled() && await agg.locator('.crawl-auto').isDisabled() && (await agg.locator('.consent-state').innerText()).includes('還沒按')
    && (await agg.locator('.blocked').innerText()).includes('要先按「確認已取得平台同意」') && (await agg.locator('.why').innerText()).includes('「開啟自動抓取」：要先按「確認已取得平台同意」並啟用這個來源'));
  await agg.scrollIntoViewIfNeeded();
  await shot(M, '比賽來源-兩顆按鈕-還沒確認同意', '#crawl-panel .src[data-source="測試彙整平台"]');
  await agg.locator('.crawl-consent').click(); await toast(M, '已記錄'); await idle(M);
  ok('按第一顆：畫面記下誰、什麼時候確認；可以啟用了，第二顆要等啟用', (await agg.locator('.consent-state').innerText()).includes('已確認取得平台同意：系統管理員') && (await agg.locator('.crawl-consent').innerText()) === '已確認取得平台同意'
    && await agg.locator('.crawl-consent').isDisabled() && !(await agg.locator('.crawl-enable').isDisabled()) && await agg.locator('.crawl-auto').isDisabled() && (await agg.locator('.why').innerText()).includes('要先啟用這個來源'));
  await agg.locator('.crawl-enable').click(); await toast(M, '已啟用：測試彙整平台'); await idle(M);
  ok('第二層：啟用來源之後，「開啟自動抓取」與「立即抓取」可以按', (await agg.locator('.state').innerText()) === '啟用中' && !(await agg.locator('.crawl-auto').isDisabled()) && !(await agg.locator('.crawl-fetch').isDisabled()) && await agg.locator('.why').count() === 0);
  await agg.locator('.crawl-auto').click(); await toast(M, '已開啟自動抓取'); await idle(M);
  ok('按第二顆：標示每 24 小時自動抓取，記下誰、什麼時候開的，按鈕變成「關閉自動抓取」', (await agg.locator('.auto-on').innerText()).includes('每 24 小時自動抓取') && (await agg.locator('.crawl-auto').innerText()) === '關閉自動抓取'
    && (await agg.locator('.auto-state').innerText()).includes('已開啟自動抓取：系統管理員'));
  await shot(M, '比賽來源-兩顆按鈕-已確認並開啟自動抓取', '#crawl-panel .src[data-source="測試彙整平台"]');

  console.log('\n=== 第三層：立即抓取 → 候選清單');
  ok('到這裡還沒有任何對外請求', (await srcPaths()).length === 0);
  await agg.locator('.crawl-fetch').click(); await toast(M, '新增候選 5 筆'); await idle(M);
  ok('抓到的進候選清單：5 筆待處理，只有標題、來源、公告日', await P.locator('.cand').count() === 5 && (await M.locator('#cand-tab-new').innerText()) === '待處理 5'
    && (await P.locator('.cand').first().innerText()).includes('115 年全國大專校院智慧創新競賽') && (await P.locator('.cand').first().innerText()).includes('2026-12-08')
    && (await agg.locator('.last').innerText()).includes('新增候選 5 筆') && (await P.locator('.cands').innerText()).includes('[Email]'));
  ok('只讀了 robots.txt（一小時內讀過就不再讀）與列表，內頁一頁都還沒讀', JSON.stringify((await srcPaths()).filter(p => p !== '/robots.txt')) === JSON.stringify(['/rss.xml']));
  await shot(M, '比賽來源-來源與候選清單', '#crawl-panel');

  console.log('\n=== 轉成草稿（AI 開啟）：打開草稿讓管理員核對，核准才上架');
  await P.locator('.cand:has-text("115 年全國大專校院智慧創新競賽") .cand-draft').click();
  await M.waitForSelector('#cf-form'); await M.waitForSelector('#cf-prefill');
  ok('AI 整理出草稿並直接打開：提醒可能有錯、要對照官方頁面，附上那一頁讀到的文字', (await M.locator('#cf-prefill').innerText()).includes('AI 從這一頁整理出下面的內容，可能有錯或有漏')
    && (await M.inputValue('#cf-name')).startsWith('115 年全國大專校院智慧創新競賽') && await M.inputValue('#cf-deadline') === '2027-01-15' && await M.inputValue('#cf-min') === '2' && await M.inputValue('#cf-max') === '4'
    && await M.inputValue('#cf-attr') === ATTR && await M.inputValue('#cf-url') === SRC + '/news/1' && await M.getAttribute('#cf-approved', 'aria-checked') === 'false');
  await M.click('#cf-prefill summary');
  const ex1 = await M.locator('#cf-excerpt').innerText();
  ok('對照用的文字沒有 Email、電話、聯絡人姓名', ex1.includes('報名至 2027-01-15') && ex1.includes('[Email]') && ex1.includes('[電話]') && !ex1.includes('someone@') && !ex1.includes('2451') && !ex1.includes('王小明'));
  await shot(M, '比賽來源-轉成草稿-AI草稿核對');
  await M.click('#cf-approved'); await M.click('#cf-save'); await toast(M, '上架中'); await M.waitForSelector('#cf-form', { state: 'detached' });
  const compRow = M.locator('#comp-admin tr:has-text("115 年全國大專校院智慧創新競賽")');
  ok('核對後打開上架儲存：競賽資料庫列出這一筆，標示 AI 擷取與資料來源', (await compRow.innerText()).includes('AI 擷取') && (await compRow.locator('.comp-attr').innerText()) === ATTR
    && await compRow.locator('button:has-text("停用")').count() === 1);
  ok('候選清單剩 4 筆待處理', (await M.locator('#cand-tab-new').innerText()) === '待處理 4' && await P.locator('.cand').count() === 4);
  await M.click('#cand-tab-drafted'); await M.waitForSelector('.cand .pill.green');
  ok('已轉草稿的分頁看得到剛剛那一筆', await P.locator('.cand').count() === 1 && (await P.locator('.cand').innerText()).includes('已轉成草稿'));
  await M.click('#cand-tab-new'); await M.waitForFunction(() => document.querySelectorAll('#crawl-panel .cand').length === 4);

  console.log('\n=== AI 關閉：轉成草稿改成帶進人工表單');
  await M.click('#ai-switch'); await toast(M, 'AI 功能已關閉');
  await M.waitForFunction(() => document.querySelector('#crawl-paste-form .hint').innerText.includes('AI 功能沒有開'));
  ok('AI 關掉之後，貼網址的說明跟著改', (await M.locator('#crawl-paste-form .hint').innerText()).includes('會把標題與連結帶進人工表單'));
  const n0 = await llmCount();
  await P.locator('.cand:has-text("青年創業比賽說明會") .cand-draft').click();
  await M.waitForSelector('#cf-form'); await M.waitForSelector('#cf-prefill');
  ok('打開「新增比賽」表單：標題、連結、資料來源標示已經帶入，預設不上架，說明原因', (await M.locator('.modal h2').innerText()) === '新增比賽' && (await M.locator('#cf-prefill').innerText()).includes('AI 功能沒有開：標題與連結已經帶入（這一則的公告日是 2026-12-05）')
    && await M.inputValue('#cf-name') === '青年創業比賽說明會' && await M.inputValue('#cf-url') === SRC + '/news/6' && await M.inputValue('#cf-source') === SRC + '/news/6'
    && await M.inputValue('#cf-attr') === ATTR && await M.getAttribute('#cf-approved', 'aria-checked') === 'false' && await llmCount() === n0);
  await M.click('#cf-prefill summary');
  ok('那一頁讀到的文字放在表單裡對照', (await M.locator('#cf-excerpt').innerText()).includes('財務規劃'));
  await shot(M, '比賽來源-AI關閉-帶進人工表單');
  await M.fill('#cf-deadline', '2027-02-20'); await M.click('#cf-skill-add');
  await M.locator('#cf-form table.skills select').first().selectOption({ label: '簡報設計' });
  await M.click('#cf-save'); await toast(M, '草稿，還沒上架'); await M.waitForSelector('#cf-form', { state: 'detached' });
  await M.waitForFunction(() => document.querySelector('#cand-tab-new').innerText === '待處理 3');
  const manualRow = M.locator('#comp-admin tr:has-text("青年創業比賽說明會")');
  ok('存檔後是還沒上架的草稿（來源：人工），候選移到已轉草稿', (await manualRow.innerText()).includes('人工') && await manualRow.locator('button:has-text("核准")').count() === 1 && await P.locator('.cand').count() === 3);
  await M.click('#ai-switch'); await toast(M, 'AI 功能已開啟');
  await M.waitForFunction(() => document.querySelector('#crawl-paste-form .hint').innerText.includes('AI 會整理成還沒上架的草稿'));

  console.log('\n=== 略過、貼網址、被拒絕的頁面');
  await P.locator('.cand:has-text("校園永續提案徵選活動起跑") .cand-skip').click();
  await M.waitForFunction(() => document.querySelector('#cand-tab-new').innerText === '待處理 2');
  await M.click('#cand-tab-skipped'); await M.waitForSelector('.cand-restore');
  ok('略過的移到「已略過」，可以放回待處理', await P.locator('.cand').count() === 1 && (await P.locator('.cand').innerText()).includes('校園永續提案徵選活動起跑'));
  await P.locator('.cand-restore').click(); await M.waitForFunction(() => document.querySelector('#cand-tab-new').innerText === '待處理 3');
  await M.click('#cand-tab-new'); await M.waitForFunction(() => document.querySelectorAll('#crawl-panel .cand').length === 3);
  const ev = SRC + '/events-list/?id=0A1B2C3D4E5F60718293A4B5C6D7E8F9';
  await M.fill('#crawl-paste-url', ev); await M.click('#crawl-paste');
  await M.waitForSelector('#cf-form'); await M.waitForSelector('#cf-prefill');
  ok('貼網址：只讀那一頁，整理成草稿並打開核對；沒有來源標示（要自己判斷）', (await M.inputValue('#cf-name')).startsWith('【競賽】逢甲創客松 2027 報名開跑') && !(await M.inputValue('#cf-name')).includes('maker@')
    && await M.inputValue('#cf-attr') === '' && await M.inputValue('#cf-deadline') === '2027-03-01' && (await srcPaths()).slice(-1)[0] === '/events-list/?id=0A1B2C3D4E5F60718293A4B5C6D7E8F9');
  await M.click('#cf-form button:has-text("取消")'); await M.waitForSelector('#cf-form', { state: 'detached' });
  ok('取消核對：草稿留在競賽資料庫，還沒上架', await M.locator('#comp-admin tr:has-text("逢甲創客松 2027") button:has-text("核准")').count() === 1 && await M.inputValue('#crawl-paste-url') === '');
  expected.push('502 ', '409 ');
  await M.fill('#crawl-paste-url', SRC + '/blocked'); await M.click('#crawl-paste'); await toast(M, '對方拒絕讀取（HTTP 403），不重試');
  ok('對方拒絕（403）：照實顯示，不重試', (await srcPaths()).filter(p => p === '/blocked').length === 1);
  await M.waitForFunction(() => !document.querySelector('.toast'), null, { timeout: 8000 });
  await M.fill('#crawl-paste-url', 'http://169.254.169.254/latest/meta-data/'); await M.click('#crawl-paste'); await toast(M, '這個網址指向內部網路的位址，不讀取');
  ok('內部位址：不讀', true);
  await M.waitForFunction(() => !document.querySelector('.toast'), null, { timeout: 8000 });
  await M.fill('#crawl-paste-url', ev); await M.click('#crawl-paste'); await toast(M, '競賽資料庫裡已經有這個網址的比賽');
  ok('同一個網址貼第二次：不重複建立', true);
  await M.fill('#crawl-paste-url', '');

  console.log('\n=== 來源出問題、修改來源、刪除來源');
  await M.waitForFunction(() => !document.querySelector('.toast'), null, { timeout: 8000 });
  await M.click('#crawl-add'); await M.waitForSelector('#cs-form');
  await M.fill('#cs-name', '測試：對方拒絕的來源'); await M.selectOption('#cs-category', 'PRIVATE'); await M.selectOption('#cs-kind', 'RSS'); await M.fill('#cs-url', SRC + '/blocked');
  await M.selectOption('#cs-basis', 'TERMS_OK'); await M.fill('#cs-note', '2026-12-10 檢查使用條款沒有禁止自動讀取');
  await M.click('#cs-save'); await toast(M, '已新增：測試：對方拒絕的來源'); await idle(M);
  const blk = row(M, '測試：對方拒絕的來源');
  ok('依據是條款檢查通過的來源：沒有「確認已取得平台同意」這顆按鈕，直接可以啟用', await blk.locator('.crawl-consent').count() === 0 && !(await blk.locator('.crawl-enable').isDisabled()));
  await blk.locator('.crawl-enable').click(); await toast(M, '已啟用'); await idle(M);
  await M.waitForFunction(() => !document.querySelector('.toast'), null, { timeout: 8000 });
  await blk.locator('.crawl-fetch').click(); await toast(M, '對方不允許讀取，已自動停用這個來源'); await idle(M);
  ok('對方拒絕：來源自動關掉，畫面用紅字寫出原因', (await blk.locator('.state').innerText()) === '已關閉' && (await blk.locator('.last.bad').innerText()).includes('對方拒絕讀取（HTTP 403）'));
  await blk.scrollIntoViewIfNeeded();
  await shot(M, '比賽來源-對方拒絕-自動停用', '#crawl-panel .src[data-source="測試：對方拒絕的來源"]');
  await blk.locator('.crawl-delete').click();
  await blk.locator('button:has-text("刪除")').last().click(); await toast(M, '已刪除：測試：對方拒絕的來源'); await idle(M);
  ok('刪除要再按一次確認；內建的來源沒有刪除按鈕', await blk.count() === 0 && await gov.locator('.crawl-delete').count() === 0 && await fcu.locator('.crawl-delete').count() === 0);
  await M.waitForFunction(() => !document.querySelector('.toast'), null, { timeout: 8000 });
  await agg.locator('.crawl-edit').click(); await M.waitForSelector('#cs-reset-note');
  await M.fill('#cs-url', SRC + '/rss.xml?v=2'); await M.click('#cs-save'); await toast(M, '來源已經關閉，要重新確認後再啟用'); await idle(M);
  ok('改了列表網址：同意確認作廢，來源與自動抓取一起關掉', (await agg.locator('.state').innerText()) === '已關閉' && (await agg.locator('.consent-state').innerText()).includes('還沒按') && await agg.locator('.auto-on').count() === 0 && await agg.locator('.auto-state').count() === 0
    && !(await agg.locator('.crawl-consent').isDisabled()) && await agg.locator('.crawl-enable').isDisabled());

  console.log('\n=== 學生端：核准的比賽帶著資料來源標示；手機版');
  const S = await open('student001@example.edu');
  await S.goto(BASE + '/#/competitions'); await S.waitForSelector('.card');
  const listText = await S.locator('body').innerText();
  ok('學生的找比賽：看得到核准的那一場，看不到兩筆還沒上架的草稿', listText.includes('115 年全國大專校院智慧創新競賽') && !listText.includes('青年創業比賽說明會') && !listText.includes('逢甲創客松 2027'));
  await S.click('a:has-text("115 年全國大專校院智慧創新競賽")'); await S.waitForSelector('#comp-attribution');
  ok('比賽頁顯示資料來源標示，裡面的網址可以點', (await S.locator('#comp-attribution').innerText()) === ATTR && await S.locator('#comp-attribution a').getAttribute('href') === 'https://example.org/license'
    && await S.locator('#comp-attribution a').getAttribute('rel') === 'noopener');
  await shot(S, '比賽頁-資料來源標示');
  const PH = await open('admin@example.edu', { width: 390, height: 844 }, true);
  await PH.goto(BASE + '/#/admin'); await PH.waitForSelector('#crawl-panel .cand');
  await PH.locator('#crawl-panel').scrollIntoViewIfNeeded();
  const small = await PH.evaluate(() => [...document.querySelectorAll('#crawl-panel button.btn, #crawl-panel .segment button')].filter(b => b.offsetParent && b.getBoundingClientRect().height < 44).map(b => b.innerText + ' ' + Math.round(b.getBoundingClientRect().height)));
  const wide = await PH.evaluate(() => { const r = document.querySelector('#crawl-panel').getBoundingClientRect(); return [...document.querySelectorAll('#crawl-panel .src, #crawl-panel .switchrow, #crawl-panel form')].filter(e => e.getBoundingClientRect().right > r.right + 1).length; });
  ok('手機寬度：按鈕都至少 44px 高，來源卡片不會超出面板', small.length === 0 && wide === 0, small.join('、'));
  await shot(PH, '手機-比賽來源', '#crawl-panel');

  console.log('\n=== 關掉總開關');
  await M.click('#crawl-switch'); await toast(M, '比賽抓取已關閉');
  ok('關掉總開關：立即抓取、轉成草稿、貼網址馬上都不能按；候選清單還在', await P.locator('.crawl-fetch:not([disabled])').count() === 0 && await P.locator('.cand-draft:not([disabled])').count() === 0
    && await M.locator('#crawl-paste').isDisabled() && await P.locator('.cand').count() === 3);
  const all = await srcPaths();
  ok('整段測試只讀了假來源站，內建的兩個真實來源沒有被讀過', (await api('GET', '/admin/crawl', admin)).sources.filter(s => s.builtin).every(s => s.lastFetchAt === null) && all.length > 0, `${all.length} 個請求`);

  await browser.close();
  await api('POST', '/admin/reset', admin, {});
  if (errors.length) { console.log('\n發現問題：\n' + [...new Set(errors)].join('\n')); process.exit(1); }
  console.log(`\n全部通過：${passed.length} 項；截圖在 ${OUT}`);
})().catch(e => { console.error(e.message.split('\n')[0]); if (errors.length) console.log([...new Set(errors)].join('\n')); process.exit(1); });
