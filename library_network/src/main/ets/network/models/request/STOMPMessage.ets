import { Log } from 'static_library_common'
import { StompTimeUtil } from '../../../utils/StompTimeUtil'

/**
 * STOMP 消息模型选项接口
 *
 * 可选参数构造器入参，所有字段均为可选，省略时走类默认值
 */
export interface STOMPMessageOptions {
  /** 发送者用户名（协议身份） */
  senderName?: string
  /** 接收者用户名（协议身份） */
  receiverName?: string
  /** 消息内容 */
  content?: string
  /** 消息 ID */
  msgId?: string
  /** 发送者 ID */
  senderId?: number
  /** 接收者 ID */
  receiverId?: number
  /** 消息类型（TEXT / IMAGE / FILE / SYSTEM 等） */
  msgType?: string
  /** 发送时间（服务端格式 yyyy-MM-dd HH:mm:ss.SSS） */
  sendTime?: string
  /** 是否已撤回 */
  isRecalled?: boolean
  /** DH 公钥（用于端到端加密） */
  dhPublicKey?: string
  /** N 密钥参数 */
  nKey?: number
  /** PN 密钥参数 */
  pnKey?: number
}

/**
 * 服务端 JSON 原始字段（兼容 Jackson 输出的 nkey 小写字段）
 */
interface STOMPMessageJson {
  senderName?: string
  receiverName?: string
  content?: string
  msgId?: string
  senderId?: number
  receiverId?: number
  msgType?: string
  sendTime?: string
  isRecalled?: boolean
  dhPublicKey?: string
  nKey?: number
  nkey?: number
  pnKey?: number
}

/**
 * STOMP 消息模型
 *
 * 映射自服务端 PrivateMessageDTO，用于 WebSocket STOMP 协议的消息传输对象。
 * 支持通过 STOMPMessageOptions 接口一次性构造，也支持无参构造（所有字段保持默认值）。
 */
export class STOMPMessage {
  /** 发送者用户名（协议身份） */
  senderName: string = ''

  /** 接收者用户名（协议身份） */
  receiverName: string = ''

  /** 消息内容 */
  content: string = ''

  /** 消息 ID */
  msgId: string = ''

  /** 发送者 ID */
  senderId: number = 0

  /** 接收者 ID */
  receiverId: number = 0

  /** 消息类型，默认 "TEXT" */
  msgType: string = 'TEXT'

  /** 发送时间（服务端格式 yyyy-MM-dd HH:mm:ss.SSS），默认当前时间 */
  sendTime: string = StompTimeUtil.formatSendTime(Date.now())

  /** 是否已撤回 */
  isRecalled: boolean = false

  /** DH 公钥（用于端到端加密） */
  dhPublicKey: string = ''

  /** N 密钥参数 */
  nKey: number = 0

  /** PN 密钥参数 */
  pnKey: number = 0

  /**
   * 构造 STOMPMessage 实例
   *
   * @param options - 可选构造参数；省略时走无参 new（所有字段保持默认值）
   */
  constructor(options?: STOMPMessageOptions) {
    if (options) {
      if (options.senderName !== undefined) {
        this.senderName = options.senderName
      }
      if (options.receiverName !== undefined) {
        this.receiverName = options.receiverName
      }
      if (options.content !== undefined) {
        this.content = options.content
      }
      if (options.msgId !== undefined) {
        this.msgId = options.msgId
      }
      if (options.senderId !== undefined) {
        this.senderId = options.senderId
      }
      if (options.receiverId !== undefined) {
        this.receiverId = options.receiverId
      }
      if (options.msgType !== undefined) {
        this.msgType = options.msgType
      }
      if (options.sendTime !== undefined) {
        this.sendTime = options.sendTime
      } else {
        this.sendTime = StompTimeUtil.formatSendTime(Date.now())
      }
      if (options.isRecalled !== undefined) {
        this.isRecalled = options.isRecalled
      }
      if (options.dhPublicKey !== undefined) {
        this.dhPublicKey = options.dhPublicKey
      }
      if (options.nKey !== undefined) {
        this.nKey = options.nKey
      }
      if (options.pnKey !== undefined) {
        this.pnKey = options.pnKey
      }
    }
  }

  /**
   * 解析服务端 JSON 为 STOMPMessage
   *
   * 服务端 Jackson 实际输出字段名为 nkey（小写），这里同时兼容 nKey / nkey。
   * @param json 服务端明文 JSON 字符串
   * @returns 解析后的消息；解析失败返回 undefined
   */
  static parse(json: string): STOMPMessage | undefined {
    try {
      const raw: STOMPMessageJson = JSON.parse(json) as STOMPMessageJson
      const options: STOMPMessageOptions = {}
      if (typeof raw.senderName === 'string') {
        options.senderName = raw.senderName
      }
      if (typeof raw.receiverName === 'string') {
        options.receiverName = raw.receiverName
      }
      if (typeof raw.content === 'string') {
        options.content = raw.content
      }
      if (typeof raw.msgId === 'string') {
        options.msgId = raw.msgId
      }
      if (typeof raw.senderId === 'number') {
        options.senderId = raw.senderId
      }
      if (typeof raw.receiverId === 'number') {
        options.receiverId = raw.receiverId
      }
      if (typeof raw.msgType === 'string') {
        options.msgType = raw.msgType
      }
      if (typeof raw.sendTime === 'string') {
        options.sendTime = raw.sendTime
      }
      if (typeof raw.isRecalled === 'boolean') {
        options.isRecalled = raw.isRecalled
      }
      if (typeof raw.dhPublicKey === 'string') {
        options.dhPublicKey = raw.dhPublicKey
      }
      if (typeof raw.nKey === 'number') {
        options.nKey = raw.nKey
      } else if (typeof raw.nkey === 'number') {
        options.nKey = raw.nkey
      }
      if (typeof raw.pnKey === 'number') {
        options.pnKey = raw.pnKey
      }
      return new STOMPMessage(options)
    } catch (error) {
      Log.error(`[STOMPMessage] parse 异常: ${JSON.stringify(error)}`)
      return undefined
    }
  }
}
