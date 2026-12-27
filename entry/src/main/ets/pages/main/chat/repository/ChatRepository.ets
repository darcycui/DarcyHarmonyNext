/**
 * ChatRepository - 聊天数据仓库
 *
 * 通过 PrivateMessageDao 读写 private_message 表中的真实消息。
 *
 * 架构流向：
 *   UseCase → ChatRepository → PrivateMessageDao → RdbStore
 */
import { BaseRepository, Log } from 'static_library_common';
import { StompTimeUtil } from 'library_network/src/main/ets/utils/StompTimeUtil';
import { DarcyIMDatabase, PrivateMessageEntity } from 'library_database';
import { MessageKey } from 'library_crypto/src/main/ets/x3dh/model/MessageKey';
import { ChatItem } from '../../../../models/ui/im/ChatItem';

/** 文本消息类型 */
const MESSAGE_TYPE_TEXT: number = 1;

export class ChatRepository extends BaseRepository {
  /**
   * 查询当前用户与目标用户之间的双向聊天消息
   *
   * @param currentUserId - 当前登录用户 ID
   * @param targetId - 聊天对象用户 ID
   * @param currentUserName - 当前登录用户展示名
   * @param targetName - 聊天对象展示名
   * @returns 按时间升序排列的聊天消息列表
   */
  async fetchMessages(currentUserId: number, targetId: number, currentUserName: string,
    targetName: string): Promise<ChatItem[]> {
    return this.safeCall(async () => {
      const dao = await DarcyIMDatabase.getInstance().getPrivateMessageDao();
      const sentMessages: PrivateMessageEntity[] = await dao.getByUserPair(currentUserId, targetId);
      const receivedMessages: PrivateMessageEntity[] = await dao.getByUserPair(targetId, currentUserId);
      const allMessages: PrivateMessageEntity[] = sentMessages.concat(receivedMessages);
      allMessages.sort((a: PrivateMessageEntity, b: PrivateMessageEntity): number => {
        return this.compareByCreatedTime(a, b);
      });
      Log.info(`[ChatRepository] 查询聊天消息: currentUserId=${currentUserId}, targetId=${targetId}, ` +
        `count=${allMessages.length}`);
      return allMessages.map((entity: PrivateMessageEntity): ChatItem => {
        return this.toChatItem(entity, currentUserId, currentUserName, targetName);
      });
    });
  }

  /**
   * 发送聊天消息并写入数据库
   *
   * @param currentUserId - 当前登录用户 ID
   * @param targetId - 聊天对象用户 ID
   * @param currentUserName - 当前登录用户展示名
   * @param message - 消息内容
   * @param msgId - 消息 ID（与 STOMP 帧保持一致）
   * @param messageKey - Double Ratchet 派生的消息密钥（落库协商字段）
   * @returns 写入成功后生成的消息
   */
  async sendMessage(currentUserId: number, targetId: number, currentUserName: string,
    message: string, msgId: string, messageKey: MessageKey): Promise<ChatItem> {
    return this.safeCall(async () => {
      const now: string = Date.now().toString();
      const entity: PrivateMessageEntity = new PrivateMessageEntity(
        0,
        msgId,
        currentUserId,
        targetId,
        message,
        MESSAGE_TYPE_TEXT,
        now,
        now,
        messageKey.dhPublicKey,
        messageKey.nKey,
        messageKey.pnKey
      );
      const dao = await DarcyIMDatabase.getInstance().getPrivateMessageDao();
      const rowId: number = await dao.insert(entity);
      entity.id = rowId;
      Log.info(`[ChatRepository] 发送聊天消息成功: rowId=${rowId}, targetId=${targetId}`);
      return this.toChatItem(entity, currentUserId, currentUserName, '');
    });
  }

  /**
   * 保存收到的消息（内容为 E2E 解密后的明文）
   */
  async saveReceivedMessage(currentUserId: number, targetId: number, currentUserName: string,
    targetName: string, message: string, msgId: string, sendTime: string): Promise<ChatItem> {
    return this.safeCall(async () => {
      const now: string = Date.now().toString();
      const createdTime: string = StompTimeUtil.normalizeToEpoch(sendTime, Date.now());
      const entity: PrivateMessageEntity = new PrivateMessageEntity(
        0,
        msgId,
        targetId,
        currentUserId,
        message,
        MESSAGE_TYPE_TEXT,
        createdTime,
        now,
        '',
        0,
        0
      );
      const dao = await DarcyIMDatabase.getInstance().getPrivateMessageDao();
      const rowId: number = await dao.insert(entity);
      entity.id = rowId;
      Log.info(`[ChatRepository] 保存收到的消息成功: rowId=${rowId}, from=${targetId}`);
      return this.toChatItem(entity, currentUserId, currentUserName, targetName);
    });
  }

  /**
   * 将数据库实体转换为 UI 模型
   */
  private toChatItem(entity: PrivateMessageEntity, currentUserId: number, currentUserName: string,
    targetName: string): ChatItem {
    const isSelf: boolean = entity.userId === currentUserId;
    let from: string = isSelf ? currentUserName : targetName;
    if (from.length === 0) {
      from = isSelf ? '我' : `用户${entity.userId}`;
    }
    return new ChatItem(entity.userId, from, entity.content, this.formatTime(entity.createdTime), isSelf);
  }

  /**
   * 按创建时间升序比较，时间无效时退化为按主键排序
   */
  private compareByCreatedTime(a: PrivateMessageEntity, b: PrivateMessageEntity): number {
    const timeA: number = Number(a.createdTime);
    const timeB: number = Number(b.createdTime);
    if (timeA > 0 && timeB > 0 && timeA !== timeB) {
      return timeA - timeB;
    }
    return a.id - b.id;
  }

  /**
   * 将数据库时间字符串格式化为页面展示时间
   */
  private formatTime(createdTime: string): string {
    if (createdTime.length === 0) {
      return new Date().toLocaleTimeString();
    }
    const timestamp: number = Number(createdTime);
    const date: Date = timestamp > 0 ? new Date(timestamp) : new Date(createdTime);
    if (date.getTime() > 0) {
      return date.toLocaleTimeString();
    }
    return createdTime;
  }
}
