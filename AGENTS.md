# Diario

## 项目概况

面向 macOS 的个人待办与时间线应用：**SwiftUI + AppKit 纯原生应用**，单 Swift Package 同源产出桌面端（`Diario.app`：菜单栏常驻 + 主窗口 + 全局快捷速记/悬浮条）与命令行工具（`diario` CLI），SQLite 本地持久化，纯暗黑主题。

- 沟通、注释、文档用中文；术语以本项目代码与 `docs/REQUIREMENTS.md` 为准。
- 运行环境基准：macOS 27.2+（Apple Silicon `arm64`），Swift 6.4+（CommandLineTools 构建，无完整 Xcode.app，不依赖 `.xcassets`/Storyboard/WidgetKit）。

## 项目结构

```text
Diario/
├── Package.swift   # SwiftPM 工程清单，统一管理 Core / App / CLI 与测试
├── Sources/        # 源码目录（DiarioCore 领域与存储、DiarioApp 界面、DiarioCLI 命令行）
├── Tests/          # 核心模型、解析器与数据层测试
├── scripts/        # .app 打包、测试实例启动与发布脚本（deploy.sh）
├── docs/           # 需求口径、变更日志与待办清单
├── .agents/        # 项目专属 skills（diario-dev / diario-deploy / diario-docs）
├── diario          # 正式版 CLI 二进制（/opt/homebrew/bin/diario 软链目标，未确认更新前勿动）
└── README.md       # 面向用户的使用说明与 CLI 参考
```

## 开发前必读

- 权威需求口径：`docs/REQUIREMENTS.md`（与实现不一致视为缺陷；独立大功能放 `docs/features/`）。
- 更新日志：`docs/changelog.md`；处理清单：`docs/backlog.md`。
- `README.md` 是面向人的项目介绍与使用手册；开发约定以本文件与 `docs/` 为准。

## 核心产品约定

1. **App 与 CLI 同源对等**：桌面端与 `diario` CLI 共用 `DiarioCore`（单一输入语法解析器与单一 SQLite 存储层，不写双实现）；页面核心增删改查 CLI 同步提供。
2. **纯日期与状态推导**：时间戳一律 `YYYY-MM-DD`，统计不展示时长；状态不单独落库，由时间戳推导；删除一律软删进回收站。
3. **纯暗黑原生体验**：聚焦 macOS 暗黑材质与 Liquid Glass 层次，不做浅色模式；交互原生适配中文 IME、非激活浮窗与实时多窗同步。
4. **单人本地应用**：数据全部本地 SQLite 存储，不设内嵌浏览器 Web 服务。

## 环境与命令

- 开发（本机无完整 Xcode.app，CommandLineTools 需指定 `MacOSX26.5.sdk` 以避开 `SwiftUIMacros` 缺失）：

```bash
SDKROOT=/Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk swift build
SDKROOT=/Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk swift test --disable-xctest
./scripts/deploy.sh test            # 跑单测 + 打包并启动隔离测试实例 (/tmp/diario-test)
./scripts/deploy.sh stop-test       # 按 PID 精确停止测试实例
./scripts/deploy.sh prod --confirm  # 正式版发布（仅在用户明确指示后执行）
```

- **两套环境隔离**：开发与测试一律使用独立测试实例（`/tmp/diario-test/DiarioTest.app`、`com.von.diario.test`、`/tmp/diario-test/diario.db`、`⌥⇧Space/D/M`、菜单栏与顶栏 `TEST` 标识），与正式版（`~/Applications/Diario.app`、`com.von.diario.app`、`~/io/app-data/Diario/diario-v2.db`、`⌥Space/D/M`）完全隔离，可并行运行互不干扰；用完按 PID 精确停止。

## 验证要求

```bash
SDKROOT=/Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk swift test --disable-xctest
```

- **两套测试门槛**：必须先通过单测（`swift test`）+ 独立测试实例完整实测验收，才能准备推送正式版。
- 验收标准是需求本身：编译通过、单测全绿不能单独替代真实界面交互与测试库实测验收。

## 代码风格

- 格式化：改动完成后可用系统自带 `swift format`（`/Library/Developer/CommandLineTools/usr/bin/swift-format`）校验/整理，不新引入第三方 formatter，保持风格一致。
- 注释：一律中文、标识符英文。对外契约（公共 API、导出类型、模型字段、配置项）必注一句话职责；关键逻辑只注“为什么”与非显而易见约束（并发、安全边界、失败路径、时序）；不逐行复述、不用模板化注释；自解释代码不加。
- 命名：遵循 Swift API Design Guidelines；同一概念全仓一个名字，不造同义词；业务字段在代码、CLI 输出与 SQLite 列之间保持语义对应。
- 错误与日志：错误不吞，抛出或返回时附带上下文；日志用英文（grep 友好），覆盖关键路径与失败现场，级别恰当。
- 敏感信息不进源码、日志与输出。

## 修改纪律

- 贴合个人自用规模：实现保持直接精简，不为低概率扩展或过度防御堆砌冗余抽象与兜底逻辑。
- 改已有代码前先读它，匹配既有风格。
- 对外 / 不可逆操作（切生产部署、操作真实数据、清理进程/文件）先确认再动。
- 不自造实现：系统框架（SwiftUI/AppKit/Foundation/SQLite3）已有能力直接复用。
- 同一功能两处使用时抽成公共实现；仅一处使用不预先抽象。
- 新增第三方 SwiftPM 依赖前先确认必要性、优先系统框架与标准库；版本锁定，不擅自升级。

## 硬红线

- **正式版持续可用**：初版交付前不覆盖当前在役旧版；初版交付后同样保持正式版一直可用——**除非用户明确说要更新，严禁主动替换、覆盖或重启正式版**（`~/Applications/Diario.app`、根目录 `diario`、`/opt/homebrew/bin/diario` 及 launchd 服务）。
- **生产数据绝不触碰**：`~/io/app-data/Diario/diario-v2.db` 为用户真实生产数据。开发、调试、自动化测试一律只能连接独立测试库，严禁读写生产库。
- **WAL 数据安全**：生产库处于 SQLite WAL 模式；任何备份或迁移前必须先停写并执行 checkpoint，绝不单独拷贝 `.db` 文件。

## 文档纪律

- 行为变更后同步三处：`docs/REQUIREMENTS.md`（或对应 `docs/features/*.md`）、`docs/changelog.md`、`docs/backlog.md` 勾选。
- 需求尚未拍板的细节显式标注待定，不臆造规格。

## Skill 路由

| 场景 | Skill |
|---|---|
| 日常功能迭代 / bug 修复 | `.agents/skills/diario-dev` |
| 测试打包 / 正式版发布 | `.agents/skills/diario-deploy` |
| 文档对齐 | `.agents/skills/diario-docs` |

不预建其他常驻 skill；确需新增时走 `ai-scaffold` 增量。临时 skill 阶段结束即删。

## 原生 macOS 开发避坑经验

- **无 Xcode 构建与单测**：CommandLineTools 下必须指定 `SDKROOT=/Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk`（避开 27.2 SDK 缺失 `SwiftUIMacros`）；单测通过 `swift test --disable-xctest` 并挂载 `libTestingMacros.dylib`。
- **测试与正式并行隔离**：测试实例（`--test-mode`）独立使用 `/tmp/diario-test/DiarioTest.app`、`com.von.diario.test`、`/tmp/diario-test/diario.db`、`⌥⇧Space/D/M`（避开正式版 `⌥` 与 macOS 输入法 `⌃⌥Space`）及菜单栏/顶栏 `TEST` 标识，可与正式版并行互不干扰；正式发布仅经 `./scripts/deploy.sh prod --confirm` 在用户明确确认后执行。
- **顶栏交通灯与点击事件**：`NSWindow` 挂 `.unified` 空 `NSToolbar` 会由透明 `NSToolbarView` 截获顶栏点击；搜索与操作按钮须通过 `NSTitlebarAccessoryViewController`（`.leading`/`.trailing`）挂载。
- **卡片等宽与原生划选文本**：外接鼠标下 `ScrollView(showsIndicators: true)` 会在内容超屏时插入 16px 占宽滚动条导致卡片跳窄，列表统一用 `showsIndicators: false`；封装只读 `NSTextView` 须设 `mouseDownCanMoveWindow = false`、`intrinsicContentSize = noIntrinsicMetric`，且 `sizeThatFits` 严禁将 `.infinity` 传入 `NSTextContainer`。
- **全局材质连贯与消除系统蓝框**：窗口设 `isOpaque = false`、`backgroundColor = .clear` 与 `titlebarSeparatorStyle = .none`；主窗（顶栏/侧栏/主画布）与各浮窗统一共用 `.popover` `.behindWindow` 原生毛玻璃（`blurAlpha = 1.0`，仅调暗色遮罩），避免混搭 `.sidebar`/`.hudWindow`/`NSGlassEffectView` 造成色差断层；macOS 26+ 滚动区须加 `.scrollEdgeEffectHidden(true, for: .all)` 去顶栏渐隐雾带；自定义按钮加 `.focusEffectDisabled()` 且激活窗口时清非输入态 `firstResponder` 消除蓝色焦点框；自控坐标/尺寸的浮窗 `NSPanel` 内嵌 `NSHostingView` 须设 `sizingOptions = []`，可自由缩放且含图片/复杂视图时外包一层 `NSView` 容器隔离 `NSHostingView` 并对图片解码做 `NSCache` 缓存，避免首次显示重置尺寸或 live-resize 抽搐。

## Git 提交管理

- **分支与规范**：默认分支为 `dev`；提交信息采用语义化前缀 + 中文简述（`feat:` / `fix:` / `refactor:` / `docs:` / `chore:`），每次改动聚焦单一主题；提交前确保 `swift test --disable-xctest` 通过。
- **同步节奏**：日常完成独立改动并验证通过后自动做本地 `git commit`；发布正式版（`./scripts/deploy.sh prod --confirm`）并归档 `docs/changelog.md` 后，自动打语义化版本 tag（如 `v2.4.1`）并 `git push` 分支与 tag 到远端。
- **提交边界**：严禁提交根目录 `diario` 二进制、`.build/` 及任何 `.db*` 数据文件，亦不将业务/个人数据写入源码或测试夹具。

## AI 输出要求

- 汇报改动点、影响范围、验证结果、未验证项；明确区分事实与推断。
