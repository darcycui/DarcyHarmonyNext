# DarcyIM 服务端实现笔记

> **用途：** 记录客户端工程（DarcyHarmonyNext，`com.darcy.harmonys`）对应服务端项目 `DarcyIM-Server` 的实现，供客户端对接 HTTP 接口、STOMP 协议、传输加密、X3DH 与排查问题时查阅。
>
> **源码位置：** `C:\Users\DarcyCH\Documents\Server\DarcyIM-Server`（服务端仓库，只读参考；本笔记基于 2026-12-26 的源码状态）。
>
> **统计口径：** `src/main` 下 194 个 `.kt`、合计 9903 行（非空行 8647 行）；另有 `src/test` 26 个 `.kt`。接口文件 14 个（`api/` 下 13 个 + 根包 `IGroupMessageApi.kt`），方法级端点 44 个（42 个 POST + 2 个 GET），类级 `@RequestMapping` 14 个。本笔记所有类名、路径、字段名、常量值均保持源码原样。
>
> **阅读方式：** 先看 §1 总览与 §2 请求处理链；对接接口看 §3（加密）、§4（REST 契约）、§5（STOMP）；排查数据与错误码看 §6、§7；X3DH 看 §8；与服务端对接相关的差异汇总在 §10。

## 目录

- [1. 总览](#1-总览)
- [2. 分层架构与请求处理链](#2-分层架构与请求处理链)
- [3. 传输加密与 DH 密钥协商](#3-传输加密与-dh-密钥协商)
- [4. REST 接口契约清单](#4-rest-接口契约清单)
- [5. STOMP 协议](#5-stomp-协议)
- [6. 数据模型](#6-数据模型)
- [7. 错误码](#7-错误码)
- [8. X3DH](#8-x3dh)
- [9. 客户端 ↔ 服务端对应关系](#9-客户端--服务端对应关系)
- [10. 已知差异与注意事项](#10-已知差异与注意事项)
- [11. 关键源码文件索引](#11-关键源码文件索引)

---

## 1. 总览

### 1.1 技术栈与版本

| 分类 | 组件 / 版本 | 出处 |
|---|---|---|
| 框架 | Spring Boot `3.5.12` | `build.gradle.kts` |
| 语言 / 运行时 | Kotlin `1.9.25`、Kotlin coroutines `1.10.2`、Java 21 toolchain | `build.gradle.kts` |
| 构建 | Gradle 8.13，Maven 仓库阿里云镜像 | `settings.gradle.kts` / `AGENTS.md` |
| Web | `spring-boot-starter-web`、`spring-boot-starter-websocket`、`javax.websocket-api:1.1` | `build.gradle.kts` |
| 持久化 | Spring Data JPA（Hibernate）+ `mysql-connector-j:9.4.0`；JSON 字段用 `@JdbcTypeCode(SqlTypes.JSON)` | `build.gradle.kts` / 实体 |
| JSON | `fastjson2:2.0.61`（`ResultEntity.toJsonString`、`JsonUtil`）+ Jackson（Spring 消息转换、`JwtTokenProvider`） | `build.gradle.kts` |
| 安全 | Spring Security + `jjwt 0.13.0`（HS512）；BCrypt 密码哈希 | `build.gradle.kts` / `JwtTokenProvider` / `PasswordUtil` |
| AOP | `spring-boot-starter-aop`（Controller 日志切面） | `build.gradle.kts` |
| 数据库迁移 | `flyway-core` / `flyway-mysql` `12.0.0`（**已配置但全禁用**，见 §1.3） | `build.gradle.kts` / `application-dev.yaml` |
| 校验 | `spring-boot-starter-validation`（`@Valid` + jakarta validation） | `build.gradle.kts` |
| 测试 | JUnit 5 + Spring Boot Test + Mockito `5.23.0`（Java Agent 注入） | `build.gradle.kts` |

入口类：`DemoWebsocketApplication.kt`（`@SpringBootApplication` + `@EnableScheduling`）。

### 1.2 包结构总览

包根：`com.darcy.kotlin.server.demowebsocket`（源码路径 `src/main/kotlin/com/darcy/kotlin/server/demowebsocket/`）。

```
demowebsocket/
├── DemoWebsocketApplication.kt
├── IGroupMessageApi.kt           # 根包下唯一的接口（群消息，@RequestParam 形式）
├── api/                          # REST 接口定义（13 个文件，含 api/x3dh/IX3DHApi.kt）
├── http/
│   ├── controller/               # REST 控制器实现（14 个）
│   ├── service/                  # 业务逻辑（含 X3DHService、DHService 等）
│   ├── repository/               # Spring Data JPA Repository
│   └── x3dh/                     # X3DH 辅助（chain/、exchange/、sign/、user/）
├── config/
│   ├── WebMvcConfig.kt
│   ├── advice/                   # 统一响应/异常/加解密 Advice
│   ├── aop/ControllerLoggingAspect.kt
│   ├── filter/RequestBodyCachingFilter.kt
│   ├── jwt/                      # JwtTokenProvider、JwtAuthenticationFilter、401/403 处理器
│   └── secure/SecurityConfig.kt
├── crypto/
│   ├── annotation/Encrypted.kt
│   └── transport/                # ITransportCipher、TransportKeyManager、AES-GCM/ChaCha20、WebsocketCrypto
├── domain/
│   ├── ResultEntity.kt
│   ├── error/ErrorEntity.kt
│   ├── dto/                      # 请求 DTO（input/）与响应 DTO
│   └── table/                    # 18 个 @Entity + BaseEntity
├── exception/                    # BaseException + code100/200/300/600/700/800/900/1000/1100
├── websocket/                    # 【已废弃】旧 javax.websocket 实现
├── websocket_stomp/              # 【活跃】STOMP over WebSocket 实现
├── utils/                        # TokenUtil、HexUtil、KeyUtil、PasswordUtil、JsonUtil、TimeUtil 等
└── log/                          # Logger.kt（logD/logI/logW/logE）与彩色输出转换器
```

### 1.3 三个 profile 对比（`src/main/resources/`）

| 配置项 | `application.yaml`（default/main） | `application-dev.yaml`（dev） | `application-server.yaml`（server） |
|---|---|---|---|
| `server.port` | 7443 | 7443 | 7443 |
| `server.ssl` | 启用：`classpath:test2IPSelf241.p12`（PKCS12，TLSv1.2，指定 ciphers） | `enabled: false` | `enabled: false` |
| `spring.datasource.url` | `jdbc:mysql://localhost:3306/mydatabase`（`useSSL=false&serverTimezone=Asia/Shanghai&useLegacyDatetimeCode=false&allowPublicKeyRetrieval=true`） | 同 main | `jdbc:mysql://mysql:3306/mydatabase`（Docker 服务名） |
| DB 账号/密码 | `root` / `123456@123` | 同 main | `root` / `root` |
| `spring.jpa.show-sql` | `true` | `false` | `false` |
| `spring.jpa.hibernate.ddl-auto` | `update` | `update` | `update` |
| `spring.servlet.multipart.max-file-size` / `max-request-size` | `10MB` / `10MB` | `10240MB` / `10240MB` | `10240MB` / `10240MB` |
| `spring.flyway.enabled` | 未配置（实际受 `spring.profiles.active: dev` 影响） | `false`（注释里有 `enabled: true` 备选） | `false` |
| `spring.sql.init.mode` | 未配置 | `always`，`schema-locations: classpath:db/db_init.sql` | 同 dev |
| `spring.profiles.active` | `dev`（注释中另有 `server`） | — | — |
| `logging.level` | root `INFO`，`org.apache.tomcat` DEBUG | root `INFO`，`com.darcy.kotlin.server.demowebsocket` DEBUG、`org.springframework.web/security/web.socket/messaging.simp` DEBUG | 同 dev |
| `upload.path.image` | `D:/uploads/image` | `D:/uploads/image` | `D:/uploads/image` |

- `application.properties` 只有一行注释掉的 `#spring.application.name=demo-websocket`。
- `logback-spring.xml` 通过自定义转换器（`CustomLevelColorConverter`、`ColoredMessageConverter`）把日志输出到 Console（pattern 含 `%customLevelColor`、`%coloredMsg`）。
- `db/db_init.sql` 全部为注释（无种子数据）。
- `db/migration/` 下有 2 个 Flyway 脚本：`V1.0.001__modify_user_username_collation.sql`（`users.username` 改为 `utf8mb4_bin`、重建 `idx_username` 唯一索引）、`V1.0.002__add_jwt_token_version_to_user.sql`（新增 `jwt_token_version` 列，默认 0）；**Flyway 当前未启用**，建表实际依赖 `ddl-auto: update`。
- `src/main/resources/static/` 为旧版 WebSocket/STOMP 演示页（`index.html`、`ui/**`、`user/**` 等），与客户端对接无关。

### 1.4 启动与构建

```bash
# 启动（dev profile，需本地 MySQL）
./gradlew bootRun --args='--spring.profiles.active=dev'
# Windows
gradlew.bat bootRun --args='--spring.profiles.active=dev'

# 运行全部测试
./gradlew test
# 运行单个测试类
./gradlew test --tests "*X3DHTests*"
# 跳过测试构建
./gradlew build -x test
```

JDK 21 必须可用；`dev` 连接 `localhost:3306`，`server` 连接 Docker 服务名 `mysql:3306`。

---

## 2. 分层架构与请求处理链

### 2.1 分层

```
api/（接口定义：@RequestMapping + @PostMapping/@GetMapping + DTO）
   ↓ implements
http/controller/（@RestController，11 个类带 @Encrypted，3 个不带）
   ↓
http/service/（业务逻辑、@Transactional）
   ↓
http/repository/（Spring Data JPA，JPQL / 派生查询）
   ↓
domain/table/（JPA @Entity → MySQL 表）
```

- 控制器大多只把 DTO 字段转交给 Service，再转 `toDTO()`；业务校验、事务在 Service。
- 异常：Service/Controller 抛 `BaseException` 子类（按错误码分包，见 §7）。
- 接口类与实现类的 `@Encrypted` 标注：以**实现类**为准（`@Encrypted` 标在 Controller 类上；`api/IMessageReadApi.kt` 有未使用的 import，实际标注看 `MessageReadController`）。
- Controller AOP：`ControllerLoggingAspect` 环绕 `com.darcy.kotlin.server.demowebsocket.http.controller.*.*(..)`，打印请求头、请求体（`ContentCachingRequestWrapper` 读取）、表单参数与响应 JSON（美化输出），`MultipartFile` 参数会跳过 body 打印。

### 2.2 统一响应：`ResultEntity` 与 `ErrorEntity`

`ResultEntity<T>`（`domain/ResultEntity.kt`，字段按 `@JSONField(ordinal)` 顺序序列化）：

| 字段 | 类型 | 成功时 | 失败时（`ResultEntity.error`） |
|---|---|---|---|
| `resultcode` | Int | 200 | **仍为 200** |
| `result` | T? | 业务数据 | `ErrorEntity` |
| `error_code` | Int | `0` | `ErrorEntity.status`（即 `exceptionCode`） |
| `reason` | String | `""` | `""`（未赋值） |

`ErrorEntity`（`domain/error/ErrorEntity.kt`）：`timestamp: Long`（默认当前毫秒）、`status: Int`、`error: String`、`message: String`、`path: String`（默认 `"/"`）。

> 客户端解析要点：HTTP 层与 `resultcode` 都是 200，业务成败看 `error_code`（0=成功，非 0=错误码，见 §7）；失败时 `result` 是 `ErrorEntity`，其中 `status == error_code`。

### 2.3 响应/异常/加密 Advice 链（优先级）

| 顺序 | 类 | 标注 | 作用 |
|---|---|---|---|
| 1 | `UnifiedResponseAdvice` | `@ControllerAdvice` + `@Priority(1)` + `@Encrypted` | 把非 `ResultEntity` 返回值包装为 `ResultEntity.success(body)`；`body` 已是 `ResultEntity` 时直接返回 |
| 2 | `GlobalExceptionAdvice` | `@RestControllerAdvice` + `@Priority(2)` + `@Encrypted` | 统一异常处理（见下表） |
| 3 | `EncryptResponseBodyAdvice` | `@ControllerAdvice` + `@Priority(3)` | 对 `@Encrypted` 方法/类或 `@ExceptionHandler` 的响应加密（见 §3.4） |

`DecryptRequestBodyAdvice` 实现 `RequestBodyAdvice`，**无 `@Priority`**，负责请求体解密（见 §3.3）。

过滤器：`RequestBodyCachingFilter`（`@Component` + `@Order(1)`，实现 `jakarta.servlet.Filter`），把 `HttpServletRequest` 包装为 `ContentCachingRequestWrapper` 供日志切面复用读取。

`GlobalExceptionAdvice` 异常映射：

| 异常 | 返回 |
|---|---|
| `BaseException`（含全部子类） | `ResultEntity.error(ex)`：`error_code=ex.exceptionCode`，`result=ErrorEntity(status=exceptionCode, message=exceptionMessage)` |
| `MethodArgumentNotValidException` | `ParamsException.ParamsNotValid(fieldErrors → Map<字段, defaultMessage>)` → 错误码 `603`，message `参数无效:{...}` |
| `NoResourceFoundException` | `BaseException.NOT_FOUND_EXCEPTION`（错误码 `104`，`资源未找到异常`） |
| `Exception` | `BaseException.UNKNOWN_EXCEPTION`（`102`）并追加 `:异常类名 :截断消息`（超过 200 字符截断为 `...(已截断)`） |
| `Throwable` | `BaseException.UNKNOWN_THROWABLE`（`101`），同上追加消息 |

### 2.4 Spring Security 与 JWT

- `SecurityConfig`（`config/secure/SecurityConfig.kt`）：
  - `authorizeHttpRequests` 放行清单：`/index.html`、`/user/**`、`/ui/**`、`/api/users/create`、`/api/login`、`/api/register`、**`/api/**`（全放行）**、`/stomp-ws/**`、`/stomp-sockjs/**`、`/js/**`、`/error/**`；其余 `anyRequest().authenticated()`。
  - `csrf.disable()`；`sessionManagement(SessionCreationPolicy.STATELESS)`。
  - CORS（`corsConfigurationSource`）：`allowedOriginPatterns = ["*", "null"]`、`allowedMethods = ["*"]`、`allowedHeaders = ["*"]`、`allowCredentials = true`、`maxAge = 30`，注册路径 `/**`；`WebMvcConfig.addCorsMappings` 为空（注释：由 SecurityConfig 处理）。
  - 认证失败/拒绝：`JsonAuthenticationEntryPoint`（HTTP 401，Body 为 `ErrorEntity`，非 `ResultEntity` 包裹）、`JsonAccessDeniedHandler`（HTTP 403，Body 为 `ResultEntity.success(ErrorEntity)`）。
  - 过滤器：`JwtAuthenticationFilter` 加在 `UsernamePasswordAuthenticationFilter` 之前。
  - `passwordEncoder()` Bean 为 `BCryptPasswordEncoder`。
- `TokenUtil`：`TOKEN_HEADER = "Authorization"`、`BEARER_TOKEN_PREFIX = "Bearer "`、`cutOnlyToken()`（有 `Bearer ` 前缀时去掉前 7 位）。
- `JwtTokenProvider`：
  - `JWT_SECRET` 硬编码在源码中（HS512 密钥）；`JWT_EXPIRATION = 604800000L`（7 天）；claim `tokenVersion`。
  - `generateToken(username, tokenVersion, expiration)`：`subject=username`、`claim("tokenVersion", tokenVersion)`、`issuedAt=now`、`expiration`、`signWith(key, Jwts.SIG.HS512)`，**返回值带 `Bearer ` 前缀**（`"Bearer $token"`）。
  - `validateToken(token, currentVersion)`：验签 + 过期校验，并比较 `tokenVersion == currentVersion`。
  - `getUsernameFromJWT(token)`：解析失败/空返回 `""`。
- `JwtAuthenticationFilter`（`OncePerRequestFilter`）：从 `Authorization` 头取 token → 解析 username → `userService.queryJwtTokenVersionByUsername(username)` → `validateToken(jwt, currentVersion)` 通过则 `CustomUserDetailsService.loadUserByUsername` 并写入 `SecurityContextHolder`；否则继续放行（不阻断）。
- 登录/注册签发：
  - `LoginService.getValidateUser(phone, password)`：`queryUserByPhone` → 校验密码（客户端传的是 SHA-256 hex，见 §9）→ `jwtTokenVersion + 1` → 生成新 token 写回用户表 → 返回 `User`（`UserDTO.token` 字段携带 `"Bearer ..."`）。
  - `RegisterService.register(userEntity)`：`UserService.createUser` 后同样 `jwtTokenVersion + 1` 并生成 token。
- 安全漏洞/注意：`/api/**` 放行意味着未登录也能进入 Controller；但 `@Encrypted` 接口在 `DecryptRequestBodyAdvice` 中会强制解析 token 并要求用户存在（无 token 抛 `UserException(110, "未登录或token已过期")`），`EncryptResponseBodyAdvice` 在无 token/用户不存在时**不加密**直接返回明文 `ResultEntity`。

### 2.5 HTTP 请求处理顺序（概括）

```
RequestBodyCachingFilter(@Order(1))
  → Spring Security FilterChain（CORS → JwtAuthenticationFilter → ...）
  → DispatcherServlet / HandlerMapping
  → DecryptRequestBodyAdvice.beforeBodyRead（仅 @Encrypted 且不在白名单，按 AAD 解密 hex 密文为 JSON）
  → JSON 反序列化 + @Valid 校验（失败 → MethodArgumentNotValidException → 603）
  → ControllerLoggingAspect → Controller → Service
  → UnifiedResponseAdvice(1) 包 ResultEntity
  → GlobalExceptionAdvice(2) 处理异常（若抛出）
  → EncryptResponseBodyAdvice(3) 加密（有有效 token 时输出 hex 密文）
```

---

## 3. 传输加密与 DH 密钥协商

### 3.1 密文格式与算法

- 默认实现：`TransportCipherAESGCM`（`object`），`AES/GCM/NoPadding`，12 字节 Nonce，128-bit Tag。
  - 加密输出：`[Nonce(12B)] + [ciphertext+tag]`；对外传输前转为**十六进制小写字符串**。
  - 解密输入：hex → bytes，前 12 字节为 Nonce，其余为密文+Tag；`require(ciphertext.size >= 12)`。
  - 异常被 `runCatching` 吞掉并返回空 `ByteArray`（解密失败表现为空 body）。
- `TransportCipherChaCha20` 同样实现 `ITransportCipher`（`ChaCha20-Poly1305`，12 字节 Nonce，布局相同），但 `DecryptRequestBodyAdvice`/`EncryptResponseBodyAdvice` **固定注入 `TransportCipherAESGCM`**，ChaCha20 未被控制器链路使用。
- `TransportKeyManager`（`@Component object`）：`mutableMapOf<Long, ByteArray>()` 内存缓存 `userId → sharedSecret`；`getTransportKey(userId)` 未命中返回空字节数组（原从 DB 回查的代码已注释）；服务重启后内存密钥丢失，需重新 DH 交换。

### 3.2 密钥协商（DH）

- 接口：`POST /api/transport/dh/exchange`（`IDHApi` / `DHController`，**无 `@Encrypted`**，在 `noNeedEncryptList` 白名单中）。
- 请求 `DHExchangeRequestDTO`：`userId: Long`（@NotNull）、`publicKey: String`（@NotBlank）。
  - 公钥为 **X25519 裸公钥的 hex**（无 X.509 前缀）；`KeyUtil` 中定义了前缀：`PUBLIC_KEY_X509_PREFIX = "302a300506032b656e032100"`、`PRIVATE_KEY_PKCS8_PREFIX = "302e020100300506032b656e04220420"`，解析/导出密钥时拼接/裁剪。
- 处理（`DHService.dhKeyExchange`）：
  1. `userService.queryUserById(userId)`；
  2. `ECCExchangeHelper.generateKeyPair()`：`KeyPairGenerator.getInstance("X25519")`；
  3. `sharedSecret = ECCExchangeHelper.getSharedSecret(ephemeralPriv, clientPub)`（`KeyAgreement("X25519")`），存为 hex 字符串；
  4. 写 `dh_key_exchanges` 表（按 `userId` upsert：`findByUserId`；字段 `remotePublicKey`、`privateKey`、`publicKey`、`sharedSecret`；`sessionId` 默认 `""`；表对 `user_id` 唯一）；
  5. `TransportKeyManager.setTransportKey(userId, sharedSecret.hexStrToBytes())`。
- 响应 `DHKeyExchangeDTO`：`id`、`userId`、`sessionId`、`publicKey`（**服务端临时公钥 hex，无 X.509 前缀**）、`keySize`（2048）、`algorithm`、`isCompleted`、`isExpired`、`expiresAt`、`completedAt`、`createdAt`、`updatedAt`（时间字段经 `TimeUtil.formatDateTimeToString`，格式 `yyyy-MM-dd HH:mm:ss.SSS`）。
- 客户端对照：`library_login/src/main/ets/dh/usecase/ServerDHExchangeUseCase.ets`（生成 X25519 密钥对 → 调 `/api/transport/dh/exchange` → 用服务端 `publicKey` 协商 → `ServerDHSecretManager.setDHSecret(sharedSecretHex)`）。

### 3.3 HTTP 请求解密（`DecryptRequestBodyAdvice`）

- `supports`：方法或所在 Controller 类带 `@Encrypted`。
- `beforeBodyRead` 流程：
  1. 取到 `HttpServletRequest`；若 `EncryptResponseBodyAdvice.noNeedEncrypt(requestURI)`（白名单：`"/api/login"`、`"/api/register"`、`"/api/transport/dh/exchange"`）→ 不解密，原样返回。
  2. 读取 `Authorization` 头，`cutOnlyToken` 后 `getUsernameFromJWT`；为空 → `UserException(110, "未登录或token已过期")`（注意 110 为硬编码，无对应常量）；用户不存在 → `UserException.USER_NOT_EXIST`（101）。
  3. `userId = userService.queryUserByUsername(username).id`。
  4. `aad = "${servletRequest.method}:${servletRequest.requestURI}"`（例如 `POST:/api/users/query/id`，**无 `HTTP:` 前缀**）。
  5. 原始请求体文本按十六进制字符串解码 `hexStrToBytes()`，`TransportCipherAESGCM.decrypt(userId, ciphertext, aad)`，得到明文 JSON 字节流；用新的 `HttpInputMessage` 返回解密后的 body。
- 客户端对照：`library_crypto/src/main/ets/aead/AADs.ets`（前缀 `POST:`、`GET:` 等）与 `TransportCipherUtil` 的密文布局 `[IV(12B) + GCM 密文 + AuthTag(16B)]`。

### 3.4 HTTP 响应加密（`EncryptResponseBodyAdvice`）

- `supports`：方法或类带 `@Encrypted`，**或**方法带 `@ExceptionHandler`。
- `beforeBodyWrite` 流程：
  1. `body == null` → 返回 `null`；
  2. `noNeedEncrypt(request.uri.path)`（白名单同上）→ 返回明文 body；
  3. 解析 `Authorization` → username；为空或用户不存在 → **不加密，返回明文 body**（logW）；
  4. `JsonUtil.toJson(body)`（fastjson2）；`aad = "${realRequest.method}:${realRequest.uri.path}"`；
  5. `TransportCipherAESGCM.encrypt(userId, json.toByteArray(), aad).bytesToHexStr()`，返回 hex 字符串作为响应体。
- 响应体形态：`@Encrypted` 接口成功响应与（有效 token 下的）异常响应都是一串小写 hex；`Content-Type` 为 `application/json;charset=UTF-8`（`WebMvcConfig` 强制设置 Jackson 支持的类型）。
- `@Encrypted` Controller 清单（11 个）：`ConversationController`、`FriendRequestController`、`FriendshipController`、`GroupController`、`GroupInviteController`、`GroupMessageController`、`MessageReadController`、`PrivateMessageController`、`UploadFileController`、`UserController`、`X3DHApiController`。
- 未标注（3 个）：`DHController`、`LoginController`、`RegisterController`。

### 3.5 STOMP 传输加密链路

- 入站 `InDecryptInterceptor`（注册在 `clientInboundChannel`，顺序：`InUserInterceptor` → `InReceiptInterceptor` → `InDecryptInterceptor`）：
  - 仅处理 `destination` 以 `/app` 开头（`CLIENT_SEND_MESSAGE_PREFIX`）的消息；payload 为 `ByteArray` 时：
  - 取帧头 `fromUserId` → `TransportCipherAESGCM.decrypt(userId=fromUserId, ciphertext=payload 文本按 hex 解码, aad="WS:$url")`，`url` 取自帧头 `url`。
  - 解密后用明文重新封装消息返回（日志里还会尝试按 `PrivateMessageDTO` 解析一份，失败则仅用于日志）。
- 出站 `OutEncryptInterceptor`（注册在 `clientOutboundChannel`）：
  - `destination?.startsWith("/queue/message")`（`SEND_PRIVATE_MESSAGE_URL`，**前缀匹配同时命中 `/queue/message/read`**）且 payload 为 `ByteArray` 时：
  - 取帧头 `toUserId` → `TransportCipherAESGCM.encrypt(userId=toUserId, plaintext=payload, aad="WS:$url")` → 密文 hex → ASCII 字节数组发送。
- `brokerChannel`：`configureBrokerChannel().interceptors(` 中 `outEncryptInterceptor` **被注释**（无拦截器）。因此 `/topic/message`、`/topic/group/message/{id}` 广播消息**不加密**。
- `WebsocketCrypto` 工具（`crypto/transport/websocket/WebsocketCrypto.kt`）同样封装 AES-256-GCM + `AAD = "WS:$url"`（入参与出参均为 hex 字符串），当前拦截器直接调用 `TransportCipherAESGCM`，未调用此类。
- 客户端对照：`library_network/src/main/ets/network/websocket/stomp/StompCipherUtil.ets`，`buildAad(url) = 'WS:' + UrlUtil.stripUrlToPath(url)`，密钥来自 `ServerDHSecretManager`（DH 共享密钥 hex）。

---

## 4. REST 接口契约清单

> 口径：14 个接口文件、44 个端点（42 POST + 2 GET）。所有请求体均为 JSON（除 `GroupMessage` 的 `@RequestParam` 与上传 multipart、下载 `GET`）。`@Valid` 校验失败统一返回 `error_code=603`。
>
> 请求 DTO 中“必填”表示带 `@NotNull`/`@NotBlank`/`@Size`/`@Email` 校验。所有 `@Encrypted` 接口的请求体为 hex 密文、响应为 hex 密文（见 §3）；“鉴权”列表示 Service/Advice 层是否要求有效 JWT（SecurityConfig 本身全部放行）。

### 4.1 登录 / 注册（2 个端点，无 `@Encrypted`，白名单）

| 方法 | 路径 | 请求 DTO 与字段 | 响应 | 说明 |
|---|---|---|---|---|
| POST | `/api/login` | `LoginRequestDTO`：`phone` 必填、`password` 必填（客户端传 SHA-256 hex，64 字符） | `UserDTO`（含 `token`） | 验证 BCrypt，`jwtTokenVersion+1` 生成新 `"Bearer ..."`；错误 `101`（用户不存在）/`102`（用户名或密码错误） |
| POST | `/api/register` | `RegisterRequestDTO`：`username` 必填 2–20、`password` 必填 64、`nickname`/`avatar`/`phone`/`email`(Email)/`gender`/`roles` 必填，`signature`、`settings` 选填 | `UserDTO`（含 `token`） | 查重 username/phone/email（`106`/`107`/`108`）；`userid = user_<uuid>`；`passwordHash` 用 BCrypt 存；`status=NORMAL`、`onlineStatus=ONLINE` |

### 4.2 用户（7 个端点，`@Encrypted`，`UserController`）

| 方法 | 路径 | 请求 DTO 与字段 | 响应 |
|---|---|---|---|
| POST | `/api/users/update` | `UserUpdateRequestDTO`：`userId` 必填；`username`（无默认值）、`password`、`nickname`、`avatar`、`phone`、`email`、`gender`、`roles`、`signature`、`settings` 选填 | `UserDTO`（实现中只更新 `username`） |
| POST | `/api/users/delete` | `UserQueryIdRequestDTO`：`userId` 必填 | `StringDTO`（`删除用户成功`/`删除用户失败`） |
| POST | `/api/users/delete/username` | `UserQueryNameRequestDTO`：`username` 必填 | `StringDTO` |
| POST | `/api/users/delete/phone` | `UserQueryPhoneRequestDTO`：`phone` 必填 | `StringDTO` |
| POST | `/api/users/query/id` | `UserQueryIdRequestDTO`：`userId` 必填 | `UserDTO` |
| POST | `/api/users/query/phone` | `UserQueryPhoneRequestDTO`：`phone` 必填 | `UserDTO` |
| POST | `/api/users/query/email` | `UserQueryEmailRequestDTO`：`email` 必填 | `UserDTO` |

删除用户时会先级联删除 `dh_key_exchanges`、`key_signed_prekeys`、`key_one_time_prekeys`、`key_identity_keys`、`hello_messages`、`devices`、`friend_relationships`、`friend_requests`、`group_members`、`group_invites`、群消息（按 sender）、`private_messages`、`message_read_status`、`conversations`、`groups`（按 owner）。

### 4.3 好友请求（6 个端点，`@Encrypted`，`FriendRequestController`）

| 方法 | 路径 | 请求 DTO 与字段 | 响应 |
|---|---|---|---|
| POST | `/api/friend-requests/create` | `FriendRequestCreateRequestDTO`：`fromUserId` 必填、`toUserId` 必填 | `FriendRequestDTO`（greeting 默认 `你好，我是{fromUsername}`、remark `昵称：{toUsername}`；已是好友 `122`，已有待处理/已接受请求 `113`） |
| POST | `/api/friend-requests/accept` | `FriendRequestActionRequestDTO`：`friendRequestId` 必填 | `FriendRequestDTO`（置 ACCEPTED、handleTime、handleResult=`已接受`；并双向创建 `friend_relationships`） |
| POST | `/api/friend-requests/reject` | `FriendRequestActionRequestDTO` | `FriendRequestDTO`（REJECTED、`已拒绝`） |
| POST | `/api/friend-requests/ignore` | `FriendRequestActionRequestDTO` | `FriendRequestDTO`（IGNORED、`已忽略`） |
| POST | `/api/friend-requests/query/from` | `FriendRequestQueryFromRequestDTO`：`fromUserId` 必填 | `List<FriendRequestDTO>` |
| POST | `/api/friend-requests/query/to` | `FriendRequestQueryToRequestDTO`：`toUserId` 必填 | `List<FriendRequestDTO>` |

### 4.4 好友关系（2 个端点，`@Encrypted`，`FriendshipController`）

| 方法 | 路径 | 请求 DTO 与字段 | 响应 |
|---|---|---|---|
| POST | `/api/friendships/query/all` | `CommonRequestDTO`：`userId` 必填 | `List<FriendshipDTO>` |
| POST | `/api/friendships/delete` | `FriendshipDeleteRequestDTO`：`userId` 必填、`friendId` 必填 | `StringDTO`（`删除成功`/`删除失败`；同时删除好友请求、hello、已读状态、私聊消息、会话；判定要求各删除数 > 0（私聊/会话 >= 0）） |

### 4.5 会话（3 个端点，`@Encrypted`，`ConversationController`）

| 方法 | 路径 | 请求 DTO 与字段 | 响应 |
|---|---|---|---|
| POST | `/api/conversations/create` | `ConversationCreateRequestDTO`：`userId` 必填、`targetId` 必填、`conversationType` 必填（1=PRIVATE，2=GROUP） | `ConversationDTO`（PRIVATE 需已是好友，否则 `121`；GROUP 校验群存在；已存在则直接返回旧会话；新会话 `conversationId = conv_<uuid>`，仅给 `userId` 建一条） |
| POST | `/api/conversations/query/all` | `CommonRequestDTO`：`userId` 必填 | `List<ConversationDTO>` |
| POST | `/api/conversations/query/id` | `ConversationQueryRequestDTO`：`conversationId`（Long，必填） | `ConversationDTO`（不存在 `701`） |

### 4.6 私聊消息（2 个端点，`@Encrypted`，`PrivateMessageController`）

| 方法 | 路径 | 请求 DTO 与字段 | 响应 |
|---|---|---|---|
| POST | `/api/private-messages/send` | `PrivateMessageSendRequestDTO`：`senderId`、`receiverId`、`conversationId`、`content`、`msgId` 均必填 | `PrivateMessageDTO`（校验好友关系与私聊会话双方匹配；`msgId` 为客户端传值） |
| POST | `/api/private-messages/query/page` | `PrivateMessageQueryRequestDTO`：`conversationId` 必填、`conversationType` 默认 1（必填校验）、`page`、`size`（注解误用 `@NotBlank` 于 Int） | `Page<PrivateMessageDTO>`（`PageRequest.of(page,size)`，**page 从 0 开始**；当前页 `content` 被 `reversed()` 后重新包装 `PageImpl`） |

### 4.7 消息已读（3 个端点，`@Encrypted`，`MessageReadController`）

| 方法 | 路径 | 请求 DTO 与字段 | 响应 |
|---|---|---|---|
| POST | `/api/message/read/receiver/pull/offline` | `ReceiverOfflineMessageSyncRequestDTO`：`userId`、`targetId`、`conversationId`、`conversationType` 必填；`lastMsgId?`、`lastSyncTime?`、`page?`、`size?`、`limit=50`、`deviceId`、`clientType` | `Page<PrivateMessageDTO>`（按未读状态 `findUnreadMsgIdsByConversation` 取未读 msgIds 再分页查消息；**客户端 page 从 1 开始**，服务端减 1；`size` 仅 1..100 有效否则 50；无未读返回空 Page） |
| POST | `/api/message/read/receiver/push/read` | `ReceiverMessageReadStatusMarkRequestDTO`：`userId`、`fromUserName`、`targetId`、`targetName`、`conversationId`、`conversationType` 必填；`msgIds`（List<String>）、`clientType`、`deviceId` | `MessageReadStatusDTO`（批量标记 `targetId=receiverId AND msgId IN msgIds`；标记后通过 STOMP 推给 `targetName`，目的 `/queue/message/read`，帧头 `fromUserId=userId, toUserId=targetId, url=/private`） |
| POST | `/api/message/read/sender/sync/offline` | `SenderOfflineMessageReadSyncRequestDTO`：`userId`、`targetId`、`conversationId`、`conversationType` 必填；`deviceId`、`clientType`、`since`、`until` | `MessageReadStatusDTO`（`since` 为空时取该用户 `lastActiveTime` 格式化值；`until` 为空取当前时间；查 PRIVATE 且 `isRead=true` 的已读记录） |

### 4.8 群组（6 个端点，`@Encrypted`，`GroupController`）

| 方法 | 路径 | 请求 DTO 与字段 | 响应 |
|---|---|---|---|
| POST | `/api/groups/create` | `GroupCreateRequestDTO`：`ownerId` 必填、`groupName` 必填 | `GroupDTO`（`groupId=group_<uuid>`；`maxMembers=20`、`joinType=FREE`；创建者入群为 OWNER；并为 owner 创建 GROUP 会话） |
| POST | `/api/groups/update` | `GroupUpdateRequestDTO`：`groupId` 必填、`groupName` 必填 | `GroupDTO`（改名相同 `902`） |
| POST | `/api/groups/delete` | `GroupQueryRequestDTO`：`groupId` 必填 | `StringDTO`（`成功删除群组:{id} {name}`） |
| POST | `/api/groups/query/id` | `GroupQueryRequestDTO`：`groupId` 必填 | `GroupDTO` |
| POST | `/api/groups/invite` | `GroupInviteCreateRequestDTO`：`groupId`、`inviterId`、`inviteeId` 必填 | `GroupMemberDTO`（同时创建群邀请记录（默认 ACCEPTED）、把被邀请人加群（**role 被赋值为 OWNER**，源码如此）、为被邀请人创建 GROUP 会话） |
| POST | `/api/groups/query/members` | `GroupQueryRequestDTO`：`groupId` 必填 | `List<GroupMemberDTO>` |

### 4.9 群邀请（3 个端点，`@Encrypted`，`GroupInviteController`）

| 方法 | 路径 | 请求 DTO 与字段 | 响应 |
|---|---|---|---|
| POST | `/api/group-invites/create` | `GroupInviteCreateRequestDTO`：`groupId`、`inviterId`、`inviteeId` 必填 | `GroupInviteDTO`（要求邀请人与被邀请人是好友，否则 `121`；`status` 默认 ACCEPTED） |
| POST | `/api/group-invites/query/from` | `GroupInviteQueryFromRequestDTO`：`fromUserId` 必填 | `List<GroupInviteDTO>` |
| POST | `/api/group-invites/query/to` | `GroupInviteQueryToRequestDTO`：`toUserId` 必填 | `List<GroupInviteDTO>` |

### 4.10 群消息（2 个端点，`@Encrypted`，`GroupMessageController`，`@RequestParam` 非 JSON Body）

| 方法 | 路径 | 请求 DTO 与字段 | 响应 |
|---|---|---|---|
| POST | `/api/group-messages/send` | `GroupMessageSendRequestDTO`（`@RequestParam` 绑定）：`senderId`、`receiverId`、`conversationId`、`content`、`msgId` 必填 | `GroupMessageDTO`（Controller 把 `params.receiverId` 当作 `groupId` 传给 Service；Service 校验 GROUP 会话且 `targetId == groupId`、发送者是群成员） |
| POST | `/api/group-messages/query/page` | `GroupMessageQueryRequestDTO`（`@RequestParam` 绑定）：`groupId`、`userId`、`conversationId`、`page`、`size` 必填 | `Page<GroupMessageDTO>`（page 从 0 开始；校验会话与群成员） |

### 4.11 文件上传（3 个端点，`@Encrypted`，`UploadFileController`）

| 方法 | 路径 | 请求 | 响应 |
|---|---|---|---|
| POST | `/api/upload/image` | `@RequestParam("userId") Long` + `@RequestParam("file") MultipartFile` | `String`：实现内手动返回 `ResultEntity.success(UploadFileDTO).toJsonString()` / 错误时 `FileException.FILE_SAVE_FAILED.toJsonString()`、`DBException.DB_SAVE_FAILURE.toJsonString()`；文件保存到 `upload.path.image`（`D:/uploads/image`）；`SHA-1` 哈希去重（同 hash 复用已有记录；`UploadFileDTO.type` 由 contentType 映射 `1 IMAGE/2 VIDEO/3 AUDIO/4 DOCUMENT/5 OTHER`） |
| GET | `/api/download/image/{fileName}` | `@PathVariable fileName` | `ResponseEntity<Resource>`（`Content-Type` 由 `Files.probeContentType` 推断，`Content-Disposition: attachment; filename="..."`；文件不存在返回 404） |
| GET | `/api/list/images` | — | `String`：**未实现**，方法体 `TODO("Not yet implemented")` → 运行时抛 `NotImplementedError`，被统一异常处理返回 `102` |

另：`WebMvcConfig.addResourceHandlers` 把 `/file/**` 映射到 `file:$picDir`（`D:/uploads/image`），静态访问路径与 `/api/download/image/{fileName}` 并存。

### 4.12 DH（1 个端点，无 `@Encrypted`，白名单）

| 方法 | 路径 | 请求 DTO 与字段 | 响应 |
|---|---|---|---|
| POST | `/api/transport/dh/exchange` | `DHExchangeRequestDTO`：`userId` 必填、`publicKey` 必填（X25519 裸公钥 hex） | `DHKeyExchangeDTO`（`publicKey` 为服务端 X25519 临时公钥 hex）；详见 §3.2 |

### 4.13 X3DH（4 个端点，`@Encrypted`，`X3DHApiController`；接口参数未标 `@Valid`）

| 方法 | 路径 | 请求 DTO 与字段 | 响应 |
|---|---|---|---|
| POST | `/api/x3dh/push/keys` | `X3DHPushKeysRequestDTO`：`userId` 必填、`identityKey` 必填、`signedPreKey` 必填、`oneTimePreKeys` 必填（`List<OneTimePreKeyInputDTO>`：`id`/`keyId`/`userId`/`publicKey`，实际只用 `keyId` 与 `publicKey`） | `X3DHPushKeysDTO`：`userId`、`status`（三者齐全为 1 否则 0）、`message="success"` |
| POST | `/api/x3dh/pull/keys` | `X3DHPullKeysRequestDTO`：`aliceUserId` 必填、`bobUserId` 必填 | `X3DHPullKeysDTO`：`identityKey`、`signedPreKey`、`oneTimePreKey`、`oneTimePreKeyId`（均为 Bob 的公钥 / keyId） |
| POST | `/api/x3dh/push/alice/hello` | `X3DHPushHelloRequestDTO`：`aliceUserId`、`bobUserId`、`aliceIdentityKey`、`aliceEphemeralKey`、`bobOneTimePreKeyId` 必填 | `HelloMessageDTO`：`id`、`fromUserId`、`toUserId`、`aliceIdentityKey`、`aliceEphemeralKey`、`bobOneTimePreKeyId`、`createdAt`、`updatedAt`（`LocalDateTime`，Jackson 默认序列化） |
| POST | `/api/x3dh/pull/alice/hello` | `X3DHPullHelloRequestDTO`：`aliceUserId` 必填、`bobUserId` 必填 | `HelloMessageDTO`（不存在返回错误 `1005`） |

### 4.14 响应 DTO 字段速查

**`UserDTO`**：`username`、`passwordHash`（`toDTO()` 永远置 `""`）、`nickname`、`avatar`、`phone`、`email`、`gender`、`signature`、`status`（Int：UserStatus 1 NORMAL/2 DISABLED/3 DELETED/4 BANNED）、`onlineStatus`（1 OFFLINE/2 ONLINE/3 BUSY/4 STEALTH）、`lastActiveTime`、`deletedAt`、`settings: Map<String,Any>`、`roles`、`token`、`id`、`createdAt`、`updatedAt`。

**`ConversationDTO`**：`conversationId`（String）、`user: UserDTO`、`conversationType`（Int 1/2）、`target: UserDTO`、`lastMsgId`、`lastMsgContent`、`lastMsgType`、`lastMsgSenderId`、`lastMsgTime`、`unreadCount`、`isMuted`、`isPinned`、`isTop`、`draft`、`draftTime`、`extData: Map<String,Any>`、`id`、`createdAt`、`updatedAt`。

**`FriendRequestDTO`**：`fromUser: UserDTO`、`toUser: UserDTO`、`greeting`、`remark`、`status`（1 PENDING/2 ACCEPTED/3 REJECTED/4 IGNORED/5 EXPIRED）、`handleTime`、`handleResult`、`id`、`createdAt`、`updatedAt`。

**`FriendshipDTO`**：`user: UserDTO`、`friend: UserDTO`、`alias`、`relationStatus`（1 PENDING/2 FRIEND/3 REJECTED/4 DELETED）、`source`、`greeting`、`addedAt`、`isBlocked`、`isMuted`、`isPinned`、`id`、`createdAt`、`updatedAt`。

**`PrivateMessageDTO`**：`msgId`、`senderId`、`senderName`、`receiverId`、`receiverName`、`content`、`msgType`（String 枚举名，默认 `"TEXT"`）、`sendTime`、`isRecalled`、`dhPublicKey`、`nKey`（序列化名 `nKey`，`@JSONField(name="nKey")`）、`pnKey`。

**`MessageReadStatusDTO`**：`id`、`msgIds: List<String>`、`userId`、`conversationType`、`targetId`、`isRead`、`readTime`、`clientType`、`deviceId`。

**`GroupDTO`**：`groupId`（String）、`groupName`、`avatar`、`description`、`ownerId`、`maxMembers`、`currentMembers`、`joinType`（1 FREE/2 VERIFICATION/3 INVITATION）、`joinQuestion`、`joinAnswer`、`announcement`、`announcementPublisherId`、`announcementPublishTime`、`status`（1 NORMAL/2 DISSOLVED/3 BANNED）、`permissions: Map<String,Boolean>`、`id`、`createdAt`、`updatedAt`。

**`GroupInviteDTO`**：`groupId`（String）、`inviterId`、`inviteeId`、`message`、`status`（1 PENDING/2 ACCEPTED/3 REJECTED/4 EXPIRED/5 CANCELLED）、`expireTime`、`handleTime`、`handleRemark`、`isReminded`、`remindCount`、`id`、`createdAt`、`updatedAt`。

**`GroupMemberDTO`**：`groupId`（String）、`userId`、`alias`、`role`（1 OWNER/2 ADMIN/3 MEMBER）、`joinTime`、`lastReadMsgId`、`unreadCount`、`isMuted`、`muteUntil`、`isPinned`、`isShowNickname`、`inviterId`、`inviteTime`、`id`、`createdAt`、`updatedAt`。

**`GroupMessageDTO`**：`msgId`、`groupId`、`groupName`、`senderId`、`senderName`、`content`、`msgType`（String 枚举名，默认 `"TEXT"`；枚举 1 TEXT/2 IMAGE/3 VOICE/4 VIDEO/5 FILE/6 LOCATION/7 CARD/8 EMOJI/9 SYSTEM/10 CUSTOM）、`extraData`、`isRecalled`、`seqId`、`sendTime`、`recallTime`（`LocalDateTime?`）、`isAtAll`、`atUsers: List<Long>`、`replyToMsgId`、`readCount`、`totalMembers`。

**`UploadFileDTO`**：`userId`、`name`、`path`、`size`、`type`（1–5）、`hash`、`id`、`createdAt`、`updatedAt`。

**`DHKeyExchangeDTO`** / **`StringDTO`** / **X3DH DTO**：见 §3.2 / §4 各节；`StringDTO` 仅 `content: String`。

**`Page<T>`**：Spring Data `Page` 序列化（客户端对应 `library_network/src/main/ets/network/models/response/Pageable.ets`、`Sort.ets`、`*Page.ets`）。

---

## 5. STOMP 协议

### 5.1 端点与前缀（`StompWebsocketConfig`）

| 项 | 值 |
|---|---|
| 原生 STOMP 端点 | `/stomp-ws`（`setAllowedOriginPatterns("*","null")` + `StompHandshakeInterceptor`） |
| SockJS 端点 | `/stomp-sockjs`（同上 + `.withSockJS().setHeartbeatTime(10_000L)`） |
| Broker | `enableSimpleBroker("/topic", "/queue")` |
| 客户端发送前缀 | `setApplicationDestinationPrefixes("/app")`（常量 `CLIENT_SEND_MESSAGE_PREFIX`） |
| 用户目的地前缀 | `setUserDestinationPrefix("/user")`（常量 `SERVER_SEND_MESSAGE_PREFIX`） |
| 服务端常量 | `SEND_PRIVATE_MESSAGE_URL = "/queue/message"`、`SEND_PRIVATE_MESSAGE_READ_URL = "/queue/message/read"`、`SEND_ALL_GROUP_MESSAGE_URL = "/topic/message"`、`SEND_TARGET_GROUP_MESSAGE_URL_PREFIX = "/topic/group/message/"` |
| 消息大小/时限 | `setMessageSizeLimit(128*1024)`、`setSendBufferSizeLimit(512*1024)`、`setSendTimeLimit(10*1000)`；加 `WebSocketExceptionDecorator` |
| 通道线程池 | clientInbound 与 clientOutbound 均 `corePoolSize=4`、`maxPoolSize=4`、`queueCapacity=10_000` |
| 拦截器 | clientInbound：`InUserInterceptor`、`InReceiptInterceptor`、`InDecryptInterceptor`；clientOutbound：`OutEncryptInterceptor`；brokerChannel：**无**（`outEncryptInterceptor` 被注释） |

> 心跳：仅 SockJS 端点配置了 `setHeartbeatTime(10_000L)`；原生 STOMP 端点未设置 `setHeartbeatValue`/TaskScheduler 心跳。客户端协议层使用 10000/10000ms 心跳（见 `StompClient`）。

### 5.2 `@MessageMapping`（`IStomp.kt`，4 个）

| 目的地（客户端 SEND） | 实现 `StompController` | 帧头（native header） | 处理（`STOMPService`） |
|---|---|---|---|
| `/app/sendPrivateMessage` | `sendPrivate` | `dhPublicKey`、`fromUserId`、`toUserId`、`N_KEY`、`PN_KEY`、`url`（缺 from/to/N/PN/url 抛 X3DHException 1006/1010/1007/1008/1009） | payload `PrivateMessageDTO`；`privateMessageService.createMessage(toEntity(sendUser, receiveUser, dhPublicKey, N, PN))` 落库；创建发送方已读状态（`senderCreateOrUpdateReadStatus(..., isRead=false)`）；`convertAndSendToUser(receiverName, "/queue/message", privateMessage, headers{fromUserId, toUserId=receiverId, dhPublicKey, N_KEY, PN_KEY, url})` |
| `/app/markMessageRead` | `markMessageRead` | `fromUserId`、`toUserId`、`url` | payload `ReceiverMessageReadStatusMarkRequestDTO`；批量标记已读 → `receiverGetMessageListReadStatus` → `convertAndSendToUser(targetName, "/queue/message/read", result.toDTO(), headers{fromUserId, toUserId, url})` |
| `/app/sendAllGroupMessage` | `sendAllGroup` | — | payload `GroupMessageDTO`；广播 `convertAndSend("/topic/message", groupMessage)`；保存群消息；为除发送者外全体群成员创建未读状态 |
| `/app/sendTargetGroupMessage` | `sendTargetGroup` | — | payload `GroupMessageDTO`；广播 `convertAndSend("/topic/group/message/{groupId}", groupMessage)`；保存群消息；为除发送者外群成员创建未读状态 |

失败时抛 `STOMPException`（821/822/823/824）。发送单聊时若会话已关闭（`Cannot send a message when session is closed`）只记录日志不打印堆栈，但仍抛 `821`。

### 5.3 订阅地址（服务端发送目的地）

| 用途 | 目的地 |
|---|---|
| 单聊消息（用户队列） | `/user/queue/message`（常量 `/queue/message` + 用户前缀） |
| 已读状态（用户队列） | `/user/queue/message/read` |
| 全员群消息（广播） | `/topic/message` |
| 指定群消息（广播） | `/topic/group/message/{groupId}` |

客户端 `StompDestinations` 只包含前 3 项常量中的 3 个 + 2 个 SEND 目的地（详见 §9/§10），没有群发目的地。

### 5.4 Receipt 机制（`InReceiptInterceptor`）

- 对 `SEND`/`SUBSCRIBE`/`UNSUBSCRIBE`/`DISCONNECT` 中带 `receipt` 帧头的消息：`preSend` 打印日志；`afterSendCompletion` 在 `sent=true` 时调用 `sendReceiptFrame(receiptId, accessor)`：构造 `StompCommand.RECEIPT` 的 `StompHeaderAccessor`（`receiptId`、`sessionId`、native header `receipt-id`、空 body），通过 `@Qualifier("clientOutboundChannel")` 直接发送确认帧到客户端。会话已关闭（`Cannot send a message when session is closed`）时忽略异常。
- 客户端对照：`StompClient` 发送私聊消息等待服务端 RECEIPT 后回调（`onSendReceipt`），Receipt 超时 10000ms。

### 5.5 鉴权（握手 + CONNECT）

- `StompHandshakeInterceptor.beforeHandshake`：读 `Authorization`（若空则读 `Sec-WebSocket-Protocol`）；空 → `attributes["userName"] = "username:$sessionId"`；非空 → `attributes["userName"] = authHeader`（原样存，未裁剪 Bearer）；另存 `attributes["sessionId"] = UUID`。
- `InUserInterceptor.preSend`：
  - `CONNECT` 与 `STOMP` 命令：`registerUserName(accessor)`：先从 STOMP native header `Authorization` 取 token → `cutOnlyToken` → `getUsernameFromJWT`；为空则从 `accessor.sessionAttributes["userName"]` 取 token 再解析；仍为空抛 `MessagingException("Authentication 认证失败: userName 为空")`；用户不存在抛 `MessagingException("Authentication 认证失败1: userName 不存在")`；通过后 `accessor.user = UserNamePrincipal(userName)`。
  - `DISCONNECT`：`userService.updateLastActiveTime(userName)`；删除传输密钥的 `TransportKeyManager.removeTransportKey(userId)` **被注释**；统计在线人数（`simpUserRegistry.userCount`）。
  - 其它命令仅日志。
- `WebSocketExceptionDecorator`（`WebSocketHandlerDecoratorFactory`）：`afterConnectionEstablished` 检查 `session.attributes["userName"]` 非空，否则 `session.close(NOT_ACCEPTABLE.withReason("Authentication required"))`；`afterConnectionClosed`/`handleMessage`/`handleTransportError` 对 `ExceptionChecker.isIgnorableException`（`session is closed`、`Cannot send a message`、`connection is closed`、`broken pipe`、`Connection reset`、`已关闭的会话`、`IOException`、`IllegalStateException` 及递归 cause）忽略异常，否则记录/上抛。

### 5.6 STOMP 传输加密摘要

- 入站 `/app` 消息：`AES-256-GCM(key=TransportKeyManager[fromUserId], aad="WS:$url")`，payload 为 hex 字符串的 `ByteArray`。
- 出站 `/queue/message*` 消息：`AES-256-GCM(key=TransportKeyManager[toUserId], aad="WS:$url")`，payload 替换为密文 hex 的 ASCII 字节。
- `/topic/**` 广播不加密（brokerChannel 拦截器被注释）。
- 详见 §3.5。

---

## 6. 数据模型

`BaseEntity`（`@MappedSuperclass`）：`id: Long`（`@Id @GeneratedValue(IDENTITY)`）、`created_at`（`@CreationTimestamp`，`nullable=false, updatable=false`）、`updated_at`（`@CreationTimestamp`，`nullable=false`）。除 `Session`、`UploadFile` 外，所有实体继承 `BaseEntity`。

共 **18 个 `@Entity`**（17 个带 `@Table` + `UploadFile` 用 `@Entity(name="UploadFile")` 无 `@Table`）：

| # | 实体 | 表名 | 关键字段与约束 |
|---|---|---|---|
| 1 | `User` | `users` | `userid`、`username`（唯一）、`password_hash`、`nickname`、`avatar`、`phone`（唯一）、`email`（唯一）、`gender`、`signature`、`status`（枚举 STRING：NORMAL/DISABLED/DELETED/BANNED）、`online_status`（OFFLINE=1/ONLINE=2/BUSY=3/STEALTH=4）、`last_active_time`、`deleted_at`、`settings` json、`roles`、`token`（`@Transient`）、`jwt_token_version`；唯一索引 `idx_username`/`idx_phone`/`idx_email`，普通索引 `idx_online_status` |
| 2 | `Conversation` | `conversations` | `conversation_id`（唯一，`conv_<uuid>`）、`user_id` FK、`conversation_type`（PRIVATE/GROUP）、`target_id`、`last_msg_id`、`last_msg_content`、`last_msg_type`、`last_msg_sender_id`、`last_msg_time`、`unread_count`、`is_muted`、`is_pinned`、`is_top`、`draft`、`draft_time`、`ext_data` json；唯一约束 `uk_user_conversation(user_id, conversation_type, target_id)` |
| 3 | `PrivateMessage` | `private_messages` | `msg_id`（唯一）、`sender_id` FK、`receiver_id` FK、`msg_type`（枚举 STRING）、`content` `@Lob`、`extra_data` json、`is_recalled`、`is_deleted_by_sender`、`is_deleted_by_receiver`、`seq_id`、`send_time`、`read_time`、`recall_time`、`reply_to_msg_id`、`client_msg_id`、`client_type`、`client_version`、`dh_public_key`、`n_key`、`pn_key`；索引 `idx_sender_receiver`、`idx_receiver_sender`、`idx_msg_id`（唯一）、`idx_send_time` |
| 4 | `MessageReadStatus` | `message_read_status` | `msg_id`、`user_id` FK、`conversation_type`、`target_id`、`is_read`、`read_time`、`client_type`、`device_id`；唯一约束 `uk_msg_user(msg_id, user_id)` |
| 5 | `FriendRequest` | `friend_requests` | `from_user_id` FK、`to_user_id` FK、`greeting`、`remark`、`status`（PENDING=1/ACCEPTED=2/REJECTED=3/IGNORED=4/EXPIRED=5）、`handle_time`、`handle_result` |
| 6 | `Friendship` | `friend_relationships` | `user_id` FK、`friend_id` FK、`alias`、`relation_status`（PENDING=1/FRIEND=2/REJECTED=3/DELETED=4）、`source`、`greeting`、`added_at`、`is_blocked`、`is_muted`、`is_pinned`；唯一约束 `uk_user_friend(user_id, friend_id)`；`@PrePersist/@PreUpdate` 为 FRIEND 补 `addedAt` |
| 7 | `Group` | `` `groups` `` | `group_id`（唯一，`group_<uuid>`）、`group_name`、`avatar`、`description`、`owner_id` FK、`max_members`（默认 500，创建时设为 20）、`current_members`、`join_type`（FREE=1/VERIFICATION=2/INVITATION=3）、`join_question`、`join_answer`、`announcement` `@Lob`、`announcement_publisher_id`、`announcement_publish_time`、`status`（NORMAL=1/DISSOLVED=2/BANNED=3）、`permissions` json |
| 8 | `GroupMember` | `group_members` | `group_id`、`user_id` FK、`alias`、`role`（OWNER=1/ADMIN=2/MEMBER=3）、`join_time`、`last_read_msg_id`、`unread_count`、`is_muted`、`mute_until`、`is_pinned`、`is_show_nickname`、`inviter_id`、`invite_time`；唯一约束 `uk_group_user(group_id, user_id)` |
| 9 | `GroupInvite` | `group_invites` | `group_id` FK、`inviter_id` FK、`invitee_id` FK、`message`、`status`（PENDING=1/ACCEPTED=2/REJECTED=3/EXPIRED=4/CANCELLED=5）、`expire_time`（默认 now+7d）、`handle_time`、`handle_remark`、`is_reminded`、`remind_count`；唯一约束 `uk_group_invite(group_id, invitee_id, status)` |
| 10 | `GroupMessage` | `group_messages` | `msg_id`（唯一）、`group_id` FK、`sender_id` FK、`msg_type`（1–10 枚举，STRING）、`content` `@Lob`、`extra_data` json、`is_recalled`、`seq_id`、`send_time`、`recall_time`、`is_at_all`、`at_users` json、`reply_to_msg_id`、`read_count`、`total_members` |
| 11 | `Device` | `devices` | `user_id` FK、`device_name`、`device_type`、`os_name`、`os_version`、`app_version`、`push_token`、`last_login_ip`、`last_login_at`、`last_logout_at`、`is_active`、`is_online`；唯一约束 `uk_user_device(user_id, device_name)` |
| 12 | `DHKeyExchange` | `dh_key_exchanges` | `user_id` FK、`session_id`、`remote_public_key`、`public_key`、`private_key`、`key_size`（2048）、`algorithm`、`shared_secret`、`is_completed`、`is_expired`、`expires_at`、`completed_at`、`client_ip`、`user_agent`；唯一约束 `uk_user_id(user_id)`（每用户一条） |
| 13 | `IdentityKey` | `key_identity_keys` | `user_id` FK、`public_key`（唯一）、`key_fingerprint`（`insertable=false, updatable=false`）、`is_current`、`is_revoked`、`is_compromised`、`activated_at`、`revoked_at`、`expires_at`、`last_used_at`、`created_by_ip`、`revoked_by_ip`、`revocation_reason`；唯一约束 `uk_public_key(public_key)`、`uk_current_per_device(user_id, is_current)` |
| 14 | `SignedPreKey` | `key_signed_prekeys` | `user_id` FK、`key_fingerprint`（`insertable=false, updatable=false`）、`public_key`、`signature`、`is_current`、`is_expired`、`is_revoked`、`expires_at`、`used_at`、`use_count`、`last_used_by_user`；唯一约束 `uk_user_device_key(user_id, key_id)`（**实体无 `keyId` 字段，见 §10**）、`uk_current_per_device(user_id, is_current)` |
| 15 | `OneTimePreKey` | `key_one_time_prekeys` | `user_id` FK、`key_id`、`public_key`、`key_fingerprint`（`insertable=false, updatable=false`）、`is_used`、`is_expired`、`expires_at`、`used_at`、`used_by_user`、`used_by_session_id`；唯一约束 `uk_user_device_key(user_id, key_id)` |
| 16 | `HelloMessage` | `hello_messages` | `from_user_id` FK、`to_user_id` FK、`alice_identity_key`、`alice_ephemeral_key`、`bob_one_time_pre_key`（字段名，DTO 为 `bobOneTimePreKeyId`）；唯一约束 `uk_from_to_user(from_user_id, to_user_id)` |
| 17 | `Session` | `sessions` | 主键 `session_id`（**在类内重新声明 `@Id`，与继承的 `BaseEntity.id` 并存**）、`user_from_id` FK、`user_to_id` FK、`local_identity_key`、`remote_identity_key`、`root_key`、`sending_chain_key`、`receiving_chain_key`、`local_ratchet_key_private`、`remote_ratchet_key_public`、`previous_counter`、`session_state`（ACTIVE/STALE/CLOSED）；**当前无任何 Repository/Service 引用该表** |
| 18 | `UploadFile` | 无 `@Table`（`@Entity(name="UploadFile")`，Hibernate 默认表名 `upload_file`） | `userId`、`name`、`path`、`size`、`type`（IMAGE=1/VIDEO=2/AUDIO=3/DOCUMENT=4/OTHER=5）、`hash` |

时间格式：对外 DTO 时间字段统一 `TimeUtil.formatDateTimeToString(LocalDateTime?)` → `yyyy-MM-dd HH:mm:ss.SSS`；`null` 输出 `1970-01-01 00:00:00.000`。解析兼容 `yyyy-MM-dd HH:mm:ss.SSS`、`yyyy-MM-dd'T'HH:mm:ss.SSS`、`ISO_LOCAL_DATE_TIME`。

---

## 7. 错误码

### 7.1 结构

- `BaseException(exceptionCode: Int = -1, exceptionMessage: String)` 继承 `IllegalStateException`。
- 错误响应：`ResultEntity.error(ex)` → `resultcode=200`、`error_code=exceptionCode`、`result=ErrorEntity(status=exceptionCode, message=exceptionMessage, timestamp, error="", path="/")`。
- 成功时 `error_code=0`（`ResultEntity` 字段默认值），**不存在独立的“0 段”异常包**。

### 7.2 通用（`BaseException` 伴生对象）

| 错误码 | 常量 | 消息 |
|---|---|---|
| 101 | `UNKNOWN_THROWABLE` | 其他异常（附加 Throwable 类名/消息） |
| 102 | `UNKNOWN_EXCEPTION` | 其他异常（附加 Exception 类名/消息） |
| 104 | `NOT_FOUND_EXCEPTION` | 资源未找到异常 |

> 注意：`BaseException` 的 101/102/104 与 `UserException` 的 101/102/104 数值重叠（不同类定义的同号错误码）；`DecryptRequestBodyAdvice` 还使用了未在常量表中定义的 `UserException(110, "未登录或token已过期")`。

### 7.3 分包错误码（9 个包）

| 包（`exception/codeXXX/`） | 范围（源码注释） | 错误码与消息 |
|---|---|---|
| `code100` 用户（`UserException`） | 101–199 | 101 `USER_NOT_EXIST` 用户不存在；102 `USER_NAME_PASSWORD_ERROR` 用户名或密码错误；103 `USER_NAME_PASSWORD_EMPTY` 用户名或密码不能为空；104 `USER_DELETE_ERROR` 用户删除失败；105 `USER_UPDATE_ERROR` 用户更新失败；106 `USER_NAME_ALREADY_EXIST` 用户名已存在；107 `USER_PHONE_ALREADY_EXIST` 手机号已存在；108 `USER_EMAIL_ALREADY_EXIST` 邮箱已存在；109 `USER_NAME_EMPTY` 用户名不能为空；110（内联）未登录或token已过期；111 `FRIEND_REQUEST_NOT_EXIST` 好友请求不存在；112 `FRIEND_REQUEST_ACCEPT_FAILED` 接受好友请求失败；113 `FRIEND_REQUEST_ALREADY_EXIST` 好友请求已经存在；121 `FRIENDSHIP_NOT_EXIST` 不存在好友关系；122 `FRIENDSHIP_ALREADY_EXIST` 已经是好友关系 |
| `code200` 文件（`FileException`） | 201–299 | 201 `FILE_SAVE_FAILED` 文件保存失败；202 `FILE_NOT_FOUND` 文件不存在 |
| `code300` DB（`DBException`） | 301–399 | 301 `DB_SAVE_FAILURE` 数据库保存失败 |
| `code600` 参数（`ParamsException`，sealed） | 601–699 | 603 `ParamsNotValid(params)` 参数无效（message 被改写为 `参数无效:{...}`；`MethodArgumentNotValidException` 也转此码） |
| `code700` 会话（`ConversationException`） | 701–799 | 701 `CONVERSATION_NOT_EXIST` 会话不存在；702 `CONVERSATION_CREATE_FAILED` 会话创建失败；703 `CONVERSATION_UPDATE_FAILED` 会话更新失败；704 `CONVERSATION_DELETE_FAILED` 会话删除失败；705 `CONVERSATION_TYPE_ERROR` 会话类型错误；706 `CONVERSATION_MEMBER_ERROR` 会话成员错误 |
| `code800` STOMP（`STOMPException`） | 801–899 | 801 `STOMP_CONNECT_FAILED` STOMP连接失败；802 `STOMP_CONNECT_TIMEOUT` STOMP连接超时；803 `STOMP_CONNECT_ERROR` STOMP心跳错误；821 `STOMP_SEND_PRIVATE_MESSAGE_FAILED`；822 `STOMP_SEND_ALL_GROUP_MESSAGE_FAILED`；823 `STOMP_SEND_TARGET_GROUP_MESSAGE_FAILED`；824 `STOMP_SEND_PRIVATE_MESSAGE_READ_STATUS_FAILED`；831 `STOMP_PRIVATE_MESSAGE_FORMAT_ERROR`；832 `STOMP_PRIVATE_MESSAGE_READ_STATUS_FORMAT_ERROR` |
| `code900` 群组（`GroupException`） | 901–999 | 901 `GROUP_NOT_EXIST` 群组不存在；902 `GROUP_INFO_NOT_CHANGED` 群组信息未发生变化，无需修改；903 `GROUP_DELETE_FAILED` 群组删除失败；904 `GROUP_FULL` 群组已满；904 `USER_NOT_GROUP_MEMBER` 当前用户不是群组成员（**904 重复**） |
| `code1000` X3DH（`X3DHException`） | 1001–1099 | 1001 `IDENTITY_KEY_NOT_EXIST` 身份密钥不存在；1002 `SIGNED_PRE_KEY_NOT_EXIST` 签名密钥不存在；1003 `ONE_TIME_PRE_KEY_NOT_EXIST` 一次性密钥不存在；1004 `DH_KEY_HEADER_NOT_EXIST` DH密钥不存在；1005 `HELLO_MESSAGE_NOT_EXIST` helloMessage不存在；1006 `FROM_USER_ID_HEADER_NOT_EXIST`；1007 `N_KEY_HEADER_NOT_EXIST`；1008 `PN_KEY_HEADER_NOT_EXIST`；1009 `URL_HEADER_NOT_EXIST`；1010 `TO_USER_ID_HEADER_NOT_EXIST` |
| `code1100` 已读状态（`MessageReadStatusException`） | 1101–1199 | 1101 `MESSAGE_READ_STATUS_NOT_EXIST` 消息已读状态不存在 |

---

## 8. X3DH

### 8.1 接口时序与数据流

```
Alice（客户端）                                  服务端（X3DHApiController / X3DHService）
  │ 1. POST /api/x3dh/push/keys（userId + identityKey + signedPreKey + oneTimePreKeys）
  │────────────────────────────────────────────▶ 保存 key_identity_keys / key_signed_prekeys / key_one_time_prekeys
  │◀──────────────────────────────────────────── X3DHPushKeysDTO{userId,status,message}
  │
  │ 2. POST /api/x3dh/pull/keys（aliceUserId, bobUserId）
  │────────────────────────────────────────────▶ 取 Bob 的 identityKey、signedPreKey、首个未用 oneTimePreKey
  │◀──────────────────────────────────────────── X3DHPullKeysDTO{identityKey, signedPreKey, oneTimePreKey, oneTimePreKeyId}
  │  （Alice 本地用 X25519 计算 X3DH 共享密钥，见客户端 usecase）
  │
  │ 3. POST /api/x3dh/push/alice/hello（aliceUserId, bobUserId, aliceIdentityKey, aliceEphemeralKey, bobOneTimePreKeyId）
  │────────────────────────────────────────────▶ 保存 hello_messages（from=Alice, to=Bob）
  │◀──────────────────────────────────────────── HelloMessageDTO
  │
  │ 4. POST /api/x3dh/pull/alice/hello（aliceUserId, bobUserId）——Bob 侧拉取
  │────────────────────────────────────────────▶ 查询 hello_messages
  │◀──────────────────────────────────────────── HelloMessageDTO（不存在 1005）
```

### 8.2 服务端实现要点

- **push keys**（`createUserKeys`，`@Transactional`）：校验用户存在（`101`）；`IdentityKey(user, publicKey)`（不处理 `is_current` 切换，重复推送可能触发 `uk_public_key` / `uk_current_per_device(user_id, is_current)` 唯一冲突）；`SignedPreKey(user, publicKey)`（DTO 未传 `signature`，默认 `""`）；`OneTimePreKey(keyId, user, publicKey)` 批量保存 `saveAll`（忽略入参 `id`/`userId`）；`status = 1` 当 identityKey/signedPreKey 公钥非空且 oneTimePreKeys 非空，否则 0；`message = "success"`。
- **pull keys**（`queryUserKeys`）：校验 alice/bob 用户存在；返回 **Bob** 的 `identityKey.publicKey`、`signedPreKey.publicKey`、`findFirstEnabled(bobUserId)`（JPQL：`isUsed = FALSE ORDER BY id ASC LIMIT 1`）的 `publicKey` 与 `keyId`。注意：**拉取不会把 one-time prekey 标记为已用**（`isUsed` 未更新）。
- **push hello**（`createHelloMessage`）：校验用户存在 → 保存 `HelloMessage(fromUser=alice, toUser=bob, aliceIdentityKey, aliceEphemeralKey, bobOneTimePreKeyId)`；表有 `uk_from_to_user(from_user_id, to_user_id)`，重复推送会冲突。
- **pull hello**（`queryHelloMessage`）：`findByUserId(fromUserId, toUserId)`，无记录抛 `X3DHException.HELLO_MESSAGE_NOT_EXIST`（1005）。
- 密钥算法辅助（`http/x3dh/`，**业务 Service 未调用，仅测试/工具代码**）：
  - `exchange/ECCExchangeHelper`：`ALGORITHM = "X25519"`，`generateKeyPair()`、`getSharedSecret(privateKey, publicKey)`（`KeyAgreement`）。
  - `exchange/EdDSASignHelper`：`Ed25519` 生成/签名/验签。
  - `sign/ECDSASignHelper`：`EC` + `secp256r1` + `SHA256withECDSA` 生成/签名/验签。
  - `chain/HKDF`：`deriveSecrets(inputKeyMaterial, salt, info?, outputLength)`；`extract` 用 `HmacSHA256`（key=salt，msg=inputKeyMaterial）；`expand` 用 `HmacSHA256`（key=prk，按 `T(prev) + info + counter`，counter 从 1 开始），输出截取到 `outputLength`；`HASH_OUTPUT_SIZE = 32`。
  - `chain/ChainKey`：`MESSAGE_KEY_SEED = byteArrayOf(0x01)`、`CHAIN_KEY_SEED = byteArrayOf(0x02)`；`getBaseMaterial(seed) = HMAC-SHA256(key, seed)`；`getNextChainKey()` 用 0x02，index+1；`getMessageKeys()` 用 0x01 作 IKM，salt `ByteArray(32)`（全 0），info `"WhisperMessageKeys"`，输出 80 字节，`splitArray80(32,32,16)` 得 messageKey/macKey/iv，仅返回 `messageKey`。
  - `user/BaseUser`（`Alice`/`Bob` 继承）：内存生成 identity/signedPreKey 与 100 个 one-time prekey 密钥对（模拟/测试用）。
  - `Utils/KeyUtil`：X25519 裸密钥与 PKCS8/X.509 的转换前缀见 §3.2；`keyToString()` 去掉前缀输出 hex 列表。
- 服务端**没有 Double Ratchet 算法实现**，也没有消息内容 E2E 加解密：`sessions` 表（字段含 `root_key`、`sending_chain_key`、`receiving_chain_key`、`local_ratchet_key_private`、`remote_ratchet_key_public`、`previous_counter`）当前无 Repository/Service 引用；`PrivateMessage` 仅存 `dh_public_key`、`n_key`、`pn_key` 并在 STOMP 帧头透传。
- 客户端对照：`library_crypto` 的 `x3dh/chain/HKDF1.ets`、`ChainKey.ets`、`x3dh/model/MessageKey.ets`、`utils/ECCExchangeUtil.ets`；`library_login` 的 `x3dh/usecase/{GenerateIdentityKey,GenerateSignedPreKey,GenerateOneTimePreKey,PushX3DHKeys}UseCase.ets`；`entry/x3dh/usecase/`（`CalculateAliceX3DHKeyUseCase`、`CalculateBobX3DHKeyUseCase`、`InitAliceDHRatchetUseCase`、`SendDoubleRatchetStepUseCase`、`ReceiveDoubleRatchetStepUseCase`、`PullX3DHKeysUseCase`、`PushAliceHelloUseCase`、`PullAliceHelloUseCase`、`SaveAliceSessionRecordUseCase`、`SaveBobSessionRecordUseCase`、`CreateMessageReadStatusUseCase`、`MarkMessageReadStatusUseCase`）与 `entry/x3dh/repository/{AliceHelloRepository,X3DHPullKeysRepository}.ets`。

---

## 9. 客户端 ↔ 服务端对应关系

| 能力 | 服务端 | 客户端（DarcyHarmonyNext） |
|---|---|---|
| 服务地址 | `server.port=7443`；default profile 启用 SSL（PKCS12），dev/server 关闭 SSL | `library_network/.../HttpHelper.ets`：`DOMAIN_LOCAL = "192.168.0.101:7443"`、`DOMAIN_SERVER = "darcycui.com.cn"`、`BASE_HTTP_URL = http://${DOMAIN}`（RELEASE 为 https） |
| REST URL 常量 | 14 个接口文件 / 44 端点（§4） | `library_network/.../network/http/url/Urls.ets`（22 个 URL，含服务端不存在的 `/api/logout`） |
| 请求/响应 DTO | `domain/dto/**`（`input/`、`conversation/`、`friend/`、`group/`、`media/`、`message/`、`string/`、`user/`、`x3dh/`、`DHKeyExchangeDTO.kt`） | `library_network/.../network/models/request/*`、`network/models/response/*`（含 `Pageable.ets`、`Sort.ets`） |
| 统一响应解析 | `ResultEntity{resultcode,result,error_code,reason}` + `ErrorEntity` | `library_network/.../network/models/HttpResultEntity.ets`、`HttpErrorEntity.ets`、`network/parser/JsonParser.ets` |
| 登录/注册 | `LoginController`、`RegisterController`、`LoginService`、`RegisterService`（BCrypt；密码取客户端 SHA-256 hex） | `library_login/src/main/ets/pages/login/**`、`pages/register/**`（`LoginRepository`/`RegisterRepository` 用 `HashUtil.sha256FromBytesSync` 生成 64 位 hex） |
| JWT | `JwtTokenProvider`（HS512、7 天、`tokenVersion`）、`JwtAuthenticationFilter` | 请求头 `Authorization: Bearer <token>`；`UserDTO.token` 返回即带 `Bearer ` 前缀 |
| HTTP 传输加密 | `TransportCipherAESGCM`（`[Nonce12][密文+Tag]`，AAD `${METHOD}:${URI}`）、`TransportKeyManager`（内存态） | `library_crypto/.../utils/TransportCipherUtil.ets`（`[IV12+密文+Tag16]`、`AADs.ets` 前缀）、`library_network` 请求/响应拦截器 |
| DH 密钥协商 | `DHController` → `DHService`（X25519；`KeyUtil` 前缀） | `library_login/.../dh/usecase/ServerDHExchangeUseCase.ets`、`dh/repository/ServerDHExchangeRepository.ets`；共享密钥存 `library_crypto/.../storage/memory/ServerDHSecretManager.ets` |
| STOMP 连接/收发 | `StompWebsocketConfig`、`StompController`、`STOMPService`、拦截器（§5） | `library_network/.../network/websocket/stomp/StompClient.ets`、`StompDestinations.ets`（5 个常量）；`entry/src/main/ets/pages/main/chat/repository/{ChatSocketRepository,ChatSocketCodec,ChatSocketMapper}.ets` |
| STOMP 加密 | `InDecryptInterceptor`/`OutEncryptInterceptor`（AES-256-GCM，AAD `WS:$url`；`/topic` 不加密） | `library_network/.../stomp/StompCipherUtil.ets`（`buildAad(url) = 'WS:' + stripUrlToPath(url)`） |
| X3DH 密钥交换 | `X3DHApiController` → `X3DHService` → `IdentityKeyService`/`SignedPreKeyService`/`OneTimePreKeyService`/`HelloMessageService` | `library_login` 生成/推送；`entry/src/main/ets/x3dh/usecase/*`（Alice/Bob 计算、Double Ratchet、Hello 收发）、`x3dh/repository/*` |
| 消息内容加密 | 服务端只存储/转发 `content` 与 `dhPublicKey`/`nKey`/`pnKey`，不做内容加解密 | `library_crypto/.../utils/{MessageCipher,MessageContentCipher}.ets`（AAD `/private/{msgId}`） |
| 本地数据库 | MySQL（JPA 实体，§6） | `library_database`（客户端 SQLite，`DarcyIMDatabase` + DAO/实体） |
| 文件上传 | `UploadFileController`（`D:/uploads/image`、SHA-1 去重） | 客户端 `Urls.ets` 未包含 upload/download URL 常量 |

---

## 10. 已知差异与注意事项

### 10.1 已废弃 / 未启用

- `websocket/` 包为**已废弃**旧实现（基于 `javax.websocket` `@ServerEndpoint`）：8 个文件中 6 个整文件被注释（`WebSocketServer`、`SendHelper`、`ActiveCheckHelper`、`WebSocketConfig`、`WsConfigurator`、`TomcatConfiguration`）；`BaseChatEntity`、`StrChatEntity` 未被注释但无引用。活跃实现是 `websocket_stomp/`。
- Flyway：dev/server 显式 `enabled: false`，main 未配置（实际激活 dev）；`db/migration/V1.0.001`、`V1.0.002` 不会执行。`db_init.sql` 全部注释，无种子数据；建表依赖 `hibernate.ddl-auto: update`。
- `brokerChannel` 上的 `OutEncryptInterceptor` 被注释 → `/topic/**` 群消息广播不加密；`clientOutboundChannel` 上仍启用，但仅对 `destination.startsWith("/queue/message")` 加密（因此 `/queue/message` 与 `/queue/message/read` 都会加密）。
- `TransportKeyManager`：仅内存缓存（DB 回查注释、`InUserInterceptor` 中 `DISCONNECT` 删除密钥的代码注释）；服务重启丢失传输密钥，需要重新登录触发 DH 交换。
- `/api/list/images`：`TODO("Not yet implemented")`，运行时抛异常返回 `102`。
- `sessions` 表与 X3DH 辅助类（`HKDF`、`ChainKey`、`EdDSASignHelper`、`ECDSASignHelper`、`Alice`/`Bob`）未被业务 Service 使用（仅测试/预留）；服务端无 Double Ratchet 与消息内容 E2E。

### 10.2 协议与接口注意

- `SecurityConfig` 对 `/api/**` 全放行：任何未登录请求都可到达 Controller；`@Encrypted` 接口依赖 `DecryptRequestBodyAdvice` 校验 token（无 token → `UserException(110, ...)`），非加密接口（登录/注册/DH）本身无需 token；`EncryptResponseBodyAdvice` 在无 token 时不加密、返回明文。
- 免加密白名单（`EncryptResponseBodyAdvice.noNeedEncryptList`）：`/api/login`、`/api/register`、`/api/transport/dh/exchange`。
- AAD 规则无 `HTTP:` 前缀：请求解密 `${METHOD}:${requestURI}`（`DecryptRequestBodyAdvice.kt:79`）、响应加密 `${METHOD}:${uri.path}`（`EncryptResponseBodyAdvice.kt:96`）、STOMP `WS:${url}`。
- `GroupMessage` 两个端点（`/api/group-messages/send`、`/api/group-messages/query/page`）用 `@RequestParam` 而非 `@RequestBody`；且 `GroupMessageController.sendMessage` 把 `params.receiverId` 当 `groupId` 传给 Service。
- `GroupMessageController` 的 `validateConversationId`/`validateGroupId`/`validateUserId` 为未使用私有方法。
- `GroupService.inviteToGroup` 加群成员时 `role = MemberRole.OWNER`（被邀请人拿到 Owner 角色）；`GroupInviteService.createGroupInvite` 默认 `status = ACCEPTED`。
- `PrivateMessageQueryRequestDTO` 的 `page`/`size` 使用 `@NotBlank` 注解（Int 字段注解误用，实际不生效）。
- 分页页码约定不一致：`/api/private-messages/query/page`（0 开始，且返回 `content` 被 `reversed()`）、`/api/group-messages/query/page`（0 开始）、`/api/message/read/receiver/pull/offline`（客户端 1 开始，服务端减 1；size 限制 1..100 否则 50）。
- `UserService.updateUser(userId, dto)` 只更新 `username`，其余字段忽略。
- `FriendshipService.deleteFriendship` 以删除计数判断成功（要求 friendship/friendRequest/hello/readStatus 删除数 > 0，privateMessage/conversation >= 0）。
- `X3DHPullKeysDTO`：服务端 `pull/keys` 不消耗 one-time prekey（未置 `isUsed`）；`push/keys` 不做 `is_current` 切换，重复推送可能触发唯一约束冲突。
- `IX3DHApi` 各方法参数只有 `@RequestBody`、未加 `@Valid`（X3DH 请求 DTO 上的校验注解不会触发）。
- `UploadFileController` 标了 `@Encrypted`，但上传是 `multipart/form-data`；`DecryptRequestBodyAdvice` 未对 multipart 做特殊处理，上传接口在真实客户端（不走请求体 hex 加密）下的行为需联调确认。下载 `GET /api/download/image/{fileName}` 无请求体，但响应受 `@Encrypted` 影响（有效 token 时会被加密，且返回 `ResponseEntity<Resource>` 与加密 Advice 的字符串输出预期不一致，需联调确认）。
- `SignedPreKey` 的 `uk_user_device_key` 唯一约束引用列 `key_id`，但实体未声明 `keyId` 字段（`ddl-auto: update` 建表时需留意）。
- 错误码冲突：`BaseException` 的 101/102/104 与 `UserException` 同号；`GroupException` 中 904 被 `GROUP_FULL` 与 `USER_NOT_GROUP_MEMBER` 共用；`DecryptRequestBodyAdvice` 的 `UserException(110, ...)` 无 companion 常量。
- `JwtTokenProvider` 的 `JWT_SECRET` 硬编码在源码（HS512）；登录/注册每次使 `jwtTokenVersion+1`，旧 token 失效（多端登录会互相挤掉）。
- `JsonAccessDeniedHandler`（403）返回 `ResultEntity.success(ErrorEntity)`（`error_code=0`），与常规错误响应不一致；`JsonAuthenticationEntryPoint`（401）返回裸 `ErrorEntity`（无 `ResultEntity` 包装）。
- `upload.path.image = D:/uploads/image` 为 Windows 绝对路径（dev/server profile 相同），非 Windows 环境需改配置。
- `UploadFile` 无 `@Table`（表名默认 `upload_file`），`Session` 在类内又声明 `@Id sessionId` 与 `BaseEntity.id` 并存（实体定义本身有疑点，当前无引用）。
- `WebMvcConfig` 强制 Jackson `supportedMediaTypes = application/json;charset=UTF-8`；响应序列化字段顺序由 fastjson2 `ResultEntity` 的 `@JSONField(ordinal)` 决定（`resultcode → result → error_code → reason`）。
- 服务端无健康检查/actuator 端点。

### 10.3 客户端侧差异（对接时注意）

- `Urls.ets` 共 22 个 URL（登录/登出/注册/DH/删除用户/搜索好友/好友请求创建+查询 from/to+接受/好友列表+删除/会话列表+创建/私聊分页/X3DH 4 接口/已读 3 接口）；服务端 44 端点中大量接口（用户查询/更新/删除、群组、群邀请、群消息、上传下载、好友请求 reject/ignore 等）客户端未接入。
- `Urls.ets` 的 `LOGOUT_URL = .../api/logout` 在服务端**不存在**（Service 层无 logout 端点）。
- `StompDestinations.ets` 只有 5 个常量：`/app/sendPrivateMessage`、`/app/markMessageRead`、`/user/queue/message`、`/topic/message`、`/user/queue/message/read`；没有服务端的 `/app/sendAllGroupMessage`、`/app/sendTargetGroupMessage`、`/topic/group/message/{id}`。
- 客户端登录/注册提交 `password = SHA-256(原始密码)` 的 64 位十六进制字符串（`LoginRepository`/`RegisterRepository` 用 `HashUtil.sha256FromBytesSync`）；服务端 `RegisterRequestDTO.password` 校验 `@Size(min=64,max=64)` 与此对应，服务端再做 BCrypt 存储与比对。
- 客户端 `HttpHelper` 调试默认 `http://192.168.0.101:7443`（`BASE_HTTP_URL_TEST`），与服务端 dev profile `ssl.enabled: false` 对应；release 地址 `https://darcycui.com.cn` 对应 default profile 的 SSL 7443（需反向代理/端口映射）。
- 客户端 STOMP 连接超时 30000ms、Receipt 超时 10000ms、心跳 10000/10000ms；服务端仅对 SockJS 端点设置 10s 心跳，原生 `/stomp-ws` 未显式配置服务端心跳。
- 客户端 `entry/pages/main/chat` 链路（`ChatEntryPage` → `ChatEntryViewModel` → `ChatSocketRepository`/`ChatSocketCodec`/`ChatSocketMapper`）只使用了服务端单聊与已读两个 `@MessageMapping`，`/topic/message` 仅订阅不处理业务。

---

## 11. 关键源码文件索引

服务端包根：`src/main/kotlin/com/darcy/kotlin/server/demowebsocket/`

| 主题 | 文件 |
|---|---|
| 入口 / 构建配置 | `DemoWebsocketApplication.kt`；根 `build.gradle.kts`、`settings.gradle.kts`、`gradle.properties` |
| 配置 | `src/main/resources/application.yaml`、`application-dev.yaml`、`application-server.yaml`、`application.properties`、`logback-spring.xml`、`db/db_init.sql`、`db/migration/*.sql` |
| API 定义（14） | `api/IConversationApi.kt`、`api/IDHApi.kt`、`api/IFriendRequestApi.kt`、`api/IFriendshipApi.kt`、`api/IGroupApi.kt`、`api/IGroupInviteApi.kt`、`api/ILoginApi.kt`、`api/IMessageReadApi.kt`、`api/IPrivateMessageApi.kt`、`api/IRegisterApi.kt`、`api/IUploadFileApi.kt`、`api/IUserApi.kt`、`api/x3dh/IX3DHApi.kt`、`IGroupMessageApi.kt` |
| Controller（14） | `http/controller/{Conversation,DH,FriendRequest,Friendship,Group,GroupInvite,GroupMessage,Login,MessageRead,PrivateMessage,Register,UploadFile,User,X3DHApi}Controller.kt` |
| 事务与业务核心 | `http/service/LoginService.kt`、`RegisterService.kt`、`UserService.kt`、`ConversationService.kt`、`FriendRequestService.kt`、`FriendshipService.kt`、`PrivateMessageService.kt`、`MessageReadStatusService.kt`、`GroupService.kt`、`GroupMemberService.kt`、`GroupInviteService.kt`、`GroupMessageService.kt`、`UploadFileService.kt`、`DHService.kt`、`X3DHService.kt`、`IdentityKeyService.kt`、`SignedPreKeyService.kt`、`OneTimePreKeyService.kt`、`HelloMessageService.kt`、`DeviceService.kt`、`CustomUserDetailsService.kt` |
| 响应/异常/加解密链 | `config/advice/UnifiedResponseAdvice.kt`、`GlobalExceptionAdvice.kt`、`EncryptResponseBodyAdvice.kt`、`DecryptRequestBodyAdvice.kt`；`config/aop/ControllerLoggingAspect.kt`；`config/filter/RequestBodyCachingFilter.kt`；`config/WebMvcConfig.kt` |
| 安全/JWT | `config/secure/SecurityConfig.kt`、`config/jwt/{JwtTokenProvider,JwtAuthenticationFilter,JsonAuthenticationEntryPoint,JsonAccessDeniedHandler}.kt`、`utils/{TokenUtil,PasswordUtil}.kt` |
| 传输加密 | `crypto/annotation/Encrypted.kt`、`crypto/transport/{ITransportCipher,TransportKeyManager}.kt`、`crypto/transport/impl/{TransportCipherAESGCM,TransportCipherChaCha20}.kt`、`crypto/transport/websocket/WebsocketCrypto.kt`、`utils/{HexUtil,KeyUtil,EncryptUtil,HashUtil,JsonUtil}.kt` |
| STOMP | `websocket_stomp/config/StompWebsocketConfig.kt`、`websocket_stomp/api/IStomp.kt`、`websocket_stomp/controller/StompController.kt`、`websocket_stomp/service/STOMPService.kt`、`websocket_stomp/interceptor/handshake/StompHandshakeInterceptor.kt`、`websocket_stomp/interceptor/in/{InUserInterceptor,InReceiptInterceptor,InDecryptInterceptor,UserNamePrincipal}.kt`、`websocket_stomp/interceptor/out/OutEncryptInterceptor.kt`、`websocket_stomp/exception/{WebSocketExceptionDecorator,ExceptionChecker}.kt` |
| 数据模型 | `domain/table/BaseEntity.kt`；`domain/table/user/User.kt`；`conversation/Conversation.kt`；`friend/{FriendRequest,Friendship}.kt`；`group/{Group,GroupMember,GroupInvite}.kt`；`message/{PrivateMessage,GroupMessage,MessageReadStatus}.kt`；`device/Device.kt`；`dh/DHKeyExchange.kt`；`x3dh/{IdentityKey,SignedPreKey,OneTimePreKey,HelloMessage,Session}.kt`；`media/UploadFile.kt` |
| DTO | `domain/dto/**`（`input/*`、`conversation/*`、`friend/*`、`group/*`、`media/*`、`message/*`、`string/*`、`user/*`、`x3dh/*`、`DHKeyExchangeDTO.kt`） |
| 响应/错误码 | `domain/ResultEntity.kt`、`domain/error/ErrorEntity.kt`、`exception/BaseException.kt`、`exception/code100/UserException.kt`、`code200/FileException.kt`、`code300/DBException.kt`、`code600/ParamsException.kt`、`code700/ConversationException.kt`、`code800/STOMPException.kt`、`code900/GroupException.kt`、`code1000/X3DHException.kt`、`code1100/MessageReadStatusException.kt` |
| X3DH 辅助 | `http/x3dh/chain/{HKDF,ChainKey}.kt`、`http/x3dh/exchange/{ECCExchangeHelper,EdDSASignHelper}.kt`、`http/x3dh/sign/ECDSASignHelper.kt`、`http/x3dh/user/{BaseUser,IUser,Alice,Bob}.kt` |
| 工具 | `utils/{UUIdGenerator,TimeUtil,RandomUtil,JsonUtil,PasswordUtil,TokenUtil,HashUtil,HexUtil,KeyUtil,EncryptUtil}.kt`；`log/{Logger,CustomLevelColorConverter,ColoredMessageConverter}.kt` |
| 已废弃 | `websocket/**`（6 个整文件注释，2 个未引用数据类） |
| 测试（26 个 .kt） | `src/test/kotlin/**`（LoginTests、RegisterTests、JWTTests、X3DHTests、TransportTests、PrivateMessageTests、GroupMessageTests、MessageReadStatusTests 等；部分继承 `WebSocketBase` 需运行中的 MySQL） |
