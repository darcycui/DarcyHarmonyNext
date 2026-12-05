import { describe, it, expect, beforeAll, afterAll } from '@ohos/hypium'
import { StompCipherUtil } from '../../../main/ets/network/websocket/stomp/StompCipherUtil'
import { ServerDHSecretManager } from 'library_crypto'

function secretHex(): string {
  let result: string = ''
  for (let i = 0; i < 32; i++) {
    const part: string = i.toString(16)
    result += part.length === 1 ? `0${part}` : part
  }
  return result
}

export default function stompCipherUtilInstrumentedTest() {
  describe('StompCipherUtilInstrumentedTest', () => {
    beforeAll(async () => {
      await ServerDHSecretManager.setDHSecret(secretHex())
    })

    afterAll(async () => {
      await ServerDHSecretManager.clearDHSecret()
    })

    it('encrypt_then_decrypt_should_restore_plain_body', 0, () => {
      const body: string = `{"content":"hello","timestamp":${Date.now()}}`
      const encrypted: string = StompCipherUtil.encryptBody(body, '/private')
      expect(encrypted.length > 0).assertTrue()
      expect(StompCipherUtil.decryptBody(encrypted, '/private')).assertEqual(body)
    })

    it('encrypted_hex_length_should_match_iv_cipher_tag_format', 0, () => {
      // 明文 'a' 1 字节；[IV12 + 密文1 + Tag16] = 29 字节 → 58 hex
      const encrypted: string = StompCipherUtil.encryptBody('a', '/private')
      expect(encrypted.length).assertEqual((12 + 1 + 16) * 2)
    })

    it('decrypt_with_different_url_should_fail', 0, () => {
      const encrypted: string = StompCipherUtil.encryptBody('{"a":1}', '/private')
      expect(StompCipherUtil.decryptBody(encrypted, '/private/readStatus')).assertEqual('')
    })

    it('encrypt_after_clear_secret_should_return_empty', 0, async () => {
      await ServerDHSecretManager.clearDHSecret()
      expect(StompCipherUtil.encryptBody('{"a":1}', '/private')).assertEqual('')
      await ServerDHSecretManager.setDHSecret(secretHex())
    })

    it('encrypt_empty_body_should_return_empty', 0, () => {
      expect(StompCipherUtil.encryptBody('', '/private')).assertEqual('')
    })
  })
}
