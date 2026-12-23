// Fomo鬆 負載測試（k6）
//   k6 run -e BASE_URL=http://localhost:8080 -e DEMO_PASSWORD=<示範帳號的密碼> perf/load_test.js
//   短版（CI 用，約 40 秒）：加 -e PROFILE=smoke
// 只能對 Demo 模式、可以丟棄的環境執行；示範站（Azure）只有一個執行個體與 3 條資料庫連線，不要對它壓測。
//
// 情境：同學登入之後看比賽、看隊伍牆、看推薦的同學、看自己的對話，都是讀取。登入放在 setup()，密碼雜湊很耗 CPU，不混進讀取的數字。
import http from 'k6/http';
import { check, group, sleep } from 'k6';

const BASE = `${__ENV.BASE_URL || 'http://localhost:8080'}/api/v1`;
const SMOKE = __ENV.PROFILE === 'smoke';
const THINK = Number(__ENV.THINK ?? 1);      // 看畫面的秒數；設 0 可以找出飽和點（這時不看延遲門檻，看每秒處理幾個請求）

export const options = {
  stages: SMOKE
    ? [{ duration: '10s', target: 20 }, { duration: '20s', target: 20 }, { duration: '10s', target: 0 }]
    : [{ duration: '30s', target: 20 }, { duration: '1m', target: 50 }, { duration: '30s', target: 100 }, { duration: '20s', target: 0 }],
  thresholds: {
    http_req_failed: ['rate<0.01'],                                  // 失敗率低於 1%
    checks: ['rate>0.99'],
    'http_req_duration{name:competitions}': ['p(95)<250', 'p(99)<500'],
    'http_req_duration{name:wall}': ['p(95)<250', 'p(99)<500'],
    'http_req_duration{name:people}': ['p(95)<250', 'p(99)<500'],     // 每次都重算一次排序，是最重的一支
    'http_req_duration{name:conversations}': ['p(95)<250', 'p(99)<500'],
  },
  summaryTrendStats: ['avg', 'med', 'p(90)', 'p(95)', 'p(99)', 'max'],
};

export function setup() {
  const tokens = [];
  for (let n = 1; n <= 20; n++) {
    const r = http.post(`${BASE}/auth/login`, JSON.stringify({ account: `student${String(n).padStart(3, '0')}@example.edu`, password: __ENV.DEMO_PASSWORD }),
      { headers: { 'Content-Type': 'application/json' }, tags: { name: 'login' } });
    if (r.status !== 200) throw new Error(`登入失敗（HTTP ${r.status}）：請確認 DEMO_PASSWORD 和後端的 APP_DEMO_PASSWORD 相同`);
    tokens.push(r.json('token'));
  }
  return { tokens };
}

export default function ({ tokens }) {
  const headers = { Authorization: `Bearer ${tokens[(__VU - 1) % tokens.length]}` };
  const get = (name, path) => check(http.get(`${BASE}${path}`, { headers, tags: { name } }), { [`${name} 回 200`]: (r) => r.status === 200 });
  group('逛一輪', () => {
    get('competitions', '/competitions?status=open');
    get('wall', '/cases/wall');
    get('people', '/people');
    get('conversations', '/conversations');
  });
  if (THINK > 0) sleep(THINK);
}
