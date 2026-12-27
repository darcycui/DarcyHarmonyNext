import { describe, it, expect } from '@ohos/hypium'
import { ChatSocketMapper } from '../main/ets/pages/main/chat/repository/ChatSocketMapper'
import { MessageKey } from 'library_crypto/src/main/ets/x3dh/model/MessageKey'
import { STOMPMessage } from 'library_network/src/main/ets/network/models/request/STOMPMessage'
import { StompTimeUtil } from 'library_network/src/main/ets/utils/StompTimeUtil'

function buildMessageKey(): MessageKey {
  return new MessageKey(1, 2, 'dh-key', 'msg-key', 'mac-key', 'iv-key', 7, 3, '/private')
}

export default function chatSocketMapperTest() {
  describe('chatSocketMapper', () => {
    it('build_headers_should_contain_only_negotiation_fields', 0, () => {
      const headers: Record<string, string> = ChatSocketMapper.buildHeaders(buildMessageKey())
      expect(headers['fromUserId']).assertEqual('1')
      expect(headers['toUserId']).assertEqual('2')
      expect(headers['dhPublicKey']).assertEqual('dh-key')
      expect(headers['N_KEY']).assertEqual('7')
      expect(headers['PN_KEY']).assertEqual('3')
      expect(headers['url']).assertEqual('/private')
      expect(headers['messageKey']).assertUndefined()
      expect(headers['macKey']).assertUndefined()
      expect(headers['iv']).assertUndefined()
    })

    it('should_accept_should_match_both_directions_of_the_pair', 0, () => {
      const incoming: STOMPMessage = new STOMPMessage({ senderId: 2, receiverId: 1 })
      expect(ChatSocketMapper.shouldAccept(incoming, 1, 2)).assertTrue()
      const outgoing: STOMPMessage = new STOMPMessage({ senderId: 1, receiverId: 2 })
      expect(ChatSocketMapper.shouldAccept(outgoing, 1, 2)).assertTrue()
      const unrelated: STOMPMessage = new STOMPMessage({ senderId: 9, receiverId: 8 })
      expect(ChatSocketMapper.shouldAccept(unrelated, 1, 2)).assertFalse()
    })

    it('create_outgoing_message_should_fill_ratchet_fields', 0, () => {
      const messageKey: MessageKey = buildMessageKey()
      const message: STOMPMessage = ChatSocketMapper.createOutgoingMessage(
        1, 2, 'alice', 'bob', 'encrypted-content', 'msg-1', messageKey)
      expect(message.senderId).assertEqual(1)
      expect(message.receiverId).assertEqual(2)
      expect(message.senderName).assertEqual('alice')
      expect(message.receiverName).assertEqual('bob')
      expect(message.msgId).assertEqual('msg-1')
      expect(message.msgType).assertEqual('TEXT')
      expect(message.dhPublicKey).assertEqual('dh-key')
      expect(message.nKey).assertEqual(7)
      expect(message.pnKey).assertEqual(3)
      expect(message.content).assertEqual('encrypted-content')
      expect(message.sendTime.length).assertEqual(23)
      expect(StompTimeUtil.parseSendTime(message.sendTime) > 0).assertTrue()
    })

    it('to_read_status_request_should_mirror_kmp_mapping', 0, () => {
      const message: STOMPMessage = new STOMPMessage({
        senderId: 2, receiverId: 1, senderName: 'bob', receiverName: 'alice', msgId: 'msg-1'
      })
      const request = ChatSocketMapper.toReadStatusRequest(message, 1)
      expect(request.userId).assertEqual(1)
      expect(request.targetId).assertEqual(2)
      expect(request.fromUserName).assertEqual('alice')
      expect(request.targetName).assertEqual('bob')
      expect(request.msgIds.length).assertEqual(1)
      expect(request.msgIds[0]).assertEqual('msg-1')
      expect(request.conversationType).assertEqual(1)
      expect(request.conversationId).assertEqual(1)
    })

    it('to_read_status_headers_should_use_read_status_url', 0, () => {
      const headers: Record<string, string> = ChatSocketMapper.toReadStatusHeaders(1, 2)
      expect(headers['fromUserId']).assertEqual('1')
      expect(headers['toUserId']).assertEqual('2')
      expect(headers['url']).assertEqual('/private/readStatus')
    })
  })
}
