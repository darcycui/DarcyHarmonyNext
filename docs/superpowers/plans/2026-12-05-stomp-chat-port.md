# DarcyHarmonyNext STOMP 聊天链路仿写实施计划

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** 在 DarcyHarmonyNext 中基于现有 `StompClient` 补齐 KMP 版本 STOMP 聊天应用层（帧体加密、目的地址、E2E 内容加密、Socket 仓储与 MVI 集成），不改动协议层。

**Architecture:** 协议层沿用 `library_network` 已有 `StompClient`（877 行，已含心跳/Receipt/重连/重订阅）。新增工作分三层：`library_crypto` 提供 E2E 内容加解密（`MessageContentCipher`）与 `WS:` AAD 常量；`library_network` 提供 STOMP 帧体传输加解密（`StompCipherUtil`）与目的地址常量（`StompDestinations`）；`entry` 按 MVI 增加 `ChatSocketMapper`（纯逻辑）、`ChatSocketCodec`（组合加解密/JSON）、`ChatSocketRepository`（StompClient 编排），并接入 `ChatEntryViewModel`。

**Tech Stack:** ArkTS / HarmonyOS NEXT API 17（编译 24）、`@kit.NetworkKit` webSocket、`@kit.CryptoArchitectureKit`、hypium（`src/test` 本地单测 + `src/ohosTest` 仪器化测试）、现有 `StompClient`/`TransportCipherUtil`/`MessageCipher`。

**Spec:** `C:\Users\DarcyCH\Documents\KMP\DarcyKMP-IM\docs\STOMP长连接实现与服务端约定.md`（KMP 侧实现与服务端约定的事实来源；本计划以其第 3~7 节为准）

---

## Global Constraints

- 语言：注释、日志、文档一律中文；类/方法命名英文。
- ArkTS 严格模式：禁止 `any`/`unknown`、禁止无类型对象字面量；`Record<string, string>`、`Map<string, string>` 显式声明。
- 模块依赖方向（禁止反向）：`entry → library_network → library_crypto → static_library_common`；`entry → library_database / library_login` 可用。
- 新代码必须走 MVI：View(@ComponentV2) → Intent → ViewModel(@ObservedV2) → UseCase → Repository → Reducer → State；不得引入 MVVM/MVC。
- 新增页面/路由走新 Navigation（本计划不改路由）；禁止旧 Router。
- 日志统一用 `static_library_common` 的 `Log`；`Util` 后缀类：所有函数必须有单测、必须 try-catch 显式捕获已知异常、必须 TDD 红绿。
- 测试环境约束：`cryptoFramework` 在本地单测（`src/test`）是桩实现（密钥生成返回对象但加解密返回空），所有加解密断言必须放 `ohosTest`（仪器化）；HAR 仪器化测试由宿主 HAP（entry）聚合执行。
- 测试入口：`library_network` 本地单测聚合在 `library_network/src/test/List.test.ets`；`entry` 本地单测聚合在 `entry/src/test/LocalUnit.test.ets`；仪器化测试聚合在 `entry/src/ohosTest/ets/test/List.test.ets`（当前仅启用 `stompClientTest()`）。
- 提交信息英文，逐条陈述修改内容，按模块分提交，前缀 `feat/fix/refactor/build`。
- 服务端契约（不得更改）：握手命令 `CONNECT`（KMP 使用 `STOMP` 命令，Spring 两者均支持，见风险清单第 1 条）；`Authorization` CONNECT 头；目的地址 `/app/sendPrivateMessage`、`/app/markMessageRead`、`/user/queue/message`、`/user/queue/message/read`、`/topic/message`；帧体加密 AAD `"WS:" + stripUrlToPath(url)`；E2E 内容 AAD `"/private/" + msgId`；心跳 10000/10000ms；Receipt 超时 10000ms；连接超时 30000ms。
- 服务端地址：由 `Websockets.WEBSOCKET_URL` 提供（`ws://<DOMAIN>/stomp-ws`，DOMAIN 来自 `HttpHelper.DOMAIN_LOCAL`）；仪器化测试需真机/模拟器可访问该地址，测试账号 13800138000/123456。

## 文件结构（新建 / 修改）

| 模块 | 文件 | 职责 |
|---|---|---|
| library_crypto | 改 `src/main/ets/aead/AADs.ets` | 增加 `AAD_PREFIX_WS = 'WS:'` |
| library_crypto | 新 `src/main/ets/utils/MessageContentCipher.ets` | E2E 内容加解密（AAD `/private/{msgId}`，复用 `MessageCipher`） |
| library_crypto | 改 `Index.ets` | barrel 导出 `MessageContentCipher` |
| library_crypto | 新 `src/ohosTest/ets/test/MessageContentCipher.test.ets` | 仪器化往返/异常用例 |
| library_network | 新 `src/main/ets/network/websocket/stomp/StompCipherUtil.ets` | STOMP 帧体传输加解密（`WS:` AAD，复用 `TransportCipherUtil` + `ServerDHSecretManager`） |
| library_network | 新 `src/main/ets/network/websocket/stomp/StompDestinations.ets` | 服务端目的地址常量 |
| library_network | 改 `Index.ets` | barrel 导出 `StompCipherUtil`、`StompDestinations` |
| library_network | 新 `src/test/StompCipherUtil.test.ets` | `buildAad` 本地单测 |
| library_network | 新 `src/test/StompDestinations.test.ets` | 常量与 `STOMPMessage` JSON 往返本地单测 |
| library_network | 新 `src/ohosTest/ets/test/StompCipherUtil.test.ets` | 仪器化加解密往返/异常用例 |
| library_network | 改 `src/test/List.test.ets` | 聚合新增本地套件 |
| entry | 新 `src/main/ets/pages/main/chat/repository/ChatSocketMapper.ets` | 纯逻辑：通知头构建、消息过滤、出站消息构建、已读请求构建 |
| entry | 新 `src/main/ets/pages/main/chat/repository/ChatSocketCodec.ets` | `IChatSocketCodec` 接口 + 默认实现（帧体解密/JSON 解析、请求体加密） |
| entry | 新 `src/main/ets/pages/main/chat/repository/ChatSocketRepository.ets` | `IStompTransport` 接口 + StompClient 生命周期/订阅/发送编排 |
| entry | 新 `src/test/ChatSocketMapper.test.ets` | 纯逻辑本地单测 |
| entry | 新 `src/test/ChatSocketRepository.test.ets` | 伪传输 + 伪编解码器本地单测 |
| entry | 新 `src/test/ChatReducer.test.ets` | 新增 socket 状态 reducer 本地单测 |
| entry | 新 `src/ohosTest/ets/test/ChatSocketCodec.test.ets` | 真实编解码器仪器化往返测试 |
| entry | 改 `src/test/LocalUnit.test.ets` | 注册以上本地套件 |
| entry | 改 `src/ohosTest/ets/test/List.test.ets` | 注册新增仪器化套件 |
| entry | 改 `src/main/ets/pages/main/chat/repository/ChatRepository.ets` | `sendMessage` 增加 msgId/MessageKey；新增 `saveReceivedMessage` |
| entry | 改 `src/main/ets/pages/main/chat/usecase/SendChatMessageUseCase.ets` | 透传 msgId/MessageKey |
| entry | 改 `src/main/ets/pages/main/chat/state/ChatState.ets` | 增加 `@Trace socketConnected` |
| entry | 改 `src/main/ets/pages/main/chat/reducer/ChatReducer.ets` | 增加 `setSocketConnected` |
| entry | 改 `src/main/ets/pages/main/chat/intent/ChatIntent.ets` | 增加 Connect/Disconnect Intent |
| entry | 改 `src/main/ets/pages/main/chat/viewmodel/ChatEntryViewModel.ets` | 连接、订阅回调、发送/接收/已读编排 |
| entry | 改 `src/main/ets/pages/main/chat/ChatEntryPage.ets` | `aboutToDisappear` 断开连接 |
| 文档 | 改 `AGENTS.md`、`CLAUDE.md` | 同步新增文件与 STOMP 链路说明（§7.2/§7.4 对应位置） |

## 任务总览（依赖顺序）

1. `MessageContentCipher`（library_crypto，仪器化 TDD）
2. `AADs.WS` + `StompCipherUtil`（library_crypto/library_network，本地 + 仪器化 TDD）
3. `StompDestinations` + `STOMPMessage` 往返（library_network，本地 TDD）
4. `ChatSocketMapper`（entry，本地 TDD）
5. `ChatSocketCodec` + `ChatSocketRepository`（entry，本地 TDD + 仪器化 TDD）
6. MVI 集成：ChatRepository / UseCase / State / Reducer / Intent / ViewModel / Page
7. 构建、仪器化回归、文档同步

---

### Task 1: library_crypto —— E2E 内容加解密 MessageContentCipher

**Files:**
- Create: `library_crypto/src/main/ets/utils/MessageContentCipher.ets`
- Create: `library_crypto/src/ohosTest/ets/test/MessageContentCipher.test.ets`
- Modify: `library_crypto/Index.ets`
- Modify: `entry/src/ohosTest/ets/test/List.test.ets`

**Interfaces:**
- Consumes: `MessageCipher.encryptSync/decryptSync`（已存在，格式 `[HMAC32 + ciphertext + tag16]`）、`MessageKey`（`src/main/ets/x3dh/model/MessageKey.ets`，字段 `messageKey/macKey/iv` 为 hex 字符串）、`ArrayUtil.stringToBytes/bytesToString`、`HexUtil`。
- Produces: `MessageContentCipher.encryptContent(content: string, msgId: string, messageKey: MessageKey): string`（hex，失败返回 `''`）；`MessageContentCipher.decryptContent(encryptedHex: string, msgId: string, messageKey: MessageKey): string`（失败返回 `''`）。AAD 固定为 `` `/private/${msgId}` ``，与 KMP `MessageHelper` 一致。

- [ ] **Step 1: 写失败的仪器化测试**

创建 `library_crypto/src/ohosTest/ets/test/MessageContentCipher.test.ets`：

```ts
import { describe, it, expect } from '@ohos/hypium'
import { MessageContentCipher } from '../../../../Index'
import { MessageKey } from '../../../main/ets/x3dh/model/MessageKey'

function hex(bytes: number[]): string {
  let result: string = ''
  for (let i = 0; i < bytes.length; i++) {
    const part: string = bytes[i].toString(16)
    result += part.length === 1 ? `0${part}` : part
  }
  return result
}

function buildMessageKey(): MessageKey {
  const keyBytes: number[] = []
  const macBytes: number[] = []
  const ivBytes: number[] = []
  for (let i = 0; i < 32; i++) {
    keyBytes.push(i)
    macBytes.push(0xFF - i)
  }
  for (let i = 0; i < 12; i++) {
    ivBytes.push(0x50 + i)
  }
  return new MessageKey(1, 2, 'dh-public-key', hex(keyBytes), hex(macBytes), hex(ivBytes), 7, 3, '/private')
}

export default function messageContentCipherTest() {
  describe('MessageContentCipherTest', () => {
    it('encrypt_then_decrypt_should_restore_content', 0, () => {
      const messageKey: MessageKey = buildMessageKey()
      const content: string = '你好 hello 123'
      const encrypted: string = MessageContentCipher.encryptContent(content, 'msg-1', messageKey)
      expect(encrypted.length > 0).assertTrue()
      const decrypted: string = MessageContentCipher.decryptContent(encrypted, 'msg-1', messageKey)
      expect(decrypted).assertEqual(content)
    })

    it('encrypted_hex_length_should_match_hmac_cipher_tag_format', 0, () => {
      const messageKey: MessageKey = buildMessageKey()
      // UTF-8 '你好' = 6 字节；输出 = [HMAC32 + 密文6 + tag16]，hex 长度 = 54*2
      const encrypted: string = MessageContentCipher.encryptContent('你好', 'msg-2', messageKey)
      expect(encrypted.length).assertEqual((32 + 6 + 16) * 2)
    })

    it('decrypt_with_wrong_msg_id_should_fail', 0, () => {
      const messageKey: MessageKey = buildMessageKey()
      const encrypted: string = MessageContentCipher.encryptContent('secret', 'msg-3', messageKey)
      // AAD 不一致，HMAC 校验失败 → 空字符串
      expect(MessageContentCipher.decryptContent(encrypted, 'msg-other', messageKey)).assertEqual('')
    })

    it('decrypt_with_wrong_mac_key_should_fail', 0, () => {
      const messageKey: MessageKey = buildMessageKey()
      const encrypted: string = MessageContentCipher.encryptContent('secret', 'msg-4', messageKey)
      const wrongKey: MessageKey = buildMessageKey()
      wrongKey.macKey = hex(new Array<number>(32).fill(0xAA))
      expect(MessageContentCipher.decryptContent(encrypted, 'msg-4', wrongKey)).assertEqual('')
    })

    it('encrypt_with_empty_message_key_should_return_empty', 0, () => {
      const emptyKey: MessageKey = new MessageKey()
      expect(MessageContentCipher.encryptContent('secret', 'msg-5', emptyKey)).assertEqual('')
    })

    it('decrypt_with_invalid_hex_should_return_empty', 0, () => {
      const messageKey: MessageKey = buildMessageKey()
      expect(MessageContentCipher.decryptContent('not-a-hex-string', 'msg-6', messageKey)).assertEqual('')
    })
  })
}
```

- [ ] **Step 2: 注册并运行，确认红**

在 `entry/src/ohosTest/ets/test/List.test.ets` 顶部加 import，并调用：

```ts
import messageContentCipherTest from 'library_crypto/src/ohosTest/ets/test/MessageContentCipher.test'
// testsuite() 内追加：
messageContentCipherTest();
```

运行（需真机/模拟器在线，模拟器/真机地址需能访问 `HttpHelper.DOMAIN_LOCAL`）：

```bash
hvigorw assembleHap -p module=entry@ohosTest
hdc install -r shared_library_context-*.hsp
hdc install -r entry-default-signed.hap
hdc install -r entry-ohosTest-signed.hap
hdc shell aa test -b com.darcy.harmonys -m entry_test -s unittest OpenHarmonyTestRunner -w 120
```

预期：编译失败 `Cannot find module '../../../../Index'`（`MessageContentCipher` 未导出）→ 红。

- [ ] **Step 3: 最小实现**

创建 `library_crypto/src/main/ets/utils/MessageContentCipher.ets`：

```ts
/**
 * 消息内容加解密工具（E2E）
 *
 * 与服务端约定：AAD = "/private/" + msgId；
 * 输出格式沿用 MessageCipher：[HMAC-SHA256(32B)] + [AES-GCM 密文 + AuthTag(16B)]，整体转 hex。
 */
import { ArrayUtil, HexUtil, Log } from 'static_library_common'
import { MessageCipher } from './MessageCipher'
import { MessageKey } from '../x3dh/model/MessageKey'

export class MessageContentCipher {
  /**
   * 加密消息内容
   * @param content 明文
   * @param msgId 消息 ID（参与 AAD）
   * @param messageKey Double Ratchet 派生的消息密钥（messageKey/macKey/iv 均为 hex）
   * @returns 密文 hex；失败返回空字符串
   */
  static encryptContent(content: string, msgId: string, messageKey: MessageKey): string {
    try {
      const key: Uint8Array = HexUtil.hexToBytes(messageKey.messageKey)
      const macKey: Uint8Array = HexUtil.hexToBytes(messageKey.macKey)
      const iv: Uint8Array = HexUtil.hexToBytes(messageKey.iv)
      if (key.length === 0 || macKey.length === 0 || iv.length === 0) {
        Log.warn('[MessageContentCipher] encryptContent: 消息密钥为空，跳过加密')
        return ''
      }
      const aad: string = `/private/${msgId}`
      const encrypted: Uint8Array = MessageCipher.encryptSync(
        ArrayUtil.stringToBytes(content), key, iv, ArrayUtil.stringToBytes(aad), macKey)
      if (encrypted.length === 0) {
        return ''
      }
      return HexUtil.bytesToHex(encrypted)
    } catch (error) {
      Log.error(`[MessageContentCipher] encryptContent 异常: ${JSON.stringify(error)}`)
      return ''
    }
  }

  /**
   * 解密消息内容
   * @param encryptedHex 密文 hex
   * @param msgId 消息 ID（参与 AAD）
   * @param messageKey Double Ratchet 派生的消息密钥（messageKey/macKey/iv 均为 hex）
   * @returns 明文；失败返回空字符串
   */
  static decryptContent(encryptedHex: string, msgId: string, messageKey: MessageKey): string {
    try {
      if (encryptedHex.length === 0) {
        return ''
      }
      const key: Uint8Array = HexUtil.hexToBytes(messageKey.messageKey)
      const macKey: Uint8Array = HexUtil.hexToBytes(messageKey.macKey)
      const iv: Uint8Array = HexUtil.hexToBytes(messageKey.iv)
      if (key.length === 0 || macKey.length === 0 || iv.length === 0) {
        Log.warn('[MessageContentCipher] decryptContent: 消息密钥为空，跳过解密')
        return ''
      }
      const aad: string = `/private/${msgId}`
      const plain: Uint8Array = MessageCipher.decryptSync(
        HexUtil.hexToBytes(encryptedHex), key, iv, ArrayUtil.stringToBytes(aad), macKey)
      if (plain.length === 0) {
        return ''
      }
      return ArrayUtil.bytesToString(plain)
    } catch (error) {
      Log.error(`[MessageContentCipher] decryptContent 异常: ${JSON.stringify(error)}`)
      return ''
    }
  }
}
```

在 `library_crypto/Index.ets` 的“加解密工具”区追加：

```ts
export { MessageContentCipher } from './src/main/ets/utils/MessageContentCipher'
```

- [ ] **Step 4: 运行测试确认绿**

同一仪器化命令重新执行。预期：`MessageContentCipherTest` 6 条全部 PASS。

- [ ] **Step 5: Commit**

```bash
git add library_crypto/src/main/ets/utils/MessageContentCipher.ets library_crypto/Index.ets library_crypto/src/ohosTest/ets/test/MessageContentCipher.test.ets entry/src/ohosTest/ets/test/List.test.ets
git commit -m "feat: add message content cipher for end-to-end encryption

 - add MessageContentCipher with /private/{msgId} AAD based on MessageCipher
 - export MessageContentCipher from library_crypto barrel
 - add instrumented round-trip tests aggregated by entry ohosTest"
```

---

### Task 2: `AADs.WS` + library_network —— STOMP 帧体传输加解密 StompCipherUtil

**Files:**
- Modify: `library_crypto/src/main/ets/aead/AADs.ets`
- Create: `library_network/src/main/ets/network/websocket/stomp/StompCipherUtil.ets`
- Create: `library_network/src/test/StompCipherUtil.test.ets`
- Create: `library_network/src/ohosTest/ets/test/StompCipherUtil.test.ets`
- Modify: `library_network/src/test/List.test.ets`
- Modify: `library_network/Index.ets`
- Modify: `entry/src/ohosTest/ets/test/List.test.ets`

**Interfaces:**
- Consumes: `TransportCipherUtil.encryptSync/decryptSync/getIV`（输出 `[IV12 + 密文 + Tag16]`）、`ServerDHSecretManager.getDHSecretSync()/isSecretReady()`（hex 字符串，登录时由 `ServerDHExchangeUseCase` 写入）、`UrlUtil.stripUrlToPath`、`AADs.AAD_PREFIX_WS`。
- Produces:
  - `StompCipherUtil.buildAad(url: string): string` → `"WS:" + stripUrlToPath(url)`
  - `StompCipherUtil.encryptBody(plainBody: string, url: string): string`（hex；secret 未就绪/空明文/失败返回 `''`）
  - `StompCipherUtil.decryptBody(encryptedHex: string, url: string): string`（明文；失败返回 `''`）

- [ ] **Step 1: 写失败的本地单测（buildAad 纯函数）**

创建 `library_network/src/test/StompCipherUtil.test.ets`：

```ts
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
```

- [ ] **Step 2: 写失败的仪器化测试（加解密往返）**

创建 `library_network/src/ohosTest/ets/test/StompCipherUtil.test.ets`：

```ts
import { describe, it, expect, beforeAll, afterAll } from '@ohos/hypium'
import { StompCipherUtil } from '../../../main/ets/network/websocket/stomp/StompCipherUtil'
import { ServerDHSecretManager } from 'library_crypto'

function secretHex(): string {
  let result: string = ''
  for (let i = 0; i < 32; i++) {
    const part: string = i.toString(16)
    result += part.length === 1 ? `0${part}` : part
  }
  return result
}

export default function stompCipherUtilInstrumentedTest() {
  describe('StompCipherUtilInstrumentedTest', () => {
    beforeAll(async () => {
      await ServerDHSecretManager.setDHSecret(secretHex())
    })

    afterAll(async () => {
      await ServerDHSecretManager.clearDHSecret()
    })

    it('encrypt_then_decrypt_should_restore_plain_body', 0, () => {
      const body: string = `{"content":"hello","timestamp":${Date.now()}}`
      const encrypted: string = StompCipherUtil.encryptBody(body, '/private')
      expect(encrypted.length > 0).assertTrue()
      expect(encrypted).assertEqual(StompCipherUtil.decryptBody(encrypted, '/private'))
    })

    it('encrypted_hex_length_should_match_iv_cipher_tag_format', 0, () => {
      // 明文 'a' 1 字节；[IV12 + 密文1 + Tag16] = 29 字节 → 58 hex
      const encrypted: string = StompCipherUtil.encryptBody('a', '/private')
      expect(encrypted.length).assertEqual((12 + 1 + 16) * 2)
    })

    it('decrypt_with_different_url_should_fail', 0, () => {
      const encrypted: string = StompCipherUtil.encryptBody('{"a":1}', '/private')
      expect(StompCipherUtil.decryptBody(encrypted, '/private/readStatus')).assertEqual('')
    })

    it('encrypt_after_clear_secret_should_return_empty', 0, async () => {
      await ServerDHSecretManager.clearDHSecret()
      expect(StompCipherUtil.encryptBody('{"a":1}', '/private')).assertEqual('')
      await ServerDHSecretManager.setDHSecret(secretHex())
    })

    it('encrypt_empty_body_should_return_empty', 0, () => {
      expect(StompCipherUtil.encryptBody('', '/private')).assertEqual('')
    })
  })
}
```

注册：
- `library_network/src/test/List.test.ets` 增加 `import stompCipherUtilTest from './StompCipherUtil.test';` 并在 `testsuite()` 中调用 `stompCipherUtilTest();`。
- `entry/src/ohosTest/ets/test/List.test.ets` 增加 `import stompCipherUtilInstrumentedTest from 'library_network/src/ohosTest/ets/test/StompCipherUtil.test';` 并在 `testsuite()` 中调用。

- [ ] **Step 3: 运行确认红**

- 本地单测：DevEco Studio 运行 library_network 的 LocalUnit 测试 → 编译失败 `Cannot find module ...StompCipherUtil`（红）。
- 仪器化：执行 Task 1 Step 2 的 hvigorw/hdc 命令 → 同样编译失败（红）。

- [ ] **Step 4: 最小实现**

`library_crypto/src/main/ets/aead/AADs.ets` 追加一行：

```ts
  static AAD_PREFIX_WS = 'WS:'
```

创建 `library_network/src/main/ets/network/websocket/stomp/StompCipherUtil.ets`：

```ts
/**
 * STOMP 帧体传输加解密工具
 *
 * 与服务端约定（对齐 KMP JsonCryptoHelper.encryptWebsocketJson）：
 *   AAD = "WS:" + stripUrlToPath(url)，url 取自帧头 url（如 /private、/private/readStatus）
 *   密钥 = 登录/注册后与服务端 DH 协商的共享密钥（ServerDHSecretManager，hex）
 *   密文 = hex([IV(12B) + AES-256-GCM 密文 + AuthTag(16B)])
 */
import { ArrayUtil, HexUtil, Log } from 'static_library_common'
import { AADs, ServerDHSecretManager, TransportCipherUtil } from 'library_crypto'
import { UrlUtil } from '../../../utils/UrlUtil'

export class StompCipherUtil {
  /**
   * 构建帧体加密 AAD
   * @param url 帧头 url（可为完整地址，仅保留路径参与 AAD）
   */
  static buildAad(url: string): string {
    return AADs.AAD_PREFIX_WS + UrlUtil.stripUrlToPath(url)
  }

  /**
   * 加密帧体
   * @param plainBody 明文 JSON
   * @param url 帧头 url
   * @returns 密文 hex；密钥未就绪、空明文或异常时返回空字符串
   */
  static encryptBody(plainBody: string, url: string): string {
    try {
      if (plainBody.length === 0) {
        return ''
      }
      if (!ServerDHSecretManager.isSecretReady()) {
        Log.warn('[StompCipherUtil] encryptBody: 服务端共享密钥未就绪，无法加密')
        return ''
      }
      const key: Uint8Array = HexUtil.hexToBytes(ServerDHSecretManager.getDHSecretSync())
      const iv: Uint8Array = TransportCipherUtil.getIV()
      if (key.length === 0 || iv.length === 0) {
        return ''
      }
      const encrypted: Uint8Array = TransportCipherUtil.encryptSync(
        ArrayUtil.stringToBytes(plainBody), key, iv, ArrayUtil.stringToBytes(StompCipherUtil.buildAad(url)))
      if (encrypted.length === 0) {
        return ''
      }
      return HexUtil.bytesToHex(encrypted)
    } catch (error) {
      Log.error(`[StompCipherUtil] encryptBody 异常: ${JSON.stringify(error)}`)
      return ''
    }
  }

  /**
   * 解密帧体
   * @param encryptedHex 密文 hex
   * @param url 帧头 url
   * @returns 明文；密钥未就绪、空密文或异常时返回空字符串
   */
  static decryptBody(encryptedHex: string, url: string): string {
    try {
      if (encryptedHex.length === 0) {
        return ''
      }
      if (!ServerDHSecretManager.isSecretReady()) {
        Log.warn('[StompCipherUtil] decryptBody: 服务端共享密钥未就绪，无法解密')
        return ''
      }
      const key: Uint8Array = HexUtil.hexToBytes(ServerDHSecretManager.getDHSecretSync())
      if (key.length === 0) {
        return ''
      }
      const plain: Uint8Array = TransportCipherUtil.decryptSync(
        HexUtil.hexToBytes(encryptedHex), key, ArrayUtil.stringToBytes(StompCipherUtil.buildAad(url)))
      if (plain.length === 0) {
        return ''
      }
      return ArrayUtil.bytesToString(plain)
    } catch (error) {
      Log.error(`[StompCipherUtil] decryptBody 异常: ${JSON.stringify(error)}`)
      return ''
    }
  }
}
```

`library_network/Index.ets` WebSocket 区追加：

```ts
export { StompCipherUtil } from './src/main/ets/network/websocket/stomp/StompCipherUtil'
```

- [ ] **Step 5: 运行确认绿**

本地 3 条 + 仪器化 5 条全部 PASS。

- [ ] **Step 6: Commit**

```bash
git add library_crypto/src/main/ets/aead/AADs.ets library_network/src/main/ets/network/websocket/stomp/StompCipherUtil.ets library_network/Index.ets library_network/src/test/StompCipherUtil.test.ets library_network/src/ohosTest/ets/test/StompCipherUtil.test.ets library_network/src/test/List.test.ets entry/src/ohosTest/ets/test/List.test.ets
git commit -m "feat: add stomp frame body cipher util

 - add AAD_PREFIX_WS constant to AADs
 - add StompCipherUtil using WS: AAD and server DH shared secret
 - add local buildAad tests and instrumented round-trip tests"
```

---

### Task 3: library_network —— StompDestinations 与 STOMPMessage JSON 往返

**Files:**
- Create: `library_network/src/main/ets/network/websocket/stomp/StompDestinations.ets`
- Create: `library_network/src/test/StompDestinations.test.ets`
- Modify: `library_network/src/test/List.test.ets`
- Modify: `library_network/Index.ets`

**Interfaces:**
- Consumes: `STOMPMessage`（已有，`src/main/ets/network/models/request/STOMPMessage.ets`，`constructor(options?: STOMPMessageOptions)`）。
- Produces: `StompDestinations` 5 个静态常量（与 KMP `KrossbowWebsocketClientImpl` 一致）。

- [ ] **Step 1: 写失败的本地单测**

创建 `library_network/src/test/StompDestinations.test.ets`：

```ts
import { describe, it, expect } from '@ohos/hypium'
import { StompDestinations } from '../main/ets/network/websocket/stomp/StompDestinations'
import { STOMPMessage } from '../main/ets/network/models/request/STOMPMessage'

export default function stompDestinationsTest() {
  describe('stompDestinations', () => {
    it('destinations_should_match_server_contract', 0, () => {
      expect(StompDestinations.SEND_PRIVATE).assertEqual('/app/sendPrivateMessage')
      expect(StompDestinations.SEND_MESSAGE_READ_STATUS).assertEqual('/app/markMessageRead')
      expect(StompDestinations.RECEIVE_PRIVATE).assertEqual('/user/queue/message')
      expect(StompDestinations.RECEIVE_TOPIC).assertEqual('/topic/message')
      expect(StompDestinations.RECEIVE_MESSAGE_READ_STATUS).assertEqual('/user/queue/message/read')
    })

    it('stomp_message_should_roundtrip_through_json', 0, () => {
      const message: STOMPMessage = new STOMPMessage({
        senderName: 'alice',
        receiverName: 'bob',
        content: 'hello',
        msgId: 'msg-1',
        senderId: 1,
        receiverId: 2,
        msgType: 'TEXT',
        sendTime: '1700000000000',
        isRead: false,
        isRecalled: false,
        dhPublicKey: 'dh-key',
        nKey: 7,
        pnKey: 3
      })
      const parsed: STOMPMessage = JSON.parse(JSON.stringify(message)) as STOMPMessage
      expect(parsed.msgId).assertEqual('msg-1')
      expect(parsed.senderId).assertEqual(1)
      expect(parsed.receiverId).assertEqual(2)
      expect(parsed.dhPublicKey).assertEqual('dh-key')
      expect(parsed.nKey).assertEqual(7)
      expect(parsed.pnKey).assertEqual(3)
      expect(parsed.sendTime).assertEqual('1700000000000')
    })

    it('stomp_message_defaults_should_be_stable', 0, () => {
      const message: STOMPMessage = new STOMPMessage()
      expect(message.msgType).assertEqual('TEXT')
      expect(message.isRead).assertFalse()
      expect(message.isRecalled).assertFalse()
      expect(message.content).assertEqual('')
    })
  })
}
```

在 `library_network/src/test/List.test.ets` 注册 `stompDestinationsTest();`。

- [ ] **Step 2: 运行确认红**

DevEco Studio 运行 library_network LocalUnit → 编译失败 `Cannot find module ...StompDestinations`（红）。

- [ ] **Step 3: 最小实现**

创建 `library_network/src/main/ets/network/websocket/stomp/StompDestinations.ets`：

```ts
/**
 * STOMP 服务端目的地址常量
 *
 * 与服务端约定（对齐 KMP KrossbowWebsocketClientImpl）：
 *   - SEND_PRIVATE：发送私聊消息
 *   - SEND_MESSAGE_READ_STATUS：发送已读状态
 *   - RECEIVE_PRIVATE：接收私聊消息队列
 *   - RECEIVE_TOPIC：主题消息（当前仅订阅，不处理）
 *   - RECEIVE_MESSAGE_READ_STATUS：接收已读状态队列
 */
export class StompDestinations {
  static readonly SEND_PRIVATE: string = '/app/sendPrivateMessage'
  static readonly SEND_MESSAGE_READ_STATUS: string = '/app/markMessageRead'
  static readonly RECEIVE_PRIVATE: string = '/user/queue/message'
  static readonly RECEIVE_TOPIC: string = '/topic/message'
  static readonly RECEIVE_MESSAGE_READ_STATUS: string = '/user/queue/message/read'
}
```

`library_network/Index.ets` WebSocket 区追加：

```ts
export { StompDestinations } from './src/main/ets/network/websocket/stomp/StompDestinations'
```

- [ ] **Step 4: 运行确认绿 + Commit**

```bash
git add library_network/src/main/ets/network/websocket/stomp/StompDestinations.ets library_network/src/test/StompDestinations.test.ets library_network/src/test/List.test.ets library_network/Index.ets
git commit -m "feat: add stomp destination constants

 - add StompDestinations matching the server contract
 - add local tests for destinations and STOMPMessage json round-trip"
```

---

### Task 4: entry —— ChatSocketMapper 纯逻辑

**Files:**
- Create: `entry/src/main/ets/pages/main/chat/repository/ChatSocketMapper.ets`
- Create: `entry/src/test/ChatSocketMapper.test.ets`
- Modify: `entry/src/test/LocalUnit.test.ets`

**Interfaces:**
- Consumes: `MessageKey`（deep import `library_crypto/src/main/ets/x3dh/model/MessageKey`）；`STOMPMessage`、`MessageReadStatusRequest`（deep import `library_network/src/main/ets/network/models/...`，避免 barrel 引入 `@kit.NetworkKit`）。
- Produces:
  - `ChatSocketMapper.buildHeaders(messageKey: MessageKey): Record<string, string>`（仅 6 个协商头，禁止泄漏 messageKey/macKey/iv）
  - `ChatSocketMapper.shouldAccept(message: STOMPMessage, localUserId: number, targetId: number): boolean`
  - `ChatSocketMapper.createOutgoingMessage(currentUserId, targetId, currentUserName, targetName, content, msgId, messageKey): STOMPMessage`
  - `ChatSocketMapper.toReadStatusRequest(message: STOMPMessage, localUserId: number): MessageReadStatusRequest`
  - `ChatSocketMapper.toReadStatusHeaders(localUserId: number, remoteUserId: number): Record<string, string>`

- [ ] **Step 1: 写失败的本地单测**

创建 `entry/src/test/ChatSocketMapper.test.ets`：

```ts
import { describe, it, expect } from '@ohos/hypium'
import { ChatSocketMapper } from '../main/ets/pages/main/chat/repository/ChatSocketMapper'
import { MessageKey } from 'library_crypto/src/main/ets/x3dh/model/MessageKey'
import { STOMPMessage } from 'library_network/src/main/ets/network/models/request/STOMPMessage'

function buildMessageKey(): MessageKey {
  return new MessageKey(1, 2, 'dh-key', 'msg-key', 'mac-key', 'iv-key', 7, 3, '/private')
}

export default function chatSocketMapperTest() {
  describe('chatSocketMapper', () => {
    it('build_headers_should_contain_only_negotiation_fields', 0, () => {
      const headers: Record<string, string> = ChatSocketMapper.buildHeaders(buildMessageKey())
      expect(headers['fromUserId']).assertEqual('1')
      expect(headers['toUserId']).assertEqual('2')
      expect(headers['dhPublicKey']).assertEqual('dh-key')
      expect(headers['N_KEY']).assertEqual('7')
      expect(headers['PN_KEY']).assertEqual('3')
      expect(headers['url']).assertEqual('/private')
      expect(headers['messageKey']).assertUndefined()
      expect(headers['macKey']).assertUndefined()
      expect(headers['iv']).assertUndefined()
    })

    it('should_accept_should_match_both_directions_of_the_pair', 0, () => {
      const incoming: STOMPMessage = new STOMPMessage({ senderId: 2, receiverId: 1 })
      expect(ChatSocketMapper.shouldAccept(incoming, 1, 2)).assertTrue()
      const outgoing: STOMPMessage = new STOMPMessage({ senderId: 1, receiverId: 2 })
      expect(ChatSocketMapper.shouldAccept(outgoing, 1, 2)).assertTrue()
      const unrelated: STOMPMessage = new STOMPMessage({ senderId: 9, receiverId: 8 })
      expect(ChatSocketMapper.shouldAccept(unrelated, 1, 2)).assertFalse()
    })

    it('create_outgoing_message_should_fill_ratchet_fields', 0, () => {
      const messageKey: MessageKey = buildMessageKey()
      const message: STOMPMessage = ChatSocketMapper.createOutgoingMessage(
        1, 2, 'alice', 'bob', 'encrypted-content', 'msg-1', messageKey)
      expect(message.senderId).assertEqual(1)
      expect(message.receiverId).assertEqual(2)
      expect(message.senderName).assertEqual('alice')
      expect(message.receiverName).assertEqual('bob')
      expect(message.msgId).assertEqual('msg-1')
      expect(message.msgType).assertEqual('TEXT')
      expect(message.dhPublicKey).assertEqual('dh-key')
      expect(message.nKey).assertEqual(7)
      expect(message.pnKey).assertEqual(3)
      expect(message.content).assertEqual('encrypted-content')
    })

    it('to_read_status_request_should_mirror_kmp_mapping', 0, () => {
      const message: STOMPMessage = new STOMPMessage({
        senderId: 2, receiverId: 1, senderName: 'bob', receiverName: 'alice', msgId: 'msg-1'
      })
      const request = ChatSocketMapper.toReadStatusRequest(message, 1)
      expect(request.userId).assertEqual(1)
      expect(request.targetId).assertEqual(2)
      expect(request.fromUserName).assertEqual('alice')
      expect(request.targetName).assertEqual('bob')
      expect(request.msgIds.length).assertEqual(1)
      expect(request.msgIds[0]).assertEqual('msg-1')
      expect(request.conversationType).assertEqual(1)
    })

    it('to_read_status_headers_should_use_read_status_url', 0, () => {
      const headers: Record<string, string> = ChatSocketMapper.toReadStatusHeaders(1, 2)
      expect(headers['fromUserId']).assertEqual('1')
      expect(headers['toUserId']).assertEqual('2')
      expect(headers['url']).assertEqual('/private/readStatus')
    })
  })
}
```

在 `entry/src/test/LocalUnit.test.ets` 顶部 import，并在 `localUnitTest()` 函数体第一行调用 `chatSocketMapperTest();`（位于 `describe` 之前，hypium 允许多个 describe）。

- [ ] **Step 2: 运行确认红**

DevEco Studio 运行 entry LocalUnit → 编译失败 `Cannot find module ...ChatSocketMapper`（红）。

- [ ] **Step 3: 最小实现**

创建 `entry/src/main/ets/pages/main/chat/repository/ChatSocketMapper.ets`：

```ts
/**
 * ChatSocketMapper - STOMP 聊天协议纯逻辑映射
 *
 * 不依赖系统 API，可本地单测。与服务端约定对齐 KMP：
 *   - 私聊 SEND 帧头携带 Double Ratchet 协商字段与 url=/private
 *   - 已读状态 SEND 帧头 url=/private/readStatus
 */
import { STOMPMessage } from 'library_network/src/main/ets/network/models/request/STOMPMessage'
import { MessageReadStatusRequest } from 'library_network/src/main/ets/network/models/request/MessageReadStatusRequest'
import { MessageKey } from 'library_crypto/src/main/ets/x3dh/model/MessageKey'

export class ChatSocketMapper {
  /** 构建私聊 SEND 帧头（仅协商字段，密钥材料不上行） */
  static buildHeaders(messageKey: MessageKey): Record<string, string> {
    const headers: Record<string, string> = {}
    headers['fromUserId'] = messageKey.fromUserId.toString()
    headers['toUserId'] = messageKey.toUserId.toString()
    headers['dhPublicKey'] = messageKey.dhPublicKey
    headers['N_KEY'] = messageKey.nKey.toString()
    headers['PN_KEY'] = messageKey.pnKey.toString()
    headers['url'] = messageKey.url
    return headers
  }

  /** 收到的消息是否属于当前会话（任一方向命中即可） */
  static shouldAccept(message: STOMPMessage, localUserId: number, targetId: number): boolean {
    return message.senderId === targetId || message.receiverId === targetId
  }

  /** 构建出站 STOMPMessage（content 由调用方传入已 E2E 加密后的密文） */
  static createOutgoingMessage(currentUserId: number, targetId: number, currentUserName: string,
    targetName: string, content: string, msgId: string, messageKey: MessageKey): STOMPMessage {
    return new STOMPMessage({
      senderName: currentUserName,
      receiverName: targetName,
      content: content,
      msgId: msgId,
      senderId: currentUserId,
      receiverId: targetId,
      msgType: 'TEXT',
      sendTime: Date.now().toString(),
      dhPublicKey: messageKey.dhPublicKey,
      nKey: messageKey.nKey,
      pnKey: messageKey.pnKey
    })
  }

  /** 构建已读状态请求（字段映射对齐 KMP WebsocketRepository.sendMessageReadStatus） */
  static toReadStatusRequest(message: STOMPMessage, localUserId: number): MessageReadStatusRequest {
    return new MessageReadStatusRequest({
      userId: localUserId,
      fromUserName: message.receiverName,
      targetId: message.senderId,
      targetName: message.senderName,
      msgIds: [message.msgId],
      conversationType: 1,
      clientType: '',
      deviceId: ''
    })
  }

  /** 构建已读状态 SEND 帧头 */
  static toReadStatusHeaders(localUserId: number, remoteUserId: number): Record<string, string> {
    const headers: Record<string, string> = {}
    headers['fromUserId'] = localUserId.toString()
    headers['toUserId'] = remoteUserId.toString()
    headers['url'] = '/private/readStatus'
    return headers
  }
}
```

- [ ] **Step 4: 运行确认绿 + Commit**

```bash
git add entry/src/main/ets/pages/main/chat/repository/ChatSocketMapper.ets entry/src/test/ChatSocketMapper.test.ets entry/src/test/LocalUnit.test.ets
git commit -m "feat: add chat socket mapper for stomp protocol mapping

 - add header building, pair filtering and outgoing message mapping
 - add read status request and header mapping aligned with KMP
 - add local unit tests"
```

---

### Task 5: entry —— ChatSocketCodec 与 ChatSocketRepository

**Files:**
- Create: `entry/src/main/ets/pages/main/chat/repository/ChatSocketCodec.ets`
- Create: `entry/src/main/ets/pages/main/chat/repository/ChatSocketRepository.ets`
- Create: `entry/src/test/ChatSocketRepository.test.ets`
- Create: `entry/src/ohosTest/ets/test/ChatSocketCodec.test.ets`
- Modify: `entry/src/test/LocalUnit.test.ets`
- Modify: `entry/src/ohosTest/ets/test/List.test.ets`

**Interfaces:**
- Consumes: `StompClient`/`StompClientConfig`/`StompIncomingMessage`/`StompReceipt`/`StompMessageHandler`（`library_network` barrel）、`StompDestinations`、`StompCipherUtil`、`Websockets.WEBSOCKET_URL`、`Log`；`ChatSocketMapper`（Task 4）。
- Produces:
  - `interface ChatSocketListener { onConnected(): void; onDisconnected(reason: string): void; onError(message: string): void; onMessage(message: STOMPMessage, headers: Record<string, string>): void; onReadStatus(response: MessageReadStatusResponse): void; onSendReceipt(msgId: string): void }`
  - `interface IChatSocketCodec { decodeMessage(frame): STOMPMessage | undefined; decodeReadStatus(frame): MessageReadStatusResponse | undefined; encodeSendBody(message, headers): string; encodeReadStatusBody(request, headers): string }`
  - `class ChatSocketCodec implements IChatSocketCodec`（真实实现，组合 `StompCipherUtil` + `JSON.parse`）
  - `interface IStompTransport`（结构等价于 StompClient 用到的 7 个方法）与 `type StompTransportFactory`
  - `class ChatSocketRepository { constructor(transportFactory?: StompTransportFactory, codec?: IChatSocketCodec); connect(localUserId, targetId, token, listener): Promise<void>; disconnect(): Promise<void>; isConnected(): boolean; sendPrivateMessage(message: STOMPMessage, messageKey: MessageKey): void; sendReadStatus(request: MessageReadStatusRequest, localUserId: number, remoteUserId: number): void }`

- [ ] **Step 1: 写失败的本地单测（伪传输 + 伪编解码器）**

创建 `entry/src/test/ChatSocketRepository.test.ets`：

```ts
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
    return Promise.resolve({ id: 'receipt-1', headers: {} })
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
      handler({ command: 'MESSAGE', headers: { url: '/private' }, body: 'enc' })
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
      fake.subscriptions.get('/user/queue/message')!({ command: 'MESSAGE', headers: {}, body: 'enc' })
      expect(listener.messages.length).assertEqual(0)
    })

    it('decode_failure_should_report_error', 0, async () => {
      const fake = new FakeTransport()
      const codec = new FakeCodec()
      codec.message = undefined
      const listener = new RecordingListener()
      const repository = buildRepository(fake, codec)
      await repository.connect(1, 2, 'token', listener)
      fake.subscriptions.get('/user/queue/message')!({ command: 'MESSAGE', headers: {}, body: 'enc' })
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
  })
}
```

在 `entry/src/test/LocalUnit.test.ets` 注册 `chatSocketRepositoryTest();`。

> 先按 `src/test` 执行；若运行器在模块加载阶段无法初始化 `@kit.NetworkKit`（`StompClient`/`Websockets` 传递依赖 `HttpHelper` 的静态初始化 `new http.HttpInterceptorChain()`），把本文件整体移到 `entry/src/ohosTest/ets/test/ChatSocketRepository.test.ets` 并在仪器化聚合器中注册后执行；测试本身只使用伪对象、不访问网络，两种环境断言相同。

- [ ] **Step 2: 运行确认红**

DevEco Studio 运行 entry LocalUnit → 编译失败 `Cannot find module ...ChatSocketRepository`（红）。

- [ ] **Step 3: 最小实现——ChatSocketCodec**

创建 `entry/src/main/ets/pages/main/chat/repository/ChatSocketCodec.ets`：

```ts
/**
 * ChatSocketCodec - STOMP 帧编解码
 *
 * 负责传输层加解密（StompCipherUtil）与 JSON 序列化/反序列化；
 * E2E 内容加解密由 ViewModel 在拿到 Double Ratchet MessageKey 后处理。
 */
import { Log } from 'static_library_common'
import { StompIncomingMessage } from 'library_network'
import { STOMPMessage } from 'library_network'
import { MessageReadStatusResponse } from 'library_network'
import { MessageReadStatusRequest } from 'library_network'
import { StompCipherUtil } from 'library_network'

export interface IChatSocketCodec {
  decodeMessage(frame: StompIncomingMessage): STOMPMessage | undefined
  decodeReadStatus(frame: StompIncomingMessage): MessageReadStatusResponse | undefined
  encodeSendBody(message: STOMPMessage, headers: Record<string, string>): string
  encodeReadStatusBody(request: MessageReadStatusRequest, headers: Record<string, string>): string
}

export class ChatSocketCodec implements IChatSocketCodec {
  decodeMessage(frame: StompIncomingMessage): STOMPMessage | undefined {
    try {
      const url: string = frame.headers['url'] ?? ''
      const plain: string = StompCipherUtil.decryptBody(frame.body, url)
      if (plain.length === 0) {
        Log.error('[ChatSocketCodec] decodeMessage: 帧体解密失败')
        return undefined
      }
      return JSON.parse(plain) as STOMPMessage
    } catch (error) {
      Log.error(`[ChatSocketCodec] decodeMessage 异常: ${JSON.stringify(error)}`)
      return undefined
    }
  }

  decodeReadStatus(frame: StompIncomingMessage): MessageReadStatusResponse | undefined {
    try {
      const url: string = frame.headers['url'] ?? ''
      const plain: string = StompCipherUtil.decryptBody(frame.body, url)
      if (plain.length === 0) {
        Log.error('[ChatSocketCodec] decodeReadStatus: 帧体解密失败')
        return undefined
      }
      return JSON.parse(plain) as MessageReadStatusResponse
    } catch (error) {
      Log.error(`[ChatSocketCodec] decodeReadStatus 异常: ${JSON.stringify(error)}`)
      return undefined
    }
  }

  encodeSendBody(message: STOMPMessage, headers: Record<string, string>): string {
    const url: string = headers['url'] ?? ''
    return StompCipherUtil.encryptBody(JSON.stringify(message), url)
  }

  encodeReadStatusBody(request: MessageReadStatusRequest, headers: Record<string, string>): string {
    const url: string = headers['url'] ?? ''
    return StompCipherUtil.encryptBody(JSON.stringify(request), url)
  }
}
```

- [ ] **Step 4: 最小实现——ChatSocketRepository**

创建 `entry/src/main/ets/pages/main/chat/repository/ChatSocketRepository.ets`：

```ts
/**
 * ChatSocketRepository - 聊天 STOMP 会话编排
 *
 * 复用 library_network 的 StompClient（心跳/Receipt/自动重连已具备），
 * 负责：CONNECT 头、订阅、帧过滤、出站加密与 Receipt 回调。
 * 纯逻辑在 ChatSocketMapper，编解码在 IChatSocketCodec，本类不承载业务。
 */
import { Log } from 'static_library_common'
import {
  StompClient,
  StompClientConfig,
  StompIncomingMessage,
  StompMessageHandler,
  StompReceipt
} from 'library_network'
import { StompDestinations } from 'library_network'
import { Websockets } from 'library_network'
import { STOMPMessage } from 'library_network'
import { MessageReadStatusRequest } from 'library_network'
import { MessageReadStatusResponse } from 'library_network'
import { MessageKey } from 'library_crypto/src/main/ets/x3dh/model/MessageKey'
import { ChatSocketMapper } from './ChatSocketMapper'
import { ChatSocketCodec, IChatSocketCodec } from './ChatSocketCodec'

/** 聊天 STOMP 事件监听器 */
export interface ChatSocketListener {
  onConnected(): void
  onDisconnected(reason: string): void
  onError(message: string): void
  onMessage(message: STOMPMessage, headers: Record<string, string>): void
  onReadStatus(response: MessageReadStatusResponse): void
  onSendReceipt(msgId: string): void
}

/** StompClient 中本仓储使用到的方法子集（结构类型，便于单测替换） */
export interface IStompTransport {
  connect(): Promise<void>
  disconnect(): Promise<void>
  isConnected(): boolean
  subscribe(destination: string, handler: StompMessageHandler, headers?: Record<string, string>): string
  unsubscribe(id: string, headers?: Record<string, string>): void
  send(destination: string, body: string, headers?: Record<string, string>): void
  sendWithReceipt(destination: string, body: string, headers?: Record<string, string>,
    timeoutMs?: number): Promise<StompReceipt>
}

export type StompTransportFactory = (config: StompClientConfig) => IStompTransport

const CONNECT_TIMEOUT: number = 30_000
const HEARTBEAT: number = 10_000
const RECEIPT_TIMEOUT: number = 10_000

export class ChatSocketRepository {
  private transport: IStompTransport | undefined = undefined
  private codec: IChatSocketCodec
  private listener: ChatSocketListener | undefined = undefined
  private localUserId: number = 0
  private targetId: number = 0
  private transportFactory: StompTransportFactory

  constructor(transportFactory?: StompTransportFactory, codec?: IChatSocketCodec) {
    this.transportFactory = transportFactory ?? ((config: StompClientConfig): IStompTransport => {
      return new StompClient(config)
    })
    this.codec = codec ?? new ChatSocketCodec()
  }

  async connect(localUserId: number, targetId: number, token: string,
    listener: ChatSocketListener): Promise<void> {
    this.localUserId = localUserId
    this.targetId = targetId
    this.listener = listener
    if (this.transport !== undefined) {
      await this.disconnect()
    }
    const connectHeaders: Record<string, string> = {}
    if (token.length > 0) {
      connectHeaders['Authorization'] = token
    }
    const config: StompClientConfig = {
      url: Websockets.WEBSOCKET_URL,
      connectHeaders: connectHeaders,
      connectTimeout: CONNECT_TIMEOUT,
      heartbeatOutgoing: HEARTBEAT,
      heartbeatIncoming: HEARTBEAT,
      receiptTimeout: RECEIPT_TIMEOUT,
      onConnect: (): void => {
        this.listener?.onConnected()
      },
      onDisconnect: (reason: string): void => {
        this.listener?.onDisconnected(reason)
      },
      onError: (message: string): void => {
        Log.error(`[ChatSocketRepository] StompClient 错误: ${message}`)
        this.listener?.onError(message)
      }
    }
    const transport: IStompTransport = this.transportFactory(config)
    this.transport = transport
    transport.subscribe(StompDestinations.RECEIVE_PRIVATE, (frame: StompIncomingMessage): void => {
      this.handlePrivateFrame(frame)
    })
    transport.subscribe(StompDestinations.RECEIVE_MESSAGE_READ_STATUS, (frame: StompIncomingMessage): void => {
      this.handleReadStatusFrame(frame)
    })
    transport.subscribe(StompDestinations.RECEIVE_TOPIC, (frame: StompIncomingMessage): void => {
      Log.warn('[ChatSocketRepository] 收到主题消息，当前不处理')
    })
    await transport.connect()
  }

  async disconnect(): Promise<void> {
    const transport: IStompTransport | undefined = this.transport
    this.transport = undefined
    if (transport !== undefined) {
      await transport.disconnect()
    }
  }

  isConnected(): boolean {
    return this.transport !== undefined && this.transport.isConnected()
  }

  /** 发送私聊消息，等待服务端 RECEIPT 后回调 onSendReceipt(msgId) */
  sendPrivateMessage(message: STOMPMessage, messageKey: MessageKey): void {
    const transport: IStompTransport | undefined = this.transport
    if (transport === undefined || !transport.isConnected()) {
      this.listener?.onError('发送消息失败: STOMP 未连接')
      return
    }
    const headers: Record<string, string> = ChatSocketMapper.buildHeaders(messageKey)
    const body: string = this.codec.encodeSendBody(message, headers)
    if (body.length === 0) {
      this.listener?.onError('发送消息失败: 帧体加密结果为空')
      return
    }
    transport.sendWithReceipt(StompDestinations.SEND_PRIVATE, body, headers).then((receipt: StompReceipt) => {
      Log.info(`[ChatSocketRepository] 收到发送确认帧: msgId=${message.msgId}, receipt=${receipt.id}`)
      this.listener?.onSendReceipt(message.msgId)
    }).catch((error: Error) => {
      this.listener?.onError(`发送消息失败: ${error.message}`)
    })
  }

  /** 发送已读状态（KMP autoReceipt 覆盖该帧：同样携带 receipt 等待 ≤10s） */
  sendReadStatus(request: MessageReadStatusRequest, localUserId: number, remoteUserId: number): void {
    const transport: IStompTransport | undefined = this.transport
    if (transport === undefined || !transport.isConnected()) {
      Log.warn('[ChatSocketRepository] 发送已读状态失败: STOMP 未连接')
      return
    }
    const headers: Record<string, string> = ChatSocketMapper.toReadStatusHeaders(localUserId, remoteUserId)
    const body: string = this.codec.encodeReadStatusBody(request, headers)
    if (body.length === 0) {
      Log.warn('[ChatSocketRepository] 发送已读状态失败: 帧体加密结果为空')
      return
    }
    transport.sendWithReceipt(StompDestinations.SEND_MESSAGE_READ_STATUS, body, headers)
      .then((receipt: StompReceipt) => {
        Log.info(`[ChatSocketRepository] 已读状态已确认: receipt=${receipt.id}`)
      })
      .catch((error: Error) => {
        Log.warn(`[ChatSocketRepository] 已读状态发送未确认: ${error.message}`)
      })
  }

  private handlePrivateFrame(frame: StompIncomingMessage): void {
    const message: STOMPMessage | undefined = this.codec.decodeMessage(frame)
    if (message === undefined) {
      this.listener?.onError('收到私聊消息但解密/解析失败')
      return
    }
    if (!ChatSocketMapper.shouldAccept(message, this.localUserId, this.targetId)) {
      return
    }
    this.listener?.onMessage(message, frame.headers)
  }

  private handleReadStatusFrame(frame: StompIncomingMessage): void {
    const response: MessageReadStatusResponse | undefined = this.codec.decodeReadStatus(frame)
    if (response === undefined) {
      Log.warn('[ChatSocketRepository] 收到已读状态但解密/解析失败')
      return
    }
    this.listener?.onReadStatus(response)
  }
}
```

- [ ] **Step 5: 写仪器化测试（真实 ChatSocketCodec 往返）**

创建 `entry/src/ohosTest/ets/test/ChatSocketCodec.test.ets`：

```ts
import { describe, it, expect, beforeAll, afterAll } from '@ohos/hypium'
import { ChatSocketCodec } from '../../../main/ets/pages/main/chat/repository/ChatSocketCodec'
import { STOMPMessage } from 'library_network'
import { StompIncomingMessage } from 'library_network'
import { ServerDHSecretManager } from 'library_crypto'
import { MessageKey } from 'library_crypto/src/main/ets/x3dh/model/MessageKey'
import { MessageContentCipher } from 'library_crypto'

function fixedHex(length: number, offset: number): string {
  let result: string = ''
  for (let i = 0; i < length; i++) {
    const part: string = ((i + offset) & 0xFF).toString(16)
    result += part.length === 1 ? `0${part}` : part
  }
  return result
}

function buildMessageKey(): MessageKey {
  return new MessageKey(1, 2, 'dh', fixedHex(32, 0), fixedHex(32, 128), fixedHex(12, 64), 7, 3, '/private')
}

export default function chatSocketCodecTest() {
  describe('ChatSocketCodecTest', () => {
    beforeAll(async () => {
      await ServerDHSecretManager.setDHSecret(fixedHex(32, 0))
    })

    afterAll(async () => {
      await ServerDHSecretManager.clearDHSecret()
    })

    it('codec_should_roundtrip_message_with_transport_and_e2e_cipher', 0, () => {
      const codec: ChatSocketCodec = new ChatSocketCodec()
      const messageKey: MessageKey = buildMessageKey()
      const plainContent: string = '你好，STOMP'
      const e2eContent: string = MessageContentCipher.encryptContent(plainContent, 'msg-1', messageKey)
      expect(e2eContent.length > 0).assertTrue()
      const message: STOMPMessage = new STOMPMessage({
        senderId: 1, receiverId: 2, msgId: 'msg-1', content: e2eContent, dhPublicKey: 'dh', nKey: 7, pnKey: 3
      })
      const headers: Record<string, string> = {}
      headers['url'] = '/private'
      const body: string = codec.encodeSendBody(message, headers)
      expect(body.length > 0).assertTrue()
      const frame: StompIncomingMessage = { command: 'MESSAGE', headers: headers, body: body }
      const decoded: STOMPMessage | undefined = codec.decodeMessage(frame)
      expect(decoded !== undefined).assertTrue()
      expect(decoded!.msgId).assertEqual('msg-1')
      const content: string = MessageContentCipher.decryptContent(decoded!.content, decoded!.msgId, messageKey)
      expect(content).assertEqual(plainContent)
    })

    it('decode_with_wrong_url_should_return_undefined', 0, () => {
      const codec: ChatSocketCodec = new ChatSocketCodec()
      const headers: Record<string, string> = {}
      headers['url'] = '/private/readStatus'
      const body: string = codec.encodeSendBody(new STOMPMessage({ msgId: 'm' }), headers)
      const wrongHeaders: Record<string, string> = {}
      wrongHeaders['url'] = '/private'
      expect(codec.decodeMessage({ command: 'MESSAGE', headers: wrongHeaders, body: body })).assertUndefined()
    })
  })
}
```

在 `entry/src/ohosTest/ets/test/List.test.ets` 注册 `chatSocketCodecTest();`。

- [ ] **Step 6: 运行确认绿 + Commit**

本地 9 条与仪器化 2 条全部 PASS 后：

```bash
git add entry/src/main/ets/pages/main/chat/repository/ChatSocketCodec.ets entry/src/main/ets/pages/main/chat/repository/ChatSocketRepository.ets entry/src/test/ChatSocketRepository.test.ets entry/src/test/LocalUnit.test.ets entry/src/ohosTest/ets/test/ChatSocketCodec.test.ets entry/src/ohosTest/ets/test/List.test.ets
git commit -m "feat: add stomp chat socket repository and codec

 - add ChatSocketRepository orchestrating StompClient with KMP parity config
 - add ChatSocketCodec for transport decryption and json parsing
 - add fake-transport local tests and instrumented codec round-trip tests"
```

---

### Task 6: entry —— MVI 集成（ChatRepository / UseCase / State / Reducer / Intent / ViewModel / Page）

**Files:**
- Modify: `entry/src/main/ets/pages/main/chat/repository/ChatRepository.ets`
- Modify: `entry/src/main/ets/pages/main/chat/usecase/SendChatMessageUseCase.ets`
- Modify: `entry/src/main/ets/pages/main/chat/state/ChatState.ets`
- Modify: `entry/src/main/ets/pages/main/chat/reducer/ChatReducer.ets`
- Modify: `entry/src/main/ets/pages/main/chat/intent/ChatIntent.ets`
- Modify: `entry/src/main/ets/pages/main/chat/viewmodel/ChatEntryViewModel.ets`
- Modify: `entry/src/main/ets/pages/main/chat/ChatEntryPage.ets`
- Create: `entry/src/test/ChatReducer.test.ets`
- Modify: `entry/src/test/LocalUnit.test.ets`

**Interfaces:**
- Consumes: Task 4/5 产出；已有 `SendDoubleRatchetStepUseCase`、`ReceiveDoubleRatchetStepUseCase`（entry x3dh）、`CreateMessageReadStatusUseCase`、`MarkMessageReadStatusUseCase`、`MessageContentCipher`、`UserManager`、`TokenManager`、`UUIDUtil`、`PrivateMessageDao`。
- Produces:
  - `ChatRepository.sendMessage(currentUserId, targetId, currentUserName, message, msgId, messageKey): Promise<ChatItem>`（写入 msgId/dhPublicKey/nKey/pnKey）
  - `ChatRepository.saveReceivedMessage(currentUserId, targetId, currentUserName, targetName, message, msgId, sendTime): Promise<ChatItem>`
  - `ChatState.socketConnected: boolean`、`ChatReducer.setSocketConnected(state, connected)`
  - `ConnectChatSocketIntent`、`DisconnectChatSocketIntent`
  - `ChatEntryViewModel` 新增私有方法 `connectSocket()/disconnectSocket()/handleSocketMessage()/handleReadStatus()`

- [ ] **Step 1: 写失败的本地单测（Reducer）**

创建 `entry/src/test/ChatReducer.test.ets`：

```ts
import { describe, it, expect } from '@ohos/hypium'
import ChatState from '../main/ets/pages/main/chat/state/ChatState'
import ChatReducer from '../main/ets/pages/main/chat/reducer/ChatReducer'

export default function chatReducerTest() {
  describe('chatReducerSocket', () => {
    it('set_socket_connected_should_toggle_state', 0, () => {
      const state: ChatState = new ChatState()
      const reducer: ChatReducer = new ChatReducer()
      expect(state.socketConnected).assertFalse()
      reducer.setSocketConnected(state, true)
      expect(state.socketConnected).assertTrue()
      reducer.setSocketConnected(state, false)
      expect(state.socketConnected).assertFalse()
    })
  })
}
```

在 `entry/src/test/LocalUnit.test.ets` 注册 `chatReducerTest();`。

- [ ] **Step 2: 运行确认红**

DevEco Studio 运行 entry LocalUnit → 编译失败 `Property 'socketConnected' does not exist` / `setSocketConnected`（红）。

- [ ] **Step 3: 实现 State / Reducer / Intent**

`ChatState.ets` 增加：

```ts
  /** STOMP 连接状态 */
  @Trace socketConnected: boolean = false;
```

`ChatReducer.ets` 增加：

```ts
  /**
   * 更新 STOMP 连接状态
   */
  setSocketConnected(state: ChatState, connected: boolean): void {
    state.socketConnected = connected;
  }
```

`ChatIntent.ets` 增加：

```ts
/**
 * 建立聊天 STOMP 连接 Intent
 * 页面加载消息后触发
 */
export class ConnectChatSocketIntent extends ChatIntent {
  targetId: number;
  targetName: string;

  constructor(targetId: number, targetName: string) {
    super();
    this.targetId = targetId;
    this.targetName = targetName;
  }
}

/**
 * 断开聊天 STOMP 连接 Intent
 * 页面销毁时触发
 */
export class DisconnectChatSocketIntent extends ChatIntent {
}
```

- [ ] **Step 4: 运行确认绿**

entry LocalUnit `chatReducerSocket` PASS（红→绿完成）。

- [ ] **Step 5: 实现 ChatRepository 扩展**

`ChatRepository.ets`：
- 顶层 import 增加 `MessageKey`（`library_crypto/src/main/ets/x3dh/model/MessageKey`）。
- `sendMessage` 签名改为：

```ts
  async sendMessage(currentUserId: number, targetId: number, currentUserName: string,
    message: string, msgId: string, messageKey: MessageKey): Promise<ChatItem> {
```

实体构造改为：

```ts
      const entity: PrivateMessageEntity = new PrivateMessageEntity(
        0,
        msgId,
        currentUserId,
        targetId,
        message,
        MESSAGE_TYPE_TEXT,
        now,
        now,
        messageKey.dhPublicKey,
        messageKey.nKey,
        messageKey.pnKey
      );
```

- 新增：

```ts
  /**
   * 保存收到的消息（内容为 E2E 解密后的明文）
   */
  async saveReceivedMessage(currentUserId: number, targetId: number, currentUserName: string,
    targetName: string, message: string, msgId: string, sendTime: string): Promise<ChatItem> {
    return this.safeCall(async () => {
      const now: string = Date.now().toString();
      const entity: PrivateMessageEntity = new PrivateMessageEntity(
        0,
        msgId,
        targetId,
        currentUserId,
        message,
        MESSAGE_TYPE_TEXT,
        sendTime.length > 0 ? sendTime : now,
        now,
        '',
        0,
        0
      );
      const dao = await DarcyIMDatabase.getInstance().getPrivateMessageDao();
      const rowId: number = await dao.insert(entity);
      entity.id = rowId;
      Log.info(`[ChatRepository] 保存收到的消息成功: rowId=${rowId}, from=${targetId}`);
      return this.toChatItem(entity, currentUserId, currentUserName, targetName);
    });
  }
```

`SendChatMessageUseCase.ets`：`SendChatMessageParams` 增加 `msgId: string`、`messageKey: MessageKey`；`execute` 透传：

```ts
    return this.repository.sendMessage(
      params.currentUserId,
      params.targetId,
      params.currentUserName,
      params.message.trim(),
      params.msgId,
      params.messageKey
    );
```

- [ ] **Step 6: 实现 ViewModel 集成**

`ChatEntryViewModel.ets` 关键改动（其余保持原样）：

```ts
import { TokenManager, STOMPMessage, MessageReadStatusResponse } from 'library_network';
import { MessageKey } from 'library_crypto/src/main/ets/x3dh/model/MessageKey';
import { MessageContentCipher } from 'library_crypto';
import { UUIDUtil } from 'static_library_common';
import { SendDoubleRatchetStepUseCase } from '../../../../x3dh/usecase/SendDoubleRatchetStepUseCase';
import { ReceiveDoubleRatchetStepUseCase } from '../../../../x3dh/usecase/ReceiveDoubleRatchetStepUseCase';
import { CreateMessageReadStatusUseCase } from '../../../../x3dh/usecase/CreateMessageReadStatusUseCase';
import { MarkMessageReadStatusUseCase } from '../../../../x3dh/usecase/MarkMessageReadStatusUseCase';
import { ChatSocketRepository, ChatSocketListener } from '../repository/ChatSocketRepository';
import { ChatSocketMapper } from '../repository/ChatSocketMapper';
import { ConnectChatSocketIntent, DisconnectChatSocketIntent } from '../intent/ChatIntent';
import { HexUtil } from 'static_library_common';
```

类内新增依赖与方法：

```ts
  private socketRepository: ChatSocketRepository = new ChatSocketRepository();
  private sendRatchetUseCase: SendDoubleRatchetStepUseCase = new SendDoubleRatchetStepUseCase();
  private receiveRatchetUseCase: ReceiveDoubleRatchetStepUseCase = new ReceiveDoubleRatchetStepUseCase();
  private createReadStatusUseCase: CreateMessageReadStatusUseCase = new CreateMessageReadStatusUseCase();
  private markReadStatusUseCase: MarkMessageReadStatusUseCase = new MarkMessageReadStatusUseCase();

  // dispatch 追加分支：
  } else if (intent instanceof ConnectChatSocketIntent) {
    await this.connectSocket(intent.targetId, intent.targetName);
  } else if (intent instanceof DisconnectChatSocketIntent) {
    await this.disconnectSocket();
  }

  /** 建立连接并订阅（KMP：进入聊天页即连接） */
  private async connectSocket(targetId: number, targetName: string): Promise<void> {
    const token: string = TokenManager.getTokenSync();
    if (token.length === 0) {
      Log.error('[ChatEntryViewModel] 连接 STOMP 失败: token 为空');
      return;
    }
    const currentUser = UserManager.getUserSync();
    const listener: ChatSocketListener = {
      onConnected: (): void => {
        Log.info('[ChatEntryViewModel] STOMP 已连接');
        this.reducer.setSocketConnected(this.state, true);
      },
      onDisconnected: (reason: string): void => {
        Log.warn(`[ChatEntryViewModel] STOMP 断开: ${reason}`);
        this.reducer.setSocketConnected(this.state, false);
      },
      onError: (message: string): void => {
        Log.error(`[ChatEntryViewModel] STOMP 错误: ${message}`);
      },
      onMessage: (message: STOMPMessage, headers: Record<string, string>): void => {
        this.handleSocketMessage(message, headers, currentUser.id, targetId, targetName, currentUser.nickname || currentUser.username);
      },
      onReadStatus: (response: MessageReadStatusResponse): void => {
        this.handleReadStatus(response);
      },
      onSendReceipt: (msgId: string): void => {
        Log.info(`[ChatEntryViewModel] 消息已送达服务端: msgId=${msgId}`);
      }
    };
    try {
      await this.socketRepository.connect(currentUser.id, targetId, token, listener);
    } catch (error) {
      Log.error(`[ChatEntryViewModel] 连接 STOMP 异常: ${JSON.stringify(error)}`);
      this.reducer.setSocketConnected(this.state, false);
    }
  }

  /** 断开连接（页面销毁时调用） */
  private async disconnectSocket(): Promise<void> {
    await this.socketRepository.disconnect();
    this.reducer.setSocketConnected(this.state, false);
  }

  /** 处理收到的私聊消息：Double Ratchet 接收步进 → E2E 解密 → 落库 → 刷新 UI → 回送已读 */
  private handleSocketMessage(message: STOMPMessage, headers: Record<string, string>,
    localUserId: number, targetId: number, targetName: string, currentUserName: string): void {
    const headerMap: Map<string, string> = new Map();
    Object.keys(headers).forEach((key: string) => {
      headerMap.set(key, headers[key]);
    });
    const remoteKey: MessageKey = MessageKey.fromMap(headerMap);
    this.receiveRatchetUseCase.execute({
      localUserId: localUserId,
      remoteUserId: remoteKey.fromUserId,
      remoteDHKey: HexUtil.hexToBytes(remoteKey.dhPublicKey),
      msgId: message.msgId,
      N_KEY: remoteKey.nKey,
      PN_KEY: remoteKey.pnKey
    }).then(async (messageKey: MessageKey) => {
      const plainContent: string = MessageContentCipher.decryptContent(message.content, message.msgId, messageKey);
      if (plainContent.length === 0) {
        Log.error(`[ChatEntryViewModel] 收到消息但内容解密失败: msgId=${message.msgId}`);
        return;
      }
      const item: ChatItem = await this.repository.saveReceivedMessage(
        localUserId, remoteKey.fromUserId, currentUserName, targetName, plainContent, message.msgId, message.sendTime);
      this.reducer.appendMessage(this.state, item);
      // 回送已读状态（对齐 KMP handleReceiveMessage → sendMessageReadStatus）
      const request = ChatSocketMapper.toReadStatusRequest(message, localUserId);
      this.socketRepository.sendReadStatus(request, localUserId, remoteKey.fromUserId);
    }).catch((error: Error) => {
      Log.error(`[ChatEntryViewModel] 处理收到消息失败: ${error.message}`);
    });
  }

  /** 处理已读状态：更新数据库已读标记（对齐 KMP MarkMessageReadStatusUseCase） */
  private handleReadStatus(response: MessageReadStatusResponse): void {
    this.markReadStatusUseCase.execute({ messageReadStatusResponse: JSON.stringify(response) })
      .then(() => {
        Log.info(`[ChatEntryViewModel] 已读状态更新成功: ${response.msgIds.length} 条`);
      })
      .catch((error: Error) => {
        Log.error(`[ChatEntryViewModel] 已读状态更新失败: ${error.message}`);
      });
  }
```

`sendMessage` 方法改为（对齐 KMP `actionSendMessage`：先棘轮 → 落库 → 发送）：

```ts
  async sendMessage(message: string, targetId: number, targetName: string): Promise<void> {
    await this.safeLoad(this.state.screenState, async () => {
      const currentUser = UserManager.getUserSync();
      const currentUserName: string = currentUser.nickname || currentUser.username;
      // 1. 发送端 Double Ratchet 步进
      const messageKey: MessageKey = await this.sendRatchetUseCase.execute({
        localUserId: currentUser.id,
        remoteUserId: targetId
      });
      // 2. E2E 加密内容（AAD = /private/{msgId}）
      const msgId: string = UUIDUtil.generateMessageId();
      const encryptedContent: string = MessageContentCipher.encryptContent(message.trim(), msgId, messageKey);
      if (encryptedContent.length === 0) {
        throw new Error('消息内容加密失败');
      }
      // 3. 落库（数据库保存明文）
      const item: ChatItem = await this.repository.sendMessage(
        currentUser.id, targetId, currentUserName, message.trim(), msgId, messageKey);
      this.reducer.appendMessage(this.state, item);
      // 4. 发送前创建已读状态记录（未读）
      const stompMessage: STOMPMessage = ChatSocketMapper.createOutgoingMessage(
        currentUser.id, targetId, currentUserName, targetName, encryptedContent, msgId, messageKey);
      try {
        await this.createReadStatusUseCase.execute({ stompMessage: JSON.stringify(stompMessage) });
      } catch (error) {
        Log.warn(`[ChatEntryViewModel] 创建已读状态失败: ${JSON.stringify(error)}`);
      }
      // 5. STOMP 发送（等 RECEIPT 回调 onSendReceipt）
      this.socketRepository.sendPrivateMessage(stompMessage, messageKey);
      Log.info(`[ChatEntryViewModel] 发送聊天消息成功: ${message}`);
    });
  }
```

`loadMessages` 末尾追加连接意图派发。必须放在 `safeLoad` 之外且不 await：`StompClient.connect()` 在自动重连期间保持 pending（服务端不可达也不会 reject），若等待它会让 `screenState` 永挂 LOADING，之后 `sendMessage` 的 `safeLoad` 会提前返回、消息被静默丢弃：

```ts
    await this.safeLoad(this.state.screenState, async () => {
      // ...（原加载逻辑不变）
      this.reducer.setMessages(this.state, result);
    });
    // 连接 STOMP 与消息加载解耦：connectSocket 内部已捕获全部异常，失败只影响连接状态
    this.dispatch(new ConnectChatSocketIntent(targetId, targetName));
```

- [ ] **Step 7: 页面生命周期接入**

`ChatEntryPage.ets` `aboutToDisappear`：

```ts
  aboutToDisappear(): void {
    Log.error(`-->ChatEntryPage aboutToDisappear`)
    this.viewModel.dispatch(new DisconnectChatSocketIntent())
  }
```

同时在文件顶部 import `DisconnectChatSocketIntent`（从 `./intent/ChatIntent` 一并导入）。

- [ ] **Step 8: 编译与回归**

```bash
hvigorw assembleHap --mode module -p product=default -p buildMode=debug
```

预期：编译通过（ArkTS 无 any/类型错误）。若 `safeLoad` 对 `sendMessage` 异常的处理与现有 UI 一致则不再改动。

- [ ] **Step 9: Commit**

```bash
git add entry/src/main/ets/pages/main/chat/repository/ChatRepository.ets entry/src/main/ets/pages/main/chat/usecase/SendChatMessageUseCase.ets entry/src/main/ets/pages/main/chat/state/ChatState.ets entry/src/main/ets/pages/main/chat/reducer/ChatReducer.ets entry/src/main/ets/pages/main/chat/intent/ChatIntent.ets entry/src/main/ets/pages/main/chat/viewmodel/ChatEntryViewModel.ets entry/src/main/ets/pages/main/chat/ChatEntryPage.ets entry/src/test/ChatReducer.test.ets entry/src/test/LocalUnit.test.ets
git commit -m "feat: wire stomp chat flow into mvi layers

 - persist msgId and ratchet metadata when sending messages
 - add saveReceivedMessage for incoming stomp messages
 - connect and subscribe stomp when chat page loads, disconnect on leave
 - handle ratchet step, e2e decryption, unread status and read receipts"
```

---

### Task 7: 回归验证与文档同步

**Files:**
- Modify: `AGENTS.md`（§7.2 chat 段落、§7.4 library_network/library_crypto 文件清单）
- Modify: `CLAUDE.md`（保持一致）
- Verify: 全部测试套件

- [ ] **Step 1: 全量构建**

```bash
hvigorw assembleHap --mode module -p product=default -p buildMode=debug
hvigorw assembleHar --mode module -p product=default -p buildMode=debug
```

预期：两条命令成功。

- [ ] **Step 2: 本地单测**

DevEco Studio 分别运行 `entry` 与 `library_network` 的 LocalUnit 测试。预期：原有套件 + `stompCipherUtil`(3) + `stompDestinations`(3) + `chatSocketMapper`(5) + `chatSocketRepository`(9) + `chatReducerSocket`(1) 全部 PASS。

- [ ] **Step 3: 仪器化测试**

```bash
hvigorw assembleHap -p module=entry@ohosTest
hdc install -r shared_library_context-*.hsp
hdc install -r entry-default-signed.hap
hdc install -r entry-ohosTest-signed.hap
hdc shell aa test -b com.darcy.harmonys -m entry_test -s unittest OpenHarmonyTestRunner -w 120
```

预期：`messageContentCipherTest`(6) + `stompCipherUtilInstrumentedTest`(5) + `chatSocketCodecTest`(2) + 既有 `stompClientTest` 全部 PASS。

- [ ] **Step 4: 手工验收（双账号，需 KMP 端在线）**

1. A/B 两端登录后先完成好友与 X3DH 会话建立（`session_record` 存在）。
2. A 打开与 B 的聊天页 → 日志出现 `STOMP 已连接` 且 `sub-*` 订阅建立（确认服务端接受 `CONNECT` 命令握合并返回 `CONNECTED`）。
3. A 发送消息 → 日志出现 `收到发送确认帧`（RECEIPT），B 端实时收到并显示明文。
4. B 端自动回送已读状态 → B 端日志 `已读状态已确认`，A 端日志 `已读状态更新成功`。
5. A 退出聊天页 → 日志 `STOMP 断开`，无心跳日志残留。
6. 断网重连场景：服务端不可达时 StompClient 指数退避重连，恢复后自动重订阅。

> 无法在无第二账号/服务端不可达时完成第 4 步验证，需在结论中如实说明。

- [ ] **Step 5: 文档同步 + Commit**

更新 `AGENTS.md`：
- §3 `library_network` 条目补充 `stomp/StompCipherUtil.ets`、`stomp/StompDestinations.ets`；
- §3 `library_crypto` 条目补充 `MessageContentCipher.ets`；
- §7.2 chat 条目补充 `repository/ChatSocketMapper.ets`、`repository/ChatSocketCodec.ets`、`repository/ChatSocketRepository.ets` 及“STOMP 聊天链路”说明。
同步 `CLAUDE.md` 对应描述。

```bash
git add AGENTS.md CLAUDE.md
git commit -m "docs: sync stomp chat implementation notes

 - document stomp cipher util, destinations and message content cipher
 - document chat socket repository chain in module index"
```

---

## 风险与既定偏差（已决策，不再展开）

1. **协议层不改**：心跳/Receipt/重连沿用现有 `StompClient`；不引入第三方 STOMP 库。握手命令差异：`StompClient` 发送 `CONNECT` 命令，KMP krossbow 使用 `STOMP` 命令（`connectWithStompCommand=true`，spec §7 #2）；Spring `StompSubProtocolHandler` 对两者均支持，Task 7 手工验收须确认服务端返回 `CONNECTED`。
2. **Receipt 语义**：KMP `autoReceipt=true` 对所有帧自动挂 receipt；Harmony 私聊 SEND 与已读状态 SEND 使用 `sendWithReceipt`（能力等价于 KMP 的阻塞发送），SUBSCRIBE 不挂 receipt（依赖 StompClient 的自动重订阅）。
3. **心跳容差**：KMP 接收超时为 `expected+500ms`（约 10.5s）；Harmony 为 `incoming*2`（20s）。作为既有实现保留，不在本计划调整。
4. **gracefulDisconnect**：KMP DISCONNECT 等待 RECEIPT；Harmony `StompClient.disconnect()` 直接发送 DISCONNECT 并关闭，保留现状。
5. **不在范围**：HTTP 离线消息拉取（KMP `receiverPullOfflineMessages`）、群组/主题消息业务、消息发送状态 UI（ChatItem 无状态字段，Receipt 仅记录日志）。
6. **前置条件**：发送链路依赖 `session_record`（X3DH 会话已建立）与 `ServerDHSecretManager`（登录/注册后 DH 交换完成）；缺失时发送会在棘轮步进或帧体加密处失败并记录错误。
7. **仪器化测试依赖真实服务端**：仅 Task 7 的端到端回归与既有 `stompClientTest` 需要 `HttpHelper.DOMAIN_LOCAL` 的 WS 端点可达；Task 1/2/5 的仪器化用例只使用本地密钥与伪对象，可离线执行。
8. **与 KMP 的细粒度差异（保留现状）**：`shouldAccept` 以会话对端过滤，依赖服务端用户队列只推送本用户消息；未读记录在 STOMP 发送前创建（KMP 在 sendText 之后）；`handleReadStatus` 不校验空 `msgIds`；`StompClient` 按固定间隔发送心跳（KMP 空闲才发）；发送成功的本地 ChatItem `targetName` 为空（列表按 `isSelf()` 渲染，无可见影响）；`ChatReducer.clearFields` 不重置 `socketConnected`（当前无调用方）。

## Self-Review

- **Spec 覆盖**：CONNECT 头/握手命令差异声明/心跳/Receipt/目的地址/帧加密 AAD/内容加密 AAD/Ratchet 头/已读链路/双端收发均映射到具体任务；未覆盖项（离线拉取、群组、graceful disconnect、心跳容差）已在“既定偏差”显式声明。
- **占位符扫描**：无 TBD/TODO 式步骤；每步含实际代码或实际命令。
- **类型一致性**：`StompCipherUtil.buildAad/encryptBody/decryptBody`、`ChatSocketMapper.*`、`IChatSocketCodec.*`、`IStompTransport.*`、`ChatSocketListener.*` 在各任务的测试与实现中签名一致；`ConnectChatSocketIntent/DisconnectChatSocketIntent`、`setSocketConnected`、`saveReceivedMessage`、`SendChatMessageParams` 扩展在各任务引用处一致。
