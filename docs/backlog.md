# 处理清单

> 按三类维护，完成项勾选并注明完成日期。

## 文档缺口

- [x] 对齐并更新 `docs/REQUIREMENTS.md`：完成 5 轮功能 + 4 轮样式/图标/交互终版细化并定稿（完成：2026-12-02）
- [x] `⌥D` 正在做悬浮条内条目展开详情的具体视觉样式已确认（形态 B：向靠屏内侧滑出独立玻璃详情气泡）（完成：2026-12-02）
- [x] `docs/DEVELOPMENT.md` 与 `docs/features/desktop-app.md` 已归档至 `legacy/docs/` 并同步更新文档索引（完成：2026-12-03）
- [x] `scripts/deploy.sh` 已补齐 SwiftPM 构建、单测门槛、图标生成、隔离测试实例（`test`/`stop-test`）与带备份防误触的正式发布流程（`prod --confirm`）（完成：2026-12-03）

## 待办

- [x] 梳理新版全部功能细节、定制图标、侧栏、编辑卡与浮窗交互并完成终版预览确认（完成：2026-12-02）
- [x] 阶段 A：搭建 SwiftPM 工程骨架、`DiarioCore`（纯净 SQLite Schema / 单一解析器 / CRUD·排序·批量·子任务·附图·导出 / `import-legacy`）、`DiarioCLI` 与全面单测（完成：2026-12-02）
- [x] 阶段 B：实现 `DiarioApp` 两栏 Liquid Glass 纯暗黑主窗口（可折叠侧栏 + 彩色图标 + 待办/总览/管理 + 按需展开卡 + 批量编辑）与 `./scripts/deploy.sh test` 独立测试包（完成：2026-12-02）
- [x] 阶段 C：实现菜单栏版本 A 彩色自绘图标与角标、`⌥Space` 速记窗（含 `⌘V` 贴图）、`⌥D` 智能贴边悬浮条（含形态 B 内侧详情气泡）与 `⌥M`/`⌘W`/红叉隐藏控制及 CLI 实时通知同步（完成：2026-12-02）
- [x] 阶段 D-1：完成旧版生产库停写确认、WAL checkpoint、双份时间戳备份，并由隔离迁移 subagent 导入正式新库 `~/io/app-data/Diario/diario-v2.db` 且逐行逐字节核验 100% 一致（完成：2026-12-03）
- [x] 阶段 D-2：执行 `./scripts/deploy.sh prod --confirm` 发布正式版 `~/Applications/Diario.app` 与 `/opt/homebrew/bin/diario` 并拉起验证（完成：2026-12-03）

## 已知问题（旧版源码核实，新版须根治）

- [x] CLI `diario reopen` 错清 `ended`（DDL）而非 `done_at`（已在 `DiarioCore`/`DiarioCLI` 根治并加单测回归，完成：2026-12-02）
- [x] 元数据筛选条与快捷片未过滤 `deleted=0`，回收站项目/标签会泄漏显示（已在 `activeProjects`/`activeTags` 根治并加单测回归，完成：2026-12-02）
- [x] 输入语法解析器在已有合法 `&日期` 后会吞掉后续 `&xxx`（如 `Q&A`），且 `&31号` 小月未顺延（已在 `InputParser` 根治并加单测回归，完成：2026-12-02）
- [x] 「正在做」区拖拽排序未按 `sort` 渲染导致弹回，跨分组拖拽静默失败（已在 `TodoBoardView`/`DiarioStore` 根治，完成：2026-12-02）
- [x] 中文输入法（IME）合成态按回车误触发提交/保存（已在 `IMEAwareComposerTextView` 与原生 SwiftUI 控件根治，完成：2026-12-02）
- [x] 长标题截断后单击展开仍看不到完整标题；管理页就地重命名失败节点消失；切视图后快捷键误操作今日列表（已在阶段 B 主窗口根治，完成：2026-12-02）
- [x] 正在做悬浮条用 UTC 计算“今天”（00:00~08:00 跨天偏差）、emoji 截断乱码、超出高度无法滚动，且浮窗未跟随主题色（已在 `FloatingPanels.swift` 根治，完成：2026-12-02）
- [x] 速记小窗靠 400ms 轮询总条数变化自动隐藏容易误关，位置保存依赖失焦副作用（已在 `QuickCaptureController` 根治，完成：2026-12-02）
