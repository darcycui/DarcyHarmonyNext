# Open Code Review 评审报告 — 2026-12-05 工作区改动

| 项目 | 内容 |
|---|---|
| 评审日期 | 2026-12-05 |
| 评审工具 | Open Code Review（`ocr` CLI v1.14.9）+ `open-code-review-delegate` 技能 |
| 评审模式 | delegation（复用宿主 Agent 模型，无需 OCR 独立 API Key） |
| 评审范围 | workspace 未提交改动（staged / unstaged / untracked） |
| 评审对象 | 5 个构建生成文件 + 1 份新增实施计划文档 |
| 覆盖率 | 6 / 6（100%），另排除 1 个 gitlink |

---

## 1. 评审方法与流程说明

### 1.1 工具链

- **OCR CLI**：负责确定评审范围（选文件、过滤）、按文件特征匹配规则、输出结构化评审骨架。
- **委托模式**：帧级判断（缺陷分析、行号定位、影响评估）由宿主 Agent（Qoder）的模型完成，不需要 `ocr config provider` 配置。

### 1.2 流程偏离（preview 与手动枚举）

标准流程 `ocr delegate preview --format json` 在本仓库**执行失败**，原因如下：

- 仓库存在嵌套 git 仓库 `.codegenie`（git-dir 位于 `.codegenie/.git`，但 `core.worktree` 指向项目根目录）；
- 主仓库将 `.codegenie` 记录为 gitlink（无 `.gitmodules`）；
- `git status` 检查该 gitlink 时会进入 `.codegenie` 查询子仓库状态，而内层仓库的 worktree（项目根）又包含 `.codegenie` 自身，形成自我递归，报错：
  `fatal: 'git status --porcelain=2' failed in submodule .codegenie`

**绕过方式**：改用等价命令枚举工作区范围，不修改 `.codegenie` 任何配置：

```bash
git status --ignore-submodules=all --porcelain=2
git ls-files -m -d
git ls-files -o --exclude-standard
```

评审规则通过 `ocr delegate rule --format json <files...>` 正常获取（ArkTS 规则组 + default 规则组）。

> 建议：`.codegenie` 的 worktree 自引用问题是仓库级隐患，会导致所有依赖 `git status` 的工具（OCR preview、脚本、IDE 插件等）失败，建议后续单独排查该工具配置。

---

## 2. 评审范围

### 2.1 可评审文件（6）

| 文件 | 状态 | 类型 | 改动内容 |
|---|---|---|---|
| `library_camera/BuildProfile.ets` | M | 构建生成 | `BUILD_MODE_NAME: 'test' → 'debug'` |
| `library_database/BuildProfile.ets` | M | 构建生成 | 同上 |
| `library_login/BuildProfile.ets` | M | 构建生成 | 同上 |
| `library_napi/BuildProfile.ets` | M | 构建生成 | 同上 |
| `library_network/BuildProfile.ets` | M | 构建生成 | 同上 |
| `docs/superpowers/plans/2026-12-05-stomp-chat-port.md` | 新增 | 实施计划文档 | 全文新增（1920 行） |

### 2.2 排除项（1）

| 文件 | 原因 |
|---|---|
| `.codegenie` | gitlink 变化（嵌套工具仓库 HEAD 变化），非源码改动；且其自引用配置正是 preview 失败根因，不纳入评审 |

### 2.3 事实核对结论

计划文档中的代码片段已与仓库真实代码逐项核对（17+ 接口），全部吻合，包括但不限于：

- `MessageKey` 构造器参数顺序、帧头常量（`fromUserId`/`toUserId`/`dhPublicKey`/`N_KEY`/`PN_KEY`/`url`）、`fromMap`
- `TransportCipherUtil.encryptSync(data, key, iv, aad)` / `decryptSync(data, key, aad)` / `getIV()`
- `ServerDHSecretManager.setDHSecret/clearDHSecret`（async）与 `getDHSecretSync/isSecretReady`
- `StompClientConfig` 全部字段、`Websockets.WEBSOCKET_URL`、`HttpHelper.DOMAIN_LOCAL`
- `MessageReadStatusRequest/Response`、`STOMPMessage` 默认值、`PrivateMessageEntity` 11 参构造器
- `ChatRepository.safeCall/toChatItem/MESSAGE_TYPE_TEXT`、`MarkMessageReadStatusUseCase`/`CreateMessageReadStatusUseCase` 入参
- 测试聚合器现状（`entry/src/test/LocalUnit.test.ets`、`entry/src/ohosTest/ets/test/List.test.ets`、`library_network/src/test/List.test.ets`）

---

## 3. 发现清单

> 该计划对应的实施工作已完成并提交（`e642e05` → `2fbc2c7` → `111c49b` → `b5d9980`），以下问题多为文档记录与遗留收尾项，无阻断级缺陷。

### 3.1 Medium（建议处理）

#### 发现 1：计划文档明文记录测试账号与密码

- **位置**：`docs/superpowers/plans/2026-12-05-stomp-chat-port.md:27`
- **类别 / 严重度**：security / medium
- **问题**：文档明文写入 `测试账号 13800138000/123456`。若该账号有效，文档提交入库即构成凭据泄露（含密码的手机号可直接尝试登录）。
- **建议**：改为占位符（如 `<测试手机号>/<测试密码>`），账号信息通过内部渠道传递，不入库。

#### 发现 2：`ChatSocketMapper.shouldAccept` 未使用 `localUserId` 参数

- **位置**：`docs/superpowers/plans/2026-12-05-stomp-chat-port.md` Task 4（约行 767-769）；对应已落地代码 `entry/src/main/ets/pages/main/chat/repository/ChatSocketMapper.ets`
- **类别 / 严重度**：bug（既定偏差）/ medium
- **问题**：当前实现仅判断消息是否涉及 `targetId`：

  ```ts
  static shouldAccept(message: STOMPMessage, localUserId: number, targetId: number): boolean {
    return message.senderId === targetId || message.receiverId === targetId;
  }
  ```

  `localUserId` 声明但未使用，无法拦截「涉及 `targetId` 但 `localUserId` 不参与」的帧。例如 `local=1, target=2` 时收到 `{senderId: 2, receiverId: 3}` 会被误接受。计划风险清单第 8 条已声明「依赖服务端用户队列只推送本用户消息」，但与该函数签名的意图不一致，防御性不足。
- **建议**：收紧为双向 pair 判断，并补一条 third-party 用例：

  ```ts
  static shouldAccept(message: STOMPMessage, localUserId: number, targetId: number): boolean {
    return (message.senderId === localUserId && message.receiverId === targetId)
      || (message.senderId === targetId && message.receiverId === localUserId);
  }
  ```

  新增测试：`should_reject_frame_involving_target_but_not_local_user`（`{senderId:2, receiverId:3}` 对 `local=1/target=2` 应返回 `false`）。

### 3.2 Low（按需处理）

#### 发现 3：构建生成文件 `BuildProfile.ets` 被版本控制，产生噪声 diff

- **位置**：`library_camera|library_database|library_login|library_napi|library_network/BuildProfile.ets:5`
- **类别 / 严重度**：maintainability / low
- **问题**：5 个文件均为 hvigor 构建产物（切换 debug 构建时自动改写 `BUILD_MODE_NAME`），内容本身无缺陷（`'debug'` 与 `DEBUG = true` 一致）。但被 git 跟踪导致每次构建模式切换都产生 5 个文件的噪声 diff，容易混入提交。
- **建议**：评估 `git rm --cached <files>` + `.gitignore` 管理；若保留跟踪，至少提交时显式排除（本次评审仅提示，未改动）。

#### 发现 4：计划文档状态已过时

- **位置**：`docs/superpowers/plans/2026-12-05-stomp-chat-port.md:24`（及全文复选框）
- **类别 / 严重度**：documentation / low
- **问题**：实施已完成提交，但文中所有 `- [ ]` 复选框均未勾选；行 24「当前仅启用 `stompClientTest()`」的描述已与现状不符（聚合器现启用 4 个套件：`messageContentCipherTest`、`stompCipherUtilInstrumentedTest`、`stompClientTest`、`chatSocketCodecTest`）。
- **建议**：勾选已完成步骤，或在文首补一行「状态：已完成（实施提交 e642e05…b5d9980）」。

#### 发现 5：Spec 指向机器相关的绝对路径

- **位置**：`docs/superpowers/plans/2026-12-05-stomp-chat-port.md:11`
- **类别 / 严重度**：documentation / low
- **问题**：`C:\Users\DarcyCH\Documents\KMP\DarcyKMP-IM\docs\STOMP长连接实现与服务端约定.md` 为机器特定路径，换环境/换人后失效。
- **建议**：改为姊妹仓库相对说明（如「KMP 仓库 `DarcyKMP-IM/docs/STOMP长连接实现与服务端约定.md`」）。

#### 发现 6：测试清理逻辑不在 finally 中

- **位置**：`docs/superpowers/plans/2026-12-05-stomp-chat-port.md:379-383`
- **类别 / 严重度**：test / low
- **问题**：`encrypt_after_clear_secret_should_return_empty` 在用例内 clear → 断言 → 恢复（`setDHSecret`）；若断言失败，恢复语句被跳过，会污染后续依赖 secret 已设置的用例。
- **建议**：恢复逻辑放入 `finally` 或 `afterEach`。

#### 发现 7：本地单测 barrel 导入与 deep-import 约定矛盾

- **位置**：`docs/superpowers/plans/2026-12-05-stomp-chat-port.md:859-863`（Task 4 约定见行 645；fallback 声明见行 1106）
- **类别 / 严重度**：maintainability / low
- **问题**：Task 5 本地单测从 `library_network` barrel 导入，会拉起 `@kit.NetworkKit` 静态初始化（`StompClient`/`Websockets` → `HttpHelper`），与 Task 4「deep import 避免 barrel 引入 @kit.NetworkKit」的约定相矛盾。文档第 1106 行已声明该风险及迁移 ohosTest 的 fallback，且当前 `LocalUnit.test.ets` 已实际跑通，可作为已知偏差接受。
- **建议**：如后续本地单测出现环境初始化问题，按 fallback 迁移至 `entry/src/ohosTest/ets/test/`；否则保持现状。

---

## 4. 覆盖率与影响

| 指标 | 值 |
|---|---|
| total_files | 6 |
| reviewed_files | 6 |
| skipped_files | 0 |
| coverage_rate | 100% |

- **行为变化**：无。`BuildProfile.ets` 仅构建元数据变化；计划文档为纯新增文档，均无运行时影响。
- **敏感信息**：除发现 1 外，未在 diff 中发现其他密钥/令牌/证书等敏感信息。

---

## 5. 结论与处理建议

1. **优先处理发现 1**（凭据入库风险），其次发现 2（过滤逻辑与签名意图不符，可顺手补测试）。
2. 发现 3~7 为维护性与文档质量问题，可按迭代节奏处理；其中发现 4 建议在计划文档归档前修正状态。
3. 计划文档与已落地代码的一致性良好，本次改动**无阻断问题**。
4. 附带建议：`\.codegenie` 的 worktree 自引用配置会破坏所有依赖 `git status` 的工具链（本次 OCR preview 失败即由其导致），建议单独排查该工具配置。

---

*报告生成：Qoder + `open-code-review-delegate`（OCR delegation 模式，规则来源 `ocr delegate rule`；范围枚举因 `.codegenie` 递归改用 `git status --ignore-submodules=all` 等价实现）。*
