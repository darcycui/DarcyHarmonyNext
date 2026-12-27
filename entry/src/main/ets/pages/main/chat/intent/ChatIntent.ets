/**
 * ChatIntent - 聊天页面专属 Intent 定义
 *
 * dispatch 通过 instanceof 进行分支判断。
 */
import { IIntent } from 'static_library_common';

/**
 * 聊天页面 Intent 基类
 */
export class ChatIntent implements IIntent {
}

/**
 * 加载聊天消息 Intent
 * 页面初始化时触发
 */
export class LoadChatMessagesIntent extends ChatIntent {
  /** 聊天对象用户 ID */
  targetId: number;
  /** 聊天对象展示名 */
  targetName: string;
  /** 聊天对象用户名（STOMP 协议身份） */
  targetUsername: string;

  constructor(targetId: number, targetName: string, targetUsername: string) {
    super();
    this.targetId = targetId;
    this.targetName = targetName;
    this.targetUsername = targetUsername;
  }
}

/**
 * 发送聊天消息 Intent
 * 点击发送按钮时触发，携带消息内容
 */
export class SendChatMessageIntent extends ChatIntent {
  /** 消息内容 */
  message: string;
  /** 聊天对象用户 ID */
  targetId: number;
  /** 聊天对象展示名 */
  targetName: string;
  /** 聊天对象用户名（STOMP 协议身份） */
  targetUsername: string;

  constructor(message: string, targetId: number, targetName: string, targetUsername: string) {
    super();
    this.message = message;
    this.targetId = targetId;
    this.targetName = targetName;
    this.targetUsername = targetUsername;
  }
}

/**
 * 建立聊天 STOMP 连接 Intent
 * 页面加载消息后触发
 */
export class ConnectChatSocketIntent extends ChatIntent {
  targetId: number;
  targetName: string;
  /** 聊天对象用户名（STOMP 协议身份） */
  targetUsername: string;

  constructor(targetId: number, targetName: string, targetUsername: string) {
    super();
    this.targetId = targetId;
    this.targetName = targetName;
    this.targetUsername = targetUsername;
  }
}

/**
 * 断开聊天 STOMP 连接 Intent
 * 页面销毁时触发
 */
export class DisconnectChatSocketIntent extends ChatIntent {
}
