import { describe, it, expect } from '@ohos/hypium'
import { MessageContentCipher } from '../../../../Index'
import { MessageKey } from '../../../main/ets/x3dh/model/MessageKey'

function hex(bytes: number[]): string {
  let result: string = ''
  for (let i = 0; i < bytes.length; i++) {
    const part: string = bytes[i].toString(16)
    result += part.length === 1 ? `0${part}` : part
  }
  return result
}

function buildMessageKey(): MessageKey {
  const keyBytes: number[] = []
  const macBytes: number[] = []
  const ivBytes: number[] = []
  for (let i = 0; i < 32; i++) {
    keyBytes.push(i)
    macBytes.push(0xFF - i)
  }
  for (let i = 0; i < 12; i++) {
    ivBytes.push(0x50 + i)
  }
  return new MessageKey(1, 2, 'dh-public-key', hex(keyBytes), hex(macBytes), hex(ivBytes), 7, 3, '/private')
}

export default function messageContentCipherTest() {
  describe('MessageContentCipherTest', () => {
    it('encrypt_then_decrypt_should_restore_content', 0, () => {
      const messageKey: MessageKey = buildMessageKey()
      const content: string = '你好 hello 123'
      const encrypted: string = MessageContentCipher.encryptContent(content, 'msg-1', messageKey)
      expect(encrypted.length > 0).assertTrue()
      const decrypted: string = MessageContentCipher.decryptContent(encrypted, 'msg-1', messageKey)
      expect(decrypted).assertEqual(content)
    })

    it('encrypted_hex_length_should_match_hmac_cipher_tag_format', 0, () => {
      const messageKey: MessageKey = buildMessageKey()
      // UTF-8 '你好' = 6 字节；输出 = [HMAC32 + 密文6 + tag16]，hex 长度 = 54*2
      const encrypted: string = MessageContentCipher.encryptContent('你好', 'msg-2', messageKey)
      expect(encrypted.length).assertEqual((32 + 6 + 16) * 2)
    })

    it('decrypt_with_wrong_msg_id_should_fail', 0, () => {
      const messageKey: MessageKey = buildMessageKey()
      const encrypted: string = MessageContentCipher.encryptContent('secret', 'msg-3', messageKey)
      // AAD 不一致，HMAC 校验失败 → 空字符串
      expect(MessageContentCipher.decryptContent(encrypted, 'msg-other', messageKey)).assertEqual('')
    })

    it('decrypt_with_wrong_mac_key_should_fail', 0, () => {
      const messageKey: MessageKey = buildMessageKey()
      const encrypted: string = MessageContentCipher.encryptContent('secret', 'msg-4', messageKey)
      const wrongKey: MessageKey = buildMessageKey()
      wrongKey.macKey = hex(new Array<number>(32).fill(0xAA))
      expect(MessageContentCipher.decryptContent(encrypted, 'msg-4', wrongKey)).assertEqual('')
    })

    it('encrypt_with_empty_message_key_should_return_empty', 0, () => {
      const emptyKey: MessageKey = new MessageKey()
      expect(MessageContentCipher.encryptContent('secret', 'msg-5', emptyKey)).assertEqual('')
    })

    it('decrypt_with_invalid_hex_should_return_empty', 0, () => {
      const messageKey: MessageKey = buildMessageKey()
      expect(MessageContentCipher.decryptContent('not-a-hex-string', 'msg-6', messageKey)).assertEqual('')
    })
  })
}
