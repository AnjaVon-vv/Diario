# Diario — 个人待办与时间线（原生 macOS 版）

面向 macOS 的纯原生个人待办与时间线应用（SwiftUI + AppKit，单 Swift Package 同源产出 `Diario.app` 与 `diario` CLI），纯暗黑 Liquid Glass 风格，SQLite 本地持久化，零内嵌 Web 服务。

文档地图：[权威需求口径](docs/REQUIREMENTS.md) · [更新日志](docs/changelog.md) · [处理清单](docs/backlog.md) · [Agent 约定](AGENTS.md)

---

## 核心特性与操作

- **菜单栏常驻**：仅显示在菜单栏（不占 Dock），左键唤起/隐藏主窗口，右键打开速记、正在做悬浮条或退出应用；点击主窗红叉或按 `⌘W` 仅隐藏窗口不退出常驻进程。
- **全局快捷键（正式版）**：
  - `⌥Space`：快速记下浮窗（支持自由拖拽定位与八边缩放记忆、`⌘V` 粘贴截图附图、四行快插与图形化日历指定日期）
  - `⌥D`：正在做悬浮条显隐（自由拖拽/改大小、拖近屏边自动贴边、原生毛玻璃暗度可在偏好设置调节、顶栏 `＋` 快速从待办移入、点击条目向内侧滑出可自由划选复制的详情气泡）
  - `⌥M`：主窗口显隐切换（主窗口默认分配给所有桌面）
- **快捷录入语法（App 与 CLI 唯一解析器）**：
  - 首行：`¥项目`（末个生效）、`#标签`（多个）、`@高/@中/@无`（`@低`=无）、`&日期`（`&今天`/`&明天`/`&后天`/`&昨天`/`&前天`/`&周X`/`&N号`/`&YYYY-MM-DD`/`&M-D`/`&M月D日`），其余行作备注（支持 Markdown 与可点击 URL）；中文 IME 原生兼容，回车换行、`⌘⏎` 提交。
- **待办 / 总览 / 管理**：
  - **待办**：顶部「正在做」+ 下方「高 / 中 / 无」分组，支持同组与跨分组直接拖拽排序；点击任务原地展开为只读玻璃详情卡（标题与备注均可自由划选复制、轻点标题或顶栏直接折叠、右上支持一键复制完整内容与进入编辑态），含子任务检查清单与本地附图；支持完整批量编辑与 5 秒撤销。
  - **总览**：今天 / 本周 / 本月 / 全部 / 自定义区间 + 可折叠「区间统计」（点击统计项联动过滤）+ 全量按天时间线（归属优先级：完成日 > 开始日 > 创建日；「今天」同步显示跨天仍在做的任务）。
  - **管理**：项目 / 标签 / 保存的筛选 / 回收站 / 偏好设置（暗黑强调色自由取色器 + 悬浮条默认暗度实时预览）。
- **主窗口键盘快捷键**：`⌘N` / `n` 新建、`/` 搜索、`⌥⌘S` 折叠侧栏、`⌘W` 隐藏主窗、`⌘1/2/3` 切页、`j/k` 或 `↑/↓` 移动、`Enter` 展开/收起、`x` 完成、`s` 开始、`1/2/3` 设优先级、`⌘⌫` 移入回收站、`Esc` 收起弹层。

---

## `diario` CLI（与 App 共用 `DiarioCore`）

全局命令 `/opt/homebrew/bin/diario`（软链至仓库 `diario`），默认读写正式库 `~/io/app-data/Diario/diario-v2.db`，写入后经 macOS 分布式通知实时刷新运行中的 `Diario.app`：

```bash
diario add "排查超时 ¥账号系统 #紧急 @高 &今天"   # 同源快捷语法录入
diario ls [--status todo|doing|done] [--project X] [--tag X] [--pri high|med|none] [--q 词] [--json]
diario begin <id> / done <id> / reopen <id>      # 开始 / 完成 / 重开
diario edit <id> [--title ...] [--pri ...] [--project ...] [--tags a,b] [--note ...] [--started ...] [--ended ...] [--done-at ...]
diario rm <id> / restore <id> / purge <id> / trash [--json]
diario projects [--add 名] [--rm 名 [--cascade]] [--color #HEX] [--icon 徽标] [--json]
diario tags [--add 名] [--rm id] [--color #HEX] [--json]
diario filters [--json]
diario export json|csv [-o 文件]                 # 全量导出
diario config [key value]                        # 后台配置查看/修改（如 density）
diario open [app路径] / status                   # 唤起主窗 / 查看数据库概况
diario --db /tmp/diario-test/diario.db ls        # 显式指定隔离测试库
```

---

## 测试与正式环境清晰区分

| 维度 | 正式版（`prod`） | 隔离测试版（`test`） |
|---|---|---|
| **应用路径 / Bundle ID** | `~/Applications/Diario.app`（`com.von.diario.app`） | `/tmp/diario-test/DiarioTest.app`（`com.von.diario.test`） |
| **数据库与附件** | `~/io/app-data/Diario/diario-v2.db` + `attachments/` | `/tmp/diario-test/diario.db` + `attachments/` |
| **全局快捷键** | `⌥Space` / `⌥D` / `⌥M` | `⌥⇧Space` / `⌥⇧D` / `⌥⇧M` |
| **菜单栏与界面标识** | 纯净紫杯子图标、界面无测试标 | 菜单栏图标带 `TEST`、顶栏与浮窗带琥珀色 `TEST` 徽章 |
| **构建与启停脚本** | `./scripts/deploy.sh prod --confirm` | `./scripts/deploy.sh test` / `./scripts/deploy.sh stop-test` |

## 开发与构建

```bash
SDKROOT=/Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk swift test --disable-xctest
./scripts/deploy.sh test            # 单测 + 编译启动隔离测试实例 (/tmp/diario-test)
./scripts/deploy.sh stop-test       # 精确停止测试实例
./scripts/deploy.sh prod --confirm  # 正式版发布（仅确认后执行）
```
