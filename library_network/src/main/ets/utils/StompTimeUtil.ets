import { Log } from 'static_library_common'

/**
 * STOMP 服务端时间格式工具
 *
 * 服务端 TimeUtil 使用 `yyyy-MM-dd HH:mm:ss.SSS`（本地时间）格式，
 * 不支持 epoch 毫秒字符串，这里负责客户端发送格式化、接收解析与入库归一化。
 */
export class StompTimeUtil {
  /**
   * 将毫秒时间戳格式化为服务端可解析的 `yyyy-MM-dd HH:mm:ss.SSS`
   * @param timestampMs 毫秒时间戳
   * @returns 格式化字符串；无效时间或异常时返回空字符串
   */
  static formatSendTime(timestampMs: number): string {
    try {
      if (!Number.isFinite(timestampMs)) {
        return ''
      }
      const date: Date = new Date(timestampMs)
      const year: number = date.getFullYear()
      const month: number = date.getMonth() + 1
      const day: number = date.getDate()
      const hour: number = date.getHours()
      const minute: number = date.getMinutes()
      const second: number = date.getSeconds()
      const millis: number = date.getMilliseconds()
      return `${year}-${('0' + month).slice(-2)}-${('0' + day).slice(-2)} ` +
        `${('0' + hour).slice(-2)}:${('0' + minute).slice(-2)}:${('0' + second).slice(-2)}.` +
        `${('00' + millis).slice(-3)}`
    } catch (error) {
      Log.error(`[StompTimeUtil] formatSendTime 异常: ${JSON.stringify(error)}`)
      return ''
    }
  }

  /**
   * 解析服务端时间字符串为毫秒时间戳
   * 支持 `yyyy-MM-dd HH:mm:ss.SSS`、`yyyy-MM-dd'T'HH:mm:ss.SSS` 及历史 epoch 毫秒字符串。
   * @param value 时间字符串
   * @returns 毫秒时间戳；无法解析或异常时返回 0
   */
  static parseSendTime(value: string): number {
    try {
      const trimmed: string = value.trim()
      if (trimmed.length === 0) {
        return 0
      }
      if (/^\d+$/.test(trimmed)) {
        const epoch: number = Number(trimmed)
        return Number.isFinite(epoch) ? epoch : 0
      }
      if (trimmed.length < 19) {
        return 0
      }
      const dateSeparator: string = trimmed.substring(10, 11)
      if (dateSeparator !== ' ' && dateSeparator !== 'T') {
        return 0
      }
      if (trimmed.substring(4, 5) !== '-' || trimmed.substring(7, 8) !== '-' ||
        trimmed.substring(13, 14) !== ':' || trimmed.substring(16, 17) !== ':') {
        return 0
      }
      if (trimmed.length > 19 && trimmed.substring(19, 20) !== '.') {
        return 0
      }
      const millisRaw: string = trimmed.length > 20 ? trimmed.substring(20) : ''
      if (millisRaw.length > 3) {
        return 0
      }
      const yearText: string = trimmed.substring(0, 4)
      const monthText: string = trimmed.substring(5, 7)
      const dayText: string = trimmed.substring(8, 10)
      const hourText: string = trimmed.substring(11, 13)
      const minuteText: string = trimmed.substring(14, 16)
      const secondText: string = trimmed.substring(17, 19)
      if (!/^\d+$/.test(yearText) || !/^\d+$/.test(monthText) || !/^\d+$/.test(dayText) ||
        !/^\d+$/.test(hourText) || !/^\d+$/.test(minuteText) || !/^\d+$/.test(secondText) ||
        (millisRaw.length > 0 && !/^\d+$/.test(millisRaw))) {
        return 0
      }
      const year: number = Number(yearText)
      const month: number = Number(monthText)
      const day: number = Number(dayText)
      const hour: number = Number(hourText)
      const minute: number = Number(minuteText)
      const second: number = Number(secondText)
      const millis: number = Number((millisRaw + '00').slice(0, 3))
      const date: Date = new Date(year, month - 1, day, hour, minute, second, millis)
      const timestamp: number = date.getTime()
      if (Number.isNaN(timestamp) || !Number.isFinite(timestamp)) {
        return 0
      }
      return timestamp
    } catch (error) {
      Log.error(`[StompTimeUtil] parseSendTime 异常: ${JSON.stringify(error)}`)
      return 0
    }
  }

  /**
   * 将服务端时间字符串归一化为 epoch 毫秒字符串
   * @param value 时间字符串
   * @param fallbackMs 无法解析时使用的兜底毫秒时间戳
   * @returns epoch 毫秒字符串
   */
  static normalizeToEpoch(value: string, fallbackMs: number): string {
    try {
      const parsed: number = StompTimeUtil.parseSendTime(value)
      if (parsed > 0) {
        return parsed.toString()
      }
      return fallbackMs.toString()
    } catch (error) {
      Log.error(`[StompTimeUtil] normalizeToEpoch 异常: ${JSON.stringify(error)}`)
      return fallbackMs.toString()
    }
  }
}
