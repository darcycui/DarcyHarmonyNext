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
}
