import { describe, it, expect } from '@ohos/hypium'
import { StompFrame, StompFrameCodec, StompFrameParser } from '../main/ets/network/websocket/stomp/StompFrame'

export default function stompFrameTest() {
  describe('stompFrame', () => {
    it('encode_connect_frame', 0, () => {
      let headers: Record<string, string> = {}
      headers['accept-version'] = '1.2,1.1,1.0'
      headers['host'] = 'example.com'
      let raw: string = StompFrameCodec.encode('CONNECT', headers)
      expect(raw.startsWith('CONNECT\n')).assertTrue()
      expect(raw.endsWith(StompFrameCodec.NULL)).assertTrue()
      expect(raw.indexOf('accept-version:1.2,1.1,1.0\n') >= 0).assertTrue()
    })

    it('parse_single_frame', 0, () => {
      let parser: StompFrameParser = new StompFrameParser()
      let frames = parser.append('MESSAGE\nsubscription:sub-0\ndestination:/topic/a\n\nhello\u0000')
      expect(frames.length).assertEqual(1)
      expect(frames[0].command).assertEqual('MESSAGE')
      expect(frames[0].headers['subscription']).assertEqual('sub-0')
      expect(frames[0].headers['destination']).assertEqual('/topic/a')
      expect(frames[0].body).assertEqual('hello')
    })

    it('parse_split_frame', 0, () => {
      let parser: StompFrameParser = new StompFrameParser()
      let first = parser.append('MESSAGE\nsubscription:sub-0\n\nhe')
      expect(first.length).assertEqual(0)
      let second = parser.append('llo\u0000')
      expect(second.length).assertEqual(1)
      expect(second[0].body).assertEqual('hello')
    })

    it('parse_multiple_frames', 0, () => {
      let parser: StompFrameParser = new StompFrameParser()
      let frames = parser.append('MESSAGE\nsubscription:a\n\n1\u0000MESSAGE\nsubscription:b\n\n2\u0000')
      expect(frames.length).assertEqual(2)
      expect(frames[0].body).assertEqual('1')
      expect(frames[1].body).assertEqual('2')
    })

    it('ignore_heartbeat', 0, () => {
      let parser: StompFrameParser = new StompFrameParser()
      let heartbeats = parser.append('\n\n')
      expect(heartbeats.length).assertEqual(0)
      let frames = parser.append('\nMESSAGE\nsubscription:a\n\n1\u0000')
      expect(frames.length).assertEqual(1)
    })

    it('escape_and_unescape_headers', 0, () => {
      let headers: Record<string, string> = {}
      headers['x-test'] = 'a:b\nc\\d'
      let raw: string = StompFrameCodec.encode('SEND', headers, 'body')
      let parser: StompFrameParser = new StompFrameParser()
      let frames = parser.append(raw)
      expect(frames.length).assertEqual(1)
      expect(frames[0].headers['x-test']).assertEqual('a:b\nc\\d')
      expect(frames[0].body).assertEqual('body')
    })

    it('utf8_byte_length', 0, () => {
      expect(StompFrameCodec.byteLength('abc')).assertEqual(3)
      expect(StompFrameCodec.byteLength('你好')).assertEqual(6)
      expect(StompFrameCodec.byteLength('😀')).assertEqual(4)
    })

    it('parse_crlf_frame', 0, () => {
      let parser: StompFrameParser = new StompFrameParser()
      let frames = parser.append('MESSAGE\r\nsubscription:a\r\n\r\nbody\u0000')
      expect(frames.length).assertEqual(1)
      expect(frames[0].command).assertEqual('MESSAGE')
      expect(frames[0].headers['subscription']).assertEqual('a')
      expect(frames[0].body).assertEqual('body')
    })

    it('encode_frame_and_reset', 0, () => {
      let headers: Record<string, string> = {}
      headers['destination'] = '/topic/a'
      let frame: StompFrame = {
        command: 'SEND',
        headers: headers,
        body: 'hi'
      }
      let raw: string = StompFrameCodec.encodeFrame(frame)
      let parser: StompFrameParser = new StompFrameParser()
      let frames = parser.append(raw)
      expect(frames.length).assertEqual(1)
      expect(frames[0].headers['destination']).assertEqual('/topic/a')
      parser.reset()
      let next = parser.append('MESSAGE\nsubscription:a\n\n1\u0000')
      expect(next.length).assertEqual(1)
    })

    it('encode_connect_should_not_escape_headers', 0, () => {
      let headers: Record<string, string> = {}
      headers['host'] = '192.168.0.101:7443'
      headers['Authorization'] = 'Bearer a:b\\c'
      let raw: string = StompFrameCodec.encode('CONNECT', headers)
      expect(raw.indexOf('host:192.168.0.101:7443\n') >= 0).assertTrue()
      expect(raw.indexOf('Authorization:Bearer a:b\\c\n') >= 0).assertTrue()
      expect(raw.indexOf('192.168.0.101\\c7443') < 0).assertTrue()
    })

    it('parse_connected_should_not_unescape_headers', 0, () => {
      let parser: StompFrameParser = new StompFrameParser()
      let frames = parser.append('CONNECTED\nx-test:a\\nb\nheart-beat:0,0\n\n\u0000')
      expect(frames.length).assertEqual(1)
      expect(frames[0].headers['x-test']).assertEqual('a\\nb')
    })
  })
}
