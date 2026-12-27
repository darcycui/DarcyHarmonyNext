/**
 * STOMP 协议帧模型。
 */
export interface StompFrame {
  /** 帧命令，例如 CONNECT、CONNECTED、SEND、MESSAGE、SUBSCRIBE、RECEIPT、ERROR。 */
  command: string
  /** 帧头，key/value 均为解码后的原始值。 */
  headers: Record<string, string>
  /** 帧体。 */
  body: string
}

/**
 * STOMP 1.0/1.1/1.2 文本帧编解码工具。
 *
 * 帧格式：COMMAND\nheader:value\n\nbody\0
 */
export class StompFrameCodec {
  static readonly NULL: string = '\u0000'
  static readonly LF: string = '\n'

  /**
   * 编码一个 STOMP 帧。
   */
  static encode(command: string, headers: Record<string, string>, body: string = ''): string {
    let shouldEscape: boolean = command !== 'CONNECT' && command !== 'CONNECTED' && command !== 'STOMP'
    let result: string = `${command}\n`
    let keys: string[] = Object.keys(headers)
    for (let i = 0; i < keys.length; i++) {
      let key: string = keys[i]
      if (shouldEscape) {
        result += `${StompFrameCodec.escapeHeader(key)}:${StompFrameCodec.escapeHeader(headers[key])}\n`
      } else {
        result += `${key}:${headers[key]}\n`
      }
    }
    result += '\n'
    result += body
    result += StompFrameCodec.NULL
    return result
  }

  /**
   * 编码一个已构造的帧。
   */
  static encodeFrame(frame: StompFrame): string {
    return StompFrameCodec.encode(frame.command, frame.headers, frame.body)
  }

  /**
   * 按 STOMP 1.1/1.2 规则转义帧头。
   */
  static escapeHeader(value: string): string {
    let result: string = ''
    for (let i = 0; i < value.length; i++) {
      let ch: string = value.charAt(i)
      if (ch === '\\') {
        result += '\\\\'
      } else if (ch === '\n') {
        result += '\\n'
      } else if (ch === '\r') {
        result += '\\r'
      } else if (ch === ':') {
        result += '\\c'
      } else {
        result += ch
      }
    }
    return result
  }

  /**
   * 按 STOMP 1.1/1.2 规则反转义帧头。
   */
  static unescapeHeader(value: string): string {
    let result: string = ''
    for (let i = 0; i < value.length; i++) {
      let ch: string = value.charAt(i)
      if (ch !== '\\' || i + 1 >= value.length) {
        result += ch
        continue
      }
      i++
      let next: string = value.charAt(i)
      if (next === '\\') {
        result += '\\'
      } else if (next === 'n') {
        result += '\n'
      } else if (next === 'r') {
        result += '\r'
      } else if (next === 'c') {
        result += ':'
      } else {
        result += next
      }
    }
    return result
  }

  /**
   * 计算 UTF-8 字节长度，用于 content-length 帧头。
   */
  static byteLength(value: string): number {
    let length: number = 0
    for (let i = 0; i < value.length; i++) {
      let code: number = value.charCodeAt(i)
      if (code < 0x80) {
        length += 1
      } else if (code < 0x800) {
        length += 2
      } else if (code >= 0xD800 && code <= 0xDBFF && i + 1 < value.length) {
        length += 4
        i++
      } else {
        length += 3
      }
    }
    return length
  }
}

/**
 * STOMP 增量帧解析器。
 *
 * WebSocket 消息可能粘包或拆包，append() 会把新数据追加到内部缓冲区，
 * 并返回本次能够完整解析出的所有帧。纯 LF 心跳会被忽略。
 */
export class StompFrameParser {
  private buffer: string = ''

  /**
   * 追加一段文本并返回已解析完成的帧。
   */
  append(chunk: string): StompFrame[] {
    if (chunk.length === 0) {
      return []
    }
    this.buffer += chunk
    let frames: StompFrame[] = []
    let index: number = this.buffer.indexOf(StompFrameCodec.NULL)
    while (index >= 0) {
      let raw: string = this.buffer.substring(0, index)
      this.buffer = this.buffer.substring(index + StompFrameCodec.NULL.length)
      let frame: StompFrame | undefined = StompFrameParser.parseOne(raw)
      if (frame !== undefined) {
        frames.push(frame)
      }
      index = this.buffer.indexOf(StompFrameCodec.NULL)
    }
    return frames
  }

  /**
   * 清空未完成的缓冲区。
   */
  reset(): void {
    this.buffer = ''
  }

  private static parseOne(raw: string): StompFrame | undefined {
    let start: number = 0
    while (start < raw.length) {
      let ch: string = raw.charAt(start)
      if (ch !== '\n' && ch !== '\r') {
        break
      }
      start++
    }
    if (start >= raw.length) {
      return undefined
    }
    let content: string = raw.substring(start)
    let lfIndex: number = content.indexOf('\n\n')
    let crlfIndex: number = content.indexOf('\r\n\r\n')
    let headerEnd: number = -1
    let bodyStart: number = -1
    if (lfIndex >= 0 && (crlfIndex < 0 || lfIndex <= crlfIndex)) {
      headerEnd = lfIndex
      bodyStart = lfIndex + 2
    } else if (crlfIndex >= 0) {
      headerEnd = crlfIndex
      bodyStart = crlfIndex + 4
    }
    if (headerEnd < 0) {
      return undefined
    }
    let headerText: string = content.substring(0, headerEnd)
    let body: string = content.substring(bodyStart)
    let lines: string[] = headerText.split('\n')
    if (lines.length === 0) {
      return undefined
    }
    let command: string = lines[0]
    if (command.endsWith('\r')) {
      command = command.substring(0, command.length - 1)
    }
    command = command.trim()
    if (command.length === 0) {
      return undefined
    }
    let headers: Record<string, string> = {}
    let shouldUnescape: boolean = command !== 'CONNECT' && command !== 'CONNECTED' && command !== 'STOMP'
    for (let i = 1; i < lines.length; i++) {
      let line: string = lines[i]
      if (line.endsWith('\r')) {
        line = line.substring(0, line.length - 1)
      }
      if (line.length === 0) {
        continue
      }
      let colonIndex: number = line.indexOf(':')
      if (colonIndex < 0) {
        continue
      }
      let key: string = line.substring(0, colonIndex)
      let value: string = line.substring(colonIndex + 1)
      if (shouldUnescape) {
        key = StompFrameCodec.unescapeHeader(key)
        value = StompFrameCodec.unescapeHeader(value)
      }
      headers[key] = value
    }
    return {
      command: command,
      headers: headers,
      body: body
    }
  }
}
