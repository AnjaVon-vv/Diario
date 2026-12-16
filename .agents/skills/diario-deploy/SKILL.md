---
name: diario-deploy
description: Diario 的测试实例启动与正式版打包发布流程。用户要求“启动测试版验收 / 打包发布 / 更新正式版”时使用；用法：区分测试验收（test）与更新正式版（prod），正式版更新仅在用户明确指示时执行；不适用于日常编码调试。
---

# diario-deploy

> 开工前先读根目录 `AGENTS.md`：红线、两套隔离与正式版可用性约束以它为准。
> 不自行新建常驻 skill；确需新增走 `ai-scaffold` 增量。

目标：把“独立测试实例验收”与“正式版安全发布”收敛为可重复执行的单一路径，避免误触生产库或破坏在役正式版。

构建、打包与发布命令统一维护在 `scripts/deploy.sh`（改命令只改脚本，不在本文件堆命令）。流程与决策点：

1. **分流确认**：
   - **测试验收（`./scripts/deploy.sh test`）**：编译产物 → 组装独立测试 `.app` / 测试 CLI → 连接独立测试库（`/tmp/diario-test/diario.db`）运行；严禁接触 `~/io/app-data/Diario/diario.db`。
   - **推送正式版（`./scripts/deploy.sh prod`）**：**必须同时满足三个前提**——① `swift test` 全绿；② 独立测试实例实测通过；③ **用户明确指示更新正式版**。缺一不可。
2. **发布前安全动作（仅 `prod`）**：
   - 核对旧正式版/在役进程状态；涉及数据结构变更或首次切换架构前，先停写并执行 SQLite WAL checkpoint 后再备份生产库，绝不单独拷贝 `diario.db`。
   - 保留上一个可用正式版备份路径，便于异常回滚。
3. **执行**：运行 `scripts/deploy.sh <test|prod>`；任一步失败立即中止并如实报错。
4. **发布后验证**：
   - `test`：核对测试实例启动、核心增删改查、快捷键/浮窗与 CLI 读写测试库正常；验收完按 PID 精确停止并清理 `/tmp/diario-test`。
   - `prod`：核对正式版 `~/Applications/Diario.app` 常驻拉起正常、历史数据可读、`/opt/homebrew/bin/diario` CLI 可用；异常立即切回上一个可用版本并报告。

红线：见 `AGENTS.md`「硬红线」一节——**除非用户明确说要更新，严禁主动替换、覆盖或重启正式版**。
