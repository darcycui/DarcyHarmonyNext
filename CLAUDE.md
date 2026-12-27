# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

> 仓库根目录另有 `AGENTS.md`（更详细的模块清单、项目索引 §7（模块与页面全量地图）、N-API、签名与构建配置说明）。两文件同源，本文件聚焦“大图景 + 干活路径”；细节以 `AGENTS.md` 为准，改动注意同步。

## 项目定位

鸿蒙 Next API 示例集合（`com.darcy.harmonys`），用于演示 HarmonyOS Next 的各种 API 与开发模式（状态管理 V1/V2、Promise/异步、线程、文件/数据持久化、HTTP、HAR/HSP、N-API、自定义状态管理框架等）。工程纯本地 DevEco Studio 构建，无 CI。目标/兼容 SDK：5.0.5（API 17）。绝大多数页面文件与注释均为中文。

## 常用命令（在项目根目录，hvigor 构建）

- 构建主应用 HAP：`hvigorw assembleHap --mode module -p product=default -p buildMode=debug`
- 构建 HAR/HSP 库：`hvigorw assembleHar --mode module -p product=default -p buildMode=debug`
- 清理：`hvigorw clean`
- 工程未提交 `hvigorw` 包装脚本，日常在 DevEco Studio 中点击 Run 构建/安装到模拟器或真机调试。

## 模块结构与依赖

- `entry/`：主 HAP，全部演示页面与 IM 主功能（`pages/main/*`，MVI）所在地，227 个 .ets、115 个 `@Entry`。
- `static_library_common/`：公共静态库 HAR（所有模块的底座）。`Index.ets` 是其 barrel 导出（Log/HiLog/InitCommon/NavigationUtil/RouterHelper/AbilityUtil/ToastUtil/BasicDataSource/静态演示组件/`base/mvvm/` MVI 基类等）。`InitCommon.init()` 需在各 AbilityStage/Ability 的 `onCreate` 调用一次。
- `shared_library_context/`：HSP 动态库（共享上下文，`packageType: InterfaceHar`）。
- `library_camera/`：HAR，相机拍照（`SaveButton` 安全控件保存照片）。
- `library_napi/`：HAR + C++ 原生（`src/main/cpp/`，CMake 编 `library_napi.so`），TS 包装在 `ets/napi/`，演示 N-API 与 C/C++ 调用。
- `library_network/`：HAR，网络封装（HTTP/证书锁定/拦截器/WebSocket/STOMP/DTO），含 `StompDestinations` 目的地址常量与 `StompCipherUtil` 帧体加解密（AAD 前缀 `WS:`），entry 与 library_login 均依赖。
- `library_crypto/`：HAR，加解密（`TransportCipherUtil` 传输 AES-256-GCM、`MessageCipher` 消息加解密、`MessageContentCipher` 消息内容 E2E、`ECCExchangeUtil` X25519、HKDF/ChainKey 链密钥），barrel 导出在 `Index.ets`。
- `library_login/`：HAR，登录/注册（MVI）+ X3DH 密钥生成，路由名 `pages/static/login/LoginPage`、`pages/static/login/RegisterPage`。
- `library_database/`：HAR，SQLite 关系型数据库（`DarcyIMDatabase` + DAO/实体）。
- `HarmonyNext/`：ArkTS/状态管理/多线程/持久化等学习笔记（markdown），改代码前先查对应笔记。其中 `HarmonyNext/DarcyIM服务端实现笔记.md` 记录对应服务端项目（源码位置 `C:\Users\DarcyCH\Documents\Server\DarcyIM-Server`，只读参考）的架构、传输加密、REST 契约、STOMP 协议、数据表、错误码与 X3DH 实现，对接接口/协议时先查该笔记。

依赖方向：`entry → static_library_common, shared_library_context, library_camera, library_napi, library_network, library_crypto, library_login, library_database`；`library_login → static_library_common, library_network, library_crypto, library_database`；`library_network → static_library_common, library_crypto`；其余库存 → `static_library_common`；`shared_library_context`/`static_library_common` 无依赖，禁止反向依赖。模块间引用用 `import { X } from '模块名'` 或显式深路径；新增依赖在目标模块 `oh-package.json5` 加 `"模块名": "file:../模块目录"` 后执行 `ohpm install`。

## 关键入口与页面骨架

- `EntryAbility.ets` 继承 `static_library_common` 的 `BaseUIAbility`（抽象基类：模板化 lifecycle 日志、WindowStage 事件；子类须实现 `getInitPageName()`（返回 `PAGE_HOME`）与 `getLocalStorage()`）。
- `EntryAbilityStage.ets` 继承 `BaseAbilityState`，在 `onStageCreate()` 调 `InitCommon.init()`、`HttpCertHelper.initSelfCert()`。
- 启动页 `pages/HomePage.ets`：`@Provider('HomePathStack')` 提供根导航栈，`aboutToAppear` 自动跳转登录页 `PAGE_LOGIN`。
- 主界面 `pages/Index.ets`：登录成功后进入，`Navigation` 包裹 `Tabs`，3 个 Tab = `ConversationListPage`（会话）/ `ContactPage`（联系人）/ `MinePage`（我的）。根 Navigation 栈通过 `@Consumer('HomePathStack')` 复用（`onReady` 中取 `context.pathStack`）。
- 演示菜单 `pages/StartPage.ets`（从 MinePage 进入）：遍历 `pageNameArray: ItemBean[]`（41 个入口，`ItemBean = {pageName 常量, string 资源}`）渲染按钮。
- 聊天页 `pages/main/chat/ChatEntryPage.ets`：加载消息后经 `ConnectChatSocketIntent` 建立 STOMP 连接并订阅用户队列，离开时派发 `DisconnectChatSocketIntent`。STOMP 链路分三层：`ChatSocketRepository`（连接/订阅/收发编排，复用 `StompClient`）→ `ChatSocketCodec`（帧体传输加解密 + JSON 编解码）→ `ChatSocketMapper`（SEND 帧头/`STOMPMessage`/已读状态纯逻辑映射），业务编排在 `ChatEntryViewModel`，连接态记录于 `ChatState.socketConnected`。服务端对齐：协议身份统一 username（展示名与 `targetUsername` 分离）、`sendTime` 服务端格式、发送前 128KB 校验（含固定 receipt 头）、未连接阶段 ERROR 停止重连、握手 Authorization + `caPath`、RECEIPT 仅传输层语义。
- 页面名常量统一放 `entry/src/main/ets/pages/PageName.ets`（124 个 `PAGE_XXX = "pages/..."`），字符串文案在 `entry/src/main/resources/base/element/string.json`。

## 两套路由机制并存（新增页面最容易踩的坑）

同一工程内同时存在两套跳转，新页面要按目标页面形态选择：

1. **新 Navigation / NavPathStack 命名路由（新增代码统一使用）**：目标为 NavDestination 形态页面，通过 `NavigationUtil.startPage(pathStack, PAGE_XXX, params?, replace?, single?)` → `pushDestination`。Navigation 跨模块共享同一 `@Provider('HomePathStack')` / `@Consumer('HomePathStack')`。`name → 组件` 的映射声明在 `router_map.json`（`buildFunction: "NavigationBuilder"`）。HAR/HSP（跨模块）页面与 statusv2 系列子页面走这条。
2. **旧 Router（仅存量代码）**：目标为 `@Entry` 页面，通过 `RouterHelper.startPage(context: UIContext, url, params?, replace?, single?)` → `router.pushUrl`。此类页面必须登记在 `entry/src/main/resources/base/profile/main_pages.json` 的 `src` 里。当前 StartPage 菜单中绝大多数按钮走这条路，新增代码禁止使用。

`NavigationUtil` / `RouterHelper` 均封装于 `static_library_common`。

## 新增一个演示页面的标准流程

1. 在 `entry/src/main/ets/pages/<分类目录>/` 下新建页面，沿用目录内同类的写法（组件化 + `NavigationBuilder`/`@Entry` 视目标路由而定）；页面生命周期方法（`aboutToAppear`/`onPageShow`/`onPageHide`/`onBackPress`/`aboutToDisappear` 等）内必须打日志。
2. 在 `PageName.ets` 加 `PAGE_XXX = "pages/..."` 常量。
3. 按跳转方式登记路由：Router 目标加入 `main_pages.json`；Navigation 命名路由目标加入 `router_map.json`。
4. 在 `string.json` 加菜单标题资源，在 `StartPage.ets` 的 `pageNameArray` 末尾追加一个 `new ItemBean(PAGE_XXX, $r('app.string.XXX'))`。
5. 需要 UI 展示的大块示例（status/freeze/render_control/statusv2 等）采用“聚合入口页 + 子页”结构：入口页加入菜单，子页从入口页内再跳转。

## 约定与注意事项

- 一切日志用 `static_library_common` 的 `Log` / `HiLog`；`Log` 默认进应用侧，`HiLog` 进系统侧，排查可用 hdc。
- 注释用中文；`TODO`/`FIXME` 标注待办。资源文案集中在 `string.json`，页面用 `$r('app.string.xxx')` 引用，少写死字符串。
- 状态管理：V1（`@State/@Prop/@Link/@Provide/@Consume/@Observed/@Watch/LocalStorage/AppStorage/PersistentStorage`）已废弃，仅存量演示页面使用；新增页面统一 V2（`@ObservedV2/@Trace/@Local/@Param/@Once/@Event/@Provider/@Consumer/@Monitor/@Computed`），示例参照 `pages/entry/statusv2/`。
- 架构模式统一 MVI（Model-View-Intent）：View(@ComponentV2) → ViewModel(@ObservedV2) → UseCase → Repository → Reducer → State；基类在 `static_library_common/base/mvvm/`。禁止 MVVM/MVC。
- 每个库模块必须保留 `Index.ets` barrel 导出。
- 企业微信自定义状态管理框架（`pages/entry/custom/styles/modifier/weixingroup/`）有已知坑：组件与 Data 必须一一对应，否则状态错乱（见 README）。
- N-API C++ 改动留意 `.clangd`/`.clang-tidy` 静态分析；so 依赖 `libace_napi.z.so`、`libace_ndk.z.so`。

## 测试

- 框架：`@ohos/hypium` 1.0.18 + `@ohos/hamock` 1.0.0（根 `oh-package.json5` devDependencies）。
- 单元测试在 `src/test/`、仪器化测试在 `src/ohosTest/`（`entry/build-profile.json5` 的 targets 含 `ohosTest`）。`entry/src/test/` 覆盖 Promise/AsyncWait/ThreadPool/Worker/LocalUnit 等，`LocalUnit.test.ets` 汇总 suite。
- HAR 仪器化测试须经宿主 HAP（entry）执行：测试源码可放被测库 `src/ohosTest/`，由 `entry/src/ohosTest/ets/test/List.test.ets` 聚合（library_crypto 采用此模式，库内测试文件不能自引用模块名，须用相对路径导入被测类）。
- 测试在 DevEco Studio 内运行；CLI 跑仪器化测试见 `AGENTS.md` §4（`hvigorw assembleHap -p module=entry@ohosTest` + hdc 安装 + `hdc shell aa test ...`）。

## 提醒

- 签名配置在根 `build-profile.json5`，指向本地 `.p12`/`.p7b`/`.cer` 绝对路径，他人需自换。
- 无 `.github`，无 CI/流水线。
