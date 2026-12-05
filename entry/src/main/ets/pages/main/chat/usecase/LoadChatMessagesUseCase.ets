/**
 * LoadChatMessagesUseCase - 加载聊天消息业务用例
 *
 * 架构流向：
 *   ChatEntryViewModel → LoadChatMessagesUseCase → ChatRepository
 */
import { BaseUseCase } from 'static_library_common';
import { ChatItem } from '../../../../models/ui/im/ChatItem';
import { ChatRepository } from '../repository/ChatRepository';

/**
 * 加载聊天消息入参
 */
export interface LoadChatMessagesParams {
  /** 当前登录用户 ID */
  currentUserId: number;
  /** 聊天对象用户 ID */
  targetId: number;
  /** 当前登录用户展示名 */
  currentUserName: string;
  /** 聊天对象展示名 */
  targetName: string;
}

export class LoadChatMessagesUseCase extends BaseUseCase<LoadChatMessagesParams, ChatItem[]> {
  private repository: ChatRepository;

  constructor(repository: ChatRepository) {
    super();
    this.repository = repository;
  }

  async execute(params: LoadChatMessagesParams): Promise<ChatItem[]> {
    if (params.currentUserId <= 0) {
      throw new Error('当前用户未登录');
    }
    if (params.targetId <= 0) {
      throw new Error('聊天对象无效');
    }

    return this.repository.fetchMessages(
      params.currentUserId,
      params.targetId,
      params.currentUserName,
      params.targetName
    );
  }
}
