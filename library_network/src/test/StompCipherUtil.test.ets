import { describe, it, expect } from '@ohos/hypium'
import { StompCipherUtil } from '../main/ets/network/websocket/stomp/StompCipherUtil'

export default function stompCipherUtilTest() {
  describe('stompCipherUtil', () => {
    it('build_aad_should_prefix_ws_scheme', 0, () => {
      expect(StompCipherUtil.buildAad('/private')).assertEqual('WS:/private')
    })

    it('build_aad_should_strip_url_scheme_and_host', 0, () => {
      expect(StompCipherUtil.buildAad('ws://192.168.0.101:7443/private')).assertEqual('WS:/private')
      expect(StompCipherUtil.buildAad('wss://darcycui.com.cn/private/readStatus'))
        .assertEqual('WS:/private/readStatus')
    })

    it('build_aad_empty_url_should_fallback_to_root', 0, () => {
      expect(StompCipherUtil.buildAad('')).assertEqual('WS:/')
    })
  })
}
