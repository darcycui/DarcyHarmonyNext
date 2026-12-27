# 记录 STOMP 客户端-服务端对齐审查发现 Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** 将 2026-12-26 STOMP 客户端-服务端对齐只读审查中发现的阻塞项、行为偏差、功能缺口与服务端侧注意项落盘为正式审查发现文档，供后续修复与联调追溯。

**Architecture:** 只读审查结论汇总为一份新的审查发现文档，沿用 `docs/superpowers/reviews/` 目录与 `2026-12-05-open-code-review-评审报告.md` 的命名约定；不改动任何业务代码，不改动服务端仓库，不改动原计划文档。

**Tech Stack:** Markdown（中文）。

**Spec:** 来源为 `docs/superpowers/plans/2026-12-26-stomp-client-server-alignment-review.md` 的执行结论（审查发现已在会话中产出）。

## Global Constraints

- 文档正文使用简体中文。
- 只读审查结论，不修改客户端/服务端业务代码。
- 每条结论保留 `file:line` 证据与结论分类（阻塞对齐 / 行为偏差 / 功能缺口 / 服务端侧注意项）。
- 文档保留在 `docs/superpowers/` 下，不删除。

## Review Focus

- 文档中的证据路径与行号需与审查结论一致，避免转写漂移。
- 待联调验证项须单独成节，不得与已静态确认结论混淆。

---

### Task 1: 新增 STOMP 对齐审查发现文档

**Files:**
- Create: `docs/superpowers/reviews/2026-12-27-stomp-client-server-alignment-review-审查发现.md`
- Read: `docs/superpowers/plans/2026-12-26-stomp-client-server-alignment-review.md`

**Interfaces:**
- Consumes: 上一轮会话中已核实的审查结论（含源码 `file:line` 与 Spring 6.2.17 jar 字节码/Jackson 实测证据）。
- Produces: 审查发现文档，含：标题与审查范围、结论速览表、逐项核对（11 个核对项，固定模板：服务端行为/客户端实现/结论/影响/建议）、待联调验证项。

- [x] **Step 1: 创建审查发现文档**

按上述结构写入 `docs/superpowers/reviews/2026-12-27-stomp-client-server-alignment-review-审查发现.md`，内容取自会话中已输出的完整审查结论，服务端路径基准与客户端路径基准在文首声明。

- [x] **Step 2: 回读校验**

读取新建文档，确认：标题/范围/速览表/11 项核对/待联调项齐全，每条含 `file:line` 与服务端/客户端行为、结论分类、影响、建议，且未修改其他文件。

- [x] **Step 3: 汇报完成**

告知用户文档路径与章节结构，不执行编译/测试（本次仅文档变更）。
