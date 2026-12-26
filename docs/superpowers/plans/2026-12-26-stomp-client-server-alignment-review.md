# 客户端 STOMP 与服务端对齐审查计划（修订版）

**目标：** 依据 `DarcyIM-Server` 的 STOMP 配置与实现，逐项核对 `DarcyHarmonyNext` 客户端 WebSocket STOMP 实现是否与服务端对齐，并输出可追溯的问题清单（只读审查，不修改代码）。

**范围：** 客户端 `library_network` / `entry`（chat 链路）/ `library_crypto` / `library_login`（DH 与 Token）；服务端 `websocket_stomp/**` 及关联加密、DTO、鉴权、异常处理与配置文件（只读参考）。

**技术栈：** ArkTS（HarmonyOS NEXT）、Spring WebSocket STOMP 6.2.17（SimpleBroker）、AES-256-GCM 传输加密。

---

## 一、涉及文件与模块

> 路径基准：客户端相对 `DarcyHarmonyNext/`，服务端相对 `DarcyIM-Server/`。

### 服务端（只读参考）

- `src/main/kotlin/com/darcy/kotlin/server/demowebsocket/websocket_stomp/config/StompWebsocketConfig.kt`：端点、前缀、拦截器、消息大小/时限
- `websocket_stomp/api/IStomp.kt`、`controller/StompController.kt`、`service/STOMPService.kt`：`@MessageMapping`、帧头要求、转发与 Receipt 时序
- `websocket_stomp/interceptor/in/{InUserInterceptor,InReceiptInterceptor,InDecryptInterceptor}.kt`
- `websocket_stomp/interceptor/out/OutEncryptInterceptor.kt`
- `websocket_stomp/interceptor/handshake/StompHandshakeInterceptor.kt`
- `websocket_stomp/exception/{WebSocketExceptionDecorator,ExceptionChecker}.kt`、`exception/code800/STOMPException.kt`
- `crypto/transport/{TransportKeyManager.kt,impl/TransportCipherAESGCM.kt}`、`http/service/DHService.kt`
- `config/jwt/JwtTokenProvider.kt`、`config/secure/SecurityConfig.kt`
- `http/service/{PrivateMessageService,MessageReadStatusService}.kt`
- `domain/dto/message/{PrivateMessageDTO,MessageReadStatusDTO,GroupMessageDTO}.kt`、`domain/dto/input/ReadStatusRequestDTO.kt`
- `utils/{TokenUtil,TimeUtil}.kt`
- `src/main/resources/application.yaml`、`application-dev.yaml`、`application-server.yaml`

### 客户端

- `library_network/src/main/ets/network/websocket/stomp/{StompClient,StompFrame,StompDestinations,StompCipherUtil}.ets`
- `library_network/src/main/ets/network/websocket/server/Websockets.ets`
- `library_network/src/main/ets/network/http/{HttpHelper,ssl/HttpCertHelper}.ets`
- `library_network/src/main/ets/utils/UrlUtil.ets`、`storage/memory/TokenManager.ets`
- `library_network/src/main/ets/network/models/request/{STOMPMessage,MessageReadStatusRequest,ReceiverMessageReadStatusMarkRequestDTO}.ets`
- `library_network/src/main/ets/network/models/response/MessageReadStatusResponse.ets`
- `library_crypto/src/main/ets/x3dh/model/MessageKey.ets`、`storage/memory/ServerDHSecretManager.ets`、`utils/TransportCipherUtil.ets`、`aead/AADs.ets`
- `library_login/src/main/ets/dh/usecase/ServerDHExchangeUseCase.ets`、`storage/memory/UserManager.ets`
- `entry/src/main/ets/pages/main/chat/repository/{ChatSocketRepository,ChatSocketCodec,ChatSocketMapper}.ets`
- `entry/src/main/ets/pages/main/chat/{ChatEntryPage}.ets`、`intent/ChatIntent.ets`、`state/ChatState.ets`、`viewmodel/ChatEntryViewModel.ets`
- `entry/src/main/ets/pages/main/conversation/ConversationListPage.ets`（仅用于核对进入聊天页时 `userName = nickname || username` 的传参来源，本身无 STOMP 实现）

### 背景线索

- `HarmonyNext/DarcyIM服务端实现笔记.md` §5/§10：仅作审查线索，所有结论须回到服务端当前源码复核。

---

## 二、核对步骤（按顺序执行）

1. **服务端配置基线**：端点 `/stomp-ws` 与 `/stomp-sockjs`、Broker 前缀 `/topic`、`/queue`、应用前缀 `/app`、用户前缀 `/user`、消息大小/时限（128KB/512KB/10s）、拦截器链、Broker 心跳默认行为、active profile 与 SSL 配置。
2. **客户端连接基线**：`Websockets.ets` 的 URL 选择（`WEBSOCKET_URL_WS_LOCAL` 固定 vs `WEBSOCKET_URL_WSS_SERVER` 未使用）、`ChatSocketRepository` 的 `connectHeaders`/`handshakeHeaders`/`caPath`、CONNECT 帧头（`accept-version`、`host`、`heart-beat`、`Authorization`）、超时/Receipt/重连参数。
3. **端点与 TLS 对齐**：服务端各 profile 的 `ssl.enabled` 与端口，对比客户端当前构建模式使用 `ws://` 还是 `wss://`、是否需要 `caPath`；明确 `/stomp-sockjs` 客户端未使用。
4. **帧层与消息类型对齐**：STOMP 1.2 帧头转义、UTF-8 `content-length`、`CONNECT` 命令与 `accept-version`、SUBSCRIBE 的 `id`/`ack`、心跳空白帧；客户端 ArrayBuffer 发送与 `\0` 截断补回；球端 `StompDecoder` 恒为 `byte[]`、`StompSubProtocolHandler` 的出站 Text/Binary 判定；`InDecryptInterceptor` 的 `payload is ByteArray` 分支与 `OutEncryptInterceptor` 的 `/queue/message*` + ByteArray 分支是否命中。
5. **目的地对齐**：SEND 目的地（`/app/sendPrivateMessage`、`/app/markMessageRead`）与 SUBSCRIBE 目的地（`/user/queue/message`、`/user/queue/message/read`、`/topic/message`）逐项比对；单独核对群消息目的地（`/app/sendAllGroupMessage`、`/app/sendTargetGroupMessage`、`/topic/group/message/{groupId}`）及 `GroupMessageDTO`。
6. **鉴权对齐**：握手拦截器（无 Authorization 时占位）、CONNECT 原生头 Authorization、`TokenUtil.cutOnlyToken` 与 Bearer 前缀、JWT subject 为 username、SecurityConfig 对 `/stomp-ws/**` 放行、`WebSocketExceptionDecorator` 拒绝行为。
7. **帧头与加密对齐**：私聊/已读帧头（`fromUserId`、`toUserId`、`dhPublicKey`、`N_KEY`、`PN_KEY`、`url`）、AAD 规则（`WS:${url}`）、密钥来源与格式（DH 共享密钥 hex）、`ServerDHSecretManager` 与 `TransportKeyManager` 均为内存态；入站 `/app/**` 加密、出站 `/queue/message*` 加密（含 `/queue/message/read` 前缀命中）、`/topic/**` 不加密；`convertAndSendToUser` 自定义 headers 是否透传为 MESSAGE 原生帧头（供客户端取 `url` 解密）。
8. **密钥与 Token 生命周期 / 重连与错误处理**：服务端重启或 App 重启后 DH 密钥丢失、`InUserInterceptor` 中 DISCONNECT 删密钥代码被注释的影响；密钥未就绪时 `StompCipherUtil` 返回空串的失败路径；无效/过期 Token（`tokenVersion` 变更）触发 `MessagingException`，客户端 `StompClient` 是否无限指数退避重连；已连接收到 ERROR 帧仅 `notifyError` 不断开的行为。
9. **载荷 DTO 对齐（显式字段表）**：`STOMPMessage` ↔ `PrivateMessageDTO`（重点：客户端多出 `isRead`、服务端 fastjson2 `@JSONField(name="nKey")` 在 Spring Jackson 转换器下的实际字段名）；`MessageReadStatusRequest` ↔ `ReceiverMessageReadStatusMarkRequestDTO`（客户端缺 `conversationId`、服务端默认 1、客户端重复 DTO `ReceiverMessageReadStatusMarkRequestDTO.ets` 默认值漂移）；`MessageReadStatusResponse` ↔ `MessageReadStatusDTO`；`sendTime` 双向格式（客户端 epoch 毫秒字符串 vs 服务端 `TimeUtil` 仅支持格式化字符串、失败回退 1970）及 `readTime` 空值会被格式化为 1970。
10. **业务语义与 Receipt 对齐**：`convertAndSendToUser` 路由键必须为 JWT username，核对客户端 `receiverName`/`targetName` 传 `nickname || username` 的路径；`STOMPService.sendPrivate` 回传原 DTO（`senderName` 保持客户端传入值）对已读回送的影响；`InReceiptInterceptor` 在 `afterSendCompletion(sent=true)` 发 RECEIPT 与业务落库/转发的时序，客户端将 RECEIPT 直接作为发送成功回调的风险；`STOMPException` 821-824 与 ERROR 帧处理。
11. **消息大小与时限对比**：服务端 128KB 消息上限/512KB 发送缓冲/10s 发送时限 vs 客户端加密 hex 密文体积（约明文 2 倍 + IV/Tag）、`content-length`、Receipt 超时 10s、连接超时 30s；超限后的 ERROR/断连/无 Receipt 表现。
12. **输出结论**：按固定模板输出，每条包含：核对项、服务端行为（`file:line`）、客户端实现（`file:line`）、结论（阻塞对齐 / 行为偏差 / 功能缺口 / 服务端侧注意项）、影响、建议。写入最终答复（不落额外文档，除非用户要求）。

---

## 三、验证方式

- 每条结论引用客户端与服务端源码 `file:line`；框架行为引用本地依赖 jar 的类/方法（`javap -c -p`）作为证据。
- 对 Spring 默认行为（Jackson 转换器 Feature/Kotlin 模块、Broker 默认心跳、`convertAndSendToUser` native header 透传、出站 Text/Binary 判定、`StompDecoder` byte[]）以本地 `spring-messaging-6.2.17.jar`/`spring-websocket-6.2.17.jar` 字节码核实。
- 无法静态确认的运行时行为统一标注“待联调验证”。
- 本任务为只读审查，不涉及编译/测试；不运行 `devecocli build`。

---

## 四、主要风险与约束

- 服务端仓库为只读参考，任何情况下不修改服务端代码；客户端本次也不改代码。
- 仅静态核对，不做真机/模拟器联调；运行时结论注明前提（如服务端未配置心跳 → 协商 0,0）。
- 背景笔记可能过期，不作为结论依据，须回源码复核。
- 若用户后续要求修复问题，需另行制定实施计划并按项目约定编写/运行测试，不在本计划内执行。
