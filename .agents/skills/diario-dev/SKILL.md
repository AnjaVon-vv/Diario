---
name: diario-dev
description: Diario 的日常功能迭代与 bug 修复全流程，六步：需求对齐/定性→同源实现→自测与测试版预览→多轮微调→正式版发布→收尾对齐与 Git 同步。用户提出新功能、界面/交互优化、CLI 增强或报告 bug 时使用；不适用于纯调研或仅做文档整理（走 diario-docs）。
---

# diario-dev

> 开工前先读根目录 `AGENTS.md`：红线、两套隔离规则、构建命令与 Git 规范以它为准。

## 适用范围

新功能开发、界面/交互体验优化、CLI 能力扩展，以及运行期缺陷与行为修正。

## 第 1 步：需求对齐 / 问题定性

- **新功能与交互优化**：先查现有实现与 `docs/REQUIREMENTS.md`，识别未明说但选错代价高的细节（交互入口、默认状态/尺寸、持久化范围、窄窗回退、与 CLI/快捷键的联动）；存在真实取舍时给出选项、利弊与推荐并确认后再开工；方案唯一且明确时直接推进。
- **Bug 修复**：先在代码或隔离测试实例中定位根因（能复现先复现，证伪则附证据停止），不靠猜打表面补丁。

## 第 2 步：同源实现与精简测试

- **App / CLI 同源**：数据模型、输入语法解析与 SQLite 存储统一写在 `DiarioCore`，严禁双实现；Schema 变更保持向后兼容（新增列带默认值，精简 UI 时不轻易删库列）。
- **现态代码与注释**：改已有代码前先读上下文，复用现有组件与主题 token；注释只写现态职责与非显而易见约束，**不写进行时状态、事故现场或历史修补叙事**，修改过程中顺手清理已有无用注释。
- **必要测试与脱敏**：只写有长期回归价值的必要单测（集中在 `Tests/DiarioCoreTests/`），不堆砌无用测试文件；一次性排查测试用完即删；**测试夹具、注释与文档示例一律使用通用脱敏样例，严禁带入个人真实任务词或业务字段名**。

## 第 3 步：自测与隔离测试版预览

- 执行 `./scripts/deploy.sh test`：自动跑全量单测（`swift test --disable-xctest`）、Debug 编译、停止旧测试实例并拉起隔离测试版（`/tmp/diario-test/DiarioTest.app`，测试库 `/tmp/diario-test/diario.db`，快捷键 `⌥⇧Space/D/M`）。
- **保持测试版运行供用户直观看效果**，简明汇报改动点、验证结果与待实测项；同步将面向用户的行为变化写入 `docs/changelog.md` 的 `## Unreleased` 顶部。
- 独立改动验证通过后自动做本地语义化 `git commit`（`feat:` / `fix:` / `refactor:`）。
- **硬红线**：除非用户明确说“发布 / 改好自测完直接发布”，严禁触碰正式版与生产库。

## 第 4 步：多轮微调收敛

- 用户在测试版验收后提出细节调整时，回到第 2–3 步快速迭代并重拉测试版（`./scripts/deploy.sh test`），同步更新 `docs/changelog.md` 的 `Unreleased`，直到用户满意。

## 第 5 步：发布正式版（仅用户明确指令后执行）

1. **归档变更日志**：将 `docs/changelog.md` 的 `## Unreleased` 归档为 `## vX.Y.Z（YYYY-MM-DD）`（新功能升次版本，修复/微调升修订号）。
2. **停止测试版并发布正式版**：执行 `./scripts/deploy.sh stop-test && ./scripts/deploy.sh prod --confirm`，确认单测全绿、Release 编译成功、正式版拉起且 CLI 读取生产库正常。

## 第 6 步：收尾对齐与 Git 同步

每次迭代收尾（尤其是发布正式版前后），按以下清单逐项核对，改动须**按现态直接写对（必要时整段/整块重写），不层层打补丁式无限增补**：

1. **文档对齐**：核对 `docs/REQUIREMENTS.md`（或对应 `docs/features/*.md`）、`docs/changelog.md`、`docs/backlog.md` 与 `README.md`，确保规格描述与当前实现完全一致。
2. **全局 `diario` skill 按需同步**：仅当 CLI 高频能力、核心语法或关键边界有重要变化时才更新全局 `diario` skill；全局 skill 不枚举所有冷门命令与参数（平时用高频用法或 `diario --help` 现查）。
3. **项目 Skill / `AGENTS.md` 自检**：检查项目内 skill 与 `AGENTS.md` 是否有过时规则或需修正的经验；涉及写入规则/经验前先给草案等用户确认。
4. **Git 提交与推送**：核对 `git status` 无二进制产物、`.build/` 或 `.db*` 混入，按语义化前缀提交；正式版发布后打语义化 tag（`git tag -a vX.Y.Z -m "Release vX.Y.Z"`）并将 `dev` 分支与 tag 推送至远端。
5. **收尾汇报**：明确列出本次文档、全局 skill、项目提示词/skill 的更新与核对结论。

## 原生 macOS 交互与实现经验（长期复用）

- **可拖拽双栏分隔线**：分隔线自身会随占比横移，`DragGesture` 必须用 `coordinateSpace: .global` 防抖；置于 `ScrollView` 内双栏 `HStack` 时加 `.fixedSize(horizontal: false, vertical: true)` 撑满高度；`NSCursor.push/pop` 须状态位配对并在 `onDisappear` 兜底归还。
- **浮窗自由缩放防抽搐**：可调尺寸的 `NSPanel` 内含图片或复杂 SwiftUI 视图时，用 `NSView` 容器隔离 `NSHostingView`（设 `sizingOptions = []`），并对本地图片解码加内存缓存（`NSCache`），避免 live-resize 时 SwiftUI `fittingSize` 反拉窗口。
- **无 WebView 富文本与图片**：编辑态内联图片用 `NSTextAttachment` 与 Markdown 源码双向映射，剪贴板优先读无损 PNG/文件流；表格、数学公式与安全内联 HTML 走原生解析渲染并保证宽内容可横滑、文本可划选复制；浮窗内点图弹出独立看图浮窗，不抢焦跳回主窗，看图器不放删除键。
- **编辑态与快插防误操作**：编辑态改优先级不立即触发列表重排跳走，保存或退出时落库；速记快插区单选维度（项目/优先级）二次点击自动替换旧 token，多选维度（标签）自动去重；备注与子任务共存，有值才展示，宽窗双栏、窄窗自动回退纵向堆叠。

红线：见 `AGENTS.md`「硬红线」一节。
