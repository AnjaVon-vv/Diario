---
name: diario-docs
description: Diario 的文档对齐流程：行为变更后同步 docs/REQUIREMENTS.md、docs/changelog.md、docs/backlog.md 及 README.md，或整理文档缺口。用户说“对齐文档 / 更新需求文档 / 补 changelog / 整理 backlog”时使用；用法：说明本次变更范围即可；经 diario-dev 完成的迭代已在其第 6 步覆盖，无需重复调用；不适用于新增 docs 目录结构（走 ai-scaffold 增量）。
---

# diario-docs

> 开工前先读根目录 `AGENTS.md`：红线与文档纪律以它为准。
> 不自行新建常驻 skill；确需新增走 `ai-scaffold` 增量。

目标：让文档与当前实现保持对齐，缺口显式登记、不做无关扩写。

1. 对照本次改动的代码与行为，列出受影响的文档条目。
2. **`docs/REQUIREMENTS.md`（及 `docs/features/*.md`）**：已核实的行为/口径变更同步进对应小节；未拍板或未实现项标 `<!-- TODO(待补): ... -->` 并登记进 backlog，不臆造规格。
3. **`docs/changelog.md`**：新条目逆序写入 `Unreleased` 顶部，一行一条，只记面向使用者的行为变化。
4. **`docs/backlog.md`**：勾选已完成项（注明完成日期）；新发现的缺口或问题按分类登记（带来源日期）。
5. **`README.md`**：仅当用户用法、快捷键或 CLI 命令发生变化时同步更新。
6. 汇报：列出更新了哪些文档点、登记了哪些缺口。
