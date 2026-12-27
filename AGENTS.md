# AGENTS.md - DarcyHarmonyNext 项目指南

> 鸿蒙 Next API 示例集合（bundleName: `com.darcy.harmonys`，versionName 1.0.3），演示 HarmonyOS Next 的各种 API 与开发模式。纯本地 DevEco Studio 构建，无 CI/CD。绝大多数页面文件与注释均为中文。姊妹文件 `CLAUDE.md` 聚焦"大图景 + 干活路径"，细节以本文件为准，改动注意同步。

## 1. 技术栈和框架

| 分类 | 技术                                                                                                                                                                                                                         |
|---|----------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------|
| 平台 | HarmonyOS NEXT，Stage 模型，compatible/target SDK 5.0.5 (API 17)，编译 SDK 6.1.1 (24)                                                                                                                                             |
| 语言 | ArkTS（TypeScript 子集）+ ArkUI 声明式 UI；C++（N-API 原生层）                                                                                                                                                                          |
| 构建 | hvigor（appTasks 插件，入口 `hvigorfile.ts`），hvigor 6.24.4 / 工具链 6.1.1.125                                                                                                                                                       |
| 包管理 | ohpm（模块间用 `file:../xxx` 源码依赖）                                                                                                                                                                                              |
| IDE | DevEco Studio（工程未提交 `hvigorw` 包装脚本，日常在 IDE 中 Run 构建/安装调试）                                                                                                                                                                  |
| 状态管理 | V1：已废弃（仅存量演示页面使用），新增页面统一使用 V2 `@State/@Prop/@Link/@Provide/@Consume/@Observed/@ObjectLink/@Watch/LocalStorage/AppStorage/PersistentStorage`；V2：`@ObservedV2/@Trace/@Local/@Param/@Once/@Event/@Provider/@Consumer/@Monitor/@Computed` |
| 架构模式 | MVI（Model-View-Intent）：View(@ComponentV2) → ViewModel(@ObservedV2) → UseCase → Repository → Reducer → State；基类在 `static_library_common/base/mvvm/`（见 §3、§6、§7）                                                                                                                                                                                     |
| 原生集成 | N-API（`library_napi`，CMake 编译 C++ 为 .so）                                                                                                                                                                                   |
| 测试 | `@ohos/hypium` 1.0.18 + `@ohos/hamock` 1.0.0                                                                                                                                                                               |
| C++ 静态分析 | `.clang-tidy` / `.clangd`（检查项见 §5）                                                                                                                                                                                         |

## 2. 目录结构与各目录职责

```
DarcyHarmonyNext/
├── AppScope/              # 应用级配置（app.json5：bundleName/版本/图标/应用名）
├── entry/                 # 主 HAP（入口；115 个 @Entry 页面 / 227 个 .ets）
├── static_library_common/ # HAR 公共底座（MVI 基类、工具类、BaseUIAbility/BaseAbilityState）
├── shared_library_context/# HSP 动态库（共享上下文/资源，packageType: InterfaceHar）
├── library_camera/        # HAR 相机（SaveButton 安全控件拍照）
├── library_napi/          # HAR（N-API C++ 原生调用）
├── library_network/       # HAR 网络（HTTP/证书锁定/拦截器/WebSocket/STOMP/DTO 模型）
├── library_crypto/        # HAR 加解密（AES-256-GCM/X25519/HKDF/X3DH 链密钥）
├── library_login/         # HAR 登录注册 + X3DH 密钥生成（MVI）
├── library_database/      # HAR 关系型数据库（SQLite + DAO）
├── HarmonyNext/           # 学习笔记文档（17 篇 markdown，改代码前先查对应笔记）
├── image/                 # 图片素材（README 用）
├── hvigor/ hvigorfile.ts  # hvigor 构建配置
├── oh_modules/            # ohpm 安装目录（自动生成）
├── build-profile.json5    # 根构建配置：签名、product、模块列表
├── oh-package.json5       # 根依赖（devDeps: hypium/hamock）
└── .pi/                   # pi 编码助手技能（skills）
```

### 依赖关系（禁止反向依赖，防止循环）

```
entry → static_library_common, shared_library_context, library_camera, library_napi,
        library_network, library_crypto, library_login, library_database
library_login → static_library_common, library_network, library_crypto, library_database
library_network → static_library_common, library_crypto
library_crypto / library_camera / library_napi / library_database → static_library_common
shared_library_context / static_library_common → 无依赖
```

- 模块间引用用 `import { X } from '模块名'`（barrel 导出）或显式深路径 `'static_library_common/src/main/ets/utils/xxx'`。
- 新增依赖方式：目标模块 `oh-package.json5` 的 `dependencies` 加 `"模块名": "file:../模块目录"`，然后执行安装依赖命令： ohpm install。

## 3. 核心模块/文件及其作用

### 应用入口与生命周期

| 文件 | 作用                                                                                                                                                                       |
|---|--------------------------------------------------------------------------------------------------------------------------------------------------------------------------|
| `AppScope/app.json5` | 应用级配置（bundleName、versionCode 1000003、图标/名称）                                                                                                                              |
| `entry/src/main/ets/abilitystage/EntryAbilityStage.ets` | AbilityStage，继承 `BaseAbilityState`；在 `onStageCreate()` 中调 `InitCommon.init(context, isDebug)` 和 `HttpCertHelper.initSelfCert(context)`                                   |
| `entry/src/main/ets/entryability/EntryAbility.ets` | 主 Ability，继承 `BaseUIAbility`；实现 `getInitPageName()`（返回 `PAGE_HOME`，即 HomePage 启动页）和 `getLocalStorage()`；演示 want 参数解析、eventHub、LocalStorage/AppStorage/PersistentStorage/Environment 用法 |
| `entry/src/main/ets/pages/HomePage.ets` | 启动页：`@Provider('HomePathStack')` 根导航栈的提供者，`aboutToAppear` 自动跳转登录页 `PAGE_LOGIN` |
| `entry/src/main/ets/pages/Index.ets` | 主页面：`Navigation` 包裹 `Tabs`（3 个 Tab = ConversationListPage / ContactPage / MinePage），通过 `@Consumer('HomePathStack')` 复用根导航栈 |
| `entry/src/main/ets/pages/StartPage.ets` | 演示菜单（41 个入口），遍历 `pageNameArray: ItemBean[]` 渲染按钮，从 MinePage 进入 |

### static_library_common（公共底座，barrel 文件 `Index.ets`）

- **日志**：`Log`（应用侧）/ `HiLog`（系统侧，hdc 可查）；`InitCommon.init()` 在 AbilityStage/Ability 的 `onCreate` 调用一次，设置全局 Context 与日志开关。
- **路由**：`NavigationUtil`（新 Navigation），禁止使用 `RouterHelper`（旧 Router）已废弃 见 §6。
- **工具类**：`ToastUtil`、`AbilityUtil`、`Contexts`、`FileUtil`、`ArrayUtil`、`HashUtil`、`HexUtil`、`Base64Util`、`ObjectUtil`、`UUIDUtil`、`ErrorUtil`、`Functions`、`BasicDataSource`（LazyForEach 数据源基类）。
- **Ability 基类**：`BaseUIAbility`（抽象基类，模板化生命周期日志 + WindowStage 事件监听；子类须实现 `getInitPageName()`/`getLocalStorage()`）、`BaseAbilityState`（AbilityStage 基类，子类实现 `onStageCreate()`）。
- **MVI 基类**（`base/mvvm/`）：`IIntent`、`IReducer`、`IState`、`ScreenState`/`ScreenPhase`（加载态）、`BaseViewModel`（@ObservedV2 + @Trace）、`BaseUseCase`（含 `NoParamUseCase`）、`BaseRepository`/`ResponseHolder`；entry 的 TodoList、pages/main/* 与 library_login 的 Login/Register 均基于此套基类。
- **演示组件**：`StaticMainPage`、`StaticInnerPage`（验证 HAR 组件跨模块引用）。

### library_network（网络库）

- `network/http/HttpHelper.ets`：`BASE_HTTP_URL`、`doGet`、`doPost` 封装；接口 URL 集中在 `network/http/url/Urls.ets`（`UrlUtil` 负责 URL 截取）。
- `network/http/interceptor/`：`HttpInterceptorManager` + 请求拦截实现（`TokenRequestImpl`/`EncryptRequestImpl`/`LogRequestImpl`）与响应拦截实现（`DecryptResponseImpl`/`NeedAuthResponseImpl`/`LogResponseImpl`）。
- `network/http/ssl/HttpCertHelper.ets`：自签名证书初始化（`initSelfCert`），证书锁定见 `HttpsCertPinPage`。
- `network/websocket/`：`WebSocket.ets` + `Heartbeat.ets`（连接与心跳）、`server/Websockets.ets`、`stomp/StompClient.ets` + `StompFrame.ets`（STOMP 协议）、`stomp/StompDestinations.ets`（服务端目的地址常量）、`stomp/StompCipherUtil.ets`（帧体 AES-256-GCM 加解密，AAD 前缀 `WS:` 取帧头 url）；`utils/StompTimeUtil.ets`（服务端 `yyyy-MM-dd HH:mm:ss.SSS` 时间格式化/解析/入库归一化）。
- `network/parser/JsonParser.ets`：JSON 解析封装；`storage/memory/TokenManager.ets`：内存 Token 管理。
- `network/models/`：请求 DTO（Login/Register/Conversation/Friend/X3DH 等 20+）与响应实体（Pageable、Sort 等）；`models/MessageBean.ets` 为聊天消息模型。

### `library_camera`：调用相机拍照
  - `CameraHelper`、`CameraComponent`、`GlobalCameraContext`、`PermissionUtils`（拍照用 `SaveButton` 安全控件保存）。
  - 页面 `pages/camera/CameraEntryPage.ets`，路由名 `pages/static/camera/CameraEntryPage`（见库内 `router_map.json`）。
### `library_napi`：NApi调用示例
  - TS 侧 `ets/napi/NApis.ets`（JS↔C++ 桥）、`ets/lib_napiability/LibNapiAbility.ets`、`ets/pages/NApiPage.ets`；
  - C++ 侧 `src/main/cpp/`（`napi_init.cpp`、`NativeEntry.cpp`、`ArkUI*Node.h` 自定义 ArkUI 节点渲染）；
  - `CMakeLists.txt` 编 `library_napi.so`。
### `shared_library_context`：HSP 示例
  - `components/SharedMainPage.ets`（@Component）、`pages/SharedIndex.ets`（@Entry 测试页）、`pages/SharedInnerPage.ets`（Navigation 路由页，路由名 `pages/shared/context/SharedInnerPage`）。
  - `resource/ContextResourceManager.ets`（跨模块资源获取）、`utils/Calc.ets`（barrel 导出的 add 函数）。
### `library_crypto`：加解密 HAR。
  - `utils/TransportCipherUtil.ets`（AES-256-GCM 传输加解密，格式 `[IV(12B)+密文+AuthTag(16B)]`，用于请求/响应外层加密）。
  - `utils/MessageCipher.ets`（AES-256-GCM + HMAC-SHA256 消息加解密，格式 `[HMAC(32B)+AES-GCM 密文]`）。
  - `utils/MessageContentCipher.ets`（E2E 消息内容加解密，AAD 为 `/private/{msgId}`，基于 `MessageCipher` 与 Double Ratchet 派生的 `MessageKey`）。
  - `utils/ECCExchangeUtil.ets`（X25519 密钥对生成/编解码/DH 协商）、`utils/KeyUtil.ets`、`utils/EncryptUtil.ets`（字节拼接/分割等辅助）。
  - `x3dh/chain/HKDF1.ets`（HKDF-SHA256）、`x3dh/chain/ChainKey.ets`、`x3dh/model/MessageKey.ets`；`aead/AADs.ets`（HTTP 方法 AAD 前缀）。
  - `storage/memory/ServerDHSecretManager.ets`（服务器端 DH 密钥管理）。
### `library_login`：登录注册 HAR（MVI 架构）。
  - 页面 `pages/login/LoginPage.ets`、`pages/register/RegisterPage.ets`，均按 MVI 分层（intent/state/reducer/usecase/repository/viewmodel）；路由名 `pages/static/login/LoginPage`、`pages/static/login/RegisterPage`。
  - barrel 导出 `LoginViewModelV2`/`RegisterViewModelV2`/`ServerDHExchangeRepository`/`ServerDHExchangeUseCase`、X3DH 密钥生成 UseCase（`GenerateIdentityKey`/`GenerateSignedPreKey`/`GenerateOneTimePreKey`/`PushX3DHKeys`）、`UserManager`、`AppInfo`。
  - `abilitystage/LoginAbilityStage.ets` 初始化 Context/日志/自签名证书；依赖 `library_network`（HTTP）、`library_crypto`（DH）、`library_database`（密钥/会话存储）。
### `library_database`：关系型数据库 HAR（relationalStore）。
  - `database/DarcyIMDatabase.ets`：`DarcyIMDatabase.getInstance(context)` 获取实例，再 `getXXXDao()` 获取 DAO。
  - `database/daos/`：`ConversationDao`、`FriendshipUserDao`、`IdentityKeyDao`、`MessageReadStatusDao`、`OneTimePreKeyDao`、`PrivateMessageDao`、`SessionRecordDao`、`SignedPreKeyDao`、`SkippedMessageKeyDao`。
  - `database/tables/`：`ConversationEntity`、`FriendshipEntity`、`IdentityKeyEntity`、`MessageReadStatusEntity`、`OneTimePreKeyEntity`、`PrivateMessageEntity`、`SessionRecordEntity`、`SignedPreKeyEntity`、`SkippedMessageKeyEntity`、`UserEntity`。

### entry 关键目录

- `pages/PageName.ets`：124 个页面名常量（`export let PAGE_XXX = "pages/..."`，新增页面必加）。
- `pages/` 下分类：`entry/status/`（V1 状态管理）、`entry/statusv2/`（V2）、`entry/render_control/`（渲染控制）、`entry/freeze/`（组件冻结）、`entry/custom/`（自定义组件/Builder/样式/modifier）、`entry/thread/`（TaskPool/Worker）、`entry/http/`、`entry/file/`、`entry/sp/`（偏好/键值）、`entry/database/`（关系型数据库）、`entry/background_task/`、`entry/animate/`、`entry/basepage/`、`entry/list/`、`entry/emit/`、`entry/event/`、`entry/mvvm/`、`entry/napi/`、`entry/har_hsp/`、`entry/preview/`、`entry/promise/`、`entry/want/` 等；`pages/main/` 为 IM 主功能（conversation/chat/contact/mine，均 MVI），详见 §7.2。
- `models/`：`IBean`/`IUIBean` 基础接口；`models/ui/im/`（`AddFriendBean`、`ChatItem`、`ChatListItemBean`、`FriendsItemBean`、`UserItemBean`）；`models/ui/learn/`（`ArticleBean`、`HomeItemBean`、`ItemBean`、`LearnPages`、`MessageBean`、`StudentBean`、`ThingsBean`、`TodoListBean`）。
- `repository/TodoListRepository.ets`；`utils/`（`AppInfoUtil`、`ResourceUtil`）；`workers/AddWorker.ets`（Worker 线程，登记在 entry build-profile `sourceOption.workers`）；`event/EventName.ets`（eventHub 事件名 `EntryEvent`）；`learn/`（泛型/类/`unittest/PromiseAndAsyncWait` 示例）。
- `x3dh/`：`repository/`（`AliceHelloRepository`、`X3DHPullKeysRepository`）+ `usecase/`（Alice/Bob X3DH 密钥计算、Double Ratchet 收发步进、Hello/Keys 拉取推送、会话记录保存、消息已读状态）。
- `otherability/`：`HomeAbility`、`OtherAbility`、`LongTaskAbility`（backgroundModes: dataTransfer）、`LongTaskDetailAbility`；`extension_ability/`：`EntryWorkSchedulerExtensionAbility`（workScheduler）、`EntryBackupAbility`（backup）。HAR/HSP 中的 UIAbility 需在 entry 的 `module.json5` 中登记。
- 注：`storage/keyvalue/` 目录当前为空；数据库 DAO 已迁移至 `library_database`。

### 路由配置

- 路由配置文件 `entry/src/main/resources/base/profile/router_map.json`：Navigation 命名路由映射（`buildFunction: "NavigationBuilder"`），当前注册 20 条（全量清单见 §7.5）。
- 新增的 Navigation 目标页面必须在 `router_map.json` 配置，禁止使用 Router 路由；仍走旧 Router 的存量页面无需注册。
- 各库模块的 `router_map.json` 只用于库内页面（library_login/library_camera/shared_library_context/static_library_common 各 1~2 条）。
- 注意：路由名可以与文件路径不同，例如 library_login 的文件 `pages/login/LoginPage.ets` 注册名为 `pages/static/login/LoginPage`。

## 4. 构建、测试、lint 命令

工程未提交 `hvigorw` 包装脚本，日常构建/安装/调试在 DevEco Studio 中点击 Run 完成。CLI 构建需已安装 hvigor（DevEco 自带），在项目根目录执行：

```bash
# 构建主应用 HAP（entry）
hvigorw assembleHap --mode module -p product=default -p buildMode=debug

# 构建 HAR 静态库 / HSP 动态库
hvigorw assembleHar --mode module -p product=default -p buildMode=debug

# 清理
hvigorw clean

# 安装依赖
ohpm install
```

- **测试**：框架 hypium 1.0.18 + hamock 1.0.0（根 `oh-package.json5` devDependencies）。本地单元测试在 `src/test/`（entry 最全面：`LocalUnit.test.ets` 汇总 suite，覆盖 Promise/AsyncWait/ThreadPool/Worker 等），仪器化测试在 `src/ohosTest/`（`List.test.ets` 聚合 `Ability.test.ets`）。各模块均含 `src/test` 与 `src/ohosTest` 目录（HAR 的仪器化测试须经宿主 HAP 执行）。测试在 DevEco Studio 内运行（无 CLI 单测入口）；`entry/build-profile.json5` 的 targets 含 `ohosTest`。
  - **本地单测环境限制**：`cryptoFramework` 等系统 API 在本地单测（src/test）中是桩实现（密钥生成返回非空对象但 getEncoded/generateSecret/cipher.update 返回空），加解密类代码必须在模拟器/真机上用仪器化测试验证。
  - **HAR 无法独立跑仪器化测试**：HAR 模块的 `@ohosTest` 目标只是打包 test 版 HAR（无 HAP 可安装），HAR 代码的仪器化测试须经宿主 HAP（entry）执行。
  - **测试归库 + 宿主聚合模式**（library_crypto 采用）：测试源码放在被测库 `library_crypto/src/ohosTest/ets/test/`（TransportCipherUtil 15 例 + ECCExchangeUtil 10 例 + MessageCipher 19 例，测试文件名仍沿用 TransformCryptoUtil.test），宿主 `entry/src/ohosTest/ets/test/List.test.ets` 通过 `import xxx from 'library_crypto/src/ohosTest/ets/test/Xxx.test'` 聚合执行。注意：库内测试文件自身不能 `import 'library_crypto'` 自引用（类型退化为 any，ArkTS 报 arkts-no-any-unknown），必须用相对路径 `../../../main/ets/...` 导入被测类。
  - **CLI 跑仪器化测试**（需模拟器/真机在线）：`hvigorw assembleHap -p module=entry@ohosTest` → hdc 依次安装 `shared_library_context-*.hsp`（HSP 依赖）→ `entry-default-signed.hap` → `entry-ohosTest-signed.hap` → `hdc shell aa test -b com.darcy.harmonys -m entry_test -s unittest OpenHarmonyTestRunner -w 120`。
- **C++ lint**：`.clang-tidy`/`.clangd` 对 `library_napi/src/main/cpp/` 启用静态分析（clangd 的 UnusedIncludes/UnusedFunctions 为 Strict/Check）。检查项：`misc-napi-module-name`、`misc-napi-macro-module-name`、`readability-system-capabilities`、`capi-version-validation`、`misc-unused-*`、`modernize-use-auto` 等。无 JS/TS lint（无 eslint/tslint 配置）。
- **签名**：构建依赖根 `build-profile.json5` 中的签名配置（见 §5）。

## 5. 关键依赖和配置

- **ohpm 依赖**：根 devDeps 仅 `@ohos/hypium 1.0.18`、`@ohos/hamock 1.0.0`；模块间全部为 `file:` 源码依赖（见 §2 依赖图）。`library_napi` 额外依赖本地 so 接口包 `"liblibrary_napi.so": "file:./src/main/cpp/types/library_napi"`。
- **N-API 原生依赖**：`CMakeLists.txt` 链接 `libace_napi.z.so` 和 `libace_ndk.z.so`；ABI 过滤 `arm64-v8a`、`x86_64`（entry 与 library_napi 的 `externalNativeOptions.abiFilters`）。
- **签名配置**（根 `build-profile.json5` → `signingConfigs.build`）：本地 `.p12` 密钥库 + debug `.p7b` profile + `.cer` 证书，路径为 `C:/Users/DarcyCH/Documents/KMPHarmony/keystore/` 绝对路径，算法 `SHA256withECDSA`，alias `darcy`。**其他开发者需替换为自己的签名配置**。
- **权限**（entry `module.json5`）：`ohos.permission.INTERNET`（always）、`ohos.permission.CAMERA`（inuse，EntryAbility）、`ohos.permission.KEEP_BACKGROUND_RUNNING`（inuse，LongTaskAbility）。受限权限 `READ_IMAGEVIDEO`/`WRITE_IMAGEVIDEO` 已注释（需华为官网单独申请）。
- **混淆**：`static_library_common` release 启用混淆（`obfuscation-rules.txt` + `consumer-rules.txt`）；entry release 启用（`obfuscation-rules.txt`）；library_napi release 关闭混淆但 strip 原生调试符号；其余库可选。
- **编译产物**：`static_library_common` 通过 module metadata `UseTsHar: true` 产出 TS 版 HAR。
- **product 配置**：唯一 product `default`（compatible/target 5.0.5(17)），buildMode 有 debug/release。`shared_library_context` 为 HSP（`packageType: InterfaceHar`），构建产物随 entry 一起打包进应用。
- **mock**：`entry/src/mock/`、`library_napi/src/mock/` 提供 Preview 模拟数据（`mock-config.json5`）。

## 6. 开发流程和注意事项

### 两套路由机制并存（最容易踩的坑）

同一工程内两套跳转，新页面按目标页面形态选择：

- **新 Navigation（推荐，所有新增代码）**：`NavigationUtil.startPage(pathStack, url, params?, replace?, single?)` → `pushDestination`；目标页在模块 `router_map.json` 注册。
- **旧 Router（仅存量）**：`RouterHelper.startPage(context, url, params?)` 封装 `@ohos.router`（需传入 `UIContext`），只允许已有页面继续使用。
- **根导航栈**：`HomePage` 用 `@Provider('HomePathStack')` 提供，各页面（含 library_login）用 `@Consumer('HomePathStack')` 取用；`Index.ets` 的 `onReady` 中通过 `context.pathStack` 复用该根栈。
- 登录链路：`HomePage`（启动页）→ `PAGE_LOGIN`（library_login 的 `pages/static/login/LoginPage`）→ 登录成功进入 `Index`（3 Tab）。

### 新增一个演示页面的标准流程

1. 在 `entry/src/main/ets/pages/entry/<分类目录>/` 新建页面，沿用目录内同类写法；页面生命周期方法（`aboutToAppear`/`onPageShow`/`onPageHide`/`onBackPress`/`aboutToDisappear`/`onDidBuild` 等）内必须打日志。
2. 在 `PageName.ets` 加 `PAGE_XXX = "pages/..."` 常量。
3. 登记路由：Navigation 命名路由加 `router_map.json`，禁止使用 Router 已废弃。
4. 在 `string.json` 加菜单标题资源，在 `StartPage.ets` 的 `pageNameArray: ItemBean[]` 末尾追加 `new ItemBean(PAGE_XXX, $r('app.string.XXX'))`。
5. 需要 UI 大块示例的系列（status/freeze/render_control/statusv2 等）采用"聚合入口页 + 子页"结构：入口页加入菜单，子页从入口页再跳转。

### 约定

- 日志一律用 `static_library_common` 的 `Log`（应用侧）/ `HiLog`（系统侧，hdc 排查）；`InitCommon.init()` 必须在 AbilityStage 或 Ability 的 `onCreate` 调用一次，否则 Context/日志未初始化。
- 注释用中文；`TODO`/`FIXME` 标注待办。资源文案集中在 `string.json`，页面用 `$r('app.string.xxx')` 引用，少写死字符串。
- 每个库模块必须保留 `Index.ets` barrel 导出。
- 状态管理：新代码统一参照页面 V2 在 `pages/entry/statusv2/`，禁止使用V1 在 `pages/entry/status/`已废弃。
- 学习笔记在 `HarmonyNext/`（ArkTS、UIAbility、组件、MVVM 管理状态（历史笔记）、多线程、数据持久化、HAR/HSP、UDMF、ExtensionAbility、HDC 命令等），改相关代码前先查对应笔记；全量清单见 §7.6。服务端实现（架构/加密/REST/STOMP/数据表/错误码/X3DH）见 `HarmonyNext/DarcyIM服务端实现笔记.md`，服务端仓库位于 `C:\Users\DarcyCH\Documents\Server\DarcyIM-Server`（只读参考）。
- Http/HTTPS 请求优先使用 `library_network` 的 HttpHelper 工具类，参考 `RegisterRepository`。
- 响应体为json类型为文本请求，根据url参数可以区分，不需要在 HttpHelper 中添加新的方法。
- 路由：统一使用 **新 Navigation / NavPathStack 命名路由**：目标为 NavDestination 形态页面，`NavigationUtil.startPage(pathStack, PAGE_XXX, params)` → `pushDestination`。跨模块共享 `@Provider('HomePathStack')`（HomePage）/ `@Consumer('HomePathStack')`；`name → 组件` 映射声明在 `router_map.json`。HAR/HSP 跨模块页面与 statusv2 系列子页面走这条。
- 路由：新增代码禁止使用 **旧 Router** （只允许已有代码使用，如 StartPage 菜单中绝大多数按钮的跳转）。
- 路由：统一使用 工具类 NavigationUtil 示例代码：`NavigationUtil.startPage(this.pathStack, 'pages/static/login/LoginPage', {}, true, false)`（签名：`startPage(pathStack, url, params?, replace?, single?)`）
- 代码采用MVI框架：Model-View-Intent，禁止使用其他框架，如MVVM、MVC等
- MVI框架包含 Intent State Reducer ViewModel UseCase Repository View
  - UI交互行为包装为 Intent 发送给 ViewModel
  - ViewModel 持有State，并通过 UseCase 处理业务逻辑，生成 State
  - ViewModel 通过 Reducer 更新 State
  - View 通过 State 更新 UI
  - 数据流向为：ViewModel-->UseCase-->Repository-->Reducer-->State

### 已知坑

- 企业微信自定义状态管理框架（`pages/entry/custom/styles/modifier/weixingroup/`）：组件和 Data 必须一一对应，否则状态错乱（详见 README）。
- Camera 模块用 `SaveButton` 安全控件保存照片；受限媒体权限不可随意申请。
- `BaseUIAbility.onWindowStageDestroy` 中注销 `windowStage.off('windowStageEvent')` 会报 `state abnormally`，代码中已注释禁用。
- N-API 新增 .cpp 文件需同步登记到 `CMakeLists.txt` 的 `add_library`；ABI 必须含 `arm64-v8a`/`x86_64`（否则模拟器/真机安装报 `install parse native so failed`）。

## 7. 项目索引（模块与页面全量地图）

> 用于快速定位「某功能在哪个文件」。路径约定：entry 相对 `entry/src/main/ets/`；各库相对 `<模块>/src/main/ets/`。

### 7.1 模块关键文件索引

| 模块 | 类型 | 职责 | 关键文件 |
|---|---|---|---|
| entry | HAP | 入口 + 演示页面 + IM 主功能 | `entryability/EntryAbility.ets`、`pages/HomePage.ets`、`pages/Index.ets`、`pages/StartPage.ets`、`pages/PageName.ets` |
| static_library_common | HAR | 公共底座（日志/路由/工具/MVI 基类/Ability 基类） | `InitCommon.ets`、`utils/Log.ets`、`utils/HiLog.ets`、`utils/NavigationUtil.ets`、`base/mvvm/*`、`base/BaseUIAbility.ets` |
| shared_library_context | HSP | 跨模块共享上下文/资源 | `components/SharedMainPage.ets`、`pages/SharedInnerPage.ets`、`resource/ContextResourceManager.ets` |
| library_network | HAR | HTTP/证书/拦截器/WebSocket/STOMP/DTO | `network/http/HttpHelper.ets`、`network/http/url/Urls.ets`、`network/http/interceptor/HttpInterceptorManager.ets`、`network/websocket/WebSocket.ets` |
| library_crypto | HAR | 传输/消息加解密、X25519、X3DH 密钥链 | `utils/TransportCipherUtil.ets`、`utils/MessageCipher.ets`、`utils/ECCExchangeUtil.ets`、`x3dh/chain/HKDF1.ets` |
| library_login | HAR | 登录/注册 + X3DH 密钥生成（MVI） | `pages/login/LoginPage.ets`、`pages/register/RegisterPage.ets`、`x3dh/usecase/*` |
| library_camera | HAR | 相机拍照 | `pages/camera/CameraEntryPage.ets`、`components/CameraComponent.ets`、`CameraHelper.ets` |
| library_napi | HAR | N-API C++ 原生调用 | `napi/NApis.ets`、`pages/NApiPage.ets`、`src/main/cpp/*` |
| library_database | HAR | SQLite 数据库 + DAO | `database/DarcyIMDatabase.ets`、`database/daos/*`、`database/tables/*` |

### 7.2 entry 页面索引

`pages/` 共 180 个 .ets：根页面 4 + `pages/entry/` 23 个分类 131 + `pages/main/` 45。

#### 根页面（4）

| 文件 | 说明 |
|---|---|
| `HomePage.ets` | 启动页，提供根导航栈 `HomePathStack`，自动跳转登录页 |
| `Index.ets` | 主页面：Navigation + 3 Tab（会话/联系人/我的） |
| `StartPage.ets` | 演示菜单页（41 个入口，从 MinePage 进入） |
| `PageName.ets` | 124 个路由常量（非页面文件） |

#### 演示分类 `pages/entry/`（23 个分区）

**animate/**
| 文件 | 说明 |
|---|---|
| `AnimateToPage.ets` | animateTo 显式动画（旋转、平移） |

**background_task/**
| 文件 | 说明 |
|---|---|
| `BackgroundTaskPage.ets` | 后台任务聚合入口（长时/短时/workScheduler） |
| `ShortTaskPage.ets` | requestSuspendDelay 短时任务 |
| `WorkSchedulerPage.ets` | workScheduler 延迟任务 |

**basepage/**
| 文件 | 说明 |
|---|---|
| `LayoutPage.ets` | 布局系列聚合入口（Column/Relative/Input/Image） |
| `ColumnPage.ets` | Column 列布局 |
| `RelativePage.ets` | RelativeContainer 相对布局 |
| `InputPage.ets` | TextInput 输入组件 |
| `ImagePage.ets` | Image 图片组件 |

**custom/**
| 文件 | 说明 |
|---|---|
| `CustomBuilderEntryPage.ets` | @Builder 系列聚合入口 |
| `Builders.ets` | 全局 @Builder 函数集合 |
| `builder/BuilderPage.ets` | @Builder 基础用法 |
| `builder/CustomBuilderPage.ets` | 自定义构建函数 |
| `builder/MultiBuildersPage.ets` | 多个 @Builder 参数传递 |
| `builderparam/BuilderParamPage.ets` | @BuilderParam 基础 |
| `builderparam/BuilderParamPage2.ets` | 父组件尾随闭包初始化 @BuilderParam |
| `builderparam/BuilderParamPage3.ets` | @BuilderParam 进阶用法 |
| `localbuilder/LocalBuilderPage.ets` | 局部 @Builder 基础 |
| `localbuilder/LocalBuilderPage2.ets` | 局部 @Builder 变体 2 |
| `localbuilder/LocalBuilderPage3.ets` | 局部 @Builder 变体 3 |
| `styles/StylesPage.ets` | @Styles 全局样式 |
| `styles/ExtendPage.ets` | @Extend 扩展原生组件样式 |
| `styles/StateStylesPage.ets` | @Styles 多态样式（normal/focused 等） |
| `styles/modifier/ModifierPage.ets` | AttributeModifier 跨文件使用（需 @State） |
| `styles/modifier/ModifierUpdaterPage.ets` | ModifierUpdater 增量更新（无需 @State） |
| `styles/modifier/Modifiers.ets` | AttributeModifier 实现 |
| `styles/modifier/weixingroup/WeiXinGroupAttributeUpdaterPage.ets` | 微信式分组状态管理（组件与 Data 一一对应） |
| `styles/modifier/weixingroup/data/TextData.ets` | 分组数据模型 |
| `styles/modifier/weixingroup/modifier_updater/WeiXinGroupAttributeUpdater.ets` | 分组属性更新器 |
| `wrapbuilder/WrapBuilderPage.ets` | @WrapBuilder 全局构建函数 |

**database/**
| 文件 | 说明 |
|---|---|
| `DatabasePage.ets` | relationalStore 关系型数据库增删改查 |

**emit/**
| 文件 | 说明 |
|---|---|
| `EmitPage.ets` | emitter 进程内事件（InnerEvent/EventData） |

**event/**
| 文件 | 说明 |
|---|---|
| `EventPagePage.ets` | eventHub 与 EntryAbility 通信（`EntryEvent`） |

**file/**
| 文件 | 说明 |
|---|---|
| `FilePage.ets` | 应用文件读写 |
| `UTDPage.ets` | uniformTypeDescriptor 统一数据类型 |

**freeze/**
| 文件 | 说明 |
|---|---|
| `FreezeEntryPage.ets` | 组件冻结聚合入口 |
| `FreezePage1.ets` | freezeWhenInactive 组件冻结 |
| `FreezePage2.ets` | 组件冻结变体 |
| `ListFreezePage.ets` | 列表冻结（@Watch 对照） |
| `NavigationFreezePage.ets` | Navigation 场景冻结 |
| `TabFreezePage.ets` | Tab 场景冻结 |

**har_hsp/**
| 文件 | 说明 |
|---|---|
| `StaticLibraryPage.ets` | 引用 static_library_common（HAR）组件/工具 |
| `SharedLibraryPage.ets` | 引用 shared_library_context（HSP）组件/资源 |

**http/**
| 文件 | 说明 |
|---|---|
| `HttpsPage.ets` | HTTPS 请求 |
| `HttpsCertPinPage.ets` | 自签名证书/证书锁定 |
| `WebsocketsPage.ets` | WebSocket 连接 |

**list/**
| 文件 | 说明 |
|---|---|
| `ArticleListPage.ets` | 文章列表（List + 卡片组件） |
| `ListA1.ets` | @ObjectLink 列表项观察 |

**mvvm/**（MVI/V2 对照示例）
| 文件 | 说明 |
|---|---|
| `TodoListPage.ets` | V1 页面（@Component + @State ViewModel） |
| `TodoListPageV2.ets` | V2 页面（@ComponentV2 + dispatch Intent） |
| `intent/TodoListIntent.ets` | Intent 定义 |
| `state/TodoListState.ets` | State 定义 |
| `reducer/TodoListReducer.ets` | Reducer |
| `usecase/GetTasksUseCase.ets` | UseCase |
| `viewmodel/TodoListViewModel.ets` | V1 ViewModel |
| `viewmodel/TodoListViewModelV2.ets` | V2 ViewModel |
| `viewmodel/ThingViewModel.ets` | 单项 ViewModel |
| `views/AllChooseComponent.ets` | 全选组件（V1） |
| `views/ThingComponent.ets` | 单项组件（V1） |
| `views/TodoComponent.ets` | 标题组件（V1） |
| `views/TodoListComponent.ets` | 列表组件（V1） |
| `views/v2/AllChooseComponentV2.ets` | 全选组件（V2） |
| `views/v2/ThingComponentV2.ets` | 单项组件（V2） |
| `views/v2/TodoComponentV2.ets` | 标题组件（V2） |
| `views/v2/TodoListComponentV2.ets` | 列表组件（V2） |

**napi/**
| 文件 | 说明 |
|---|---|
| `NApiPage.ets` | 调用 library_napi 的 nativeAdd |

**other/**
| 文件 | 说明 |
|---|---|
| `OtherStartPage.ets` | 其他演示聚合入口（共享 LocalStorage） |
| `LongTaskPage.ets` | 长时任务申请/取消 |
| `LongTaskDetailPage.ets` | 长时任务详情 |

**preview/**
| 文件 | 说明 |
|---|---|
| `PreviewPage.ets` | 普通预览页面 |
| `PreviewComponent.ets` | @Preview 组件预览 |

**promise/**
| 文件 | 说明 |
|---|---|
| `PromiseAsyncWaitPage.ets` | Promise / async-await |

**render_control/**
| 文件 | 说明 |
|---|---|
| `RenderControlEntryPage.ets` | 渲染控制聚合入口 |
| `ForEachPage.ets` | ForEach |
| `If_ElsePage.ets` | if/else 条件渲染 |
| `If_Else_StatePage.ets` | 条件渲染 + @State |
| `If_Else_StateChangedPage.ets` | 条件渲染 + 状态变化动画 |
| `LazyForEachPage.ets` | LazyForEach + BasicDataSource |
| `LazyForEachClassPage.ets` | 类类型数据源懒加载 |
| `LazyForEachReusablePage.ets` | LazyForEach + 组件复用 |
| `RepeatPage.ets` | Repeat |
| `RepeatVirtualScrollPage.ets` | Repeat 虚拟滚动 |

**sp/**
| 文件 | 说明 |
|---|---|
| `SPPage.ets` | Preferences 首选项 |
| `KeyValuePage.ets` | distributedKVStore 键值存储 |

**status/**（V1 存量状态管理，32 个）
| 文件 | 说明 |
|---|---|
| `StatusV1Page.ets` | V1 状态管理聚合入口 |
| `ComponentPage.ets` | @State/@Prop/@Link 父子同步 |
| `LocalAppStoragePage.ets` | LocalStorage/AppStorage 聚合入口 |
| `$$/DollarDollarPage.ets` | $$ 双向绑定语法 |
| `appstorage/AppStoragePage1.ets` | AppStorage |
| `environment/EnvironmentPage.ets` | Environment |
| `link/LinkPage.ets` | @Link |
| `localstorage/LocalStoragePage1.ets` | @LocalStorageLink（Ability 共享） |
| `localstorage/LocalStoragePage2.ets` | 路由参数 + LocalStorage |
| `localstorage/LocalStoragePage3.ets` | 父组件传递 LocalStorage |
| `localstorage/LocalStoragePage4.ets` | @LocalStorageProp 单向绑定 |
| `localstorage/LocalStoragePage5.ets` | LocalStorage 其他用法 |
| `observed/ObservedArrayPage.ets` | @Observed/@ObjectLink 数组 |
| `observed/ObservedArrayPage2.ets` | @Observed 数组变体 |
| `observed/ObservedClassPage.ets` | @Observed 对象观察 |
| `observed/ObservedClassPage2.ets` | 嵌套对象观察 |
| `persistent/PersistentPage.ets` | PersistentStorage |
| `prop/PropPage1.ets` | @Prop 单向同步 |
| `prop/PropPage2.ets` | @Prop 嵌套对象 |
| `provide/ProvideConsumePage.ets` | @Provide/@Consume |
| `provide/ProvideConsumePage2.ets` | 跨祖先绑定变体 |
| `provide/ProvideConsumePage3.ets` | 跨祖先绑定变体 2 |
| `state/StatePage.ets` | @State 基础与嵌套观察限制 |
| `state/StateChangedPage1.ets` | @State 变化场景 1 |
| `state/StateChangedPage2.ets` | @State 变化场景 2 |
| `state/StateChangedPage3.ets` | @State 变化场景 3 |
| `state/StateChangedPage4.ets` | @State 变化场景 4 |
| `state/StateChangedPage5.ets` | @State 变化场景 5 |
| `track/TrackPage.ets` | @Track 属性级观察（V2） |
| `watch/WatchPage.ets` | @Watch |
| `watch/WatchLinkPage.ets` | @Watch + @Link |
| `watch/WatchChangeTimePage.ets` | @Watch 触发时机 |

**statusv2/**（V2 状态管理，12 个）
| 文件 | 说明 |
|---|---|
| `StatusV2Page.ets` | V2 聚合入口 |
| `computed/ComputedPage.ets` | @Computed（函数） |
| `computed/ComputedClassPage.ets` | @Computed（类） |
| `event/EventPage.ets` | @Event |
| `local/LocalPage.ets` | @Local |
| `monitor/MonitorPage.ets` | @Monitor |
| `monitor/MonitorClassPage.ets` | @Monitor（类） |
| `observedv2/ObservedV2Page.ets` | @ObservedV2/@Trace |
| `once/OncePage.ets` | @Once |
| `param/ParamPage.ets` | @Param |
| `provider/ProviderPage.ets` | @Provider/@Consumer |
| `provider/ProviderFunctionPage.ets` | @Provider/@Consumer（函数类型） |

**thread/**
| 文件 | 说明 |
|---|---|
| `TaskPoolPage.ets` | TaskPool 线程池 |
| `WorkerPage.ets` | Worker 线程（AddWorker） |

**want/**
| 文件 | 说明 |
|---|---|
| `WantAbilityPage.ets` | Want 拉起 Ability |

#### IM 主功能 `pages/main/`（45 个，MVI）

**conversation/**（8）
- 页面：`ConversationListPage.ets` — 会话列表（Tab 1）。
- `intent/ConversationIntent.ets`、`state/ConversationState.ets`、`reducer/ConversationReducer.ets`、`viewmodel/ConversationListViewModel.ets`、`repository/ConversationRepository.ets`。
- `usecase/FetchConversationListUseCase.ets`、`usecase/CreateConversationUseCase.ets`。

**chat/**（14）
- 页面：`ChatEntryPage.ets`（聊天详情）、`UserInfoPage.ets`（用户信息）。
- `intent/ChatIntent.ets`、`state/ChatState.ets`、`reducer/ChatReducer.ets`、`viewmodel/ChatEntryViewModel.ets`、`repository/ChatRepository.ets`。
- STOMP 聊天链路：`repository/ChatSocketRepository.ets`（连接/订阅/收发编排，复用 library_network 的 `StompClient`）、`repository/ChatSocketCodec.ets`（帧体传输加解密 + JSON 编解码）、`repository/ChatSocketMapper.ets`（SEND 帧头、`STOMPMessage`、已读状态纯逻辑映射）。
- 链路时序：`ChatEntryPage` 消息加载后经 `ConnectChatSocketIntent` 建连并订阅 `/user/queue/message`、`/user/queue/message/read`、`/topic/message`（订阅已建立，主题消息业务不在范围）；收到消息后 `saveReceivedMessage` 落库并回送已读状态；`aboutToDisappear` 发送 `DisconnectChatSocketIntent` 断开；连接状态记录在 `ChatState.socketConnected`。
- 服务端对齐要点：协议身份字段（`senderName`/`receiverName`、已读 `targetName`/`fromUserName`）统一使用 username，UI 展示用 `nickname || username`，路由参数透传 `targetUsername`；`sendTime` 用服务端格式 `yyyy-MM-dd HH:mm:ss.SSS`，接收归一化为 epoch 入库；发送私聊前校验最终 SEND 帧（固定 `receipt: receipt-<msgId>` 头）≤128KB，超限/未连接/加密失败阻止落库并报错；`StompClient` 在未 CONNECTED 阶段收到 ERROR 时 reject connect 并停止自动重连；WebSocket 握手头带 Authorization，wss 时传 `caPath`；RECEIPT 仅视为传输层已接收。
- `usecase/LoadChatMessagesUseCase.ets`、`usecase/SendChatMessageUseCase.ets`；`datasource/ChatDataSource.ets`、`views/ChatItemComponent.ets`。

**contact/**（22）
- 页面：`ContactPage.ets`（联系人，Tab 2）、`ApplyFriendPage.ets`（申请好友）、`AcceptFriendPage.ets`（接受申请）。
- `intent/`：`ContactIntent.ets`、`ApplyFriendIntent.ets`、`AcceptFriendIntent.ets`。
- `state/`：`ContactState.ets`、`ApplyFriendState.ets`、`AcceptFriendState.ets`。
- `reducer/`：`ContactReducer.ets`、`ApplyFriendReducer.ets`、`AcceptFriendReducer.ets`。
- `viewmodel/`：`ContactViewModel.ets`、`ApplyFriendViewModel.ets`、`AcceptFriendViewModel.ets`。
- `repository/ContactRepository.ets`。
- `usecase/`：`FetchFriendsUseCase.ets`、`SearchUserUseCase.ets`、`ApplyFriendUseCase.ets`、`QueryFriendRequestsFromMeUseCase.ets`、`QueryFriendRequestsToMeUseCase.ets`、`AcceptFriendRequestUseCase.ets`。

**mine/**（1）
- `MinePage.ets` — 我的（Tab 3；登录/演示菜单入口）。

### 7.3 entry 非页面代码索引

- `abilitystage/EntryAbilityStage.ets`：AbilityStage 初始化（`InitCommon` + `HttpCertHelper`）。
- `entryability/EntryAbility.ets`：主 Ability；初始页 `PAGE_HOME`；want 解析、eventHub、LocalStorage/AppStorage/PersistentStorage/Environment 演示。
- `event/EventName.ets`：eventHub 事件名（`EntryEvent.EVENT_CLICK` 等）。
- `learn/`：`GenericClass.ets`（泛型）、`IPerson.ets`/`Person.ets`/`School.ets`（接口/类）、`unittest/PromiseAndAsyncWait.ets`（单测示例）。
- `models/`：`IBean.ets`、`IUIBean.ets`；`ui/im/`（AddFriendBean、ChatItem、ChatListItemBean、FriendsItemBean、UserItemBean）；`ui/learn/`（ArticleBean、HomeItemBean、ItemBean、LearnPages、MessageBean、StudentBean、ThingsBean、TodoListBean）。
- `repository/TodoListRepository.ets`；`utils/AppInfoUtil.ets`、`utils/ResourceUtil.ets`；`workers/AddWorker.ets`（登记于 entry build-profile `sourceOption.workers`）。
- `x3dh/repository/`：`AliceHelloRepository.ets`、`X3DHPullKeysRepository.ets`。
- `x3dh/usecase/`：`CalculateAliceX3DHKeyUseCase`、`CalculateBobX3DHKeyUseCase`、`InitAliceDHRatchetUseCase`、`SendDoubleRatchetStepUseCase`、`ReceiveDoubleRatchetStepUseCase`、`PullAliceHelloUseCase`、`PushAliceHelloUseCase`、`PullX3DHKeysUseCase`、`SaveAliceSessionRecordUseCase`、`SaveBobSessionRecordUseCase`、`CreateMessageReadStatusUseCase`、`MarkMessageReadStatusUseCase`。
- `otherability/`：`HomeAbility`、`OtherAbility`、`LongTaskAbility`、`LongTaskDetailAbility`；`otherability/extension_ability/`：`EntryWorkSchedulerExtensionAbility`、`EntryBackupAbility`。
- 注：`storage/keyvalue/` 目录当前为空。

### 7.4 各库文件索引

**static_library_common**（30）
- 入口/生命周期：`InitCommon.ets`、`base/BaseAbilityState.ets`、`base/BaseUIAbility.ets`。
- MVI 基类：`base/mvvm/intent/IIntent.ets`、`base/mvvm/reducer/IReducer.ets`、`base/mvvm/state/IState.ets`、`base/mvvm/state/substate/ScreenState.ets`、`base/mvvm/usecase/BaseUseCase.ets`、`base/mvvm/viewmodel/BaseViewModel.ets`、`base/mvvm/repository/BaseRepository.ets`、`base/mvvm/repository/ResponseHolder.ets`。
- 数据源/组件：`datasource/BasicDataSource.ets`、`components/StaticMainPage.ets`、`pages/StaticInnerPage.ets`。
- 工具：`utils/`（AbilityUtil、ArrayUtil、Base64Util、Contexts、ErrorUtil、FileUtil、Functions、HashUtil、HexUtil、HiLog、Log、NavigationUtil、ObjectUtil、RouterHelper、ToastUtil、UUIDUtil）。

**library_network**（68）
- `network/http/HttpHelper.ets`、`network/http/url/Urls.ets`、`network/http/ssl/HttpCertHelper.ets`。
- `network/http/interceptor/`：`HttpInterceptorManager.ets`；`request/IOnRequest.ets` + `impl/{Token,Encrypt,Log}RequestImpl`；`response/IOnResponse.ets` + `impl/{Decrypt,NeedAuth,Log}ResponseImpl`。
- `network/parser/JsonParser.ets`；`network/websocket/`（`WebSocket.ets`、`Heartbeat.ets`、`server/Websockets.ets`、`stomp/StompClient.ets`、`stomp/StompFrame.ets`、`stomp/StompDestinations.ets`、`stomp/StompCipherUtil.ets`）。
- `storage/memory/TokenManager.ets`、`utils/UrlUtil.ets`。
- `network/models/`：`HttpErrorEntity.ets`、`HttpResultEntity.ets`；`request/` 24 个 DTO（Login/Register/DHExchange/Conversation/Friend/PrivateMessage/X3DH 等）；`response/` 17 个响应实体（Login/Register/DHExchange/Conversation/Friendship/PrivateMessage/X3DH/Pageable/Sort 等）；`models/MessageBean.ets`（聊天消息）。

**library_crypto**（11）
- `utils/TransportCipherUtil.ets`（传输 AES-256-GCM）、`utils/MessageCipher.ets`（AES-GCM + HMAC）、`utils/MessageContentCipher.ets`（消息内容 E2E，AAD `/private/{msgId}`）、`utils/ECCExchangeUtil.ets`（X25519）、`utils/EncryptUtil.ets`、`utils/KeyUtil.ets`。
- `x3dh/chain/HKDF1.ets`、`x3dh/chain/ChainKey.ets`、`x3dh/model/MessageKey.ets`、`aead/AADs.ets`、`storage/memory/ServerDHSecretManager.ets`。

**library_login**（24）
- `abilitystage/LoginAbilityStage.ets`；`pages/login/`（LoginPage + intent/state/reducer/usecase/repository/viewmodel）；`pages/register/`（RegisterPage + 同构分层）。
- `dh/repository/ServerDHExchangeRepository.ets`、`dh/usecase/ServerDHExchangeUseCase.ets`。
- `x3dh/repository/X3DHPushKeysRepository.ets`、`x3dh/usecase/{GenerateIdentityKey,GenerateSignedPreKey,GenerateOneTimePreKey,PushX3DHKeys}UseCase.ets`。
- `storage/memory/UserManager.ets`、`utils/AppInfo.ets`。

**library_camera**（6）
- `CameraHelper.ets`、`components/CameraComponent.ets`、`constants/Constants.ets`、`pages/camera/CameraEntryPage.ets`、`state/GlobalCameraContext.ets`、`utils/PermissionUtils.ets`。

**library_napi**（TS 3 + C++）
- `napi/NApis.ets`、`pages/NApiPage.ets`、`lib_napiability/LibNapiAbility.ets`。
- `src/main/cpp/`：`napi_init.cpp`、`NativeEntry.cpp`、`ArkUI*Node.h`、`CMakeLists.txt`（新增 .cpp 必须登记）。

**library_database**（20）
- `database/DarcyIMDatabase.ets`（getInstance + getXXXDao）。
- `database/daos/`：ConversationDao、FriendshipUserDao、IdentityKeyDao、MessageReadStatusDao、OneTimePreKeyDao、PrivateMessageDao、SessionRecordDao、SignedPreKeyDao、SkippedMessageKeyDao。
- `database/tables/`：ConversationEntity、FriendshipEntity、IdentityKeyEntity、MessageReadStatusEntity、OneTimePreKeyEntity、PrivateMessageEntity、SessionRecordEntity、SignedPreKeyEntity、SkippedMessageKeyEntity、UserEntity。

**shared_library_context**（5）
- `components/SharedMainPage.ets`、`pages/SharedIndex.ets`、`pages/SharedInnerPage.ets`、`resource/ContextResourceManager.ets`、`utils/Calc.ets`。

### 7.5 路由索引（router_map.json）

**entry**（20 条，`entry/src/main/resources/base/profile/router_map.json`）

| 路由名 | 目标文件 |
|---|---|
| `pages/Index` | `pages/Index.ets` |
| `pages/StartPage` | `pages/StartPage.ets` |
| `pages/entry/har_hsp/StaticLibraryPage` | `pages/entry/har_hsp/StaticLibraryPage.ets` |
| `pages/entry/har_hsp/SharedLibraryPage` | `pages/entry/har_hsp/SharedLibraryPage.ets` |
| `pages/entry/statusv2/observedv2/ObservedV2Page` | `pages/entry/statusv2/observedv2/ObservedV2Page.ets` |
| `pages/entry/status/ComponentPage` | `pages/entry/status/ComponentPage.ets` |
| `pages/entry/statusv2/local/LocalPage` | `pages/entry/statusv2/local/LocalPage.ets` |
| `pages/entry/statusv2/param/ParamPage` | `pages/entry/statusv2/param/ParamPage.ets` |
| `pages/entry/statusv2/once/OncePage` | `pages/entry/statusv2/once/OncePage.ets` |
| `pages/entry/statusv2/event/EventPage` | `pages/entry/statusv2/event/EventPage.ets` |
| `pages/entry/statusv2/provider/ProviderPage` | `pages/entry/statusv2/provider/ProviderPage.ets` |
| `pages/entry/statusv2/provider/ProviderFunctionPage` | `pages/entry/statusv2/provider/ProviderFunctionPage.ets` |
| `pages/entry/statusv2/monitor/MonitorPage` | `pages/entry/statusv2/monitor/MonitorPage.ets` |
| `pages/entry/statusv2/monitor/MonitorClassPage` | `pages/entry/statusv2/monitor/MonitorClassPage.ets` |
| `pages/entry/statusv2/computed/ComputedPage` | `pages/entry/statusv2/computed/ComputedPage.ets` |
| `pages/entry/statusv2/computed/ComputedClassPage` | `pages/entry/statusv2/computed/ComputedClassPage.ets` |
| `pages/main/chat/UserInfoPage` | `pages/main/chat/UserInfoPage.ets` |
| `pages/main/chat/ChatEntryPage` | `pages/main/chat/ChatEntryPage.ets` |
| `pages/main/contact/ApplyFriendPage` | `pages/main/contact/ApplyFriendPage.ets` |
| `pages/main/contact/AcceptFriendPage` | `pages/main/contact/AcceptFriendPage.ets` |

**其他模块**

| 模块 | 路由名 | 目标文件 |
|---|---|---|
| library_login | `pages/static/login/LoginPage` | `pages/login/LoginPage.ets` |
| library_login | `pages/static/login/RegisterPage` | `pages/register/RegisterPage.ets` |
| library_camera | `pages/static/camera/CameraEntryPage` | `pages/camera/CameraEntryPage.ets` |
| shared_library_context | `pages/shared/context/SharedInnerPage` | `pages/SharedInnerPage.ets` |
| static_library_common | `pages/static/common/StaticInnerPage` | `pages/StaticInnerPage.ets` |

### 7.6 学习笔记索引（HarmonyNext/，17 篇）

| 文件 | 主题 |
|---|---|
| `ArkTS学习笔记.md` | ArkTS 语法与类型 |
| `UIAbility.md` | UIAbility 生命周期与启动模式 |
| `组件.md` | ArkUI 组件基础 |
| `组件复用Custom.md` | 自定义组件与复用 |
| `MVVM管理状态.md` | 状态管理历史笔记（新代码以 MVI 规则为准） |
| `多线程.md` | TaskPool/Worker 并发 |
| `单线程异步任务.md` | Promise/async-await |
| `数据持久化.md` | Preferences/数据库/文件 |
| `统一数据管理框架.md` | UDMF |
| `进程通信.md` | IPC/进程间通信 |
| `ExtentionAbility.md` | ExtensionAbility |
| `静态库HAR.md` | HAR 开发与引用 |
| `动态库HSP.md` | HSP 开发与引用 |
| `发布静态库HAR到OpenHarmony三方仓库.md` | HAR 发布流程 |
| `项目结构.md` | 工程目录说明 |
| `鸿蒙HDC命令.md` | hdc 调试命令 |
| `DarcyIM服务端实现笔记.md` | DarcyIM 服务端实现（架构/加密/REST 契约/STOMP/数据表/错误码/X3DH/客户端映射，服务端源码只读参考） |

## 代码提交

- 提交信息使用英文
- 逐条陈述修改内容，每条开始前要换行
- 不同的修改内容 使用不同的模板
  - fix: 用于修复bug
  - feat: 用于新增逻辑、功能
  - refactor: refact 用于代码重构
  - build: 用于打包、上线
- 修改内容超过三条，按不同模块分别提交，根目录视为单独模块
- 有任何疑问，停下来让我确认

## 单元测试要求

- 所有新增代码类，如果名称以`Util`后缀结尾，要满足如下要求
  - 所有的函数都必须生成单元测试函数
  - 必须显式调用 try-catch 捕获已知的异常
  - 满足TDD(Test-Driven Development) 红绿测试规则
  - 单元测试需要考虑在 test 目录还是 ohosTest 目录

## 分步执行

- 任务开始前先评估任务复杂程度，如果比较复杂，必须分步执行；
- 分布执行的任务，必须先给出修改计划，等我确认后再执行；
- 分布执行的任务，有任何不清楚的点，必须停下来告诉我，等我确认后再执行；
  - 比如 有多种方案实现同一个效果，要让我选择，不要自己决定；
  - 比如 你认为我给的要求模糊，要主动提问，不要自己猜；
  - 比如 我的要求与已有代码风格、已有框架不一致，要主动告诉我，不要直接忽略；