import { describe, it, expect, beforeAll, afterAll } from '@ohos/hypium'
import { ChatSocketCodec } from '../../../main/ets/pages/main/chat/repository/ChatSocketCodec'
import { STOMPMessage } from 'library_network'
import { StompIncomingMessage } from 'library_network'
import { StompCipherUtil } from 'library_network'
import { ServerDHSecretManager } from 'library_crypto'
import { MessageKey } from 'library_crypto/src/main/ets/x3dh/model/MessageKey'
import { MessageContentCipher } from 'library_crypto'

function fixedHex(length: number, offset: number): string {
  let result: string = ''
  for (let i = 0; i < length; i++) {
    const part: string = ((i + offset) & 0xFF).toString(16)
    result += part.length === 1 ? `0${part}` : part
  }
  return result
}

function buildMessageKey(): MessageKey {
  return new MessageKey(1, 2, 'dh', fixedHex(32, 0), fixedHex(32, 128), fixedHex(12, 64), 7, 3, '/private')
}

export default function chatSocketCodecTest() {
  describe('ChatSocketCodecTest', () => {
    beforeAll(async () => {
      await ServerDHSecretManager.setDHSecret(fixedHex(32, 0))
    })

    afterAll(async () => {
      await ServerDHSecretManager.clearDHSecret()
    })

    it('codec_should_roundtrip_message_with_transport_and_e2e_cipher', 0, () => {
      const codec: ChatSocketCodec = new ChatSocketCodec()
      const messageKey: MessageKey = buildMessageKey()
      const plainContent: string = '你好，STOMP'
      const e2eContent: string = MessageContentCipher.encryptContent(plainContent, 'msg-1', messageKey)
      expect(e2eContent.length > 0).assertTrue()
      const message: STOMPMessage = new STOMPMessage({
        senderId: 1, receiverId: 2, msgId: 'msg-1', content: e2eContent, dhPublicKey: 'dh', nKey: 7, pnKey: 3
      })
      const headers: Record<string, string> = {}
      headers['url'] = '/private'
      const body: string = codec.encodeSendBody(message, headers)
      expect(body.length > 0).assertTrue()
      const frame: StompIncomingMessage = { command: 'MESSAGE', headers: headers, body: body }
      const decoded: STOMPMessage | undefined = codec.decodeMessage(frame)
      expect(decoded !== undefined).assertTrue()
      expect(decoded!.msgId).assertEqual('msg-1')
      const content: string = MessageContentCipher.decryptContent(decoded!.content, decoded!.msgId, messageKey)
      expect(content).assertEqual(plainContent)
    })

    it('decode_with_wrong_url_should_return_undefined', 0, () => {
      const codec: ChatSocketCodec = new ChatSocketCodec()
      const headers: Record<string, string> = {}
      headers['url'] = '/private/readStatus'
      const body: string = codec.encodeSendBody(new STOMPMessage({ msgId: 'm' }), headers)
      const wrongHeaders: Record<string, string> = {}
      wrongHeaders['url'] = '/private'
      expect(codec.decodeMessage({ command: 'MESSAGE', headers: wrongHeaders, body: body })).assertUndefined()
    })

    it('decode_should_accept_server_lowercase_nkey', 0, () => {
      const plain: string = '{"msgId":"m-nkey","content":"x","senderId":1,"receiverId":2,"nkey":5,"pnKey":6}'
      const body: string = StompCipherUtil.encryptBody(plain, '/private')
      const headers: Record<string, string> = {}
      headers['url'] = '/private'
      const decoded: STOMPMessage | undefined =
        new ChatSocketCodec().decodeMessage({ command: 'MESSAGE', headers: headers, body: body })
      expect(decoded !== undefined).assertTrue()
      expect(decoded!.nKey).assertEqual(5)
      expect(decoded!.pnKey).assertEqual(6)
    })
  })
}
