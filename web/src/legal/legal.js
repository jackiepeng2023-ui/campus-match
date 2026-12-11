// 隱私權政策、服務條款、開源授權：文字放在伺服器（backend/src/main/resources/legal/legal.json），
// 網頁與 App 都從 GET /api/v1/meta/legal 拿同一份，兩邊的文字因此相同。這一頁載入一次就留著。
import { ref } from 'vue'
import { get } from '../api'

export const legal = ref(null)
let pending = null
export function loadLegal() {
  if (legal.value) return Promise.resolve(legal.value)
  if (!pending) pending = get('/meta/legal').then(j => (legal.value = j)).catch(e => { pending = null; throw e })
  return pending
}
