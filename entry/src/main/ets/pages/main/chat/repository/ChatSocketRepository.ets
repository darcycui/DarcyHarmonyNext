/**
 * ChatSocketRepository - 聊天 STOMP 会话编排
 *
 * 复用 library_network 的 StompClient（心跳/Receipt/自动重连已具备），
 * 负责：CONNECT 头、订阅、帧过滤、出站加密与 Receipt 回调。
 * 纯逻辑在 ChatSocketMapper，编解码在 IChatSocketCodec，本类不承载业务。
 */
import { Log } from 'static_library_common'
import {
  StompClient,
  StompClientConfig,
  StompIncomingMessage,
  StompMessageHandler,
  StompReceipt
} from 'library_network'
import { StompDestinations, HttpCertHelper } from 'library_network'
import { Websockets } from 'library_network'
import { STOMPMessage } from 'library_network'
import { MessageReadStatusRequest } from 'library_network'
import { MessageReadStatusResponse } from 'library_network'
import { MessageKey } from 'library_crypto/src/main/ets/x3dh/model/MessageKey'
import { ChatSocketMapper } from './ChatSocketMapper'
import { ChatSocketCodec, IChatSocketCodec } from './ChatSocketCodec'

// 便于使用方（含单测）从仓储模块统一引入编解码接口
export { IChatSocketCodec } from './ChatSocketCodec'

/** 聊天 STOMP 事件监听器 */
export interface ChatSocketListener {
  onConnected(): void
  onDisconnected(reason: string): void
  onError(message: string): void
  onMessage(message: STOMPMessage, headers: Record<string, string>): void
  onReadStatus(response: MessageReadStatusResponse): void
  onSendReceipt(msgId: string): void
}

/** StompClient 中本仓储使用到的方法子集（结构类型，便于单测替换） */
export interface IStompTransport {
  connect(): Promise<void>
  disconnect(): Promise<void>
  isConnected(): boolean
  subscribe(destination: string, handler: StompMessageHandler, headers?: Record<string, string>): string
  unsubscribe(id: string, headers?: Record<string, string>): void
  send(destination: string, body: string, headers?: Record<string, string>): void
  sendWithReceipt(destination: string, body: string, headers?: Record<string, string>,
    timeoutMs?: number): Promise<StompReceipt>
}

export type StompTransportFactory = (config: StompClientConfig) => IStompTransport

const CONNECT_TIMEOUT: number = 30_000
const HEARTBEAT: number = 10_000
const RECEIPT_TIMEOUT: number = 10_000
const MAX_SEND_MESSAGE_BYTES: number = 128 * 1024

export class ChatSocketRepository {
  private transport: IStompTransport | undefined = undefined
  private codec: IChatSocketCodec
  private listener: ChatSocketListener | undefined = undefined
  private localUserId: number = 0
  private targetId: number = 0
  private transportFactory: StompTransportFactory

  constructor(transportFactory?: StompTransportFactory, codec?: IChatSocketCodec) {
    this.transportFactory = transportFactory ?? ((config: StompClientConfig): IStompTransport => {
      return new StompClient(config)
    })
    this.codec = codec ?? new ChatSocketCodec()
  }

  async connect(localUserId: number, targetId: number, token: string,
    listener: ChatSocketListener): Promise<void> {
    this.localUserId = localUserId
    this.targetId = targetId
    this.listener = listener
    if (this.transport !== undefined) {
      await this.disconnect()
    }
    const connectHeaders: Record<string, string> = {}
    if (token.length > 0) {
      connectHeaders['Authorization'] = token
    }
    const handshakeHeaders: Record<string, string> = {}
    if (token.length > 0) {
      handshakeHeaders['Authorization'] = token
    }
    const config: StompClientConfig = {
      url: Websockets.WEBSOCKET_URL,
      connectHeaders: connectHeaders,
      handshakeHeaders: handshakeHeaders,
      connectTimeout: CONNECT_TIMEOUT,
      heartbeatOutgoing: HEARTBEAT,
      heartbeatIncoming: HEARTBEAT,
      receiptTimeout: RECEIPT_TIMEOUT,
      onConnect: (): void => {
        this.listener?.onConnected()
      },
      onDisconnect: (reason: string): void => {
        this.listener?.onDisconnected(reason)
      },
      onError: (message: string): void => {
        Log.error(`[ChatSocketRepository] StompClient 错误: ${message}`)
        this.listener?.onError(message)
      }
    }
    if (Websockets.isSecure()) {
      try {
        const certPath: string = HttpCertHelper.getCertPath()
        if (certPath.length > 0) {
          config.caPath = certPath
        }
      } catch (error) {
        Log.warn(`[ChatSocketRepository] 自签证书路径未就绪: ${JSON.stringify(error)}`)
      }
    }
    const transport: IStompTransport = this.transportFactory(config)
    this.transport = transport
    transport.subscribe(StompDestinations.RECEIVE_PRIVATE, (frame: StompIncomingMessage): void => {
      this.handlePrivateFrame(frame)
    })
    transport.subscribe(StompDestinations.RECEIVE_MESSAGE_READ_STATUS, (frame: StompIncomingMessage): void => {
      this.handleReadStatusFrame(frame)
    })
    transport.subscribe(StompDestinations.RECEIVE_TOPIC, (frame: StompIncomingMessage): void => {
      Log.warn('[ChatSocketRepository] 收到主题消息，当前不处理')
    })
    await transport.connect()
  }

  async disconnect(): Promise<void> {
    const transport: IStompTransport | undefined = this.transport
    this.transport = undefined
    if (transport !== undefined) {
      await transport.disconnect()
    }
  }

  isConnected(): boolean {
    return this.transport !== undefined && this.transport.isConnected()
  }

  /**
   * 发送前校验私聊消息：连接状态、帧体加密与最终 SEND 帧 128KB 大小上限
   * @returns 空字符串表示通过；否则返回错误信息
   */
  validatePrivateMessage(message: STOMPMessage, messageKey: MessageKey): string {
    if (this.transport === undefined || !this.transport.isConnected()) {
      return 'STOMP 未连接'
    }
    const headers: Record<string, string> = this.buildPrivateHeaders(message, messageKey)
    let body: string = ''
    try {
      body = this.codec.encodeSendBody(message, headers)
    } catch (error) {
      Log.error(`[ChatSocketRepository] validatePrivateMessage 加密异常: ${JSON.stringify(error)}`)
      return '帧体加密失败，请确认已完成密钥交换'
    }
    if (body.length === 0) {
      return '帧体加密失败，请确认已完成密钥交换'
    }
    const frameBytes: number =
      StompClient.estimateSendFrameByteLength(StompDestinations.SEND_PRIVATE, body, headers)
    if (frameBytes > MAX_SEND_MESSAGE_BYTES) {
      return '消息超过服务端 128KB 上限'
    }
    return ''
  }

  /** 发送私聊消息，等待服务端 RECEIPT（传输层已接收）后回调 onSendReceipt(msgId) */
  sendPrivateMessage(message: STOMPMessage, messageKey: MessageKey): void {
    const transport: IStompTransport | undefined = this.transport
    if (transport === undefined || !transport.isConnected()) {
      this.listener?.onError('发送消息失败: STOMP 未连接')
      return
    }
    const headers: Record<string, string> = this.buildPrivateHeaders(message, messageKey)
    const body: string = this.codec.encodeSendBody(message, headers)
    if (body.length === 0) {
      this.listener?.onError('发送消息失败: 帧体加密结果为空')
      return
    }
    transport.sendWithReceipt(StompDestinations.SEND_PRIVATE, body, headers).then((receipt: StompReceipt) => {
      Log.info(`[ChatSocketRepository] 服务端已接收消息（传输层 RECEIPT）: msgId=${message.msgId}, receipt=${receipt.id}`)
      this.listener?.onSendReceipt(message.msgId)
    }).catch((error: Error) => {
      this.listener?.onError(`发送消息失败: ${error.message}`)
    })
  }

  /** 发送已读状态（KMP autoReceipt 覆盖该帧：同样携带 receipt 等待 ≤10s） */
  sendReadStatus(request: MessageReadStatusRequest, localUserId: number, remoteUserId: number): void {
    const transport: IStompTransport | undefined = this.transport
    if (transport === undefined || !transport.isConnected()) {
      Log.warn('[ChatSocketRepository] 发送已读状态失败: STOMP 未连接')
      return
    }
    const headers: Record<string, string> = ChatSocketMapper.toReadStatusHeaders(localUserId, remoteUserId)
    const body: string = this.codec.encodeReadStatusBody(request, headers)
    if (body.length === 0) {
      Log.warn('[ChatSocketRepository] 发送已读状态失败: 帧体加密结果为空')
      return
    }
    transport.sendWithReceipt(StompDestinations.SEND_MESSAGE_READ_STATUS, body, headers)
      .then((receipt: StompReceipt) => {
        Log.info(`[ChatSocketRepository] 服务端已接收已读状态（传输层 RECEIPT）: receipt=${receipt.id}`)
      })
      .catch((error: Error) => {
        Log.warn(`[ChatSocketRepository] 已读状态发送未确认: ${error.message}`)
      })
  }

  /** 构建私聊 SEND 帧头：协商字段 + 固定 receipt 头，确保校验与发送使用同一最终帧 */
  private buildPrivateHeaders(message: STOMPMessage, messageKey: MessageKey): Record<string, string> {
    const headers: Record<string, string> = ChatSocketMapper.buildHeaders(messageKey)
    headers['receipt'] = `receipt-${message.msgId}`
    return headers
  }

  private handlePrivateFrame(frame: StompIncomingMessage): void {
    const message: STOMPMessage | undefined = this.codec.decodeMessage(frame)
    if (message === undefined) {
      this.listener?.onError('收到私聊消息但解密/解析失败')
      return
    }
    if (!ChatSocketMapper.shouldAccept(message, this.localUserId, this.targetId)) {
      return
    }
    this.listener?.onMessage(message, frame.headers)
  }

  private handleReadStatusFrame(frame: StompIncomingMessage): void {
    const response: MessageReadStatusResponse | undefined = this.codec.decodeReadStatus(frame)
    if (response === undefined) {
      Log.warn('[ChatSocketRepository] 收到已读状态但解密/解析失败')
      return
    }
    this.listener?.onReadStatus(response)
  }
}
