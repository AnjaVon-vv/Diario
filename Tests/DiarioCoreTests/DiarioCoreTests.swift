import DiarioCore
import Foundation
import Testing

/// 生成测试用独立临时数据库路径并在结束时安全清理（绝不触碰生产库）。
private func makeTempStore() throws -> (store: DiarioStore, dir: URL) {
    let dir = FileManager.default.temporaryDirectory
        .appendingPathComponent("diario-unittest-\(UUID().uuidString)", isDirectory: true)
    let dbURL = dir.appendingPathComponent("test.db")
    let store = try DiarioStore(databaseURL: dbURL)
    return (store, dir)
}

private func fixedDate(_ stamp: String) -> Date {
    DateStamp.date(from: stamp)!
}

@Suite("InputParser 单一输入语法解析器")
struct InputParserTests {
    // 基准日期与旧 parse_test.go 保持一致：2026-11-12（周四）
    private let baseNow = fixedDate("2026-11-12")

    @Test("覆盖旧版全部 13 组基准语法用例")
    func legacyParityCases() {
        struct Case {
            let name: String
            let input: String
            let title: String
            let project: String
            let tags: [String]
            let priority: TaskPriority?
            let started: String
        }

        let cases: [Case] = [
            Case(name: "纯标题", input: "买猫粮", title: "买猫粮", project: "", tags: [], priority: nil, started: ""),
            Case(name: "全套语法", input: "修登录超时 ¥账号系统 #阶段:联调 #紧急 @高 &昨天", title: "修登录超时", project: "账号系统", tags: ["阶段:联调", "紧急"], priority: .high, started: "2026-11-11"),
            Case(name: "日期词带时刻后缀忽略", input: "写周报 &昨天15:00", title: "写周报", project: "", tags: [], priority: nil, started: "2026-11-11"),
            Case(name: "纯时刻区间无日期词保留原文", input: "杂事 &9:30-11:00", title: "杂事 &9:30-11:00", project: "", tags: [], priority: nil, started: ""),
            Case(name: "中文时刻无日期词保留", input: "夜 &零点", title: "夜 &零点", project: "", tags: [], priority: nil, started: ""),
            Case(name: "周三已过顺延下周", input: "会 &周三六点半", title: "会", project: "", tags: [], priority: nil, started: "2026-11-18"),
            Case(name: "周天等同周日", input: "检查 &周天", title: "检查", project: "", tags: [], priority: nil, started: "2026-11-15"),
            Case(name: "星期天同义", input: "检查 &星期天", title: "检查", project: "", tags: [], priority: nil, started: "2026-11-15"),
            Case(name: "N号已过顺延下月", input: "对账 &11号3点", title: "对账", project: "", tags: [], priority: nil, started: "2026-12-11"),
            Case(name: "前天", input: "杂事 &前天", title: "杂事", project: "", tags: [], priority: nil, started: "2026-11-10"),
            Case(name: "@低视为无", input: "x @低", title: "x", project: "", tags: [], priority: TaskPriority.none, started: ""),
            Case(name: "¥最后一个生效", input: "a ¥甲 ¥乙", title: "a", project: "乙", tags: [], priority: nil, started: ""),
            Case(name: "非法日期保留原文", input: "事 &32号", title: "事 &32号", project: "", tags: [], priority: nil, started: ""),
        ]

        for c in cases {
            let got = InputParser.parse(c.input, now: baseNow)
            #expect(got.title == c.title, Comment(rawValue: c.name))
            #expect(got.project == c.project, Comment(rawValue: c.name))
            #expect(got.tags == c.tags, Comment(rawValue: c.name))
            #expect(got.priority == c.priority, Comment(rawValue: c.name))
            #expect(got.started == c.started, Comment(rawValue: c.name))
        }
    }

    @Test("修复旧版 Bug：已有日期后不吞 Q&A 及后续 &xxx，&31号小月顺延，支持明天/后天与多行备注")
    func bugFixesAndEnhancements() {
        // 1. 已有合法 &今天 后，不吞后续 Q&A 或 &其他
        let qa = InputParser.parse("整理 Q&A 与 &附注 &今天", now: baseNow)
        #expect(qa.started == "2026-11-12")
        #expect(qa.title == "整理 Q&A 与 &附注")

        let qaAfterDate = InputParser.parse("文档 &明天 &附注 Q&A", now: baseNow)
        #expect(qaAfterDate.started == "2026-11-13")
        #expect(qaAfterDate.title == "文档 &附注 Q&A")

        // 2. &后天
        let afterTomorrow = InputParser.parse("发布 &后天", now: baseNow)
        #expect(afterTomorrow.started == "2026-11-14")

        // 3. &31号 在 11 月（30 天小月）自动顺延到 12 月 31 日
        let day31 = InputParser.parse("月底盘点 &31号", now: baseNow)
        #expect(day31.started == "2026-12-31")
        #expect(day31.title == "月底盘点")

        // 4. 多行备注原样保留
        let multi = InputParser.parse("写方案 ¥Diario #阶段:设计\n第一行备注\n第二行 https://example.com", now: baseNow)
        #expect(multi.title == "写方案")
        #expect(multi.project == "Diario")
        #expect(multi.tags == ["阶段:设计"])
        #expect(multi.note == "第一行备注\n第二行 https://example.com")

        // 5. 显式日历日期（&YYYY-MM-DD / &M-D / &M月D日）及非法公历日期保留原文
        let exact = InputParser.parse("上线验收 &2026-12-25", now: baseNow)
        #expect(exact.started == "2026-12-25")
        #expect(exact.title == "上线验收")

        let md = InputParser.parse("复盘 &12-08", now: baseNow)
        #expect(md.started == "2026-12-08")
        #expect(md.title == "复盘")

        let cnDate = InputParser.parse("总结 &12月31日", now: baseNow)
        #expect(cnDate.started == "2026-12-31")
        #expect(cnDate.title == "总结")

        let invalidExact = InputParser.parse("测试 &2026-02-30", now: baseNow)
        #expect(invalidExact.started.isEmpty)
        #expect(invalidExact.title == "测试 &2026-02-30")
    }

    @Test("快速记下复选框子任务语法：缩进作描述，绝不误伤普通无序列表备注")
    func subtaskCheckboxSyntaxAndDescriptions() throws {
        // 1. 普通无序列表继续作普通备注，绝不误判为子任务
        let plainBullet = InputParser.parse("整理要点\n- 第一条\n- 第二条", now: baseNow)
        #expect(plainBullet.subtasks.isEmpty)
        #expect(plainBullet.note == "- 第一条\n- 第二条")

        // 2. 标准 - [ ] / - [x] 与简写 [] / [x]，缩进行归为上一条子任务描述
        let raw = """
        发布 v2.1 ¥Diario #发版 @高 &今天
        - [ ] 跑全量单测
          记得核对 Schema v4 日志
          https://example.com
        - [x] 更新 changelog
        [] 补充验证截图
        普通收容行
        """
        let parsed = InputParser.parse(raw, now: baseNow)
        #expect(parsed.title == "发布 v2.1")
        #expect(parsed.project == "Diario")
        #expect(parsed.tags == ["发版"])
        #expect(parsed.priority == .high)
        #expect(parsed.started == "2026-11-12")
        #expect(parsed.note.isEmpty)
        #expect(parsed.subtasks.count == 4)
        #expect(parsed.subtasks[0] == ParsedSubtask(title: "跑全量单测", note: "记得核对 Schema v4 日志\nhttps://example.com", done: false))
        #expect(parsed.subtasks[1] == ParsedSubtask(title: "更新 changelog", note: "", done: true))
        #expect(parsed.subtasks[2] == ParsedSubtask(title: "补充验证截图", note: "", done: false))
        #expect(parsed.subtasks[3] == ParsedSubtask(title: "普通收容行", note: "", done: false))

        // 3. 端到端通过 createFromInput 落库验证
        let (store, dir) = try makeTempStore()
        defer { try? FileManager.default.removeItem(at: dir) }
        let created = try store.createFromInput(raw, now: baseNow)
        #expect(created.note.isEmpty)
        #expect(created.subtasks.count == 4)
        #expect(created.subtasks[0].note == "记得核对 Schema v4 日志\nhttps://example.com")
        #expect(created.subtasks[1].done)

        // 4. 备注与子任务共存：复选框之前的普通文本作备注，复选框起作子任务
        let mixedRaw = """
        版本发布 ¥Diario
        重点回归性能与启动时间
        - [ ] 核对单测
          包含迁移测试
        - [x] 更新文档
        """
        let mixed = try store.createFromInput(mixedRaw, now: baseNow)
        #expect(mixed.note == "重点回归性能与启动时间")
        #expect(mixed.subtasks.count == 2)
        #expect(mixed.subtasks[0].title == "核对单测")
        #expect(mixed.subtasks[0].note == "包含迁移测试")
        #expect(mixed.subtasks[1].done == true)
    }

    @Test("内联 Markdown 附图解析：图文穿插顺序、未引用存量兜底、pending 替换与删除清理")
    func inlineMarkdownImageParsing() {
        let a1 = TaskAttachment(id: 1, taskID: 10, subtaskID: nil, filename: "img1.png", originalName: "截图1.png", createdAt: "2026-12-07")
        let a2 = TaskAttachment(id: 2, taskID: 10, subtaskID: nil, filename: "img2.png", originalName: "截图2.png", createdAt: "2026-12-07")
        let text = "第一段说明\n![截图1.png](attachment:img1.png)\n第二段说明"
        let parsed = InlineMarkdownParser.parse(text: text, attachments: [a1, a2])

        #expect(parsed.segments == [
            .text("第一段说明"),
            .image(alt: "截图1.png", attachment: a1),
            .text("第二段说明"),
        ])
        #expect(parsed.unreferenced == [a2])

        let replaced = InlineMarkdownParser.replacePendingTokens(
            in: "前置\n![图](pending:abc123)\n后置",
            mapping: ["abc123": "img1.png"]
        )
        #expect(replaced == "前置\n![图](attachment:img1.png)\n后置")

        let cleaned = InlineMarkdownParser.removingReference(filename: "img1.png", from: text)
        #expect(cleaned == "第一段说明\n第二段说明")
    }

    @Test("备注安全内联 HTML 与 Markdown 样式解析：颜色、字号、高亮、标题及非白名单安全保留")
    func richNoteHTMLAndMarkdownParsing() {
        let raw = """
        ## 发版重点
        > 注意回归 <span style="color:red; font-size:16px; font-weight:bold">关键路径</span> 与 <mark>高亮项</mark>
        - 兼容 <font color="#60a5fa" size="5">蓝字大号</font> 和 <u>下划线</u>
        忽略危险标签 <script>alert(1)</script>
        """
        let lines = RichNoteParser.parse(raw, baseFontSize: 12.5)
        #expect(lines.count == 4)

        // 1. Markdown 二级标题
        #expect(lines[0].kind == .heading(2))
        #expect(lines[0].runs.first?.text == "发版重点")
        #expect(lines[0].runs.first?.style.bold == true)
        #expect(lines[0].runs.first?.style.fontSize == 16.0)

        // 2. 引用 + <span style> + <mark>
        #expect(lines[1].kind == .quote)
        let redRun = lines[1].runs.first { $0.text == "关键路径" }
        #expect(redRun?.style.colorHex == "#F87171")
        #expect(redRun?.style.fontSize == 16.0)
        #expect(redRun?.style.bold == true)
        let markRun = lines[1].runs.first { $0.text == "高亮项" }
        #expect(markRun?.style.backgroundHex == "#FACC15")

        // 3. 列表 + <font> + <u>
        #expect(lines[2].kind == .bullet)
        let fontRun = lines[2].runs.first { $0.text == "蓝字大号" }
        #expect(fontRun?.style.colorHex == "#60A5FA")
        #expect(fontRun?.style.fontSize == 18.0)
        let uRun = lines[2].runs.first { $0.text == "下划线" }
        #expect(uRun?.style.underline == true)

        // 4. 非白名单标签安全原样保留为纯文本
        #expect(lines[3].runs.map(\.text).joined().contains("<script>alert(1)</script>"))
    }

    @Test("GFM Markdown 表格与 LaTeX 数学公式解析")
    func markdownTableAndMathFormulaParsing() {
        let note = """
        归一化公式：
        $$
        \\text{score} = \\text{round}\\left(\\frac{x}{\\max(x)} \\times w,\\ 2\\right)
        $$
        | 字段 | 类型 (`type`) | 说明 |
        | :--- | :---: | ---: |
        | 主键 `id` | ✅ 必填 | ❌ `NULL` |
        行内变量 $x^2 + \\alpha$ 说明
        """
        let parsed = InlineMarkdownParser.parse(text: note, attachments: [])
        #expect(parsed.segments.count == 4)

        // 1. 块级数学公式
        guard case .mathBlock(let formula) = parsed.segments[1] else {
            Issue.record("预期第 2 段为 mathBlock")
            return
        }
        let ast = MathFormulaParser.parse(formula)
        if case .sequence(let nodes) = ast {
            #expect(nodes.contains { if case .delimited(open: "(", close: ")", body: _) = $0 { return true }; return false })
        } else {
            Issue.record("预期数学 AST 为 sequence")
        }

        // 2. GFM Markdown 表格
        guard case .table(let table) = parsed.segments[2] else {
            Issue.record("预期第 3 段为 table")
            return
        }
        #expect(table.headers == ["字段", "类型 (`type`)", "说明"])
        #expect(table.alignments == [.leading, .center, .trailing])
        #expect(table.rows.count == 1)
        #expect(table.rows[0] == ["主键 `id`", "✅ 必填", "❌ `NULL`"])

        // 3. 行内简单公式转 Unicode
        #expect(MathFormulaParser.inlineUnicodeIfSimple(#"x^2 + \alpha"#) == "x² + α")
        #expect(MathFormulaParser.inlineUnicodeIfSimple(#"\frac{a}{b}"#) == nil)
    }
}

@Suite("DiarioStore 数据层与旧版 Bug 回归测试")
struct DiarioStoreTests {
    @Test("reopen 仅清空 done_at，绝不误清 ended 截止日期（旧版严重 Bug 回归）")
    func reopenPreservesDeadline() throws {
        let (store, dir) = try makeTempStore()
        defer { try? FileManager.default.removeItem(at: dir) }

        let task = try store.createTask(
            title: "发版检查",
            created: "2026-12-01",
            started: "2026-12-01",
            ended: "2026-12-05"
        )
        let done = try store.completeTask(id: task.id, asOf: "2026-12-02")
        #expect(done.status(asOf: "2026-12-02") == .done)
        #expect(done.doneAt == "2026-12-02")
        #expect(done.ended == "2026-12-05")

        let reopened = try store.reopenTask(id: task.id)
        #expect(reopened.doneAt.isEmpty)
        #expect(reopened.ended == "2026-12-05")
        #expect(reopened.status(asOf: "2026-12-02") == .doing)
    }

    @Test("activeProjects 与 activeTags 严格隔离回收站软删任务（旧版泄漏 Bug 回归）")
    func metaFiltersOutDeletedTasks() throws {
        let (store, dir) = try makeTempStore()
        defer { try? FileManager.default.removeItem(at: dir) }

        let active = try store.createTask(title: "保留任务", projectName: "活跃项目", tags: ["活跃标签"])
        let deleted = try store.createTask(title: "被删任务", projectName: "回收站项目", tags: ["回收站标签"])
        try store.softDeleteTask(id: deleted.id)

        let activeProjects = try store.activeProjects()
        let activeTags = try store.activeTags()

        #expect(activeProjects.map(\.name) == ["活跃项目"])
        #expect(activeTags.map(\.name) == ["活跃标签"])
        #expect(active.id > 0)

        // 大小写不敏感复用项目/标签
        let reuse = try store.createTask(title: "复用测试", projectName: "活跃项目", tags: ["活跃标签"])
        #expect(reuse.projectID == active.projectID)
    }

    @Test("正在做持久化排序 + 跨分组拖拽自动切换状态与优先级")
    func reorderDoingAndCrossGroup() throws {
        let (store, dir) = try makeTempStore()
        defer { try? FileManager.default.removeItem(at: dir) }

        let t1 = try store.createTask(title: "任务1", priority: .high, started: "2026-12-02")
        let t2 = try store.createTask(title: "任务2", priority: .med, started: "2026-12-02")
        let t3 = try store.createTask(title: "待办3", priority: .none)

        // 正在做重排 + 跨组把待办3直接拖进正在做排第一
        try store.reorderGroup(orderedIDs: [t3.id, t1.id, t2.id], targetGroup: .doing, asOf: "2026-12-02")
        let doing = try store.listTasks(status: .doing, asOf: "2026-12-02")
        #expect(doing.map(\.id) == [t3.id, t1.id, t2.id])

        // 从正在做拖回中优先级
        try store.reorderGroup(orderedIDs: [t1.id], targetGroup: .med, asOf: "2026-12-02")
        let moved = try store.getTask(id: t1.id)
        #expect(moved.priority == .med)
        #expect(moved.started.isEmpty)
        #expect(moved.status(asOf: "2026-12-02") == .todo)
    }

    @Test("子任务检查清单 + 本地附图写入与彻底删除磁盘清理")
    func subtasksAndAttachmentsLifecycle() throws {
        let (store, dir) = try makeTempStore()
        defer { try? FileManager.default.removeItem(at: dir) }

        let task = try store.createTask(title: "带子任务和附图")
        let s1 = try store.addSubtask(taskID: task.id, title: "步骤一")
        let s2 = try store.addSubtask(taskID: task.id, title: "步骤二")
        try store.toggleSubtask(id: s1.id, done: true)

        let fakePNG = Data([0x89, 0x50, 0x4E, 0x47, 0x01, 0x02, 0x03])
        let att = try store.addAttachment(taskID: task.id, data: fakePNG, originalName: "screen.png", asOf: "2026-12-02")
        let fileURL = store.fileURL(for: att)
        #expect(FileManager.default.fileExists(atPath: fileURL.path))

        let reloaded = try store.getTask(id: task.id)
        #expect(reloaded.subtasks.count == 2)
        #expect(reloaded.completedSubtaskCount == 1)
        #expect(reloaded.subtasks[1].id == s2.id)
        #expect(reloaded.attachments.count == 1)

        // 彻底删除任务必须同步清掉磁盘附件文件
        try store.purgeTask(id: task.id)
        #expect(!FileManager.default.fileExists(atPath: fileURL.path))
    }

    @Test("批量编辑与 6 秒快照一键撤销全量还原")
    func batchEditAndUndo() throws {
        let (store, dir) = try makeTempStore()
        defer { try? FileManager.default.removeItem(at: dir) }

        let a = try store.createTask(title: "A", priority: .none, projectName: "旧项目", tags: ["旧标签"])
        let b = try store.createTask(title: "B", priority: .med, tags: ["保留标签"])

        let snapshots = try store.batchEdit(
            taskIDs: [a.id, b.id],
            patch: BatchEditPatch(
                priority: .high,
                projectName: .set("新项目"),
                tagMode: .add,
                tags: ["紧急"],
                ended: .set("2026-12-10")
            )
        )

        let aAfter = try store.getTask(id: a.id)
        #expect(aAfter.priority == .high)
        #expect(aAfter.projectName == "新项目")
        #expect(aAfter.ended == "2026-12-10")
        #expect(Set(aAfter.tags.map(\.name)) == Set(["旧标签", "紧急"]))

        // 撤销快照还原
        try store.restoreSnapshots(snapshots)
        let aRestored = try store.getTask(id: a.id)
        let bRestored = try store.getTask(id: b.id)
        #expect(aRestored.priority == .none)
        #expect(aRestored.projectName == "旧项目")
        #expect(aRestored.ended.isEmpty)
        #expect(aRestored.tags.map(\.name) == ["旧标签"])
        #expect(bRestored.priority == .med)
        #expect(bRestored.tags.map(\.name) == ["保留标签"])
    }

    @Test("总览时间线：含未开始待办、完成>开始>记录优先级，且「今天」纳入跨天正在做")
    func reviewArchiveRulesAndCrossDayToday() throws {
        let (store, dir) = try makeTempStore()
        defer { try? FileManager.default.removeItem(at: dir) }

        // 1. 昨天开始、今天仍在做
        let crossDayDoing = try store.createTask(title: "跨天在做", projectName: "Diario", created: "2026-11-30", started: "2026-12-01")
        // 2. 前天记、今天完成
        let doneToday = try store.createTask(title: "今天完成", projectName: "Diario", created: "2026-11-30", started: "2026-12-01", doneAt: "2026-12-02")
        // 3. 今天记、尚未开始的纯待办
        let pureTodoToday = try store.createTask(title: "今天纯待办", projectName: "账号系统", created: "2026-12-02")
        // 4. 昨天记、尚未开始的纯待办
        let oldTodo = try store.createTask(title: "昨天纯待办", projectName: "账号系统", created: "2026-12-01")

        // 总览选「今天」：包含 crossDayDoing + doneToday + pureTodoToday，不包含 oldTodo
        let todayView = try store.reviewData(range: .today, asOf: "2026-12-02")
        #expect(todayView.groups.count == 1)
        #expect(todayView.groups[0].date == "2026-12-02")
        let todayIDs = Set(todayView.groups[0].tasks.map(\.id))
        #expect(todayIDs == Set([crossDayDoing.id, doneToday.id, pureTodoToday.id]))
        #expect(todayView.stats.multiDayCount == 2)

        // 总览选「全部」：4 条全部在各自归属日（crossDayDoing 归 12-01，oldTodo 归 12-01，doneToday & pureTodoToday 归 12-02）
        let allView = try store.reviewData(range: .all, asOf: "2026-12-02")
        let map = Dictionary(uniqueKeysWithValues: allView.groups.map { ($0.date, Set($0.tasks.map(\.id))) })
        #expect(map["2026-12-02"] == Set([doneToday.id, pureTodoToday.id]))
        #expect(map["2026-12-01"] == Set([crossDayDoing.id, oldTodo.id]))
    }

    @Test("备注与子任务同时存在，及子任务描述与专属附图清理")
    func noteAndSubtasksCoexistWithDetails() throws {
        let (store, dir) = try makeTempStore()
        defer { try? FileManager.default.removeItem(at: dir) }

        // 1. 同一任务同时拥有备注、备注附图、子任务、子任务描述与子任务附图
        let task = try store.createTask(
            title: "联调任务",
            note: "背景说明：联调 OAuth 回调"
        )
        let noteImg = try store.addAttachment(taskID: task.id, data: Data([0x89, 0x50, 0x4E, 0x47]), originalName: "note.png")
        #expect(noteImg.subtaskID == nil)

        let st1 = try store.addSubtask(taskID: task.id, title: "确认接口文档")
        let st2 = try store.addSubtask(taskID: task.id, title: "联调鉴权回调", note: "回调参数需带 state 校验")
        let subImg = try store.addAttachment(taskID: task.id, subtaskID: st2.id, data: Data([1, 2, 3, 4]), originalName: "sub.png")
        let subImgURL = store.fileURL(for: subImg)
        #expect(FileManager.default.fileExists(atPath: subImgURL.path))

        let reloaded = try store.getTask(id: task.id)
        #expect(reloaded.note == "背景说明：联调 OAuth 回调")
        #expect(reloaded.attachments.count == 1)
        #expect(reloaded.subtasks.count == 2)
        #expect(reloaded.subtasks[0].id == st1.id)
        #expect(reloaded.subtasks[1].note == "回调参数需带 state 校验")
        #expect(reloaded.subtasks[1].attachments.count == 1)
        #expect(reloaded.subtasks[1].hasDetail == true)
        #expect(reloaded.totalAttachmentCount == 2)

        // 2. 删除带附图的子任务时，同步清理对应本地磁盘文件且不影响备注与备注附图
        try store.deleteSubtask(id: st2.id)
        #expect(!FileManager.default.fileExists(atPath: subImgURL.path))
        let afterDelete = try store.getTask(id: task.id)
        #expect(afterDelete.note == "背景说明：联调 OAuth 回调")
        #expect(afterDelete.attachments.count == 1)
        #expect(afterDelete.subtasks.count == 1)
        #expect(afterDelete.totalAttachmentCount == 1)
    }
}
