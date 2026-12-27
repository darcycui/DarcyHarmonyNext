/**
 * ChatEntryViewModel - 聊天页面 ViewModel
 *
 * 架构流向：
 *   View (@ComponentV2)
 *     → ViewModel (@ObservedV2) 持有 @Trace state: ChatState
 *     → ViewModel 通过 UseCase 处理业务逻辑
 *     → Reducer 修改 @Trace 属性触发 UI 重渲染
 */
import { BaseViewModel, HexUtil, Log, UUIDUtil } from 'static_library_common';
import { UserManager } from 'library_login';
import { TokenManager, STOMPMessage, MessageReadStatusResponse } from 'library_network';
import { MessageKey } from 'library_crypto/src/main/ets/x3dh/model/MessageKey';
import { MessageContentCipher } from 'library_crypto';
import { ChatItem } from '../../../../models/ui/im/ChatItem';
import ChatState from '../state/ChatState';
import ChatReducer from '../reducer/ChatReducer';
import { ChatRepository } from '../repository/ChatRepository';
import { ChatSocketRepository, ChatSocketListener } from '../repository/ChatSocketRepository';
import { ChatSocketMapper } from '../repository/ChatSocketMapper';
import { LoadChatMessagesUseCase, LoadChatMessagesParams } from '../usecase/LoadChatMessagesUseCase';
import { SendChatMessageUseCase, SendChatMessageParams } from '../usecase/SendChatMessageUseCase';
import {
  ChatIntent,
  ConnectChatSocketIntent,
  DisconnectChatSocketIntent,
  LoadChatMessagesIntent,
  SendChatMessageIntent
} from '../intent/ChatIntent';
import { SendDoubleRatchetStepUseCase } from '../../../../x3dh/usecase/SendDoubleRatchetStepUseCase';
import { ReceiveDoubleRatchetStepUseCase } from '../../../../x3dh/usecase/ReceiveDoubleRatchetStepUseCase';
import { CreateMessageReadStatusUseCase } from '../../../../x3dh/usecase/CreateMessageReadStatusUseCase';
import { MarkMessageReadStatusUseCase } from '../../../../x3dh/usecase/MarkMessageReadStatusUseCase';

/**
 * ChatSocketListener 实现类
 *
 * ArkTS 禁止含方法的对象字面量（arkts-no-untyped-obj-literals），
 * 因此以类实现监听接口，回调函数通过构造参数注入。
 */
class ChatSocketListenerImpl implements ChatSocketListener {
  private onConnectedHandler: () => void;
  private onDisconnectedHandler: (reason: string) => void;
  private onErrorHandler: (message: string) => void;
  private onMessageHandler: (message: STOMPMessage, headers: Record<string, string>) => void;
  private onReadStatusHandler: (response: MessageReadStatusResponse) => void;
  private onSendReceiptHandler: (msgId: string) => void;

  constructor(onConnected: () => void, onDisconnected: (reason: string) => void,
    onError: (message: string) => void,
    onMessage: (message: STOMPMessage, headers: Record<string, string>) => void,
    onReadStatus: (response: MessageReadStatusResponse) => void,
    onSendReceipt: (msgId: string) => void) {
    this.onConnectedHandler = onConnected;
    this.onDisconnectedHandler = onDisconnected;
    this.onErrorHandler = onError;
    this.onMessageHandler = onMessage;
    this.onReadStatusHandler = onReadStatus;
    this.onSendReceiptHandler = onSendReceipt;
  }

  onConnected(): void {
    this.onConnectedHandler();
  }

  onDisconnected(reason: string): void {
    this.onDisconnectedHandler(reason);
  }

  onError(message: string): void {
    this.onErrorHandler(message);
  }

  onMessage(message: STOMPMessage, headers: Record<string, string>): void {
    this.onMessageHandler(message, headers);
  }

  onReadStatus(response: MessageReadStatusResponse): void {
    this.onReadStatusHandler(response);
  }

  onSendReceipt(msgId: string): void {
    this.onSendReceiptHandler(msgId);
  }
}

@ObservedV2
export default class ChatEntryViewModel extends BaseViewModel {
  /** 统一状态 */
  @Trace state: ChatState = new ChatState();

  // ─── 依赖注入 ──
  private repository: ChatRepository = new ChatRepository();
  private loadChatMessagesUseCase: LoadChatMessagesUseCase = new LoadChatMessagesUseCase(this.repository);
  private sendChatMessageUseCase: SendChatMessageUseCase = new SendChatMessageUseCase(this.repository);
  private socketRepository: ChatSocketRepository = new ChatSocketRepository();
  private sendRatchetUseCase: SendDoubleRatchetStepUseCase = new SendDoubleRatchetStepUseCase();
  private receiveRatchetUseCase: ReceiveDoubleRatchetStepUseCase = new ReceiveDoubleRatchetStepUseCase();
  private createReadStatusUseCase: CreateMessageReadStatusUseCase = new CreateMessageReadStatusUseCase();
  private markReadStatusUseCase: MarkMessageReadStatusUseCase = new MarkMessageReadStatusUseCase();

  // ─── Reducer（负责状态修改） ──────────────────────
  private reducer: ChatReducer = new ChatReducer();

  /** 接收消息串行队列：防止多帧并发交错读写 Double Ratchet 会话状态 */
  private receiveChain: Promise<void> = Promise.resolve();

  // ─── MVI dispatch 模式（统一入口） ────────────
  /**
   * 重写基类 dispatch 方法
   *
   * @param intent - 意图
   */
  async dispatch(intent: ChatIntent): Promise<void> {
    if (intent instanceof LoadChatMessagesIntent) {
      await this.loadMessages(intent.targetId, intent.targetName, intent.targetUsername);
    } else if (intent instanceof SendChatMessageIntent) {
      await this.sendMessage(intent.message, intent.targetId, intent.targetName, intent.targetUsername);
    } else if (intent instanceof ConnectChatSocketIntent) {
      await this.connectSocket(intent.targetId, intent.targetName, intent.targetUsername);
    } else if (intent instanceof DisconnectChatSocketIntent) {
      await this.disconnectSocket();
    } else {
      Log.warn(`[ChatEntryViewModel] 未处理的 Intent: ${intent}`);
    }
  }

  // ─── 业务方法 ────────────────────────────────────

  /**
   * 加载聊天消息
   *
   * @param targetId - 聊天对象用户 ID
   * @param targetName - 聊天对象展示名
   * @param targetUsername - 聊天对象用户名（STOMP 协议身份）
   */
  async loadMessages(targetId: number, targetName: string, targetUsername: string): Promise<void> {
    await this.safeLoad(this.state.screenState, async () => {
      const currentUser = UserManager.getUserSync();
      const currentUserName: string = currentUser.nickname || currentUser.username;
      const params: LoadChatMessagesParams = {
        currentUserId: currentUser.id,
        targetId: targetId,
        currentUserName: currentUserName,
        targetName: targetName
      };
      const result: ChatItem[] = await this.loadChatMessagesUseCase.execute(params);
      Log.info(`[ChatEntryViewModel] 加载聊天消息成功: ${result.length} 条`);
      this.reducer.setMessages(this.state, result);
    });
    // 连接 STOMP 与消息加载解耦：connectSocket 内部已捕获全部异常，失败只影响连接状态
    this.dispatch(new ConnectChatSocketIntent(targetId, targetName, targetUsername));
  }

  /**
   * 发送聊天消息
   *
   * @param message - 消息内容
   * @param targetId - 聊天对象用户 ID
   * @param targetName - 聊天对象展示名
   * @param targetUsername - 聊天对象用户名（STOMP 协议身份）
   */
  async sendMessage(message: string, targetId: number, targetName: string, targetUsername: string): Promise<void> {
    await this.safeLoad(this.state.screenState, async () => {
      const currentUser = UserManager.getUserSync();
      const displayName: string = currentUser.nickname || currentUser.username;
      const senderUsername: string = currentUser.username;
      if (senderUsername.length === 0 || targetUsername.length === 0) {
        throw new Error('用户名信息缺失，无法发送消息');
      }
      // 发送前连接预检：未连接时不推进 Double Ratchet
      if (!this.socketRepository.isConnected()) {
        throw new Error('STOMP 未连接');
      }
      // 1. 发送端 Double Ratchet 步进
      const messageKey: MessageKey = await this.sendRatchetUseCase.execute({
        localUserId: currentUser.id,
        remoteUserId: targetId
      });
      // 2. E2E 加密内容（AAD = /private/{msgId}）
      const msgId: string = UUIDUtil.generateMessageId();
      const encryptedContent: string = MessageContentCipher.encryptContent(message.trim(), msgId, messageKey);
      if (encryptedContent.length === 0) {
        throw new Error('消息内容加密失败');
      }
      // 3. 构造出站 STOMP 消息（协议身份使用 username）
      const stompMessage: STOMPMessage = ChatSocketMapper.createOutgoingMessage(
        currentUser.id, targetId, senderUsername, targetUsername, encryptedContent, msgId, messageKey);
      // 4. 落库前校验传输加密与最终 SEND 帧 128KB 上限
      const validationError: string = this.socketRepository.validatePrivateMessage(stompMessage, messageKey);
      if (validationError.length > 0) {
        throw new Error(validationError);
      }
      // 5. 落库（数据库保存明文）与 UI 追加
      const params: SendChatMessageParams = {
        currentUserId: currentUser.id,
        targetId: targetId,
        currentUserName: displayName,
        message: message.trim(),
        msgId: msgId,
        messageKey: messageKey
      };
      const item: ChatItem = await this.sendChatMessageUseCase.execute(params);
      this.reducer.appendMessage(this.state, item);
      // 6. 发送前创建已读状态记录（未读）
      try {
        await this.createReadStatusUseCase.execute({ stompMessage: JSON.stringify(stompMessage) });
      } catch (error) {
        Log.warn(`[ChatEntryViewModel] 创建已读状态失败: ${JSON.stringify(error)}`);
      }
      // 7. STOMP 发送（等 RECEIPT 回调 onSendReceipt）
      this.socketRepository.sendPrivateMessage(stompMessage, messageKey);
      Log.info('[ChatEntryViewModel] 发送聊天消息成功');
    });
  }

  /**
   * 建立连接并订阅（KMP：进入聊天页即连接）
   */
  private async connectSocket(targetId: number, targetName: string, targetUsername: string): Promise<void> {
    const token: string = TokenManager.getTokenSync();
    if (token.length === 0) {
      Log.error('[ChatEntryViewModel] 连接 STOMP 失败: token 为空');
      return;
    }
    const currentUser = UserManager.getUserSync();
    const displayName: string = currentUser.nickname || currentUser.username;
    Log.info(`[ChatEntryViewModel] 连接 STOMP: targetId=${targetId}, targetUsername=${targetUsername}`);
    const listener: ChatSocketListener = new ChatSocketListenerImpl(
      (): void => {
        Log.info('[ChatEntryViewModel] STOMP 已连接');
        this.reducer.setSocketConnected(this.state, true);
      },
      (reason: string): void => {
        Log.warn(`[ChatEntryViewModel] STOMP 断开: ${reason}`);
        this.reducer.setSocketConnected(this.state, false);
      },
      (message: string): void => {
        Log.error(`[ChatEntryViewModel] STOMP 错误: ${message}`);
      },
      (message: STOMPMessage, headers: Record<string, string>): void => {
        this.handleSocketMessage(message, headers, currentUser.id, targetId, targetName, displayName);
      },
      (response: MessageReadStatusResponse): void => {
        this.handleReadStatus(response);
      },
      (msgId: string): void => {
        Log.info(`[ChatEntryViewModel] 服务端已接收消息（传输层 RECEIPT）: msgId=${msgId}`);
      }
    );
    try {
      await this.socketRepository.connect(currentUser.id, targetId, token, listener);
    } catch (error) {
      Log.error(`[ChatEntryViewModel] 连接 STOMP 异常: ${JSON.stringify(error)}`);
      this.reducer.setSocketConnected(this.state, false);
    }
  }

  /**
   * 断开连接（页面销毁时调用）
   */
  private async disconnectSocket(): Promise<void> {
    await this.socketRepository.disconnect();
    this.reducer.setSocketConnected(this.state, false);
  }

  /**
   * 处理收到的私聊消息：加入串行队列，保证多帧按序处理（不交错读写 Double Ratchet 会话）
   */
  private handleSocketMessage(message: STOMPMessage, headers: Record<string, string>,
    localUserId: number, targetId: number, targetName: string, currentUserName: string): void {
    this.receiveChain = this.receiveChain
      .then(() => this.processSocketMessage(message, headers, localUserId, targetId, targetName, currentUserName))
      .catch((error: Error) => {
        Log.error(`[ChatEntryViewModel] 处理收到消息失败: ${error.message}`);
      });
  }

  /**
   * 串行处理单条收到的私聊消息：Double Ratchet 接收步进 → E2E 解密 → 落库 → 刷新 UI → 回送已读
   */
  private async processSocketMessage(message: STOMPMessage, headers: Record<string, string>,
    localUserId: number, targetId: number, targetName: string, currentUserName: string): Promise<void> {
    const headerMap: Map<string, string> = new Map();
    Object.keys(headers).forEach((key: string) => {
      headerMap.set(key, headers[key]);
    });
    const remoteKey: MessageKey = MessageKey.fromMap(headerMap);
    const messageKey: MessageKey = await this.receiveRatchetUseCase.execute({
      localUserId: localUserId,
      remoteUserId: remoteKey.fromUserId,
      remoteDHKey: HexUtil.hexToBytes(remoteKey.dhPublicKey),
      msgId: message.msgId,
      N_KEY: remoteKey.nKey,
      PN_KEY: remoteKey.pnKey
    });
    const plainContent: string = MessageContentCipher.decryptContent(message.content, message.msgId, messageKey);
    if (plainContent.length === 0) {
      Log.error(`[ChatEntryViewModel] 收到消息但内容解密失败: msgId=${message.msgId}`);
      return;
    }
    const item: ChatItem = await this.repository.saveReceivedMessage(
      localUserId, remoteKey.fromUserId, currentUserName, targetName, plainContent, message.msgId, message.sendTime);
    this.reducer.appendMessage(this.state, item);
    // 回送已读状态（对齐 KMP handleReceiveMessage → sendMessageReadStatus）
    const request = ChatSocketMapper.toReadStatusRequest(message, localUserId);
    this.socketRepository.sendReadStatus(request, localUserId, remoteKey.fromUserId);
  }

  /**
   * 处理已读状态：更新数据库已读标记（对齐 KMP MarkMessageReadStatusUseCase）
   */
  private handleReadStatus(response: MessageReadStatusResponse): void {
    this.markReadStatusUseCase.execute({ messageReadStatusResponse: JSON.stringify(response) })
      .then(() => {
        Log.info(`[ChatEntryViewModel] 已读状态更新成功: ${response.msgIds.length} 条`);
      })
      .catch((error: Error) => {
        Log.error(`[ChatEntryViewModel] 已读状态更新失败: ${error.message}`);
      });
  }

  /**
   * 重置错误状态
   */
  clearError(): void {
    this.state.screenState.reset();
  }

  /**
   * 重置 ViewModel 到初始状态
   */
  reset(): void {
    this.reducer.clearFields(this.state);
    this.state.screenState.reset();
    this.resetInitialized();
  }
}
