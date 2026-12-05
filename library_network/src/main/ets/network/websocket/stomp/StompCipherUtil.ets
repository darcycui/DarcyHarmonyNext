/**
 * STOMP 帧体传输加解密工具
 *
 * 与服务端约定（对齐 KMP JsonCryptoHelper.encryptWebsocketJson）：
 *   AAD = "WS:" + stripUrlToPath(url)，url 取自帧头 url（如 /private、/private/readStatus）
 *   密钥 = 登录/注册后与服务端 DH 协商的共享密钥（ServerDHSecretManager，hex）
 *   密文 = hex([IV(12B) + AES-256-GCM 密文 + AuthTag(16B)])
 */
import { ArrayUtil, HexUtil, Log } from 'static_library_common'
import { AADs, ServerDHSecretManager, TransportCipherUtil } from 'library_crypto'
import { UrlUtil } from '../../../utils/UrlUtil'

export class StompCipherUtil {
  /**
   * 构建帧体加密 AAD
   * @param url 帧头 url（可为完整地址，仅保留路径参与 AAD）
   */
  static buildAad(url: string): string {
    return AADs.AAD_PREFIX_WS + UrlUtil.stripUrlToPath(url)
  }

  /**
   * 加密帧体
   * @param plainBody 明文 JSON
   * @param url 帧头 url
   * @returns 密文 hex；密钥未就绪、空明文或异常时返回空字符串
   */
  static encryptBody(plainBody: string, url: string): string {
    try {
      if (plainBody.length === 0) {
        return ''
      }
      if (!ServerDHSecretManager.isSecretReady()) {
        Log.warn('[StompCipherUtil] encryptBody: 服务端共享密钥未就绪，无法加密')
        return ''
      }
      const key: Uint8Array = HexUtil.hexToBytes(ServerDHSecretManager.getDHSecretSync())
      const iv: Uint8Array = TransportCipherUtil.getIV()
      if (key.length === 0 || iv.length === 0) {
        return ''
      }
      const encrypted: Uint8Array = TransportCipherUtil.encryptSync(
        ArrayUtil.stringToBytes(plainBody), key, iv, ArrayUtil.stringToBytes(StompCipherUtil.buildAad(url)))
      if (encrypted.length === 0) {
        return ''
      }
      return HexUtil.bytesToHex(encrypted)
    } catch (error) {
      Log.error(`[StompCipherUtil] encryptBody 异常: ${JSON.stringify(error)}`)
      return ''
    }
  }

  /**
   * 解密帧体
   * @param encryptedHex 密文 hex
   * @param url 帧头 url
   * @returns 明文；密钥未就绪、空密文或异常时返回空字符串
   */
  static decryptBody(encryptedHex: string, url: string): string {
    try {
      if (encryptedHex.length === 0) {
        return ''
      }
      if (!ServerDHSecretManager.isSecretReady()) {
        Log.warn('[StompCipherUtil] decryptBody: 服务端共享密钥未就绪，无法解密')
        return ''
      }
      const key: Uint8Array = HexUtil.hexToBytes(ServerDHSecretManager.getDHSecretSync())
      if (key.length === 0) {
        return ''
      }
      const plain: Uint8Array = TransportCipherUtil.decryptSync(
        HexUtil.hexToBytes(encryptedHex), key, ArrayUtil.stringToBytes(StompCipherUtil.buildAad(url)))
      if (plain.length === 0) {
        return ''
      }
      return ArrayUtil.bytesToString(plain)
    } catch (error) {
      Log.error(`[StompCipherUtil] decryptBody 异常: ${JSON.stringify(error)}`)
      return ''
    }
  }
}
