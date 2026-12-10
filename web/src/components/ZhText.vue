<script>
// 把包在裡面的內容用中文原文顯示（3.1 第 5 批，D116）。
// 用在同意條款：英文介面看到的是參考用的翻譯，以中文版為準，所以要能在同一個位置切回中文原文來看。
// on=false 時照目前的語言顯示。裡面只放一般的文字與表單元件；子元件自己的文字不受影響。
import { withChinese } from '../i18n'
export default {
  props: { on: { type: Boolean, default: false } },
  setup(props, { slots }) { return () => props.on ? withChinese(() => slots.default?.()) : slots.default?.() },
}
</script>
