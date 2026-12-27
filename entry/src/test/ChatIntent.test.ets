import { describe, it, expect } from '@ohos/hypium'
import {
  ConnectChatSocketIntent,
  LoadChatMessagesIntent,
  SendChatMessageIntent
} from '../main/ets/pages/main/chat/intent/ChatIntent'

export default function chatIntentTest() {
  describe('chatIntent', () => {
    it('load_intent_should_carry_display_name_and_username', 0, () => {
      const intent: LoadChatMessagesIntent = new LoadChatMessagesIntent(2, '显示名', 'bob')
      expect(intent.targetId).assertEqual(2)
      expect(intent.targetName).assertEqual('显示名')
      expect(intent.targetUsername).assertEqual('bob')
    })

    it('send_intent_should_carry_display_name_and_username', 0, () => {
      const intent: SendChatMessageIntent = new SendChatMessageIntent('hi', 2, '显示名', 'bob')
      expect(intent.message).assertEqual('hi')
      expect(intent.targetId).assertEqual(2)
      expect(intent.targetName).assertEqual('显示名')
      expect(intent.targetUsername).assertEqual('bob')
    })

    it('connect_intent_should_carry_display_name_and_username', 0, () => {
      const intent: ConnectChatSocketIntent = new ConnectChatSocketIntent(2, '显示名', 'bob')
      expect(intent.targetId).assertEqual(2)
      expect(intent.targetName).assertEqual('显示名')
      expect(intent.targetUsername).assertEqual('bob')
    })
  })
}
