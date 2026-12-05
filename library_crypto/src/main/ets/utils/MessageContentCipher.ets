/**
 * 消息内容加解密工具（E2E）
 *
 * 与服务端约定：AAD = "/private/" + msgId；
 * 输出格式沿用 MessageCipher：[HMAC-SHA256(32B)] + [AES-GCM 密文 + AuthTag(16B)]，整体转 hex。
 */
import { ArrayUtil, HexUtil, Log } from 'static_library_common'
import { MessageCipher } from './MessageCipher'
import { MessageKey } from '../x3dh/model/MessageKey'

export class MessageContentCipher {
  /**
   * 加密消息内容
   * @param content 明文
   * @param msgId 消息 ID（参与 AAD）
   * @param messageKey Double Ratchet 派生的消息密钥（messageKey/macKey/iv 均为 hex）
   * @returns 密文 hex；失败返回空字符串
   */
  static encryptContent(content: string, msgId: string, messageKey: MessageKey): string {
    try {
      const key: Uint8Array = HexUtil.hexToBytes(messageKey.messageKey)
      const macKey: Uint8Array = HexUtil.hexToBytes(messageKey.macKey)
      const iv: Uint8Array = HexUtil.hexToBytes(messageKey.iv)
      if (key.length === 0 || macKey.length === 0 || iv.length === 0) {
        Log.warn('[MessageContentCipher] encryptContent: 消息密钥为空，跳过加密')
        return ''
      }
      const aad: string = `/private/${msgId}`
      const encrypted: Uint8Array = MessageCipher.encryptSync(
        ArrayUtil.stringToBytes(content), key, iv, ArrayUtil.stringToBytes(aad), macKey)
      if (encrypted.length === 0) {
        return ''
      }
      return HexUtil.bytesToHex(encrypted)
    } catch (error) {
      Log.error(`[MessageContentCipher] encryptContent 异常: ${JSON.stringify(error)}`)
      return ''
    }
  }

  /**
   * 解密消息内容
   * @param encryptedHex 密文 hex
   * @param msgId 消息 ID（参与 AAD）
   * @param messageKey Double Ratchet 派生的消息密钥（messageKey/macKey/iv 均为 hex）
   * @returns 明文；失败返回空字符串
   */
  static decryptContent(encryptedHex: string, msgId: string, messageKey: MessageKey): string {
    try {
      if (encryptedHex.length === 0) {
        return ''
      }
      const key: Uint8Array = HexUtil.hexToBytes(messageKey.messageKey)
      const macKey: Uint8Array = HexUtil.hexToBytes(messageKey.macKey)
      const iv: Uint8Array = HexUtil.hexToBytes(messageKey.iv)
      if (key.length === 0 || macKey.length === 0 || iv.length === 0) {
        Log.warn('[MessageContentCipher] decryptContent: 消息密钥为空，跳过解密')
        return ''
      }
      const aad: string = `/private/${msgId}`
      const plain: Uint8Array = MessageCipher.decryptSync(
        HexUtil.hexToBytes(encryptedHex), key, iv, ArrayUtil.stringToBytes(aad), macKey)
      if (plain.length === 0) {
        return ''
      }
      return ArrayUtil.bytesToString(plain)
    } catch (error) {
      Log.error(`[MessageContentCipher] decryptContent 异常: ${JSON.stringify(error)}`)
      return ''
    }
  }
}
