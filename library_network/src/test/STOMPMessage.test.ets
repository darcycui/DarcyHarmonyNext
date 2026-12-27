import { describe, it, expect } from '@ohos/hypium'
import { STOMPMessage } from '../main/ets/network/models/request/STOMPMessage'
import { MessageReadStatusRequest } from '../main/ets/network/models/request/MessageReadStatusRequest'
import { StompTimeUtil } from '../main/ets/utils/StompTimeUtil'

export default function stompMessageTest() {
  describe('stompMessage', () => {
    it('parse_should_accept_lowercase_nkey_from_server', 0, () => {
      const plain: string = '{"msgId":"m-1","senderId":1,"receiverId":2,"senderName":"alice","receiverName":"bob","content":"c","msgType":"TEXT","sendTime":"2026-01-02 03:04:05.006","dhPublicKey":"dh","nkey":5,"pnKey":6}'
      const message: STOMPMessage | undefined = STOMPMessage.parse(plain)
      expect(message !== undefined).assertTrue()
      expect(message!.msgId).assertEqual('m-1')
      expect(message!.nKey).assertEqual(5)
      expect(message!.pnKey).assertEqual(6)
      expect(message!.sendTime).assertEqual('2026-01-02 03:04:05.006')
    })

    it('parse_should_accept_uppercase_nkey', 0, () => {
      const message: STOMPMessage | undefined = STOMPMessage.parse('{"msgId":"m-2","nKey":7,"pnKey":8}')
      expect(message !== undefined).assertTrue()
      expect(message!.nKey).assertEqual(7)
      expect(message!.pnKey).assertEqual(8)
    })

    it('parse_invalid_json_should_return_undefined', 0, () => {
      expect(STOMPMessage.parse('not-json')).assertUndefined()
    })

    it('default_send_time_should_be_parseable_by_server_format', 0, () => {
      const message: STOMPMessage = new STOMPMessage()
      expect(message.sendTime.length).assertEqual(23)
      expect(StompTimeUtil.parseSendTime(message.sendTime) > 0).assertTrue()
    })

    it('read_status_request_conversation_id_should_default_to_one', 0, () => {
      const request: MessageReadStatusRequest = new MessageReadStatusRequest()
      expect(request.conversationId).assertEqual(1)
      const custom: MessageReadStatusRequest = new MessageReadStatusRequest({
        userId: 1,
        targetId: 2,
        fromUserName: 'alice',
        targetName: 'bob',
        msgIds: ['m-1'],
        conversationId: 2,
        conversationType: 1,
        clientType: '',
        deviceId: ''
      })
      expect(custom.conversationId).assertEqual(2)
    })
  })
}
