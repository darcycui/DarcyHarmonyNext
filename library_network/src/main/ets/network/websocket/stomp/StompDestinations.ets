/**
 * STOMP 服务端目的地址常量
 *
 * 与服务端约定（对齐 KMP KrossbowWebsocketClientImpl）：
 *   - SEND_PRIVATE：发送私聊消息
 *   - SEND_MESSAGE_READ_STATUS：发送已读状态
 *   - RECEIVE_PRIVATE：接收私聊消息队列
 *   - RECEIVE_TOPIC：主题消息（当前仅订阅，不处理）
 *   - RECEIVE_MESSAGE_READ_STATUS：接收已读状态队列
 */
export class StompDestinations {
  static readonly SEND_PRIVATE: string = '/app/sendPrivateMessage'
  static readonly SEND_MESSAGE_READ_STATUS: string = '/app/markMessageRead'
  static readonly RECEIVE_PRIVATE: string = '/user/queue/message'
  static readonly RECEIVE_TOPIC: string = '/topic/message'
  static readonly RECEIVE_MESSAGE_READ_STATUS: string = '/user/queue/message/read'
}
