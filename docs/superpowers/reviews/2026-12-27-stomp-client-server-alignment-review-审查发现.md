# STOMP 客户端-服务端对齐审查发现 — 2026-12-26 计划

| 项目 | 内容 |
|---|---|
| 审查日期 | 2026-12-27 |
| 审查类型 | 只读静态审查（不改业务代码） |
| 依据计划 | `docs/superpowers/plans/2026-12-26-stomp-client-server-alignment-review.md` |
| 客户端 | `DarcyHarmonyNext`：`library_network` / `library_crypto` / `library_login` / `entry`（chat 链路） |
| 服务端 | `DarcyIM-Server`：`websocket_stomp/**` 及关联加密、DTO、鉴权、异常处理与配置（只读参考） |
| 技术栈 | ArkTS（HarmonyOS NEXT）、Spring WebSocket STOMP 6.2.17（SimpleBroker）、AES-256-GCM 传输加密 |
| 证据口径 | 源码 `file:line`；框架行为引用本地依赖 jar 字节码（`javap -c -p`）；Jackson 字段名以服务端已编译 DTO + `Jackson2ObjectMapperBuilder.json().build()` 实测核实 |
| 路径基准 | 服务端路径省略前缀 `src/main/kotlin/com/darcy/kotlin/server/demowebsocket/`；客户端路径相对 `DarcyHarmonyNext/` |

---

## 1. 结论速览（需优先处理）

| 优先级 | 核对项 | 结论 |
|---|---|---|
| 阻塞 | 10 | `convertAndSendToUser` 用户键使用 `nickname \|\| username`，而服务端用户注册键为 JWT `username`，昵称≠用户名时私聊推送与已读回执丢失 |
| 阻塞 | 10 | RECEIPT 在异步线程池调度后、业务处理前就发送；业务异常（821-824 / 1006-1010）被 `AbstractMethodMessageHandler` 吞掉且无 ERROR 帧，客户端误判发送成功 |
| 阻塞 | 9 | `sendTime` 客户端传 epoch 毫秒字符串，服务端 `TimeUtil` 解析失败回退 1970，服务端落库时间错误 |
| 阻塞 | 8 | 传输密钥仅内存态：服务端重启 / 客户端密钥丢失 / 未登录时静默加密失败或空体；无效 Token 触发无限指数退避重连 |
| 行为偏差 | 9 | 服务端 Jackson 序列化 `PrivateMessageDTO.nKey` 实际字段名为 `nkey`（`@JSONField` 是 fastjson2 注解，Jackson 不识别） |
| 行为偏差 | 4 / 2 / 3 | CONNECT 帧头被错误转义（`host` 中 `:` → `\c`）；心跳协商结果 0,0（实际关闭）；WSS / `caPath` 未接线、`/stomp-sockjs` 未使用 |
| 功能缺口 | 5 | 群聊目的地（`/app/sendAllGroupMessage`、`/app/sendTargetGroupMessage`、`/topic/group/message/{groupId}`）与 `GroupMessageDTO` 客户端完全缺失；`/topic/message` 仅订阅后丢弃 |
| 功能缺口 | 11 | 客户端无消息长度校验与发送失败回滚；超 128KB 服务端 ERROR+断连，客户端无提示且重连 |
| 服务端侧注意项 | 6 / 7 / 8 | STOMP 未校验 JWT `tokenVersion`；brokerChannel 的 `outEncryptInterceptor` 被注释（勿重复开启）；DISCONNECT 删除传输密钥代码被注释；群聊入站仍被强制解密但出站 `/topic/**` 不加密 |

---

## 2. 逐项核对

### 核对项 1：服务端配置基线

- **服务端行为**：
  - 端点 `/stomp-ws`、`/stomp-sockjs`（`websocket_stomp/config/StompWebsocketConfig.kt:31-32,62-77`，SockJS 心跳 10s `:33,75`）。
  - Broker 前缀 `/topic`、`/queue`（`:35-36,50`）；应用前缀 `/app`（`:37,52`）；用户前缀 `/user`（`:38,54`）。
  - 入站拦截器链 `inUserInterceptor → inReceiptInterceptor → inDecryptInterceptor`（`:90-92`），出站 `outEncryptInterceptor`（`:104-106`），brokerChannel 拦截器中的 `outEncryptInterceptor` 被注释（`:56-58`）。
  - 入站/出站线程池均为 4 线程 / 队列 10000（`:85-89,99-103`）。
  - 消息大小 128KB、发送缓冲 512KB、发送时限 10s（`:116-118`）；消息转换器沿用默认（`:109-111`）。
  - Broker 心跳：`configureMessageBroker` 未设 `taskScheduler` / `heartbeat`（`:46-60`）；字节码核实 `SimpleBrokerRegistration` 默认 `heartbeat=null`，`SimpleBrokerMessageHandler` 的 CONNECT_ACK 不带 `simpHeartbeat`，`StompSubProtocolHandler.convertConnectAcktoStompConnected` 收到 null 时调用 `setHeartbeat(0,0)`，即服务端 CONNECTED 固定下发 `heart-beat:0,0`。
- **客户端实现**：`ChatSocketRepository.ets:83-100` 仅配置 `connectHeaders.Authorization`、`connectTimeout=30s`、心跳 10s/10s、`receiptTimeout=10s`。
- **结论**：配置基线对齐；服务端实际不启用心跳（协商结果 0,0）。
- **影响**：客户端发送 `heart-beat:10000,10000` 但最终协商为 0,0（`StompClient.ets:560-604`），空闲连接无 STOMP 心跳保活，依赖 TCP/NAT 保活。
- **建议**：明确是否需要流水心跳；若需要，服务端配置 `setHeartbeatValue` + `TaskScheduler`，否则客户端文档注明实际关闭。

### 核对项 2：客户端连接基线

- **服务端行为**：`.yaml` 当前 `spring.profiles.active=dev`（`src/main/resources/application.yaml:26`），dev 关闭 SSL、端口 7443（`src/main/resources/application-dev.yaml:7-10`）。
- **客户端实现**：
  - `Websockets.ets:13-17` 中 `WEBSOCKET_URL` 固定取 `WEBSOCKET_URL_WS_LOCAL`，`WEBSOCKET_URL_WSS_SERVER` 未被引用。
  - `HttpHelper.ets:13-21` 固定 `DOMAIN_LOCAL=192.168.0.101:7443` 且 `BASE_HTTP_URL` 为 `http://`（RELEASE 被注释）。
  - `ChatSocketRepository.ets:79-90` 未传 `handshakeHeaders` 与 `caPath`。
  - `StompClient.ets:417-429` CONNECT 携带 `accept-version=1.2,1.1,1.0`、`host`、`heart-beat`、`Authorization`。
  - 重连参数 `StompClient.ets:107-111,650-668` 默认 1s 起步、上限 30s；URL `resolveHost` 保留端口（`:804-818`）。
- **结论**：当前本地 dev 配置下可对齐；生产 WSS 未接线属行为偏差。
- **影响**：切到 HTTPS/WSS 时需改 `HttpHelper` 常量并传 `caPath`（自签名证书 `HttpCertHelper.ets:9-27`），否则连接失败。
- **建议**：将 `WEBSOCKET_URL_WSS_SERVER` / `caPath` / `handshakeHeaders` 接入构建配置，与 HTTP 的 release 开关保持一致。

### 核对项 3：端点与 TLS 对齐

- **服务端行为**：`src/main/resources/application.yaml:9-22` 有 SSL 配置块，但 `application-dev.yaml:7-10` 与 `application-server.yaml:7-10` 均 `ssl.enabled: false`，端口 7443；`/stomp-sockjs` 挂 SockJS（`StompWebsocketConfig.kt:62-77`）。
- **客户端实现**：只连接 `ws://192.168.0.101:7443/stomp-ws`（`Websockets.ets:14,16` + `HttpHelper.ets:13-20`）；未使用 `/stomp-sockjs`（无 SockJS 实现）；`StompClient.ets:350-352` 仅在配置 `caPath` 时透传，当前未传。
- **结论**：当前 dev 环境 `ws://` 对齐；WSS 场景阻塞对齐。
- **影响**：若服务端启用 SSL，客户端 `wss://` 未启用且无自签证书路径，握手失败。
- **建议**：切换服务端 SSL 前同步改造客户端 URL 选择与 `caPath`。

### 核对项 4：帧层与消息类型对齐

- **服务端行为**：
  - `StompDecoder` 入站帧 payload 恒为 `byte[]`（字节码 `decodeMessage` 返回 `readPayload(...)` 的 `byte[]`）。
  - `StompDecoder.decodeMessage` 对 `CONNECT` / `CONNECTED` / `STOMP` 不反转义帧头（`readHeaders` 中 `escape` 标志为 false），其他命令反转义。
  - `BufferingStompDecoder` 承载 128KB 上限。
  - `StompSubProtocolHandler.handleMessageToClient` 要求 payload 为 `byte[]`；`sendToClient` 仅在 `content-type` 兼容 `application/octet-stream` 时发 `BinaryMessage`，否则 `TextMessage`。
  - 默认转换器 `StringMessageConverter` / `ByteArrayMessageConverter` / `MappingJackson2MessageConverter`（`AbstractMessageBrokerConfiguration.brokerMessageConverter` 字节码）；Jackson DTO 转换结果为 `byte[]`、content-type 为 `application/json`，出站 MESSAGE 为 TextMessage。
- **客户端实现**：
  - `StompFrame.ets:25-36,48-65` 对所有帧头（含 CONNECT）一律做 STOMP 1.1/1.2 转义。
  - `StompFrame.ets:98-114` 计算 UTF-8 字节长度，`StompClient.ets:749-761` 发送 SEND 时补 `content-length`。
  - `StompClient.ets:643-648` 统一用 `ArrayBuffer` 发送帧；接收字符串时补 `\0`（`:390-396`）。
  - `StompClient.ets:543-552` SUBSCRIBE 带 `id`、`ack=auto`。
  - 入站 payload 恒为 `ByteArray`，使 `InDecryptInterceptor.kt:53` 分支必然命中；出站 Jackson 转 `byte[]`，使 `OutEncryptInterceptor.kt:46` 分支必然命中。
- **结论**：帧层主体对齐；CONNECT 头转义存在行为偏差。
- **影响**：CONNECT 的 `host` 值 `192.168.0.101:7443` 被编码为 `192.168.0.101\c7443`，服务端对 CONNECT 不反转义，实际收到的 host 为非法字面量；当前服务端未使用 host，暂不致命，但违反 STOMP 1.2 规范，Token 中若出现 `:` / `\` / 换行亦不会被服务端还原。
- **建议**：客户端 `StompFrameCodec.encode` 对 `CONNECT` / `STOMP` 命令跳过帧头转义（`CONNECTED` 场景按规范处理）。

### 核对项 5：目的地对齐

- **服务端行为**：
  - 私聊收发 `/app/sendPrivateMessage`（`websocket_stomp/api/IStomp.kt:11`）、已读 `/app/markMessageRead`（`:21`）。
  - 服务端推送 `/queue/message`、`/queue/message/read`（`StompWebsocketConfig.kt:39-40`），经用户目的地前缀 `/user` 暴露为 `/user/queue/message`、`/user/queue/message/read`。
  - 全量群消息 `/app/sendAllGroupMessage`（`IStomp.kt:15`）广播到 `/topic/message`（`StompWebsocketConfig.kt:41`、`STOMPService.kt:104`）。
  - 指定群 `/app/sendTargetGroupMessage`（`IStomp.kt:18`）广播到 `/topic/group/message/{groupId}`（`StompWebsocketConfig.kt:42`、`STOMPService.kt:135`）。
- **客户端实现**：`StompDestinations.ets:11-16` 仅 5 个常量，SEND 两个与 SUBSCRIBE `/user/queue/message`、`/user/queue/message/read`、`/topic/message` 均对齐（`ChatSocketRepository.ets:103-111`）；`/topic/message` 收到后仅 warn 丢弃（`:109-111`）；无群聊发送目的地、无 `GroupMessageDTO` 模型。
- **结论**：单聊/已读目的地对齐；群聊为功能缺口。
- **影响**：群消息功能客户端不可用；且若后续仅按 `/topic/message` 实现，服务端入站群消息仍会命中 `InDecryptInterceptor`（任意 `/app/**`，`InDecryptInterceptor.kt:49-68`）要求密文 hex + `fromUserId` / `url` 头，而出站 `/topic/**` 不加密（`OutEncryptInterceptor.kt:45`），需要单独约定。
- **建议**：单聊保持现状；群聊另立需求补齐目的地、DTO 与出入站加密约定。

### 核对项 6：鉴权对齐

- **服务端行为**：
  - 握手拦截器取 HTTP `Authorization` 或 `Sec-WebSocket-Protocol`，无则写入占位 `username:$sessionId`（`interceptor/handshake/StompHandshakeInterceptor.kt:30-41`）。
  - `WebSocketExceptionDecorator` 仅校验 `attributes["userName"]` 非空（`exception/WebSocketExceptionDecorator.kt:33-38`），占位可通过。
  - STOMP `CONNECT` 优先读原生头 `Authorization`（`interceptor/in/InUserInterceptor.kt:119-120`），失败回退握手属性（`:124-130`），仍为空或用户不存在则抛 `MessagingException`（`:131-139`）。
  - `TokenUtil.cutOnlyToken` 剥离 `Bearer `（`utils/TokenUtil.kt:7-12`）；JWT subject 为 username（`config/jwt/JwtTokenProvider.kt:31`、`http/service/LoginService.kt:30`）。
  - `/stomp-ws/**`、`/stomp-sockjs/**` 在 `SecurityConfig.kt:63-64` 放行。
  - JWT 过期/签名错误由 `getUsernameFromJWT` 捕获返回空（`JwtTokenProvider.kt:71-85`），走上述拒绝路径。
- **客户端实现**：`ChatEntryViewModel.ets:205-209` 取 token，`ChatSocketRepository.ets:79-82` 放入 CONNECT `Authorization`；token 原样保存服务端返回的 `Bearer xxx`（`LoginViewModelV2.ets:118` + `LoginService.kt:30` + `JwtTokenProvider.kt:37`）；不传握手头（依赖占位放行 + CONNECT 认证）。
- **Spring 行为核实**：`CONNECT` 的 `preSend` 抛出的 `MessagingException` 从 `clientInboundChannel.send()` 同步抛出，被 `StompSubProtocolHandler.handleMessageFromClient` 捕获（字节码 743-837）；`errorHandler` 未配置（构造器未初始化，服务端配置也未调用 `setErrorHandler`），`handleError` 走 `sendErrorMessage(Throwable)`：发送 `ERROR` 帧后 `close(PROTOCOL_ERROR)`（字节码 `handleError` / `sendErrorMessage`）。
- **结论**：主链路鉴权对齐；存在两处偏差/注意项：
  1. 无效/过期 Token 触发 ERROR + 断连，但 `StompClient.ets:447-457,650-668,681-695` 无限重连。
  2. STOMP 只校验签名与过期，不校验 `tokenVersion`（仅 HTTP `JwtAuthenticationFilter.kt:36-38` 校验），旧 Token 仍可建立 STOMP。
- **影响**：Token 失效客户端持续每 1s→30s 重连且 `connect()` Promise 保持 pending；被踢下线的旧 Token 仍可收发 STOMP 消息。
- **建议**：服务端在 `registerUserName` 增加 `validateToken(token, currentVersion)`；客户端收到未连接态 ERROR（尤其认证失败）停止自动重连并清 Token / 引导重新登录。

### 核对项 7：帧头与加密对齐

- **服务端行为**：
  - 私聊 SEND 必需头 `fromUserId/toUserId/N_KEY/PN_KEY/url`（`controller/StompController.kt:29-40`），`dhPublicKey` 可空；已读 SEND 必需 `fromUserId/toUserId/url`（`:61-67`）。
  - 入站 `/app/**`：payload 为 `ByteArray` 时按 `userId=fromUserId`、`aad="WS:$url"` 解密 hex 密文并回封明文 `byte[]`（`interceptor/in/InDecryptInterceptor.kt:44-68`）。
  - 出站：目的地 `startsWith("/queue/message")` 且 `payload is ByteArray` 时按 `userId=toUserId`、`aad="WS:$url"` 加密并转 hex 字节（`interceptor/out/OutEncryptInterceptor.kt:38-60`）；`/topic/**` 不加密。
  - 发送响应头来自 `STOMPService.kt:45-52,174-185`；密钥来自 DH 共享密钥 hex 字节（`http/service/DHService.kt:30-33,50`、`crypto/transport/ITransportCipher.kt:6-21`、`TransportKeyManager.kt:18-43`），均为内存态（`TransportKeyManager.kt:14`、`ServerDHSecretManager.ets:5`）。
- **Spring 行为核实**：`SimpMessagingTemplate.processHeadersToSend` 将 headers Map 逐项 `setNativeHeader`（字节码）；`UserDestinationMessageHandler.handleMessage` 以原 headers 重建消息（字节码 `MessageBuilder.createMessage(payload, headers)`）。因此 `fromUserId/toUserId/url/dhPublicKey/N_KEY/PN_KEY` 会作为 MESSAGE 帧原生头透传给客户端；解密/加密目的地前缀匹配 `/queue/message` 同时命中 `/queue/message-user*` 与 `/queue/message/read-user*`。
- **客户端实现**：
  - `ChatSocketMapper.ets:14-23` 私聊头与 `SendDoubleRatchetStepUseCase.ets:103-113` 的 `url=/private` 对齐；`:63-69` 已读头 `url=/private/readStatus` 对齐。
  - AAD 为 `AADs.AAD_PREFIX_WS` + `UrlUtil.stripUrlToPath(url)`（`StompCipherUtil.ets:18-20`、`UrlUtil.ets:3-23`、`AADs.ets:12`），与 `WS:/private`、`WS:/private/readStatus` 一致。
  - 密钥：`ServerDHSecretManager` 存 hex、`StompCipherUtil.ets:37,69` 转字节，与 `DHService.kt:50` 的 `sharedSecret.hexStrToBytes()` 同源同格式。
  - 出站加密后为 hex 字符串（`StompCipherUtil.ets:47`），与 `InDecryptInterceptor.kt:57` 的 `hexStrToBytes` 对齐；入站 `ChatSocketCodec.ets:24-25,39-40` 取 MESSAGE 帧头 `url` 解密，与透传头匹配。
- **结论**：帧头、AAD、密钥格式完全对齐；服务端注意项：
  1. `OutEncryptInterceptor` 仅挂在 clientOutboundChannel（`StompWebsocketConfig.kt:104-106`），brokerChannel 处已注释（`:56-58`），切勿同时开启以免二次加密。
  2. `/topic/**` 出站明文。
  3. 未知 `url` 或分组帧会用 `WS:` 空路径 AAD，无法解密。
- **影响**：当前单聊加解密链路可按设计命中；误开启 brokerChannel 拦截器会导致密文再加密。
- **建议**：在服务端注释处明确“仅 clientOutboundChannel 生效”；后续若加群聊，按不加密/加密统一约定。

### 核对项 8：密钥与 Token 生命周期 / 重连与错误处理

- **服务端行为**：
  - `TransportKeyManager.getTransportKey` 仅查内存，数据库回退被注释（`crypto/transport/TransportKeyManager.kt:23-28`）；密钥仅由 DH 交换写入（`http/service/DHService.kt:50`）；服务端重启后所有传输密钥丢失。
  - `InUserInterceptor` 的 DISCONNECT 删除密钥代码被注释（`interceptor/in/InUserInterceptor.kt:59-68`，`:64-66` 注释），离线用户密钥长期保留。
  - 空密钥时 `TransportCipherAESGCM.encrypt/decrypt` 捕获异常返回空字节（`crypto/transport/impl/TransportCipherAESGCM.kt:55-57,96-98`）。
- **客户端实现**：`TokenManager.ets:5`、`ServerDHSecretManager.ets:5` 均为内存态；登录成功才重建（`LoginViewModelV2.ets:105-135` 先清 token/user/DH 再登录 + DH 交换，`ServerDHExchangeUseCase.ets:92-94`）；发送/接收前 `StompCipherUtil.ets:33-36,65-68` 检查密钥未就绪直接返回空串；已连接收到 ERROR 仅 `notifyError` 不断开（`StompClient.ets:447-457`）。
- **具体失败路径**：
  1. 客户端空密钥：`sendPrivateMessage` 发现 body 为空仅回调 `onError`（`ChatSocketRepository.ets:136-138`），但 ViewModel 已先落库、追加 UI 并正常返回（`ChatEntryViewModel.ets:185-197`），页面清空输入（`ChatEntryPage.ets:72-78`），无重试/失败提示。
  2. 服务端空密钥接收：解密返回空字节，下游参数转换异常被 `AbstractMethodMessageHandler.processHandlerMethodException` 捕获后仅打印 "Unhandled exception from message handler method" 并返回（字节码），不向客户端发 ERROR，且 RECEIPT 已提前发送。
  3. 服务端空密钥加密：`OutEncryptInterceptor` 产出空 payload，客户端 `decodeMessage` 解密失败（`ChatSocketCodec.ets:26-29` → `ChatSocketRepository.ets:171-174`），只报错不回显。
- **结论**：阻塞对齐（密钥仅内存态导致的静默失败链路）；Token 失效重连为功能缺口。
- **影响**：服务端重启后已登录客户端（未重新登录）所有消息收/发静默失败或空体；客户端无任何重登/重建 DH 机制；离线用户密钥内存增长。
- **建议**：服务端 `getTransportKey` 恢复 DB 回退或在下发失败时回执错误；在服务端增加 `StompSubProtocolErrorHandler` 与 `@MessageExceptionHandler` 将业务异常转为 ERROR；客户端 `onError` 升级到 UI 状态并支持重发/失败标记，收到认证类 ERROR 停止重连。

### 核对项 9：载荷 DTO 对齐（显式字段表）

- **服务端行为**：
  - `PrivateMessageDTO` 字段 `msgId/senderId/senderName/receiverId/receiverName/content/msgType/sendTime/isRecalled/dhPublicKey/nKey(@JSONField)/pnKey`，无 `isRead`（`domain/dto/message/PrivateMessageDTO.kt:10-24`）。
  - `toEntity` 用 `TimeUtil.parseStringToDateTime(this.sendTime)`（`:51-69`）；`TimeUtil` 仅支持 `yyyy-MM-dd HH:mm:ss.SSS`、`yyyy-MM-dd'T'HH:mm:ss.SSS`、ISO（`utils/TimeUtil.kt:12-29`），失败回退 `1970-01-01T00:00`（`:49-51`）。
  - `MessageReadStatusDTO` 字段与客户端响应一致，但 `formatDateTimeToString(null)` 回退 1970（`:27,43`；`TimeUtil.kt:31-38`）。
  - `ReceiverMessageReadStatusMarkRequestDTO` 有 `conversationId` 默认 1（`domain/dto/input/ReadStatusRequestDTO.kt:21-22`），STOMP 路径实际仅用 `userId/msgIds/targetName`（`websocket_stomp/service/STOMPService.kt:170-185`）。
- **客户端实现**：
  - `STOMPMessage.ets:41-131` 多出 `isRead`（`:67`）。
  - `ChatSocketMapper.ets:31-45` 构造 `sendTime: Date.now().toString()`（`:41`）、`nKey` / `pnKey`。
  - `MessageReadStatusRequest.ets:15-40` 缺 `conversationId`；重复类 `ReceiverMessageReadStatusMarkRequestDTO.ets:16-43` 默认 `conversationId=0` 且未被 STOMP 映射使用（`ChatSocketMapper.ets:49-60` 用的是 `MessageReadStatusRequest`）。
  - `MessageReadStatusResponse.ets:1-11` 与 `MessageReadStatusDTO.kt:6-16` 字段一一对应。
- **Jackson 实测结论**（`Jackson2ObjectMapperBuilder.json().build()` + 服务端已编译 DTO 类）：
  1. 客户端 JSON 多出 `isRead` 可正常反序列化（`FAIL_ON_UNKNOWN_PROPERTIES` 关闭）。
  2. 服务端→客户端序列化为 `"pnKey":6,"nkey":5`，`@JSONField(name="nKey")` 在 Jackson 下无效，实际键为 `nkey`。
  3. 客户端 JSON 的 `nKey` 可正常反序列化为 `nKey`。
  4. `MessageReadStatusDTO` 序列化保留 `"isRead"` 字段名。
- **结论**：阻塞项：`sendTime` 格式不匹配；`nKey` 出站字段名漂移（当前接收链路用帧头 `N_KEY/PN_KEY` 做棘轮，`MessageKey.fromMap` `ChatEntryViewModel.ets:267-279`，暂未消费 body 的 `nKey`，但属 DTO 对齐缺陷）；`conversationId` / 重复 DTO 为低风险偏差。
- **影响**：服务端 `PrivateMessage` 落库 `sendTime=1970-01-01 00:00:00`，HTTP/离线同步历史时间错误；实时转发保留客户端原始 `sendTime`，接收端本地用 epoch 显示正常（`ChatRepository.ets:137-147`）掩盖了问题；将来若客户端读 `message.nKey` 会取不到值。
- **建议**：统一 `sendTime` 格式（客户端改服务端格式或服务端兼容 epoch 毫秒，推荐服务端兼容 epoch 并回写标准格式）；服务端改用 Jackson 注解或 `@get:JsonProperty("nKey")`；客户端补齐 `conversationId` 并删除重复 DTO。

### 核对项 10：业务语义与 Receipt 对齐

- **服务端行为**：
  - `STOMPService.sendPrivate` 用 `privateMessage.receiverName` 作为 `convertAndSendToUser` 的 user 键（`websocket_stomp/service/STOMPService.kt:43,69-74`），`sendMessageReadStatus` 用 `messageReadStatus.targetName`（`:180-185`）。
  - Spring 用户仓库以 `Principal.getName()` 即 JWT `username` 为键（`UserNamePrincipal.kt:8-11`、`InUserInterceptor.kt:120,156`；`DefaultUserDestinationResolver.getSessionIdsByUser` 按 username 查会话，字节码）。
  - `sendPrivate` 转发的是客户端原始 DTO（`STOMPService.kt:69-74`），`senderName` 保持客户端传来的显示名。
- **客户端实现**：
  - 进入聊天页的 `userName` 为 `nickname || username`（`ConversationListPage.ets:106-112`），`ChatEntryPage.ets:116` 接收，`ChatEntryViewModel.ets:139,164,189` 传 `targetName`，`ChatSocketMapper.createOutgoingMessage` 把它作为 `receiverName`（`:31-45`）。
  - 收到消息后自动已读请求 `targetName = message.senderName`（`:49-60`），而 `message.senderName` 来自发送方客户端传来的显示名（即发送方 `nickname || username`）。
- **Receipt 时序**：
  - 入站通道配置了 `ThreadPoolTaskExecutor(4/4/10000)`（`StompWebsocketConfig.kt:85-89`）；`ExecutorSubscribableChannel.sendInternal` 仅把 `SendTask` 提交线程池即返回 true（字节码），`AbstractMessageChannel.send` 随即触发 `afterSendCompletion(sent=true)`（字节码）。
  - `InReceiptInterceptor.afterSendCompletion` 在该时机直接发 RECEIPT（`interceptor/in/InReceiptInterceptor.kt:74-90,121-156`），早于业务线程里的落库与转发。
  - 业务抛出的 `STOMPException 821-824`（`STOMPService.kt:92,126,156,191`）或 `X3DHException 1006-1010`（`StompController.kt:29-40,61-67`）被 `AbstractMethodMessageHandler.processHandlerMethodException` 记录日志后吞掉（字节码），不会产生 ERROR 帧。
- **客户端**：`sendWithReceipt().then` 收到 RECEIPT 即日志“收到发送确认帧 / 消息已送达服务端”（`ChatSocketRepository.ets:140-145`、`ChatEntryViewModel.ets:230-232`），而消息已在 receipt 前本地落库和展示（`:185-197`）。
- **结论**：阻塞对齐：
  1. 用户键用了 `nickname || username`，与 username 不一致时 `DefaultUserDestinationResolver` 查无会话，推送/已读回执被丢弃（数据库仍写入）。
  2. RECEIPT 为“入站通道已接收”而非“业务已处理”，客户端误判成功。
  3. 服务端业务异常无 ERROR 反馈。
- **影响**：只要任何一方昵称≠用户名：对方在线也收不到实时私聊；已读请求服务端会更新 DB（repository 以 `targetId=receiverId` 更新，`http/repository/MessageReadStatusRepository.kt:19-26`）但发送方收不到已读回执；发送方 UI 显示成功但服务端可能未保存或未转发。
- **建议**：服务端改用 `receiverId` 查表取 username（或客户端 `receiverName/targetName` 改传 username，显示名走 DTO 其他字段）；服务端把业务失败通过 `@MessageExceptionHandler` 转为 ERROR 帧；客户端仅在业务错误/超时/断连时回滚消息状态；RECEIPT 仅作传输层 ACK，不应作为业务成功依据。

### 核对项 11：消息大小与时限对比

- **服务端行为**：
  - `StompWebsocketConfig.kt:116-118` 设 128KB 消息上限、512KB 发送缓冲、10s 发送时限。
  - 字节码核实 `WebMvcStompEndpointRegistry` 将 `sendTimeLimit` / `sendBufferSizeLimit` 设到 `SubProtocolWebSocketHandler`、将 `messageSizeLimit` 设到 `StompSubProtocolHandler`，后者以该值构造 `BufferingStompDecoder`（`StompSubProtocolHandler.afterSessionStarted` 字节码）在解码缓冲超限时抛异常；校验发生在解码阶段。
- **客户端实现**：
  - 无消息长度校验 / `maxLength`（`ChatEntryPage.ets:96-106` TextInput 未设 `maxLength`）。
  - 发送体为 E2E 密文 hex（`MessageContentCipher.ets:19-34`，`/private/{msgId}` AAD），再经传输加密 `[IV(12)+密文+Tag(16)]` 转 hex（`StompCipherUtil.ets:37-47`、`TransportCipherUtil.ets:156-183`），`content-length` 为 hex 串字节数（`StompClient.ets:757-759`）。
  - `receiptTimeout=10s`（`ChatSocketRepository.ets:54`、`StompClient.ets:109`）、`connectTimeout=30s`（`ChatSocketRepository.ets:52`）。
  - 超限时服务端沿 `handleMessageFromClient` 解码异常 → `handleError` → `sendErrorMessage` 发 ERROR 并 `PROTOCOL_ERROR` 关闭（字节码）；客户端 `StompClient.ets:447-457` 连接态仅 `notifyError`，随后 close → `handleDisconnected` 重连（`:681-695`），pending receipt reject（`:775-792`）。
- **结论**：行为偏差 / 功能缺口：客户端未对齐大小上限，超限无用户提示且已发消息不回滚。
- **影响**：单聊明文经两层 hex 膨胀约 4 倍（E2E 密文 hex 约 `2C+` 开销，整体传输 hex ≈ `4C + ~850B`），128KB 上限约对应 32KB UTF-8 明文（中文约 1 万字符）；超限后服务端拒绝并断连，客户端本地已落库/展示的消息成为“假发送成功”，随后自动重连，易被误认为网络抖动；10s 的 `receiptTimeout` 与服务端 10s 发送时限语义不同，慢客户端/积压可能先触发服务端断连。
- **建议**：客户端按保守阈值预校验明文长度并在超限时直接提示；发送失败（receipt 超时/断连/ERROR）标记消息为失败并提供重发；若业务需要更大消息，评估去掉传输层 hex 或提升服务端上限。

---

## 3. 待联调验证项

1. 服务端无心跳配置时客户端实际连接稳定性（NAT/代理空闲断开）——需真机长连观察。
2. `nickname≠username` 场景下 `/user/{nickname}/queue/...` 无会话丢弃的具体日志表现——需服务端日志联调确认。
3. 服务端重启后客户端收发静默失败的实际 UI 表现（空密文/空 payload 路径）——需联调确认。
4. Harmony `webSocket.send(ArrayBuffer)` / 接收 `string` 截断 `\0` 行为在不同设备/系统版本的一致性——已按客户端既有注释适配，仍建议联调确认。

---

## 4. 备注

- 本审查为只读静态审查，未修改客户端与服务端代码，未执行编译/测试。
- 框架行为均已按本地依赖 `spring-messaging-6.2.17.jar` / `spring-websocket-6.2.17.jar` 字节码核实，并标注对应类/方法。
- 若后续进入修复阶段，需另行制定实施计划并按项目约定编写/运行测试。
