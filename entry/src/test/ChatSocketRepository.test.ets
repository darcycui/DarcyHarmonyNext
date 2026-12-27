import { describe, it, expect } from '@ohos/hypium'
import {
  ChatSocketRepository,
  ChatSocketListener,
  IChatSocketCodec,
  IStompTransport,
  StompTransportFactory
} from '../main/ets/pages/main/chat/repository/ChatSocketRepository'
import { StompClientConfig, StompIncomingMessage, StompReceipt, StompMessageHandler } from 'library_network'
import { STOMPMessage } from 'library_network'
import { MessageReadStatusRequest } from 'library_network'
import { MessageReadStatusResponse } from 'library_network'
import { MessageKey } from 'library_crypto/src/main/ets/x3dh/model/MessageKey'

class FakeTransport implements IStompTransport {
  config: StompClientConfig | undefined = undefined
  connected: boolean = false
  subscriptions: Map<string, StompMessageHandler> = new Map<string, StompMessageHandler>()
  sent: string[] = []
  sentWithReceipt: string[] = []
  sentBodies: string[] = []
  sentHeaders: Record<string, string>[] = []
  disconnectCalled: boolean = false

  connect(): Promise<void> {
    this.connected = true
    return Promise.resolve()
  }

  disconnect(): Promise<void> {
    this.disconnectCalled = true
    this.connected = false
    return Promise.resolve()
  }

  isConnected(): boolean {
    return this.connected
  }

  subscribe(destination: string, handler: StompMessageHandler, headers?: Record<string, string>): string {
    this.subscriptions.set(destination, handler)
    return `sub-${destination}`
  }

  unsubscribe(id: string, headers?: Record<string, string>): void {
  }

  send(destination: string, body: string, headers?: Record<string, string>): void {
    this.sent.push(destination)
    this.sentBodies.push(body)
    this.sentHeaders.push(headers ?? {})
  }

  sendWithReceipt(destination: string, body: string, headers?: Record<string, string>,
    timeoutMs?: number): Promise<StompReceipt> {
    this.sentWithReceipt.push(destination)
    this.sentBodies.push(body)
    this.sentHeaders.push(headers ?? {})
    const receipt: StompReceipt = { id: 'receipt-1', headers: {} }
    return Promise.resolve(receipt)
  }
}

class FakeCodec implements IChatSocketCodec {
  message: STOMPMessage | undefined = undefined
  readStatus: MessageReadStatusResponse | undefined = undefined
  encodeResult: string = 'encrypted-body'

  decodeMessage(frame: StompIncomingMessage): STOMPMessage | undefined {
    return this.message
  }

  decodeReadStatus(frame: StompIncomingMessage): MessageReadStatusResponse | undefined {
    return this.readStatus
  }

  encodeSendBody(message: STOMPMessage, headers: Record<string, string>): string {
    return this.encodeResult
  }

  encodeReadStatusBody(request: MessageReadStatusRequest, headers: Record<string, string>): string {
    return this.encodeResult
  }
}

class RecordingListener implements ChatSocketListener {
  connected: number = 0
  disconnected: string = ''
  errors: string[] = []
  messages: STOMPMessage[] = []
  headers: Record<string, string>[] = []
  readStatuses: MessageReadStatusResponse[] = []
  receipts: string[] = []

  onConnected(): void {
    this.connected++
  }

  onDisconnected(reason: string): void {
    this.disconnected = reason
  }

  onError(message: string): void {
    this.errors.push(message)
  }

  onMessage(message: STOMPMessage, headers: Record<string, string>): void {
    this.messages.push(message)
    this.headers.push(headers)
  }

  onReadStatus(response: MessageReadStatusResponse): void {
    this.readStatuses.push(response)
  }

  onSendReceipt(msgId: string): void {
    this.receipts.push(msgId)
  }
}

function buildKey(): MessageKey {
  return new MessageKey(1, 2, 'dh', 'mk', 'mac', 'iv', 7, 3, '/private')
}

function buildFrame(url: string, body: string): StompIncomingMessage {
  const headers: Record<string, string> = {}
  if (url.length > 0) {
    headers['url'] = url
  }
  const frame: StompIncomingMessage = { command: 'MESSAGE', headers: headers, body: body }
  return frame
}

function buildRepository(fake: FakeTransport, codec: FakeCodec): ChatSocketRepository {
  const factory: StompTransportFactory = (config: StompClientConfig): IStompTransport => {
    fake.config = config
    return fake
  }
  return new ChatSocketRepository(factory, codec)
}

export default function chatSocketRepositoryTest() {
  describe('chatSocketRepository', () => {
    it('connect_should_build_kmp_parity_config', 0, async () => {
      const fake = new FakeTransport()
      const codec = new FakeCodec()
      const repository = buildRepository(fake, codec)
      await repository.connect(1, 2, 'token-abc', new RecordingListener())
      expect(fake.config !== undefined).assertTrue()
      const config: StompClientConfig = fake.config!
      expect(config.connectHeaders!['Authorization']).assertEqual('token-abc')
      expect(config.heartbeatOutgoing).assertEqual(10_000)
      expect(config.heartbeatIncoming).assertEqual(10_000)
      expect(config.receiptTimeout).assertEqual(10_000)
      expect(config.connectTimeout).assertEqual(30_000)
      expect(config.url.endsWith('/stomp-ws')).assertTrue()
      expect(config.handshakeHeaders !== undefined).assertTrue()
      expect(config.handshakeHeaders!['Authorization']).assertEqual('token-abc')
      expect(config.caPath).assertUndefined()
    })

    it('connect_should_subscribe_private_and_read_status_queues', 0, async () => {
      const fake = new FakeTransport()
      const repository = buildRepository(fake, new FakeCodec())
      await repository.connect(1, 2, 'token-abc', new RecordingListener())
      expect(fake.subscriptions.has('/user/queue/message')).assertTrue()
      expect(fake.subscriptions.has('/user/queue/message/read')).assertTrue()
    })

    it('incoming_private_frame_should_route_decoded_message', 0, async () => {
      const fake = new FakeTransport()
      const codec = new FakeCodec()
      codec.message = new STOMPMessage({ senderId: 2, receiverId: 1, msgId: 'm-1' })
      const listener = new RecordingListener()
      const repository = buildRepository(fake, codec)
      await repository.connect(1, 2, 'token', listener)
      const handler: StompMessageHandler = fake.subscriptions.get('/user/queue/message')!
      handler(buildFrame('/private', 'enc'))
      expect(listener.messages.length).assertEqual(1)
      expect(listener.messages[0].msgId).assertEqual('m-1')
      expect(listener.headers[0]['url']).assertEqual('/private')
    })

    it('incoming_frame_of_other_pair_should_be_ignored', 0, async () => {
      const fake = new FakeTransport()
      const codec = new FakeCodec()
      codec.message = new STOMPMessage({ senderId: 9, receiverId: 8, msgId: 'm-x' })
      const listener = new RecordingListener()
      const repository = buildRepository(fake, codec)
      await repository.connect(1, 2, 'token', listener)
      fake.subscriptions.get('/user/queue/message')!(buildFrame('', 'enc'))
      expect(listener.messages.length).assertEqual(0)
    })

    it('decode_failure_should_report_error', 0, async () => {
      const fake = new FakeTransport()
      const codec = new FakeCodec()
      codec.message = undefined
      const listener = new RecordingListener()
      const repository = buildRepository(fake, codec)
      await repository.connect(1, 2, 'token', listener)
      fake.subscriptions.get('/user/queue/message')!(buildFrame('', 'enc'))
      expect(listener.errors.length).assertEqual(1)
    })

    it('send_private_should_use_send_with_receipt_and_notify_receipt', 0, async () => {
      const fake = new FakeTransport()
      const codec = new FakeCodec()
      const listener = new RecordingListener()
      const repository = buildRepository(fake, codec)
      await repository.connect(1, 2, 'token', listener)
      const message = new STOMPMessage({ senderId: 1, receiverId: 2, msgId: 'm-2' })
      repository.sendPrivateMessage(message, buildKey())
      expect(fake.sentWithReceipt.length).assertEqual(1)
      expect(fake.sentWithReceipt[0]).assertEqual('/app/sendPrivateMessage')
      expect(fake.sentHeaders[0]['url']).assertEqual('/private')
      expect(fake.sentHeaders[0]['fromUserId']).assertEqual('1')
      expect(fake.sentHeaders[0]['receipt']).assertEqual('receipt-m-2')
      await new Promise<void>((resolve: () => void) => setTimeout(() => resolve(), 0))
      expect(listener.receipts.length).assertEqual(1)
      expect(listener.receipts[0]).assertEqual('m-2')
    })

    it('send_private_with_encode_failure_should_report_error_and_not_send', 0, async () => {
      const fake = new FakeTransport()
      const codec = new FakeCodec()
      codec.encodeResult = ''
      const listener = new RecordingListener()
      const repository = buildRepository(fake, codec)
      await repository.connect(1, 2, 'token', listener)
      repository.sendPrivateMessage(new STOMPMessage({ msgId: 'm-3' }), buildKey())
      expect(fake.sentWithReceipt.length).assertEqual(0)
      expect(listener.errors.length).assertEqual(1)
    })

    it('send_read_status_should_use_receipt_to_mark_destination', 0, async () => {
      const fake = new FakeTransport()
      const codec = new FakeCodec()
      const repository = buildRepository(fake, codec)
      await repository.connect(1, 2, 'token', new RecordingListener())
      const request = new MessageReadStatusRequest({
        userId: 1,
        targetId: 2,
        fromUserName: 'alice',
        targetName: 'bob',
        msgIds: ['m-4'],
        conversationType: 1,
        clientType: '',
        deviceId: ''
      })
      repository.sendReadStatus(request, 1, 2)
      expect(fake.sentWithReceipt.length).assertEqual(1)
      expect(fake.sentWithReceipt[0]).assertEqual('/app/markMessageRead')
      expect(fake.sentHeaders[0]['url']).assertEqual('/private/readStatus')
    })

    it('disconnect_should_call_transport_disconnect', 0, async () => {
      const fake = new FakeTransport()
      const repository = buildRepository(fake, new FakeCodec())
      await repository.connect(1, 2, 'token', new RecordingListener())
      await repository.disconnect()
      expect(fake.disconnectCalled).assertTrue()
    })

    it('validate_private_when_not_connected_should_return_error', 0, () => {
      const fake = new FakeTransport()
      const repository = buildRepository(fake, new FakeCodec())
      expect(repository.validatePrivateMessage(new STOMPMessage({ msgId: 'm-5' }), buildKey()))
        .assertEqual('STOMP 未连接')
    })

    it('validate_private_when_encode_fails_should_return_error', 0, async () => {
      const fake = new FakeTransport()
      const codec = new FakeCodec()
      codec.encodeResult = ''
      const repository = buildRepository(fake, codec)
      await repository.connect(1, 2, 'token', new RecordingListener())
      expect(repository.validatePrivateMessage(new STOMPMessage({ msgId: 'm-6' }), buildKey()))
        .assertEqual('帧体加密失败，请确认已完成密钥交换')
    })

    it('validate_private_when_frame_exceeds_limit_should_return_error', 0, async () => {
      const fake = new FakeTransport()
      const codec = new FakeCodec()
      codec.encodeResult = 'a'.repeat(200_000)
      const repository = buildRepository(fake, codec)
      await repository.connect(1, 2, 'token', new RecordingListener())
      expect(repository.validatePrivateMessage(new STOMPMessage({ msgId: 'm-7' }), buildKey()))
        .assertEqual('消息超过服务端 128KB 上限')
    })

    it('validate_private_when_frame_fits_should_pass', 0, async () => {
      const fake = new FakeTransport()
      const codec = new FakeCodec()
      codec.encodeResult = 'small-body'
      const repository = buildRepository(fake, codec)
      await repository.connect(1, 2, 'token', new RecordingListener())
      expect(repository.validatePrivateMessage(new STOMPMessage({ msgId: 'm-8' }), buildKey())).assertEqual('')
    })
  })
}
