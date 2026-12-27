import { describe, it, expect } from '@ohos/hypium'
import { StompTimeUtil } from '../main/ets/utils/StompTimeUtil'

export default function stompTimeUtilTest() {
  describe('stompTimeUtil', () => {
    it('format_send_time_should_match_server_pattern', 0, () => {
      const timestamp: number = new Date(2026, 0, 2, 3, 4, 5, 6).getTime()
      expect(StompTimeUtil.formatSendTime(timestamp)).assertEqual('2026-01-02 03:04:05.006')
    })

    it('parse_send_time_should_restore_local_timestamp', 0, () => {
      const timestamp: number = new Date(2026, 0, 2, 3, 4, 5, 6).getTime()
      expect(StompTimeUtil.parseSendTime('2026-01-02 03:04:05.006')).assertEqual(timestamp)
      expect(StompTimeUtil.parseSendTime('2026-01-02T03:04:05.006')).assertEqual(timestamp)
    })

    it('parse_send_time_should_accept_legacy_epoch_and_reject_invalid', 0, () => {
      expect(StompTimeUtil.parseSendTime('1700000000000')).assertEqual(1700000000000)
      expect(StompTimeUtil.parseSendTime('not-a-time')).assertEqual(0)
      expect(StompTimeUtil.parseSendTime('')).assertEqual(0)
    })

    it('normalize_to_epoch_should_prefer_parsed_value_and_fallback_otherwise', 0, () => {
      const timestamp: number = new Date(2026, 0, 2, 3, 4, 5, 6).getTime()
      expect(StompTimeUtil.normalizeToEpoch('2026-01-02 03:04:05.006', 999)).assertEqual(timestamp.toString())
      expect(StompTimeUtil.normalizeToEpoch('bad', 999)).assertEqual('999')
      expect(StompTimeUtil.normalizeToEpoch('', 999)).assertEqual('999')
    })
  })
}
