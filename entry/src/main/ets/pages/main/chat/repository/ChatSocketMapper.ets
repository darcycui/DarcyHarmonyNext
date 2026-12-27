/**
 * ChatSocketMapper - STOMP 聊天协议纯逻辑映射
 *
 * 不依赖系统 API，可本地单测。与服务端约定对齐 KMP：
 *   - 私聊 SEND 帧头携带 Double Ratchet 协商字段与 url=/private
 *   - 已读状态 SEND 帧头 url=/private/readStatus
 */
import { STOMPMessage } from 'library_network/src/main/ets/network/models/request/STOMPMessage'
import { MessageReadStatusRequest } from 'library_network/src/main/ets/network/models/request/MessageReadStatusRequest'
import { StompTimeUtil } from 'library_network/src/main/ets/utils/StompTimeUtil'
import { MessageKey } from 'library_crypto/src/main/ets/x3dh/model/MessageKey'

export class ChatSocketMapper {
  /** 构建私聊 SEND 帧头（仅协商字段，密钥材料不上行） */
  static buildHeaders(messageKey: MessageKey): Record<string, string> {
    const headers: Record<string, string> = {}
    headers['fromUserId'] = messageKey.fromUserId.toString()
    headers['toUserId'] = messageKey.toUserId.toString()
    headers['dhPublicKey'] = messageKey.dhPublicKey
    headers['N_KEY'] = messageKey.nKey.toString()
    headers['PN_KEY'] = messageKey.pnKey.toString()
    headers['url'] = messageKey.url
    return headers
  }

  /** 收到的消息是否属于当前会话（任一方向命中即可） */
  static shouldAccept(message: STOMPMessage, localUserId: number, targetId: number): boolean {
    return message.senderId === targetId || message.receiverId === targetId
  }

  /**
   * 构建出站 STOMPMessage（content 由调用方传入已 E2E 加密后的密文）
   * @param currentUserName 当前用户 username（服务端按 JWT username 路由）
   * @param targetName 接收方 username（服务端按 JWT username 路由）
   */
  static createOutgoingMessage(currentUserId: number, targetId: number, currentUserName: string,
    targetName: string, content: string, msgId: string, messageKey: MessageKey): STOMPMessage {
    return new STOMPMessage({
      senderName: currentUserName,
      receiverName: targetName,
      content: content,
      msgId: msgId,
      senderId: currentUserId,
      receiverId: targetId,
      msgType: 'TEXT',
      sendTime: StompTimeUtil.formatSendTime(Date.now()),
      dhPublicKey: messageKey.dhPublicKey,
      nKey: messageKey.nKey,
      pnKey: messageKey.pnKey
    })
  }

  /**
   * 构建已读状态请求（字段映射对齐 KMP WebsocketRepository.sendMessageReadStatus）
   * fromUserName/targetName 来自 STOMPMessage 的 username 字段。
   */
  static toReadStatusRequest(message: STOMPMessage, localUserId: number): MessageReadStatusRequest {
    return new MessageReadStatusRequest({
      userId: localUserId,
      fromUserName: message.receiverName,
      targetId: message.senderId,
      targetName: message.senderName,
      msgIds: [message.msgId],
      conversationId: 1,
      conversationType: 1,
      clientType: '',
      deviceId: ''
    })
  }

  /** 构建已读状态 SEND 帧头 */
  static toReadStatusHeaders(localUserId: number, remoteUserId: number): Record<string, string> {
    const headers: Record<string, string> = {}
    headers['fromUserId'] = localUserId.toString()
    headers['toUserId'] = remoteUserId.toString()
    headers['url'] = '/private/readStatus'
    return headers
  }
}
