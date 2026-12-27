import { HttpHelper } from '../../http/HttpHelper'

function toWebSocketUrl(httpUrl: string): string {
  if (httpUrl.startsWith('https://')) {
    return `wss://${httpUrl.substring(8)}`
  }
  if (httpUrl.startsWith('http://')) {
    return `ws://${httpUrl.substring(7)}`
  }
  return httpUrl
}

export class Websockets {
  static readonly WEBSOCKET_URL_WS_LOCAL: string = `${toWebSocketUrl(HttpHelper.BASE_HTTP_URL)}/stomp-ws`
  static readonly WEBSOCKET_URL_WSS_SERVER: string = `${toWebSocketUrl(HttpHelper.BASE_HTTP_URL_RELEASE)}/stomp-ws`
  static readonly WEBSOCKET_URL: string = Websockets.WEBSOCKET_URL_WS_LOCAL

  /**
   * 当前 WebSocket 地址是否为 WSS（随 HttpHelper.BASE_HTTP_URL 的 https 协议自动切换）
   */
  static isSecure(): boolean {
    return Websockets.WEBSOCKET_URL.startsWith('wss://')
  }
}
