# STOMP 客户端对齐服务端设计（2026-12-27）

## 背景

2026-12-27 的只读审查（`docs/superpowers/reviews/2026-12-27-stomp-client-server-alignment-review-审查发现.md`）对照服务端 `DarcyIM-Server` 的 Spring STOMP 实现，发现当前鸿蒙客户端私聊/已读链路存在阻塞项、行为偏差、功能缺口与服务端侧注意项。本次任务只修改鸿蒙客户端（`DarcyHarmonyNext`）的 STOMP 实现，使其与服务端当前实现对齐；服务端仓库只读，不修改。

## 目标

修正当前客户端 **私聊消息与已读状态** STOMP 链路中与服务端不一致的协议、字段、路由键、时间格式、错误处理、连接配置与消息大小校验行为，并补充对应测试与实施记录。

## 范围

- 包含：客户端 `library_network` 协议层（`StompFrame`、`StompClient`、`STOMPMessage`、`MessageReadStatusRequest`、`Websockets`、新增 `StompTimeUtil`）；`entry` 聊天链路（`ChatSocketMapper`、`ChatSocketCodec`、`ChatSocketRepository`、`ChatRepository`、`ChatEntryViewModel`、`ChatIntent`、`ChatEntryPage`、`ConversationListPage`、`ContactPage`）；相关本地单测与仪器化测试。
- 不包含：群聊协议与业务（`/app/sendAllGroupMessage`、`/app/sendTargetGroupMessage`、`/topic/group/message/{groupId}`、`GroupMessageDTO`）；发送失败消息状态与重发；WebSocket 心跳配置改动；`/stomp-sockjs` 接入；服务端仓库任何修改。

## 用户确认的决策（2026-12-27）

1. **修改范围**：仅私聊/已读链路对齐，不新增群聊功能。
2. **用户路由键**：客户端统一改用 JWT `username`（当前用户 `UserResponse.username`、对方路由参数 `targetUsername`）作为 STOMP 的 `senderName`、`receiverName`、已读请求的 `targetName` / `fromUserName`；UI 展示名继续使用 `nickname || username`，展示名与协议用户名通过路由参数分离传递（路由参数 `userName` 继续传展示名，新增 `targetUsername`）。`ContactPage.getFriendName` 目前为 `username || nickname` 优先，与代码注释及本决策不一致，本次统一改为 `nickname || username` 优先；旧路由缺少 `targetUsername` 时回退到 `targetName`。
3. **sendTime 格式**：客户端发送时生成服务端 `TimeUtil` 可解析的 `yyyy-MM-dd HH:mm:ss.SSS`（本地时间），由新增 `StompTimeUtil` 统一提供格式化/解析/归一化；接收与本地存储兼容该格式及历史 epoch 毫秒字符串，入库前归一化为 epoch 毫秒字符串（`ChatRepository.saveReceivedMessage`）。
4. **ERROR 与重连**：未收到 `CONNECTED` 阶段收到 `ERROR`（如鉴权失败）时，先清理状态/定时器/心跳与当前 socket、reject 挂起 RECEIPT 与 `connect()` Promise、触发 `onError`，并停止自动重连（`active=false`，后续不再 `scheduleReconnect`；清理重连/连接定时器）；已连接状态收到 `ERROR` 时触发 `onError` 后关闭当前连接，再由 `handleDisconnected` 通知断开并按既有指数退避自动重连逻辑处理。
5. **128KB 大小校验**：发送私聊前按服务端 128KB 消息上限，对最终 SEND 帧（含帧头、`content-length`、帧体）UTF-8 字节长度做精确校验。为避免 `sendWithReceipt` 自动生成 `receipt` 头造成漏算，`ChatSocketRepository` 统一为私聊 SEND 帧头预置 `receipt: receipt-<msgId>`，校验与发送使用同一帧头，使 `StompClient.estimateSendFrameByteLength` 计算的字节数与实际发送帧一致。超限、未连接或帧体加密失败时向 UI 报错并阻止发送，不落库、不展示、不发送；发送前先做连接预检，避免未连接时白跑 Double Ratchet 步进。超限/帧体加密失败发生在 Double Ratchet 步进之后，发送链已步进不回滚（已知副作用，后续消息可继续按新链索引发送）。
6. **WSS 与握手头**：WebSocket URL 跟随 `HttpHelper.BASE_HTTP_URL` 的 http/https 协议（当前 `Websockets.WEBSOCKET_URL` 已由 `WEBSOCKET_URL_WS_LOCAL` 通过 `toWebSocketUrl(HttpHelper.BASE_HTTP_URL)` 派生，保持该派生关系并新增 `Websockets.isSecure()` 判定）；`wss://` 时从 `HttpCertHelper.getCertPath()` 取 `caPath`（未初始化时记录警告且不阻断）；WebSocket HTTP 握手头携带 `Authorization`（服务端签发的原样 token，含 `Bearer ` 前缀），CONNECT 帧的 `Authorization` 继续保留。
7. **nKey 与 DTO 清理**：服务端出站 JSON 的 `PrivateMessageDTO.nKey` 实际字段名为 `nkey`（Jackson 不识别 fastjson2 `@JSONField`）；客户端解析同时兼容 `nkey` 与 `nKey`，规范字段仍为 `nKey`。`MessageReadStatusRequest` 补充 `conversationId`（默认 1，对齐服务端 `ReceiverMessageReadStatusMarkRequestDTO`，选项接口新增可选 `conversationId?: number`）；删除客户端未使用的重复 DTO `ReceiverMessageReadStatusMarkRequestDTO`（含 barrel 导出）；仅移除 `STOMPMessage.isRead`（服务端 DTO 无此字段，已核实客户端仅测试引用，无业务依赖；`MessageReadStatusResponse`、`PrivateMessageResponse`、`MessageReadStatusEntity` 中的 `isRead` 保留）。
8. **RECEIPT 语义与失败提示**：服务端 RECEIPT 在业务处理前发出，仅视为传输层已接收；修正客户端日志文案（私聊发送、已读发送与 `ChatEntryViewModel.onSendReceipt` 均不再宣称"已送达/发送成功"）。发送前失败（未连接、用户名为空、密钥未就绪/加密结果为空、超限）通过 `ChatEntryViewModel` 抛出错误进入 `ScreenState` 错误态并触发页面 Toast；不实现失败消息状态、数据库标记和重发。`CreateMessageReadStatusUseCase` 仅读取 `msgId/senderId/receiverId`，不依赖 `STOMPMessage.isRead` 与 `sendTime`，无需修改。

## 服务端侧注意项（不在本次修改范围）

- 服务端 RECEIPT 时序（`InReceiptInterceptor.afterSendCompletion` 早于业务线程处理）与业务异常无 ERROR 帧；
- STOMP 未校验 JWT `tokenVersion`；
- 服务端 `TransportKeyManager` 仅内存态、DISCONNECT 删除密钥代码被注释；
- 群聊入站强制解密、出站 `/topic/**` 不加密；
- Broker 未启用心跳（CONNECTED `heart-beat:0,0`）。客户端保留现有心跳 10s/10s 配置与按协商结果计算逻辑（协商为 0 时自动关闭，不修改）。

## 已知副作用与实现约束

- 发送前校验在 Double Ratchet 发送链步进与 E2E 内容加密之后执行；未连接通过步进前预检拦截，超限/帧体加密失败时发送链已步进但不回滚，消息不落库/不展示/不发送。测试与文档需明确该副作用，本期不实现链状态回滚。
- `StompClient.handleErrorFrame` 在未连接阶段走致命失败路径时，先完成状态清理与 `rejectConnect`，再触发 `onError`，避免回调重入导致误清理/误拒绝新的连接；已连接阶段由 `closeClient` 解绑 socket 事件后调用 `handleDisconnected`，防止 close 回调重复触发断开与重连。
- WSS `caPath` 分支与无效 token 的 ERROR 仪器化用例依赖真实服务端/证书环境；本地单测在 `http://` 配置下只断言 `caPath` 未设置与 `handshakeHeaders` 存在。联调时切换 `HttpHelper.BASE_HTTP_URL` 为 https 后验证 `isSecure()` 与 `caPath` 透传。
- 无效 token 场景由服务端先发 ERROR 帧再关闭会话；WebSocket 消息顺序保证通常先收到 ERROR 再 close。仪器化测试需在 `finally` 中断开清理客户端/定时器，并断言错误计数在一段时间后不再增长；若联调出现 close 先于 ERROR 的极端竞态，记录为待联调问题而非修改协议决策。

## 验收标准

1. 私聊发送与已读请求的 `senderName`、`receiverName`、`targetName`、`fromUserName` 使用 username；昵称≠用户名的账号可正确路由；`ConversationListPage`/`ContactPage` 跳转聊天页均携带 `targetUsername`，展示名统一为 `nickname || username`（`ContactPage` 修正为 nickname 优先）；旧路由缺失 `targetUsername` 时回退到 `targetName`（静态检查 + 构建验证）。
2. `StompFrameCodec.encode` 对 `CONNECT` / `CONNECTED` / `STOMP` 命令不转义帧头，`StompFrameParser` 解析这三个命令不反转义；`SEND`/`SUBSCRIBE` 等仍按 STOMP 1.2 转义/反转义。
3. `STOMPMessage` 发送的 `sendTime` 为 `yyyy-MM-dd HH:mm:ss.SSS`；解析 JSON 同时兼容 `nkey`/`nKey` 且对缺失字段不覆盖默认值；`STOMPMessage.isRead` 移除；`MessageReadStatusRequest.conversationId` 默认 1（选项接口 `conversationId?: number`）；重复 DTO 与 barrel 导出一并删除；其余响应/数据库实体的 `isRead` 不受影响。
4. `StompClient` 在未连接阶段收到 `ERROR` 时 `connect()` reject、清理定时器且不再自动重连；已连接收到 `ERROR` 时断开并继续按退避重连；`StompClient.estimateSendFrameByteLength` 可计算最终 SEND 帧字节数（含 destination、默认 content-type、content-length、帧体及调用方传入的 receipt 头）。
5. `ChatSocketRepository.connect` 配置 `handshakeHeaders.Authorization` 并保留 `connectHeaders.Authorization`，wss 时配置 `caPath`（未初始化仅警告）；私聊帧头统一含 `receipt: receipt-<msgId>`，`validatePrivateMessage` 校验未连接/加密失败/超过 128KB 并返回明确错误信息，校验估算长度与 `sendWithReceipt` 实际发送帧长度一致。
6. `ChatEntryViewModel.sendMessage` 先检查用户名与连接、在落库前完成发送校验，失败时进入错误状态并阻止落库/UI 追加；成功路径使用 username 路由、服务端格式 `sendTime`，RECEIPT 日志改为传输层语义；已说明 Double Ratchet 步进副作用。
7. 所有新增/修改代码通过 `arkts_check` 与 `devecocli build`；新增纯逻辑测试通过（本地单测）；仪器化测试在设备/服务端在线时通过（否则明确标注待联调，特别是 WSS `caPath` 与无效 token ERROR 用例）。
