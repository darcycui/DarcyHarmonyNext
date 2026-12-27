import { webSocket } from '@kit.NetworkKit'
import { BusinessError } from '@kit.BasicServicesKit'
import { util } from '@kit.ArkTS'
import { Log } from 'static_library_common'
import { StompFrame, StompFrameCodec, StompFrameParser } from './StompFrame'

/**
 * 收到的 STOMP RECEIPT 确认帧。
 */
export interface StompReceipt {
  /** 确认 ID，与请求帧的 receipt 头一致。 */
  id: string
  /** RECEIPT 帧头。 */
  headers: Record<string, string>
}

/**
 * RECEIPT 确认帧处理函数。
 */
export type StompReceiptHandler = (receipt: StompReceipt) => void

/**
 * STOMP 客户端配置。
 */
export interface StompClientConfig {
  /** WebSocket 地址，例如 ws://192.168.0.107:7443/stomp-ws。 */
  url: string
  /** STOMP CONNECT 帧头，例如 Authorization、login、passcode。 */
  connectHeaders?: Record<string, string>
  /** WebSocket HTTP 握手头，例如 Authorization。 */
  handshakeHeaders?: Record<string, string>
  /** WSS 自签名证书路径，WS 连接可不传。 */
  caPath?: string
  /** 等待 CONNECTED 帧的超时时间，单位毫秒。 */
  connectTimeout?: number
  /** 客户端期望的发送心跳间隔，单位毫秒；0 表示关闭。 */
  heartbeatOutgoing?: number
  /** 客户端期望的接收心跳间隔，单位毫秒；0 表示关闭。 */
  heartbeatIncoming?: number
  /** 指数退避的初始重连间隔，单位毫秒。 */
  reconnectDelay?: number
  /** 指数退避的最大重连间隔，单位毫秒。 */
  maxReconnectDelay?: number
  /** STOMP 连接建立回调。 */
  onConnect?: () => void
  /** 连接断开回调。 */
  onDisconnect?: (reason: string) => void
  /** 错误回调。 */
  onError?: (message: string) => void
  /** 收到任意 RECEIPT 帧时的回调。 */
  onReceipt?: StompReceiptHandler
  /** 等待 RECEIPT 帧的默认超时时间，单位毫秒。 */
  receiptTimeout?: number
  /** 调试日志回调。 */
  onDebug?: (message: string) => void
}

/**
 * 收到的 STOMP 消息帧。
 */
export interface StompIncomingMessage {
  command: string
  headers: Record<string, string>
  body: string
}

/**
 * 订阅消息处理函数。
 */
export type StompMessageHandler = (message: StompIncomingMessage) => void

class StompSubscription {
  id: string
  destination: string
  headers: Record<string, string>
  handler: StompMessageHandler

  constructor(id: string, destination: string, headers: Record<string, string>, handler: StompMessageHandler) {
    this.id = id
    this.destination = destination
    this.headers = headers
    this.handler = handler
  }
}

class StompPendingReceipt {
  id: string
  promise: Promise<StompReceipt>
  resolve: (receipt: StompReceipt) => void
  reject: (error: Error) => void
  timer: number = -1

  constructor(id: string) {
    this.id = id
    this.resolve = (_receipt: StompReceipt): void => {
    }
    this.reject = (_error: Error): void => {
    }
    this.promise = new Promise<StompReceipt>((resolve: (receipt: StompReceipt) => void,
      reject: (error: Error) => void): void => {
      this.resolve = resolve
      this.reject = reject
    })
  }
}

const DEFAULT_CONNECT_TIMEOUT: number = 10_000
const DEFAULT_HEARTBEAT: number = 10_000
const DEFAULT_RECEIPT_TIMEOUT: number = 10_000
const DEFAULT_RECONNECT_DELAY: number = 1_000
const DEFAULT_MAX_RECONNECT_DELAY: number = 30_000

/**
 * 基于原生 WebSocket 的 STOMP 客户端。
 *
 * 支持 CONNECT/SUBSCRIBE/SEND/UNSUBSCRIBE/DISCONNECT、RECEIPT确认帧、STOMP心跳、
 * 指数退避无限重连、重连后自动重新订阅，以及 WSS 的 caPath。
 */
export class StompClient {
  private config: StompClientConfig
  private socket: webSocket.WebSocket | undefined = undefined
  private parser: StompFrameParser = new StompFrameParser()
  private subscriptions: Map<string, StompSubscription> = new Map<string, StompSubscription>()
  private pendingReceipts: Map<string, StompPendingReceipt> = new Map<string, StompPendingReceipt>()
  private connected: boolean = false
  private connecting: boolean = false
  private active: boolean = false
  private subscriptionIndex: number = 0
  private receiptIndex: number = 0
  private reconnectAttempt: number = 0
  private reconnectTimer: number = -1
  private connectTimer: number = -1
  private heartbeatSendTimer: number = -1
  private heartbeatReceiveTimer: number = -1
  private lastReceivedAt: number = 0
  private connectPromise: Promise<void> | undefined = undefined
  private connectResolve: (() => void) | undefined = undefined
  private connectReject: ((error: Error) => void) | undefined = undefined

  constructor(config: StompClientConfig) {
    this.config = config
  }

  /**
   * 启动连接。首次收到 CONNECTED 帧后 resolve。
   *
   * 自动重连期间该 Promise 会保持 pending，直到连接成功或调用 disconnect()。
   */
  connect(): Promise<void> {
    this.active = true
    this.reconnectAttempt = 0
    this.clearReconnectTimer()
    if (this.connected) {
      return Promise.resolve()
    }
    if (this.connectPromise !== undefined) {
      return this.connectPromise
    }
    let promise: Promise<void> = new Promise<void>((resolve: () => void,
      reject: (error: Error) => void): void => {
      this.connectResolve = resolve
      this.connectReject = reject
    })
    this.connectPromise = promise
    this.startConnection()
    return promise
  }

  /**
   * 主动断开连接，并清理所有订阅。
   */
  async disconnect(): Promise<void> {
    let wasConnected: boolean = this.connected
    this.active = false
    this.connected = false
    this.connecting = false
    this.clearReconnectTimer()
    this.clearConnectTimer()
    this.stopHeartbeat()
    this.parser.reset()
    this.rejectAllPendingReceipts('STOMP client disconnected')
    if (this.connectReject !== undefined) {
      this.connectReject(new Error('STOMP client disconnected'))
    }
    this.connectReject = undefined
    this.connectResolve = undefined
    this.connectPromise = undefined
    let socket: webSocket.WebSocket | undefined = this.socket
    this.socket = undefined
    this.subscriptions.clear()
    if (socket !== undefined) {
      try {
        if (wasConnected) {
          let headers: Record<string, string> = {}
          try {
            await socket.send(StompClient.encodeFrameBytes(StompFrameCodec.encode('DISCONNECT', headers)))
          } catch (error) {
            this.debug(`STOMP DISCONNECT send failed: ${JSON.stringify(error)}`)
          }
        }
        socket.off('open')
        socket.off('message')
        socket.off('close')
        socket.off('error')
        await socket.close({ code: 1000, reason: 'client disconnect' })
      } catch (error) {
        this.debug(`WebSocket close error: ${JSON.stringify(error)}`)
      }
    }
    this.notifyDisconnect('client disconnect')
  }

  /**
   * 订阅目标地址，返回订阅 ID。
   *
   * 可在 headers 中传入 receipt 头，服务端返回 RECEIPT 帧时会触发 onReceipt 回调，
   * 也可以配合 waitForReceipt() 等待确认。
   */
  subscribe(destination: string, handler: StompMessageHandler,
    headers?: Record<string, string>): string {
    let id: string = `sub-${this.subscriptionIndex}`
    this.subscriptionIndex++
    let frameHeaders: Record<string, string> = {}
    StompClient.mergeHeaders(frameHeaders, headers)
    let customId: string | undefined = frameHeaders['id']
    if (customId !== undefined && customId.length > 0) {
      id = customId
    }
    let subscription: StompSubscription = new StompSubscription(id, destination, frameHeaders, handler)
    this.subscriptions.set(id, subscription)
    if (this.connected) {
      this.sendSubscribe(subscription)
    }
    return id
  }

  /**
   * 取消订阅。
   *
   * 可在 headers 中传入 receipt 头，服务端返回 RECEIPT 帧时会触发 onReceipt 回调，
   * 也可以配合 waitForReceipt() 等待确认。
   */
  unsubscribe(id: string, headers?: Record<string, string>): void {
    if (!this.subscriptions.has(id)) {
      return
    }
    this.subscriptions.delete(id)
    if (this.connected) {
      let frameHeaders: Record<string, string> = {}
      StompClient.mergeHeaders(frameHeaders, headers)
      frameHeaders['id'] = id
      this.sendRaw(StompFrameCodec.encode('UNSUBSCRIBE', frameHeaders))
    }
  }

  /**
   * 发送消息。未连接时抛出异常，由调用方捕获处理。
   *
   * 可在 headers 中传入 receipt 头，服务端返回 RECEIPT 帧时会触发 onReceipt 回调；
   * 需要等待确认时使用 sendWithReceipt()。
   */
  send(destination: string, body: string, headers?: Record<string, string>): void {
    if (!this.connected) {
      throw new Error('STOMP client is not connected')
    }
    let frameHeaders: Record<string, string> = StompClient.buildSendHeaders(destination, body, headers)
    this.sendRaw(StompFrameCodec.encode('SEND', frameHeaders, body))
  }

  /**
   * 发送消息并等待服务端返回 RECEIPT 确认帧。
   *
   * 未指定 receipt 头时自动生成唯一 ID；超时、连接断开或未连接时 Promise 会 reject。
   */
  sendWithReceipt(destination: string, body: string, headers?: Record<string, string>,
    timeoutMs?: number): Promise<StompReceipt> {
    if (!this.connected) {
      return Promise.reject(new Error('STOMP client is not connected'))
    }
    let frameHeaders: Record<string, string> = StompClient.buildSendHeaders(destination, body, headers)
    let receiptHeader: string | undefined = frameHeaders['receipt']
    if (receiptHeader === undefined || receiptHeader.length === 0) {
      receiptHeader = this.nextReceiptId()
      frameHeaders['receipt'] = receiptHeader
    }
    let receiptId: string = receiptHeader
    if (this.pendingReceipts.has(receiptId)) {
      return Promise.reject(new Error(`STOMP receipt id is already pending: ${receiptId}`))
    }
    let promise: Promise<StompReceipt> = this.waitForReceipt(receiptId, timeoutMs)
    this.sendRaw(StompFrameCodec.encode('SEND', frameHeaders, body))
    return promise
  }

  /**
   * 等待指定 receipt-id 的 RECEIPT 确认帧。
   *
   * 适用于手动在 SUBSCRIBE/UNSUBSCRIBE/SEND 等帧头中携带 receipt 的场景。
   * 超时、连接断开或未连接时 Promise 会 reject。
   */
  waitForReceipt(receiptId: string, timeoutMs?: number): Promise<StompReceipt> {
    if (!this.connected) {
      return Promise.reject(new Error('STOMP client is not connected'))
    }
    if (receiptId.length === 0) {
      return Promise.reject(new Error('STOMP receipt id is empty'))
    }
    let existing: StompPendingReceipt | undefined = this.pendingReceipts.get(receiptId)
    if (existing !== undefined) {
      return existing.promise
    }
    let timeout: number = timeoutMs === undefined ? this.resolveReceiptTimeout() : timeoutMs
    if (timeout < 0) {
      timeout = 0
    }
    let pending: StompPendingReceipt = new StompPendingReceipt(receiptId)
    pending.timer = setTimeout(() => {
      let current: StompPendingReceipt | undefined = this.pendingReceipts.get(receiptId)
      if (current === pending) {
        this.pendingReceipts.delete(receiptId)
        pending.reject(new Error(`STOMP receipt timeout: ${receiptId}`))
      }
    }, timeout)
    this.pendingReceipts.set(receiptId, pending)
    return pending.promise
  }

  /**
   * 当前是否已收到 CONNECTED 帧。
   */
  isConnected(): boolean {
    return this.connected
  }

  private startConnection(): void {
    if (this.connecting || this.connected) {
      return
    }
    this.connecting = true
    this.parser.reset()
    this.closeClient()
    let socket: webSocket.WebSocket = webSocket.createWebSocket()
    this.socket = socket
    this.bindEvents(socket)
    this.startConnectTimer()
    let options: webSocket.WebSocketRequestOptions = {}
    if (this.config.handshakeHeaders !== undefined) {
      options.header = this.config.handshakeHeaders as Object
    }
    if (this.config.caPath !== undefined && this.config.caPath.length > 0) {
      options.caPath = this.config.caPath
    }
    socket.connect(this.config.url, options).then((success: boolean) => {
      if (this.socket !== socket) {
        return
      }
      if (!success) {
        this.handleConnectionFailure('WebSocket connect returned false')
      }
    }).catch((error: BusinessError) => {
      if (this.socket !== socket) {
        return
      }
      this.handleConnectionFailure(`WebSocket connect failed: ${error.message}`)
    })
  }

  private bindEvents(socket: webSocket.WebSocket): void {
    socket.on('open', (err: BusinessError, value: object) => {
      if (this.socket !== socket) {
        return
      }
      if (err) {
        this.handleConnectionFailure(`WebSocket open error: ${err.message}`)
        return
      }
      this.debug('WebSocket opened')
      this.sendConnectFrame()
    })
    socket.on('message', (err: BusinessError, value: string | ArrayBuffer) => {
      if (this.socket !== socket) {
        return
      }
      if (err) {
        this.notifyError(`WebSocket message error: ${err.message}`)
        return
      }
      this.lastReceivedAt = Date.now()
      let text: string = ''
      if (typeof value === 'string') {
        text = value
        // 鸿蒙 WebSocket 以字符串形式接收时会在 \0 处截断，
        // 而 STOMP over WebSocket 每个消息即一个完整帧，这里补回帧结束符。
        if (text.length > 0 && text.charCodeAt(text.length - 1) !== 0) {
          text += StompFrameCodec.NULL
        }
      } else {
        text = util.TextDecoder.create('utf-8').decodeToString(new Uint8Array(value))
      }
      this.handleIncoming(text)
    })
    socket.on('close', (err: BusinessError, value: webSocket.CloseResult) => {
      if (this.socket !== socket) {
        return
      }
      this.socket = undefined
      this.handleDisconnected(`WebSocket closed: ${value.code} ${value.reason}`)
    })
    socket.on('error', (err: BusinessError) => {
      if (this.socket !== socket) {
        return
      }
      this.notifyError(`WebSocket error: ${err.message}`)
    })
  }

  private sendConnectFrame(): void {
    let headers: Record<string, string> = {}
    headers['accept-version'] = '1.2,1.1,1.0'
    headers['host'] = this.resolveHost(this.config.url)
    let outgoing: number = this.config.heartbeatOutgoing === undefined ?
      DEFAULT_HEARTBEAT : this.config.heartbeatOutgoing
    let incoming: number = this.config.heartbeatIncoming === undefined ?
      DEFAULT_HEARTBEAT : this.config.heartbeatIncoming
    headers['heart-beat'] = `${outgoing},${incoming}`
    StompClient.mergeHeaders(headers, this.config.connectHeaders)
    this.sendRaw(StompFrameCodec.encode('CONNECT', headers))
    this.debug('STOMP CONNECT sent')
  }

  private handleIncoming(text: string): void {
    let frames: StompFrame[] = this.parser.append(text)
    for (let i = 0; i < frames.length; i++) {
      this.handleFrame(frames[i])
    }
  }

  private handleFrame(frame: StompFrame): void {
    if (frame.command === 'CONNECTED') {
      this.handleConnected(frame.headers)
      return
    }
    if (frame.command === 'MESSAGE') {
      this.handleMessageFrame(frame)
      return
    }
    if (frame.command === 'ERROR') {
      this.handleErrorFrame(frame)
      return
    }
    if (frame.command === 'RECEIPT') {
      this.handleReceiptFrame(frame)
      return
    }
    this.debug(`STOMP frame ignored: ${frame.command}`)
  }

  private handleConnected(headers: Record<string, string>): void {
    this.connected = true
    this.connecting = false
    this.reconnectAttempt = 0
    this.clearConnectTimer()
    this.startHeartbeat(headers)
    this.resubscribeAll()
    this.resolveConnect()
    this.debug('STOMP connected')
    this.notifyConnect()
  }

  private handleMessageFrame(frame: StompFrame): void {
    let subscriptionId: string | undefined = frame.headers['subscription']
    let subscription: StompSubscription | undefined = undefined
    if (subscriptionId !== undefined) {
      subscription = this.subscriptions.get(subscriptionId)
    }
    if (subscription === undefined) {
      subscription = this.findSubscriptionByDestination(frame.headers['destination'])
    }
    if (subscription === undefined) {
      this.debug(`STOMP message without subscription: ${frame.headers['destination']}`)
      return
    }
    let message: StompIncomingMessage = {
      command: frame.command,
      headers: frame.headers,
      body: frame.body
    }
    try {
      subscription.handler(message)
    } catch (error) {
      this.notifyError(`STOMP message handler error: ${JSON.stringify(error)}`)
    }
  }

  private handleReceiptFrame(frame: StompFrame): void {
    let receiptHeader: string | undefined = frame.headers['receipt-id']
    if (receiptHeader === undefined || receiptHeader.length === 0) {
      this.debug('STOMP RECEIPT without receipt-id')
      return
    }
    let receiptId: string = receiptHeader
    let receipt: StompReceipt = {
      id: receiptId,
      headers: frame.headers
    }
    let pending: StompPendingReceipt | undefined = this.pendingReceipts.get(receiptId)
    if (pending !== undefined) {
      this.pendingReceipts.delete(receiptId)
      if (pending.timer >= 0) {
        clearTimeout(pending.timer)
        pending.timer = -1
      }
      pending.resolve(receipt)
    }
    this.debug(`STOMP RECEIPT: ${receiptId}`)
    this.notifyReceipt(receipt)
  }

  private findSubscriptionByDestination(destination: string | undefined): StompSubscription | undefined {
    if (destination === undefined) {
      return undefined
    }
    let items: StompSubscription[] = []
    this.subscriptions.forEach((item: StompSubscription) => {
      items.push(item)
    })
    for (let i = 0; i < items.length; i++) {
      if (items[i].destination === destination) {
        return items[i]
      }
    }
    return undefined
  }

  private sendSubscribe(subscription: StompSubscription): void {
    let headers: Record<string, string> = {}
    StompClient.mergeHeaders(headers, subscription.headers)
    headers['id'] = subscription.id
    headers['destination'] = subscription.destination
    if (headers['ack'] === undefined) {
      headers['ack'] = 'auto'
    }
    this.sendRaw(StompFrameCodec.encode('SUBSCRIBE', headers))
  }

  private resubscribeAll(): void {
    this.subscriptions.forEach((subscription: StompSubscription) => {
      this.sendSubscribe(subscription)
    })
  }

  private startHeartbeat(headers: Record<string, string>): void {
    this.stopHeartbeat()
    let clientOutgoing: number = this.config.heartbeatOutgoing === undefined ?
      DEFAULT_HEARTBEAT : this.config.heartbeatOutgoing
    let clientIncoming: number = this.config.heartbeatIncoming === undefined ?
      DEFAULT_HEARTBEAT : this.config.heartbeatIncoming
    let serverOutgoing: number = 0
    let serverIncoming: number = 0
    let heartBeat: string | undefined = headers['heart-beat']
    if (heartBeat !== undefined) {
      let parts: string[] = heartBeat.split(',')
      if (parts.length === 2) {
        let sx: number = Number(parts[0])
        let sy: number = Number(parts[1])
        serverOutgoing = sx > 0 ? sx : 0
        serverIncoming = sy > 0 ? sy : 0
      }
    }
    let outgoing: number = 0
    if (clientOutgoing > 0 && serverIncoming > 0) {
      outgoing = Math.max(clientOutgoing, serverIncoming)
    }
    let incoming: number = 0
    if (clientIncoming > 0 && serverOutgoing > 0) {
      incoming = Math.max(clientIncoming, serverOutgoing)
    }
    if (outgoing > 0) {
      this.heartbeatSendTimer = setInterval(() => {
        if (this.connected) {
          this.sendRaw(StompFrameCodec.LF)
        }
      }, outgoing)
    }
    if (incoming > 0) {
      this.lastReceivedAt = Date.now()
      this.heartbeatReceiveTimer = setInterval(() => {
        if (this.connected && Date.now() - this.lastReceivedAt > incoming * 2) {
          this.notifyError('STOMP heartbeat timeout')
          this.closeClient()
          this.handleDisconnected('STOMP heartbeat timeout')
        }
      }, incoming)
    }
    this.debug(`STOMP heartbeat outgoing=${outgoing}, incoming=${incoming}`)
  }

  private stopHeartbeat(): void {
    if (this.heartbeatSendTimer >= 0) {
      clearInterval(this.heartbeatSendTimer)
      this.heartbeatSendTimer = -1
    }
    if (this.heartbeatReceiveTimer >= 0) {
      clearInterval(this.heartbeatReceiveTimer)
      this.heartbeatReceiveTimer = -1
    }
  }

  private sendRaw(data: string): void {
    let socket: webSocket.WebSocket | undefined = this.socket
    if (socket === undefined) {
      return
    }
    try {
      let payload: ArrayBuffer = StompClient.encodeFrameBytes(data)
      socket.send(payload).then((success: boolean) => {
        if (!success) {
          this.debug('WebSocket send returned false')
        }
      }).catch((error: BusinessError) => {
        this.notifyError(`WebSocket send failed: ${error.message}`)
      })
    } catch (error) {
      this.notifyError(`WebSocket send exception: ${JSON.stringify(error)}`)
    }
  }

  /**
   * 将 STOMP 文本帧编码为 UTF-8 二进制。
   *
   * 鸿蒙 webSocket.send(string) 在遇到帧结束符 \0 时会截断数据，
   * 导致服务端收不到完整的 STOMP 帧（表现为 connect 一直超时），
   * 因此统一使用 ArrayBuffer 发送。
   */
  private static encodeFrameBytes(frame: string): ArrayBuffer {
    let bytes: Uint8Array = new util.TextEncoder().encodeInto(frame)
    let payload: ArrayBuffer = new ArrayBuffer(bytes.length)
    new Uint8Array(payload).set(bytes)
    return payload
  }

  private scheduleReconnect(): void {
    if (!this.active || this.reconnectTimer >= 0) {
      return
    }
    let baseDelay: number = this.config.reconnectDelay === undefined ?
      DEFAULT_RECONNECT_DELAY : this.config.reconnectDelay
    let maxDelay: number = this.config.maxReconnectDelay === undefined ?
      DEFAULT_MAX_RECONNECT_DELAY : this.config.maxReconnectDelay
    let delay: number = baseDelay * Math.pow(2, this.reconnectAttempt)
    if (delay > maxDelay) {
      delay = maxDelay
    }
    this.reconnectAttempt++
    this.debug(`STOMP reconnect in ${delay}ms, attempt ${this.reconnectAttempt}`)
    this.reconnectTimer = setTimeout(() => {
      this.reconnectTimer = -1
      this.startConnection()
    }, delay)
  }

  private handleConnectionFailure(message: string): void {
    if (!this.active || this.connected) {
      return
    }
    this.clearConnectTimer()
    this.stopHeartbeat()
    this.notifyError(message)
    this.closeClient()
    this.handleDisconnected(message)
  }

  private handleDisconnected(reason: string): void {
    let wasConnected: boolean = this.connected
    this.connected = false
    this.connecting = false
    this.stopHeartbeat()
    this.clearConnectTimer()
    this.rejectAllPendingReceipts(`STOMP connection lost: ${reason}`)
    this.debug(reason)
    if (wasConnected) {
      this.notifyDisconnect(reason)
    }
    if (this.active) {
      this.scheduleReconnect()
    }
  }

  private closeClient(): void {
    let socket: webSocket.WebSocket | undefined = this.socket
    this.socket = undefined
    if (socket === undefined) {
      return
    }
    try {
      socket.off('open')
      socket.off('message')
      socket.off('close')
      socket.off('error')
      socket.close().catch((error: BusinessError) => {
        this.debug(`WebSocket close error: ${error.message}`)
      })
    } catch (error) {
      this.debug(`WebSocket close exception: ${JSON.stringify(error)}`)
    }
  }

  private startConnectTimer(): void {
    this.clearConnectTimer()
    let timeout: number = this.config.connectTimeout === undefined ?
      DEFAULT_CONNECT_TIMEOUT : this.config.connectTimeout
    this.connectTimer = setTimeout(() => {
      this.connectTimer = -1
      this.handleConnectionFailure('STOMP connect timeout')
    }, timeout)
  }

  private clearConnectTimer(): void {
    if (this.connectTimer >= 0) {
      clearTimeout(this.connectTimer)
      this.connectTimer = -1
    }
  }

  private clearReconnectTimer(): void {
    if (this.reconnectTimer >= 0) {
      clearTimeout(this.reconnectTimer)
      this.reconnectTimer = -1
    }
  }

  private resolveConnect(): void {
    if (this.connectResolve !== undefined) {
      this.connectResolve()
    }
    this.connectResolve = undefined
    this.connectReject = undefined
    this.connectPromise = undefined
  }

  /**
   * 计算最终 SEND 帧的 UTF-8 字节长度（含帧头与 content-length）。
   *
   * 调用方如希望在 headers 中携带 receipt，需要自行传入 receipt 头以得到最终帧长度。
   */
  static estimateSendFrameByteLength(destination: string, body: string,
    headers?: Record<string, string>): number {
    const frameHeaders: Record<string, string> = StompClient.buildSendHeaders(destination, body, headers)
    return StompFrameCodec.byteLength(StompFrameCodec.encode('SEND', frameHeaders, body))
  }

  private handleErrorFrame(frame: StompFrame): void {
    let message: string | undefined = frame.headers['message']
    if (message === undefined || message.length === 0) {
      message = frame.body
    }
    const errorMessage: string = `STOMP ERROR: ${message}`
    if (!this.connected) {
      this.handleFatalConnectFailure(errorMessage)
      return
    }
    this.notifyError(errorMessage)
    this.closeClient()
    this.handleDisconnected(errorMessage)
  }

  private handleFatalConnectFailure(message: string): void {
    this.active = false
    this.connecting = false
    this.connected = false
    this.clearReconnectTimer()
    this.clearConnectTimer()
    this.stopHeartbeat()
    this.parser.reset()
    this.closeClient()
    this.rejectAllPendingReceipts(message)
    this.rejectConnect(new Error(message))
    this.notifyError(message)
  }

  private rejectConnect(error: Error): void {
    const reject: ((error: Error) => void) | undefined = this.connectReject
    this.connectResolve = undefined
    this.connectReject = undefined
    this.connectPromise = undefined
    if (reject !== undefined) {
      reject(error)
    }
  }

  private static buildSendHeaders(destination: string, body: string,
    headers?: Record<string, string>): Record<string, string> {
    let frameHeaders: Record<string, string> = {}
    StompClient.mergeHeaders(frameHeaders, headers)
    frameHeaders['destination'] = destination
    if (frameHeaders['content-type'] === undefined) {
      frameHeaders['content-type'] = 'application/json'
    }
    if (body.length > 0 && frameHeaders['content-length'] === undefined) {
      frameHeaders['content-length'] = `${StompFrameCodec.byteLength(body)}`
    }
    return frameHeaders
  }

  private nextReceiptId(): string {
    this.receiptIndex++
    return `receipt-${Date.now()}-${this.receiptIndex}`
  }

  private resolveReceiptTimeout(): number {
    if (this.config.receiptTimeout === undefined || this.config.receiptTimeout < 0) {
      return DEFAULT_RECEIPT_TIMEOUT
    }
    return this.config.receiptTimeout
  }

  private rejectAllPendingReceipts(reason: string): void {
    if (this.pendingReceipts.size === 0) {
      return
    }
    let pendings: StompPendingReceipt[] = []
    this.pendingReceipts.forEach((pending: StompPendingReceipt) => {
      pendings.push(pending)
    })
    this.pendingReceipts.clear()
    for (let i = 0; i < pendings.length; i++) {
      let pending: StompPendingReceipt = pendings[i]
      if (pending.timer >= 0) {
        clearTimeout(pending.timer)
        pending.timer = -1
      }
      pending.reject(new Error(reason))
    }
  }

  private static mergeHeaders(target: Record<string, string>, source?: Record<string, string>): void {
    if (source === undefined) {
      return
    }
    let keys: string[] = Object.keys(source)
    for (let i = 0; i < keys.length; i++) {
      target[keys[i]] = source[keys[i]]
    }
  }

  private resolveHost(url: string): string {
    let schemeIndex: number = url.indexOf('://')
    let start: number = schemeIndex >= 0 ? schemeIndex + 3 : 0
    let end: number = url.length
    let slashIndex: number = url.indexOf('/', start)
    if (slashIndex >= 0) {
      end = slashIndex
    }
    let authority: string = url.substring(start, end)
    let atIndex: number = authority.lastIndexOf('@')
    if (atIndex >= 0) {
      authority = authority.substring(atIndex + 1)
    }
    return authority
  }

  private notifyConnect(): void {
    if (this.config.onConnect === undefined) {
      return
    }
    try {
      this.config.onConnect()
    } catch (error) {
      Log.error(`[StompClient] onConnect 回调异常: ${JSON.stringify(error)}`)
    }
  }

  private notifyDisconnect(reason: string): void {
    if (this.config.onDisconnect === undefined) {
      return
    }
    try {
      this.config.onDisconnect(reason)
    } catch (error) {
      Log.error(`[StompClient] onDisconnect 回调异常: ${JSON.stringify(error)}`)
    }
  }

  private notifyReceipt(receipt: StompReceipt): void {
    if (this.config.onReceipt === undefined) {
      return
    }
    try {
      this.config.onReceipt(receipt)
    } catch (error) {
      Log.error(`[StompClient] onReceipt 回调异常: ${JSON.stringify(error)}`)
    }
  }

  private notifyError(message: string): void {
    this.debug(message)
    if (this.config.onError === undefined) {
      return
    }
    try {
      this.config.onError(message)
    } catch (error) {
      Log.error(`[StompClient] onError 回调异常: ${JSON.stringify(error)}`)
    }
  }

  private debug(message: string): void {
    Log.log(`[StompClient] ${message}`)
    if (this.config.onDebug === undefined) {
      return
    }
    try {
      this.config.onDebug(message)
    } catch (error) {
      Log.error(`[StompClient] onDebug 回调异常: ${JSON.stringify(error)}`)
    }
  }
}
