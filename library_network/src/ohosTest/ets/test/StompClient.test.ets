import { describe, expect, it } from '@ohos/hypium'
import { http } from '@kit.NetworkKit'
import { ArrayUtil, HashUtil, Log } from 'static_library_common'
import {
  StompClient,
  StompClientConfig,
  StompIncomingMessage,
  StompReceipt
} from '../../../main/ets/network/websocket/stomp/StompClient'
import { StompFrameCodec } from '../../../main/ets/network/websocket/stomp/StompFrame'
import { Websockets } from '../../../main/ets/network/websocket/server/Websockets'
import { Urls } from '../../../main/ets/network/http/url/Urls'

const TEST_PHONE: string = '13800138000'
const TEST_PASSWORD: string = '123456'
const WS_URL: string = Websockets.WEBSOCKET_URL_WS_LOCAL
const CONNECT_TIMEOUT: number = 15_000
const WAIT_TIMEOUT: number = 10_000
const RECEIPT_TIMEOUT: number = 10_000
const FRAME_DELAY: number = 300

interface LoginApiResult {
  token: string
}

interface LoginApiResponse {
  result?: LoginApiResult
  error_code: number
  reason: string
}

class ClientEvents {
  connected: boolean = false
  disconnected: boolean = false
  disconnectReason: string = ''
  errors: string[] = []
  receipts: StompReceipt[] = []
}

let cachedToken: string = ''
let topicIndex: number = 0

async function getToken(): Promise<string> {
  if (cachedToken.length > 0) {
    return cachedToken
  }
  const passwordHash: string = HashUtil.sha256FromBytesSync(ArrayUtil.stringToBytes(TEST_PASSWORD))
  const body: string = `{"phone":"${TEST_PHONE}","password":"${passwordHash}"}`
  const request = http.createHttp()
  try {
    const options: http.HttpRequestOptions = {
      method: http.RequestMethod.POST,
      header: { 'Content-Type': 'application/json' },
      extraData: body,
      expectDataType: http.HttpDataType.STRING,
      connectTimeout: CONNECT_TIMEOUT,
      readTimeout: CONNECT_TIMEOUT
    }
    const response: http.HttpResponse = await request.request(Urls.LOGIN_URL, options)
    const text: string = typeof response.result === 'string' ? response.result : JSON.stringify(response.result)
    const parsed: LoginApiResponse = JSON.parse(text) as LoginApiResponse
    if (parsed.error_code !== 0 || parsed.result === undefined) {
      throw new Error(`登录失败: error_code=${parsed.error_code} reason=${parsed.reason}`)
    }
    cachedToken = parsed.result.token
    return cachedToken
  } finally {
    request.destroy()
  }
}

function delay(ms: number): Promise<void> {
  return new Promise<void>((resolve: () => void): void => {
    setTimeout(resolve, ms)
  })
}

async function waitUntil(predicate: () => boolean, timeoutMs: number): Promise<boolean> {
  const start: number = Date.now()
  while (Date.now() - start < timeoutMs) {
    if (predicate()) {
      return true
    }
    await delay(50)
  }
  return predicate()
}

function hasReceipt(events: ClientEvents, receiptId: string): boolean {
  for (let i = 0; i < events.receipts.length; i++) {
    if (events.receipts[i].id === receiptId) {
      return true
    }
  }
  return false
}

async function captureReject(promise: Promise<StompReceipt>): Promise<string> {
  try {
    await promise
    return ''
  } catch (error) {
    if (error instanceof Error) {
      return error.message
    }
    return JSON.stringify(error)
  }
}

function nextTopic(): string {
  topicIndex++
  return `/topic/darcy-stomp-test-${Date.now()}-${topicIndex}`
}

function createClient(token: string, events: ClientEvents): StompClient {
  const connectHeaders: Record<string, string> = {}
  connectHeaders['Authorization'] = token
  const config: StompClientConfig = {
    url: WS_URL,
    connectHeaders: connectHeaders,
    connectTimeout: CONNECT_TIMEOUT,
    heartbeatOutgoing: 0,
    heartbeatIncoming: 0,
    reconnectDelay: 500,
    maxReconnectDelay: 1_000,
    receiptTimeout: RECEIPT_TIMEOUT,
    onConnect: (): void => {
      events.connected = true
    },
    onDisconnect: (reason: string): void => {
      events.disconnected = true
      events.disconnectReason = reason
    },
    onError: (message: string): void => {
      events.errors.push(message)
    },
    onReceipt: (receipt: StompReceipt): void => {
      events.receipts.push(receipt)
    }
  }
  return new StompClient(config)
}

async function connectClient(client: StompClient, timeoutMs: number): Promise<void> {
  let timer: number = -1
  const timeout: Promise<void> = new Promise<void>((_resolve: () => void, reject: (error: Error) => void): void => {
    timer = setTimeout(() => {
      reject(new Error(`StompClient 连接超时: ${timeoutMs}ms`))
    }, timeoutMs)
  })
  try {
    await Promise.race([client.connect(), timeout])
  } finally {
    if (timer >= 0) {
      clearTimeout(timer)
    }
  }
}

async function disconnectQuietly(client: StompClient): Promise<void> {
  try {
    await Promise.race([client.disconnect(), delay(3_000)])
  } catch (error) {
    Log.warn(`StompClient disconnect 异常: ${JSON.stringify(error)}`)
  }
}

async function captureConnectReject(client: StompClient, timeoutMs: number): Promise<string> {
  let timer: number = -1
  const timeout: Promise<void> = new Promise<void>((_resolve: () => void, reject: (error: Error) => void): void => {
    timer = setTimeout(() => {
      reject(new Error('CONNECT_TIMEOUT'))
    }, timeoutMs)
  })
  try {
    await Promise.race([client.connect(), timeout])
    return ''
  } catch (error) {
    if (error instanceof Error) {
      return error.message
    }
    return JSON.stringify(error)
  } finally {
    if (timer >= 0) {
      clearTimeout(timer)
    }
  }
}

export default function stompClientTest() {
  describe('stompClient', () => {
    it('connect_real_ws_should_resolve_and_notify', 0, async () => {
      const token: string = await getToken()
      const events: ClientEvents = new ClientEvents()
      const client: StompClient = createClient(token, events)
      try {
        await connectClient(client, CONNECT_TIMEOUT)
        expect(client.isConnected()).assertTrue()
        expect(events.connected).assertTrue()
        expect(events.errors.length).assertEqual(0)
      } finally {
        await disconnectQuietly(client)
      }
    })

    it('subscribe_then_send_should_receive_message', 0, async () => {
      const token: string = await getToken()
      const events: ClientEvents = new ClientEvents()
      const client: StompClient = createClient(token, events)
      const topic: string = nextTopic()
      const received: StompIncomingMessage[] = []
      try {
        await connectClient(client, CONNECT_TIMEOUT)
        client.subscribe(topic, (message: StompIncomingMessage): void => {
          received.push(message)
        })
        await delay(FRAME_DELAY)
        const body: string = `{"content":"hello","timestamp":${Date.now()}}`
        client.send(topic, body)
        const arrived: boolean = await waitUntil((): boolean => received.length > 0, WAIT_TIMEOUT)
        expect(arrived).assertTrue()
        expect(received[0].command).assertEqual('MESSAGE')
        expect(received[0].body).assertEqual(body)
        expect(received[0].headers['destination']).assertEqual(topic)
        expect(events.errors.length).assertEqual(0)
      } finally {
        await disconnectQuietly(client)
      }
    })

    it('subscribe_before_connect_should_resubscribe_and_receive', 0, async () => {
      const token: string = await getToken()
      const events: ClientEvents = new ClientEvents()
      const client: StompClient = createClient(token, events)
      const topic: string = nextTopic()
      const received: StompIncomingMessage[] = []
      try {
        client.subscribe(topic, (message: StompIncomingMessage): void => {
          received.push(message)
        })
        await connectClient(client, CONNECT_TIMEOUT)
        await delay(FRAME_DELAY)
        const body: string = `{"content":"resubscribe","timestamp":${Date.now()}}`
        client.send(topic, body)
        const arrived: boolean = await waitUntil((): boolean => received.length > 0, WAIT_TIMEOUT)
        expect(arrived).assertTrue()
        expect(received[0].body).assertEqual(body)
        expect(received[0].headers['subscription'] !== undefined).assertTrue()
      } finally {
        await disconnectQuietly(client)
      }
    })

    it('unsubscribe_should_stop_receiving_message', 0, async () => {
      const token: string = await getToken()
      const events: ClientEvents = new ClientEvents()
      const client: StompClient = createClient(token, events)
      const topic: string = nextTopic()
      const received: StompIncomingMessage[] = []
      try {
        await connectClient(client, CONNECT_TIMEOUT)
        const id: string = client.subscribe(topic, (message: StompIncomingMessage): void => {
          received.push(message)
        })
        await delay(FRAME_DELAY)
        client.send(topic, `{"index":1}`)
        expect(await waitUntil((): boolean => received.length === 1, WAIT_TIMEOUT)).assertTrue()
        client.unsubscribe(id)
        await delay(FRAME_DELAY)
        client.send(topic, `{"index":2}`)
        await delay(1_500)
        expect(received.length).assertEqual(1)
      } finally {
        await disconnectQuietly(client)
      }
    })

    it('send_with_receipt_should_resolve_and_notify', 0, async () => {
      const token: string = await getToken()
      const events: ClientEvents = new ClientEvents()
      const client: StompClient = createClient(token, events)
      const topic: string = nextTopic()
      try {
        await connectClient(client, CONNECT_TIMEOUT)
        const body: string = `{"content":"receipt","timestamp":${Date.now()}}`
        const receipt: StompReceipt = await client.sendWithReceipt(topic, body)
        expect(receipt.id.length > 0).assertTrue()
        expect(receipt.headers['receipt-id']).assertEqual(receipt.id)
        expect(await waitUntil((): boolean => hasReceipt(events, receipt.id), WAIT_TIMEOUT)).assertTrue()
        expect(events.errors.length).assertEqual(0)
      } finally {
        await disconnectQuietly(client)
      }
    })

    it('subscribe_with_receipt_should_resolve_pending_receipt', 0, async () => {
      const token: string = await getToken()
      const events: ClientEvents = new ClientEvents()
      const client: StompClient = createClient(token, events)
      const topic: string = nextTopic()
      const receiptId: string = `subscribe-${Date.now()}`
      try {
        await connectClient(client, CONNECT_TIMEOUT)
        const pending: Promise<StompReceipt> = client.waitForReceipt(receiptId, RECEIPT_TIMEOUT)
        const headers: Record<string, string> = {}
        headers['receipt'] = receiptId
        client.subscribe(topic, (_message: StompIncomingMessage): void => {
        }, headers)
        const receipt: StompReceipt = await pending
        expect(receipt.id).assertEqual(receiptId)
        expect(receipt.headers['receipt-id']).assertEqual(receiptId)
        expect(hasReceipt(events, receiptId)).assertTrue()
        expect(events.errors.length).assertEqual(0)
      } finally {
        await disconnectQuietly(client)
      }
    })

    it('unsubscribe_with_receipt_should_resolve_pending_receipt', 0, async () => {
      const token: string = await getToken()
      const events: ClientEvents = new ClientEvents()
      const client: StompClient = createClient(token, events)
      const topic: string = nextTopic()
      const receiptId: string = `unsubscribe-${Date.now()}`
      try {
        await connectClient(client, CONNECT_TIMEOUT)
        const id: string = client.subscribe(topic, (_message: StompIncomingMessage): void => {
        })
        await delay(FRAME_DELAY)
        const pending: Promise<StompReceipt> = client.waitForReceipt(receiptId, RECEIPT_TIMEOUT)
        const headers: Record<string, string> = {}
        headers['receipt'] = receiptId
        client.unsubscribe(id, headers)
        const receipt: StompReceipt = await pending
        expect(receipt.id).assertEqual(receiptId)
        expect(receipt.headers['receipt-id']).assertEqual(receiptId)
        expect(hasReceipt(events, receiptId)).assertTrue()
        expect(events.errors.length).assertEqual(0)
      } finally {
        await disconnectQuietly(client)
      }
    })

    it('wait_for_receipt_should_timeout', 0, async () => {
      const token: string = await getToken()
      const events: ClientEvents = new ClientEvents()
      const client: StompClient = createClient(token, events)
      const receiptId: string = `missing-${Date.now()}`
      try {
        await connectClient(client, CONNECT_TIMEOUT)
        const start: number = Date.now()
        const message: string = await captureReject(client.waitForReceipt(receiptId, 300))
        expect(message).assertEqual(`STOMP receipt timeout: ${receiptId}`)
        expect(Date.now() - start >= 300).assertTrue()
      } finally {
        await disconnectQuietly(client)
      }
    })

    it('send_with_receipt_without_connect_should_reject', 0, async () => {
      const events: ClientEvents = new ClientEvents()
      const client: StompClient = createClient('', events)
      const message: string = await captureReject(client.sendWithReceipt('/topic/darcy-stomp-test', '{}'))
      expect(message).assertEqual('STOMP client is not connected')
    })

    it('disconnect_should_reject_pending_receipt', 0, async () => {
      const token: string = await getToken()
      const events: ClientEvents = new ClientEvents()
      const client: StompClient = createClient(token, events)
      const receiptId: string = `pending-${Date.now()}`
      await connectClient(client, CONNECT_TIMEOUT)
      const rejection: Promise<string> = captureReject(client.waitForReceipt(receiptId, RECEIPT_TIMEOUT))
      await client.disconnect()
      expect(await rejection).assertEqual('STOMP client disconnected')
      expect(client.isConnected()).assertFalse()
      expect(events.receipts.length).assertEqual(0)
    })

    it('send_without_connect_should_throw', 0, async () => {
      const events: ClientEvents = new ClientEvents()
      const client: StompClient = createClient('', events)
      try {
        expect((): void => {
          client.send('/topic/darcy-stomp-test', '{}')
        }).assertThrowError('STOMP client is not connected')
      } finally {
        await disconnectQuietly(client)
      }
    })

    it('disconnect_should_notify_and_clear_connected_state', 0, async () => {
      const token: string = await getToken()
      const events: ClientEvents = new ClientEvents()
      const client: StompClient = createClient(token, events)
      await connectClient(client, CONNECT_TIMEOUT)
      expect(client.isConnected()).assertTrue()
      await client.disconnect()
      expect(client.isConnected()).assertFalse()
      expect(events.disconnected).assertTrue()
      expect(events.disconnectReason).assertEqual('client disconnect')
    })

    it('connect_with_invalid_token_should_reject_and_stop_reconnect', 0, async () => {
      const events: ClientEvents = new ClientEvents()
      const client: StompClient = createClient('Bearer invalid-token-for-test', events)
      try {
        const message: string = await captureConnectReject(client, CONNECT_TIMEOUT)
        expect(message.startsWith('STOMP ERROR:')).assertTrue()
        expect(client.isConnected()).assertFalse()
        const errorCount: number = events.errors.length
        expect(errorCount >= 1).assertTrue()
        await delay(1_500)
        expect(events.errors.length).assertEqual(errorCount)
      } finally {
        await disconnectQuietly(client)
      }
    })

    it('estimate_send_frame_byte_length_should_include_headers_and_body', 0, () => {
      const body: string = '{"content":"hello"}'
      const byteLength: number = StompClient.estimateSendFrameByteLength('/app/sendPrivateMessage', body)
      expect(byteLength > StompFrameCodec.byteLength(body)).assertTrue()
    })

    it('estimate_send_frame_byte_length_should_match_128kb_boundary', 0, () => {
      const destination: string = '/app/sendPrivateMessage'
      const probeBody: string = 'a'.repeat(100_000)
      const overhead: number = StompClient.estimateSendFrameByteLength(destination, probeBody) - probeBody.length
      const limit: number = 128 * 1024
      const exactBody: string = 'a'.repeat(limit - overhead)
      expect(StompClient.estimateSendFrameByteLength(destination, exactBody)).assertEqual(limit)
      expect(StompClient.estimateSendFrameByteLength(destination, exactBody + 'a')).assertEqual(limit + 1)
    })

    it('estimate_send_frame_byte_length_should_include_receipt_header', 0, () => {
      const destination: string = '/app/sendPrivateMessage'
      const body: string = '{"content":"hello"}'
      const base: number = StompClient.estimateSendFrameByteLength(destination, body)
      const headers: Record<string, string> = {}
      headers['receipt'] = 'receipt-1'
      const withReceipt: number = StompClient.estimateSendFrameByteLength(destination, body, headers)
      expect(withReceipt - base).assertEqual(StompFrameCodec.byteLength('receipt:receipt-1\n'))
    })
  })
}
