/**
 * SendChatMessageUseCase - 发送聊天消息业务用例
 *
 * 架构流向：
 *   ChatEntryViewModel → SendChatMessageUseCase → ChatRepository
 */
import { BaseUseCase } from 'static_library_common';
import { MessageKey } from 'library_crypto/src/main/ets/x3dh/model/MessageKey';
import { ChatItem } from '../../../../models/ui/im/ChatItem';
import { ChatRepository } from '../repository/ChatRepository';

/**
 * 发送聊天消息入参
 */
export interface SendChatMessageParams {
  /** 当前登录用户 ID */
  currentUserId: number;
  /** 聊天对象用户 ID */
  targetId: number;
  /** 当前登录用户展示名 */
  currentUserName: string;
  /** 消息内容 */
  message: string;
  /** 消息 ID（与 STOMP 帧保持一致） */
  msgId: string;
  /** Double Ratchet 派生的消息密钥 */
  messageKey: MessageKey;
}

export class SendChatMessageUseCase extends BaseUseCase<SendChatMessageParams, ChatItem> {
  private repository: ChatRepository;

  constructor(repository: ChatRepository) {
    super();
    this.repository = repository;
  }

  async execute(params: SendChatMessageParams): Promise<ChatItem> {
    if (params.currentUserId <= 0) {
      throw new Error('当前用户未登录');
    }
    if (params.targetId <= 0) {
      throw new Error('聊天对象无效');
    }
    if (!params.message || params.message.trim().length === 0) {
      throw new Error('消息内容不能为空');
    }

    return this.repository.sendMessage(
      params.currentUserId,
      params.targetId,
      params.currentUserName,
      params.message.trim(),
      params.msgId,
      params.messageKey
    );
  }
}
