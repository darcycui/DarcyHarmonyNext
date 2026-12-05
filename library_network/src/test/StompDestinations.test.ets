import { describe, it, expect } from '@ohos/hypium'
import { StompDestinations } from '../main/ets/network/websocket/stomp/StompDestinations'
import { STOMPMessage } from '../main/ets/network/models/request/STOMPMessage'

export default function stompDestinationsTest() {
  describe('stompDestinations', () => {
    it('destinations_should_match_server_contract', 0, () => {
      expect(StompDestinations.SEND_PRIVATE).assertEqual('/app/sendPrivateMessage')
      expect(StompDestinations.SEND_MESSAGE_READ_STATUS).assertEqual('/app/markMessageRead')
      expect(StompDestinations.RECEIVE_PRIVATE).assertEqual('/user/queue/message')
      expect(StompDestinations.RECEIVE_TOPIC).assertEqual('/topic/message')
      expect(StompDestinations.RECEIVE_MESSAGE_READ_STATUS).assertEqual('/user/queue/message/read')
    })

    it('stomp_message_should_roundtrip_through_json', 0, () => {
      const message: STOMPMessage = new STOMPMessage({
        senderName: 'alice',
        receiverName: 'bob',
        content: 'hello',
        msgId: 'msg-1',
        senderId: 1,
        receiverId: 2,
        msgType: 'TEXT',
        sendTime: '1700000000000',
        isRead: false,
        isRecalled: false,
        dhPublicKey: 'dh-key',
        nKey: 7,
        pnKey: 3
      })
      const parsed: STOMPMessage = JSON.parse(JSON.stringify(message)) as STOMPMessage
      expect(parsed.msgId).assertEqual('msg-1')
      expect(parsed.senderId).assertEqual(1)
      expect(parsed.receiverId).assertEqual(2)
      expect(parsed.dhPublicKey).assertEqual('dh-key')
      expect(parsed.nKey).assertEqual(7)
      expect(parsed.pnKey).assertEqual(3)
      expect(parsed.sendTime).assertEqual('1700000000000')
    })

    it('stomp_message_defaults_should_be_stable', 0, () => {
      const message: STOMPMessage = new STOMPMessage()
      expect(message.msgType).assertEqual('TEXT')
      expect(message.isRead).assertFalse()
      expect(message.isRecalled).assertFalse()
      expect(message.content).assertEqual('')
    })
  })
}
