/**
 * ChatSocketCodec - STOMP 帧编解码
 *
 * 负责传输层加解密（StompCipherUtil）与 JSON 序列化/反序列化；
 * E2E 内容加解密由 ViewModel 在拿到 Double Ratchet MessageKey 后处理。
 */
import { Log } from 'static_library_common'
import { StompIncomingMessage } from 'library_network'
import { STOMPMessage } from 'library_network'
import { MessageReadStatusResponse } from 'library_network'
import { MessageReadStatusRequest } from 'library_network'
import { StompCipherUtil } from 'library_network'

export interface IChatSocketCodec {
  decodeMessage(frame: StompIncomingMessage): STOMPMessage | undefined
  decodeReadStatus(frame: StompIncomingMessage): MessageReadStatusResponse | undefined
  encodeSendBody(message: STOMPMessage, headers: Record<string, string>): string
  encodeReadStatusBody(request: MessageReadStatusRequest, headers: Record<string, string>): string
}

export class ChatSocketCodec implements IChatSocketCodec {
  decodeMessage(frame: StompIncomingMessage): STOMPMessage | undefined {
    try {
      const url: string = frame.headers['url'] ?? ''
      const plain: string = StompCipherUtil.decryptBody(frame.body, url)
      if (plain.length === 0) {
        Log.error('[ChatSocketCodec] decodeMessage: 帧体解密失败')
        return undefined
      }
      const message: STOMPMessage | undefined = STOMPMessage.parse(plain)
      if (message === undefined) {
        Log.error('[ChatSocketCodec] decodeMessage: JSON 解析失败')
      }
      return message
    } catch (error) {
      Log.error(`[ChatSocketCodec] decodeMessage 异常: ${JSON.stringify(error)}`)
      return undefined
    }
  }

  decodeReadStatus(frame: StompIncomingMessage): MessageReadStatusResponse | undefined {
    try {
      const url: string = frame.headers['url'] ?? ''
      const plain: string = StompCipherUtil.decryptBody(frame.body, url)
      if (plain.length === 0) {
        Log.error('[ChatSocketCodec] decodeReadStatus: 帧体解密失败')
        return undefined
      }
      return JSON.parse(plain) as MessageReadStatusResponse
    } catch (error) {
      Log.error(`[ChatSocketCodec] decodeReadStatus 异常: ${JSON.stringify(error)}`)
      return undefined
    }
  }

  encodeSendBody(message: STOMPMessage, headers: Record<string, string>): string {
    const url: string = headers['url'] ?? ''
    return StompCipherUtil.encryptBody(JSON.stringify(message), url)
  }

  encodeReadStatusBody(request: MessageReadStatusRequest, headers: Record<string, string>): string {
    const url: string = headers['url'] ?? ''
    return StompCipherUtil.encryptBody(JSON.stringify(request), url)
  }
}
