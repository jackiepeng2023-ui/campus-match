// 啟動：先決定語言、載入字典，再載入整個程式（各檔案一載入就會用到字典；見 i18n.js）
import { initLocale } from './i18n'
initLocale().then(() => import('./boot.js'))
