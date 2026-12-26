# DarcyIM 服务端实现笔记 编写计划

> **For agentic workers:** REQUIRED SUB-SKILL: 使用 superpowers:executing-plans 按任务逐项执行本计划。步骤使用 `- [x]` 复选框跟踪。

**目标：** 通读服务端项目 `C:\Users\DarcyCH\Documents\Server\DarcyIM-Server`（Spring Boot 3.5.12 + Kotlin 1.9.25，`src/main` 194 个 .kt / 约 8647 行；另有 `src/test` 26 个 .kt），在客户端仓库产出一份中文《DarcyIM 服务端实现笔记》，覆盖架构、认证、加密、REST 接口契约、STOMP 协议、数据表、错误码与 X3DH 流程，供客户端对接与排查时查阅。

**架构：** 文档按「总览 → 分层与请求链 → 安全与加密 → HTTP 接口契约 → STOMP 协议 → 数据模型 → 错误码 → X3DH → 客户端映射 → 已知差异」组织，以源码为唯一事实来源；接口与 DTO 字段逐条与源码核对。

**技术栈（服务端）：** Spring Boot 3.5.12、Kotlin 1.9.25、Java 21、Gradle 8.13、Spring Data JPA + MySQL、Spring Security + JWT (jjwt 0.13.0)、STOMP over WebSocket、AES-256-GCM / ChaCha20 传输加密、X3DH。

**规格：** 无独立 spec（本任务直接以服务端源码为规格来源）。

## 全局约束

- 所有产出文档正文使用中文；文档中引用的类名、路径、字段名、常量值保持源码原样。
- 服务端仓库为只读参考，**不得修改服务端任何文件**，也不得在服务端运行任何 gradle 构建/测试任务。
- 服务端仓库当前已有未提交改动（`AM src/test/kotlin/HexUtilTest.kt`，来源不明）→ 只读校验不得直接以 `git status` 判「无变更」，改为操作前后对比状态基线。
- 客户端仓库只新增笔记文档 + 最小同步 `AGENTS.md`、`CLAUDE.md` 说明。
- 不臆测：源码中已废弃（`websocket/` 包 8 个文件中 6 个整文件注释、2 个数据类未引用）或未启用的能力（Flyway、brokerChannel 上的 `outEncryptInterceptor` 被注释）必须标注「已废弃/未启用」。
- 计数口径固定并写明出处：`src/main` 194 个 .kt / 8647 行；`api/` 下 13 个接口文件（含 `api/x3dh/IX3DHApi.kt`）+ 根包 `IGroupMessageApi.kt` = **14 个接口**；方法级 `@PostMapping/@GetMapping` 等共 **44 个端点**（类级 `@RequestMapping` 14 个，若一并计入得 58 个，仅作说明不混用）。

## 文件结构

| 文件 | 职责 |
|---|---|
| `HarmonyNext/DarcyIM服务端实现笔记.md` | 交付主文档（位置已确认） |
| `AGENTS.md` | §7.6 学习笔记索引追加一行（篇数 16 → 17，标题在第 586 行）；§2 第 34 行学习笔记目录说明篇数同步；§6 第 193 行按需同步 |
| `CLAUDE.md` | 追加服务端仓库位置与《DarcyIM 服务端实现笔记》入口说明（与 AGENTS.md 同步，第 29 行 HarmonyNext 说明附近） |
| `docs/superpowers/plans/2026-12-22-darcyim-server-implementation-notes.md` | 本计划 |

## 任务分解

### Task 1：文档骨架与总览章节

**文件：** 创建 `HarmonyNext/DarcyIM服务端实现笔记.md`

- [x] 写入文档头（用途、源码版本、阅读方式）、目录
- [x] 读取并记录：`build.gradle.kts`、`settings.gradle.kts`、`application.yaml`、`application-dev.yaml`、`application-server.yaml`、`application.properties`、`logback-spring.xml`、`db/db_init.sql`（全注释）、`db/migration/V1.0.001` / `V1.0.002`、`DemoWebsocketApplication.kt`
- [x] 记录技术栈与版本、三个 profile 实际差异（三个端口均 7443；SSL：main 配 keystore / dev、server `enabled: false`；DB：main、dev `localhost root/123456@123`，server `mysql root/root`；multipart：10MB vs 10240MB；`sql.init` 仅 dev/server；`spring.profiles.active: dev`；`upload.path.image` 三处均为 `D:/uploads/image`）、启动命令（`gradlew.bat bootRun --args='--spring.profiles.active=dev'`，需本地 MySQL）、包结构总览
- [x] 验证：profile 表格与 `application*.yaml/.properties` 逐项对照

### Task 2：分层架构与请求处理链

**文件：** 同上（追加章节）

- [x] 读取：`api/` 全部接口文件、`http/controller/` 全部控制器、`http/service/`、`http/repository/`（抽样确认职责）、`config/advice/*`、`config/aop/*`、`config/filter/*`、`config/jwt/*`、`config/WebMvcConfig.kt`、`config/secure/SecurityConfig.kt`、`ResultEntity.kt`、`domain/error/ErrorEntity.kt`
- [x] 记录：`api → controller → service → repository → table` 分层与 `ResultEntity` 统一包装（含语义：出错时 `resultcode` 仍 200、`error_code=status`、`result=ErrorEntity`；成功时 `error_code=0`）
- [x] 记录响应/异常链优先级：`UnifiedResponseAdvice(1) → GlobalExceptionAdvice(2) → EncryptResponseBodyAdvice(3)`；`DecryptRequestBodyAdvice` 为 RequestBodyAdvice 无 `@Priority`；`RequestBodyCachingFilter @Order(1)` 的作用与实际过滤器顺序
- [x] 记录 JWT 流程：登录签发、`JwtAuthenticationFilter` 解析、`Authorization: Bearer`、`SecurityConfig` 放行清单（注明 `/api/**` 全放行、HTTP `/user/**` 放行与 STOMP `/user` 前缀是两回事）、CORS `allowedOriginPatterns=["*","null"]`、无状态 Session、CSRF 关闭
- [x] 验证：Advice 的 `@Priority` 与 Security 放行路径与源码一致

### Task 3：传输加密与 DH 密钥协商

- [x] 读取：`crypto/annotation/Encrypted.kt`、`config/advice/DecryptRequestBodyAdvice.kt`、`EncryptResponseBodyAdvice.kt`、`crypto/transport/*`（含 `impl/TransportCipherAESGCM.kt`、`TransportCipherChaCha20.kt`、`websocket/WebsocketCrypto.kt`、`TransportKeyManager.kt`）、`utils/{EncryptUtil,KeyUtil,HashUtil,HexUtil}.kt`、`api/IDHApi.kt`、`http/controller/DHController.kt`、`http/service/DHService.kt`、`domain/dto/DHKeyExchangeDTO.kt`、`domain/dto/input/DHExchangeRequestDTO.kt`、`domain/table/dh/DHKeyExchange.kt`
- [x] 记录：HTTP 加解密协议（密文格式 `[IV12+密文+Tag16]`；AAD 实际规则：解密 `${METHOD}:${requestURI}`（`DecryptRequestBodyAdvice.kt:79`）、响应加密 `${METHOD}:${uri.path}`（`EncryptResponseBodyAdvice.kt:96`），**无 `HTTP:` 前缀**；与客户端 `AADs.ets` 对照）、DH 交换请求/响应字段（与客户端 `ServerDHExchangeUseCase` 对照）、共享密钥派生方式、`TransportKeyManager` 仅内存缓存（DB 回查被注释）且重启丢失、`InUserInterceptor` 中 `removeTransportKey` 被注释
- [x] 记录：`@Encrypted` 清单（11 个 Controller 带 `@Encrypted`；Login/Register/DH 未标）、`noNeedEncryptList` 白名单；STOMP 传输加密链路（`InDecryptInterceptor` / `OutEncryptInterceptor` / 客户端 `StompCipherUtil`），AAD 为 `WS:{url}`，并标注 brokerChannel 上 `outEncryptInterceptor` 被注释、clientOutbound 仍启用
- [x] 验证：AAD 拼接规则、密钥长度、IV/Tag 布局与源码逐字一致

### Task 4：REST 接口契约清单

- [x] 读取 `api/` 全部 13 个接口文件（含 `api/x3dh/IX3DHApi.kt`）+ 根包 `IGroupMessageApi.kt`（共 14 个接口）及全部 `domain/dto/input/*`、`domain/dto/**` 响应 DTO
- [x] 按模块输出接口表：路径、方法、请求 DTO（字段名 + 类型 + 校验注解）、响应类型、鉴权要求、是否 `@Encrypted`
- [x] 覆盖模块：登录/注册/用户/好友请求/好友关系/会话/私聊消息/消息已读/群组/群邀请/群消息/文件上传/DH/X3DH（4 端点，时序详 Task 6；无 health/actuator 端点）
- [x] 单独标注异常项：`GroupMessage` 使用 `@RequestParam`（非 JSON Body）、上传接口 multipart、下载接口 `GET`
- [x] 验证：计数与源码一致 —— 方法级 `@PostMapping/@GetMapping` 共 44 个端点（`Get-ChildItem -Path src\main -Recurse -Filter *.kt | Select-String -Pattern '@(Post|Get|Put|Delete|Patch)Mapping'` 期望 44 行匹配），类级 `@RequestMapping` 14 个；44 = 各模块之和，逐个回读

### Task 5：STOMP 协议章节

- [x] 读取：`websocket_stomp/api/IStomp.kt`、`controller/StompController.kt`、`config/StompWebsocketConfig.kt`、`service/STOMPService.kt`、`interceptor/**`（handshake/in/out）、`exception/*`
- [x] 记录：端点 `/stomp-ws`、`/stomp-sockjs`（SockJS），前缀 `/app`、`/user`、`/topic`、`/queue`，broker 目的地 `/topic`、`/queue`，`IStomp.kt` 4 个 `@MessageMapping` 的目的地与消息体
- [x] 记录：订阅地址常量（`/queue/message`、`/queue/message/read`、`/topic/message`、`/topic/group/message/{id}`）、receipt 机制、心跳 10000/10000ms、大小/时限限制（128KB/512KB/10s）、异常装饰器
- [x] 记录：`InUserInterceptor` 用户名 Principal 注入与握手拦截器取 JWT 的逻辑
- [x] 验证：目的地字符串与常量、客户端 `StompDestinations.ets`（5 个常量，无群发目的地）对照一致

### Task 6：数据模型、错误码与 X3DH

- [x] 读取 `domain/table/**` 全部实体（18 个 `@Entity`：17 个 `@Table` + `UploadFile` 用 `@Entity(name="UploadFile")`，`BaseEntity` 为 `@MappedSuperclass` 含 id/created_at/updated_at）与 `domain/error/ErrorEntity.kt`、`ResultEntity.kt`、`exception/**`
- [x] 输出表清单：表名、关键字段、唯一约束、关系（含审计字段；注明 `UploadFile` 无 `@Table`、`Session` 表的 ratchet 字段）
- [x] 输出错误码表：9 个分包（code100/200/300/600/700/800/900/1000/1100，分别 用户/文件/DB/参数/会话/STOMP/群组/X3DH/已读状态）+ `BaseException` 的 101/102/104 + 成功 `error_code=0`（不单列「0 段」）与典型异常消息
- [x] 读取 `http/x3dh/**`（`chain/HKDF.kt`、`ChainKey.kt`、`exchange/ECCExchangeHelper.kt`、`EdDSASignHelper.kt`、`sign/ECDSASignHelper.kt`、`user/BaseUser.kt`、`IUser.kt`、`Alice.kt`、`Bob.kt`）与 `http/service/X3DHService.kt`、`http/controller/X3DHApiController.kt`、X3DH DTO
- [x] 记录：X3DH 四接口的时序（push keys → pull keys → push hello → pull hello）、HKDF 参数、链密钥推进、签名算法；注明服务端**无 Double Ratchet 算法与消息内容 E2E**（仅 `Session` 表存 ratchet 字段，STOMP 透传 `dhPublicKey/N_KEY/PN_KEY/url` 帧头）；与客户端 `entry/x3dh`、`library_crypto` 对照
- [x] 验证：错误码范围与 `exception/codeXXX/` 分包一致；X3DH 流程与客户端 `library_crypto`/`entry/x3dh` 对照

### Task 7：客户端映射、已知差异与文档收尾

- [x] 增加「客户端 ↔ 服务端对应关系」表：`library_network`（Urls/DTO/StompClient/StompDestinations）、`library_crypto`（TransportCipherUtil/MessageCipher/ECCExchangeUtil/HKDF1）、`library_login`、`entry/x3dh`、`entry/pages/main/chat`
- [x] 增加「已知差异与注意事项」：`websocket/` 废弃（8 文件中 6 个整文件注释、2 个数据类未引用）；Flyway 仅 dev/server 显式关闭、main 未配置（靠 `spring.profiles.active: dev`）；`TransportKeyManager` 内存态；`/api/**` 全放行；`GroupMessage` 参数形式；`upload.path` 为 Windows 绝对路径；加密开关；`Urls.ets` 有 `/api/logout` 但服务端无 logout 端点；客户端 22 个 URL vs 服务端 44 个端点；客户端 `StompDestinations` 无群发目的地；服务端无 Double Ratchet/消息内容 E2E；`UploadFile` 无 `@Table`；`db_init.sql` 全注释、建表依赖 `ddl-auto: update`
- [x] 全文回读：目录锚点完整、无 TODO 占位、无未核实断言
- [x] 更新 `AGENTS.md`：§7.6 表尾追加一行（篇数 16 → 17，标题在第 586 行；§2 第 34 行「16 篇」同步，§6 第 193 行按需同步）；同步在 `CLAUDE.md` 第 29 行附近追加服务端仓库位置与《DarcyIM 服务端实现笔记》入口；改动后回读确认两文件一致
- [x] 汇报：文档路径、章节数、接口数、表数、错误码段数、未决问题清单

## 验证方式

1. 接口/字段核对：用 `Select-String` 抽取服务端 `@*Mapping`（方法级 44、类级 14）与 DTO 属性，与笔记逐条比对。
2. 常量核对：STOMP 目的地、AAD、错误码与源码常量字符串全等。
3. 文档回读：按目录逐节确认无空章、无占位。
4. 不改动服务端仓库：操作前记录 `git status --porcelain` 基线（当前含 `AM src/test/kotlin/HexUtilTest.kt`），操作后对比是否新增变更；不运行任何服务端 gradle 任务。

## 主要风险

- 服务端 `src/main` 194 文件 / 8647 行（另 `src/test` 26 个 .kt），全量精读成本高 → 以契约（接口/DTO/常量/表/异常）为主，Service 内部算法只记录与客户端相关的关键规则。
- 服务端与客户端存在实现偏差 → 笔记中单列「已知差异」，不做单方面「以谁为准」的判断。
- 文档过长影响可读性 → 以表格为主、代码片段只保留协议关键格式。

## 已确认决策（2026-12-26 用户确认）

1. 文档落位：新建 `HarmonyNext/DarcyIM服务端实现笔记.md`，并同步更新 `AGENTS.md`（§7.6 笔记索引 + §2 目录说明）与 `CLAUDE.md`（服务端仓库位置与笔记入口）。
2. 粒度：客户端对接导向 + 必要架构（Service 内部算法只记录与客户端相关的关键规则）。
3. 同步更新 `AGENTS.md` §7.6 笔记索引（篇数 16 → 17）。

## 计划修订记录

- 2026-12-26：按子 agent 评估结果修订 —— 修正接口/端点计数口径（14 接口、44 方法级端点）、AAD 规则（无 `HTTP:` 前缀）、`websocket/` 注释范围、profile 差异、错误码「0 段」表述、Flyway 表述；补 X3DH 并入接口表、`ResultEntity` 语义、`@Encrypted` 清单、已知差异若干、AGENTS.md/CLAUDE.md 行级锚点、服务端只读验证基线方式。
