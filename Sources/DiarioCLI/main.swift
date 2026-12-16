import DiarioCore
import Foundation

/// Diario 同源命令行入口：与 Diario.app 共用 DiarioCore（单一解析器 + SQLite 存储 + 分布式刷新通知）。
@main
struct DiarioCLI {
    static func main() {
        let exitCode = run(arguments: Array(CommandLine.arguments.dropFirst()))
        Foundation.exit(exitCode)
    }

    static func run(arguments: [String]) -> Int32 {
        do {
            let (dbURL, rest) = try extractDBOption(from: arguments)
            guard let sub = rest.first else {
                printUsage()
                return 0
            }
            let args = Array(rest.dropFirst())

            switch sub {
            case "-h", "--help", "help":
                printUsage()
                return 0

            case "open":
                return try runOpen(args: args)

            case "status":
                let store = try DiarioStore(databaseURL: dbURL)
                return try runStatus(store: store)

            case "add":
                let raw = args.joined(separator: " ").trimmingCharacters(in: .whitespacesAndNewlines)
                guard !raw.isEmpty else {
                    throw DiarioError.invalidInput("用法: diario add \"标题 ¥项目 #标签 @高 &今天\"")
                }
                let store = try DiarioStore(databaseURL: dbURL)
                let task = try store.createFromInput(raw)
                ChangeNotifier.postDatabaseChanged(databaseURL: dbURL)
                print("+#\(task.id) [\(task.status().label)] \(task.title)")
                return 0

            case "ls", "list":
                let store = try DiarioStore(databaseURL: dbURL)
                return try runList(store: store, args: args)

            case "begin":
                let id = try requireID(args, usage: "diario begin <id>")
                let store = try DiarioStore(databaseURL: dbURL)
                let task = try store.beginTask(id: id)
                ChangeNotifier.postDatabaseChanged(databaseURL: dbURL)
                print("▶ #\(task.id) \(task.title) (始于 \(task.started))")
                return 0

            case "done":
                let id = try requireID(args, usage: "diario done <id>")
                let store = try DiarioStore(databaseURL: dbURL)
                let task = try store.completeTask(id: id)
                ChangeNotifier.postDatabaseChanged(databaseURL: dbURL)
                print("✓ #\(task.id) \(task.title) (完成于 \(task.doneAt))")
                return 0

            case "reopen":
                let id = try requireID(args, usage: "diario reopen <id>")
                let store = try DiarioStore(databaseURL: dbURL)
                let task = try store.reopenTask(id: id)
                ChangeNotifier.postDatabaseChanged(databaseURL: dbURL)
                print("↺ #\(task.id) \(task.title) (状态: \(task.status().label))")
                return 0

            case "edit":
                let store = try DiarioStore(databaseURL: dbURL)
                return try runEdit(store: store, args: args, dbURL: dbURL)

            case "rm":
                let id = try requireID(args, usage: "diario rm <id>")
                let store = try DiarioStore(databaseURL: dbURL)
                try store.softDeleteTask(id: id)
                ChangeNotifier.postDatabaseChanged(databaseURL: dbURL)
                print("已移入回收站: #\(id)")
                return 0

            case "restore":
                let id = try requireID(args, usage: "diario restore <id>")
                let store = try DiarioStore(databaseURL: dbURL)
                let task = try store.restoreTask(id: id)
                ChangeNotifier.postDatabaseChanged(databaseURL: dbURL)
                print("已恢复: #\(task.id) \(task.title)")
                return 0

            case "purge":
                let id = try requireID(args, usage: "diario purge <id>")
                let store = try DiarioStore(databaseURL: dbURL)
                try store.purgeTask(id: id)
                ChangeNotifier.postDatabaseChanged(databaseURL: dbURL)
                print("已彻底删除: #\(id)")
                return 0

            case "trash":
                let store = try DiarioStore(databaseURL: dbURL)
                let items = try store.listTrash()
                if args.contains("--json") {
                    try printJSON(items)
                } else if items.isEmpty {
                    print("回收站为空")
                } else {
                    for t in items {
                        print("#\(t.id)  \(t.title)  (创建 \(t.created))")
                    }
                }
                return 0

            case "projects":
                let store = try DiarioStore(databaseURL: dbURL)
                return try runProjects(store: store, args: args, dbURL: dbURL)

            case "tags":
                let store = try DiarioStore(databaseURL: dbURL)
                return try runTags(store: store, args: args, dbURL: dbURL)

            case "filters":
                let store = try DiarioStore(databaseURL: dbURL)
                let list = try store.listFilters()
                if args.contains("--json") {
                    try printJSON(list)
                } else if list.isEmpty {
                    print("暂无保存的筛选")
                } else {
                    for f in list {
                        print("#\(f.id)  \(f.name)  [\(f.query.autoSummary)]")
                    }
                }
                return 0

            case "export":
                let store = try DiarioStore(databaseURL: dbURL)
                return try runExport(store: store, args: args)

            case "config":
                let store = try DiarioStore(databaseURL: dbURL)
                return try runConfig(store: store, args: args, dbURL: dbURL)

            default:
                throw DiarioError.invalidInput("未知子命令「\(sub)」，运行 `diario help` 查看用法")
            }
        } catch {
            fputs("error: \(error.localizedDescription)\n", stderr)
            return 1
        }
    }

    // MARK: - 子命令实现

    private static func runList(store: DiarioStore, args: [String]) throws -> Int32 {
        var status: TaskStatus? = nil
        var filter = FilterQuery()
        var asJSON = false

        var i = 0
        while i < args.count {
            let arg = args[i]
            switch arg {
            case "--status":
                let val = try nextValue(args, after: &i, flag: "--status")
                guard let st = TaskStatus(rawValue: val) else {
                    throw DiarioError.invalidInput("无效状态（支持 todo / doing / done）：\(val)")
                }
                status = st
            case "--project":
                filter.project = try nextValue(args, after: &i, flag: "--project")
            case "--tag":
                filter.tag = try nextValue(args, after: &i, flag: "--tag")
            case "--pri", "--priority":
                filter.priority = try nextValue(args, after: &i, flag: arg)
            case "--q", "--query":
                filter.keyword = try nextValue(args, after: &i, flag: arg)
            case "--json":
                asJSON = true
            default:
                throw DiarioError.invalidInput("未知参数：\(arg)")
            }
            i += 1
        }

        let today = DateStamp.today()
        let tasks = try store.listTasks(status: status, filter: filter, asOf: today)
        if asJSON {
            try printJSON(tasks)
            return 0
        }
        if tasks.isEmpty {
            print("没有匹配的任务")
            return 0
        }
        for t in tasks {
            let st = t.status(asOf: today)
            let mark: String = (st == .done) ? "✓" : (st == .doing ? "▶" : "·")
            let pri = t.priority == .none ? " " : t.priority.shortLabel
            let proj = t.projectName.isEmpty ? "" : " ¥\(t.projectName)"
            let tags = t.tags.isEmpty ? "" : " " + t.tags.map { "#\($0.name)" }.joined(separator: " ")
            let sub = t.subtasks.isEmpty ? "" : " [☑ \(t.completedSubtaskCount)/\(t.subtasks.count)]"
            let att = t.attachments.isEmpty ? "" : " [🖼 \(t.attachments.count)]"
            let ddl = t.ended.isEmpty ? "" : (t.isOverdue(asOf: today) ? " ⏱\(shortMD(t.ended))!" : " ⏱\(shortMD(t.ended))")
            print("\(mark) #\(t.id) [\(pri)] \(t.title)\(proj)\(tags)\(sub)\(att)\(ddl)")
        }
        return 0
    }

    private static func runEdit(store: DiarioStore, args: [String], dbURL: URL) throws -> Int32 {
        let id = try requireID(args, usage: "diario edit <id> [--title ...] [--pri high|med|none] ...")
        var patch = TaskPatch()
        var i = 1
        while i < args.count {
            let arg = args[i]
            switch arg {
            case "--title":
                patch.title = try nextValue(args, after: &i, flag: "--title")
            case "--pri", "--priority":
                let raw = try nextValue(args, after: &i, flag: arg)
                guard let pri = TaskPriority.parse(raw) else {
                    throw DiarioError.invalidInput("无效优先级：\(raw)")
                }
                patch.priority = pri
            case "--project":
                let val = try nextValue(args, after: &i, flag: "--project")
                patch.projectName = val.isEmpty ? .clear : .set(val)
            case "--tags":
                let val = try nextValue(args, after: &i, flag: "--tags")
                patch.tags = val.isEmpty ? [] : val.split(separator: ",").map { String($0) }
            case "--note":
                patch.note = try nextValue(args, after: &i, flag: "--note")
            case "--started":
                let val = try nextValue(args, after: &i, flag: "--started")
                patch.started = val.isEmpty ? .clear : .set(val)
            case "--ended":
                let val = try nextValue(args, after: &i, flag: "--ended")
                patch.ended = val.isEmpty ? .clear : .set(val)
            case "--done-at":
                let val = try nextValue(args, after: &i, flag: "--done-at")
                patch.doneAt = val.isEmpty ? .clear : .set(val)
            default:
                throw DiarioError.invalidInput("未知参数：\(arg)")
            }
            i += 1
        }
        let updated = try store.updateTask(id: id, patch: patch)
        ChangeNotifier.postDatabaseChanged(databaseURL: dbURL)
        print("已更新 #\(updated.id): \(updated.title) [\(updated.status().label)]")
        return 0
    }

    private static func runProjects(store: DiarioStore, args: [String], dbURL: URL) throws -> Int32 {
        var removeName: String? = nil
        var cascade = false
        var addName: String? = nil
        var color = ""
        var icon = ""
        var asJSON = false

        var i = 0
        while i < args.count {
            let arg = args[i]
            switch arg {
            case "--rm":
                removeName = try nextValue(args, after: &i, flag: "--rm")
            case "--cascade":
                cascade = true
            case "--add":
                addName = try nextValue(args, after: &i, flag: "--add")
            case "--color":
                color = try nextValue(args, after: &i, flag: "--color")
            case "--icon":
                icon = try nextValue(args, after: &i, flag: "--icon")
            case "--json":
                asJSON = true
            default:
                throw DiarioError.invalidInput("未知参数：\(arg)")
            }
            i += 1
        }

        if let removeName {
            try store.deleteProject(named: removeName, cascade: cascade)
            ChangeNotifier.postDatabaseChanged(databaseURL: dbURL)
            print("已删除项目「\(removeName)」\(cascade ? "（关联任务已移入回收站）" : "（仅解除归属）")")
            return 0
        }
        if let addName {
            let p = try store.createProject(name: addName, color: color, icon: icon)
            ChangeNotifier.postDatabaseChanged(databaseURL: dbURL)
            print("已新建项目 #\(p.id): \(p.name)")
            return 0
        }

        let items = try store.allProjects()
        if asJSON {
            try printJSON(items)
        } else if items.isEmpty {
            print("暂无项目")
        } else {
            for p in items {
                let badge = p.icon.isEmpty ? "" : " [\(p.icon)]"
                let col = p.color.isEmpty ? "" : " \(p.color)"
                print("#\(p.id)  \(p.name)\(badge)\(col)  (\(p.taskCount) 条)")
            }
        }
        return 0
    }

    private static func runTags(store: DiarioStore, args: [String], dbURL: URL) throws -> Int32 {
        var addName: String? = nil
        var color = ""
        var removeID: Int64? = nil
        var asJSON = false

        var i = 0
        while i < args.count {
            let arg = args[i]
            switch arg {
            case "--add":
                addName = try nextValue(args, after: &i, flag: "--add")
            case "--color":
                color = try nextValue(args, after: &i, flag: "--color")
            case "--rm":
                let raw = try nextValue(args, after: &i, flag: "--rm")
                guard let id = Int64(raw) else { throw DiarioError.invalidInput("标签 ID 无效：\(raw)") }
                removeID = id
            case "--json":
                asJSON = true
            default:
                throw DiarioError.invalidInput("未知参数：\(arg)")
            }
            i += 1
        }

        if let removeID {
            try store.deleteTag(id: removeID)
            ChangeNotifier.postDatabaseChanged(databaseURL: dbURL)
            print("已删除标签 #\(removeID)")
            return 0
        }
        if let addName {
            let g = try store.createTag(name: addName, color: color)
            ChangeNotifier.postDatabaseChanged(databaseURL: dbURL)
            print("已新建标签 #\(g.id): #\(g.name)")
            return 0
        }

        let items = try store.allTags()
        if asJSON {
            try printJSON(items)
        } else if items.isEmpty {
            print("暂无标签")
        } else {
            for g in items {
                let col = g.color.isEmpty ? "" : " \(g.color)"
                print("#\(g.id)  #\(g.name)\(col)  (\(g.taskCount) 条)")
            }
        }
        return 0
    }

    private static func runExport(store: DiarioStore, args: [String]) throws -> Int32 {
        guard let fmtRaw = args.first, let fmt = ExportFormat(rawValue: fmtRaw.lowercased()) else {
            throw DiarioError.invalidInput("用法: diario export json|csv [-o 文件]")
        }
        var outPath: String? = nil
        var i = 1
        while i < args.count {
            if args[i] == "-o" || args[i] == "--out" {
                outPath = try nextValue(args, after: &i, flag: args[i])
            } else {
                throw DiarioError.invalidInput("未知参数：\(args[i])")
            }
            i += 1
        }
        let tasks = try store.listTasks()
        let content = try Exporter.export(tasks: tasks, format: fmt)
        if let outPath {
            try content.write(toFile: outPath, atomically: true, encoding: .utf8)
            print("已导出 \(tasks.count) 条任务至 \(outPath)")
        } else {
            print(content, terminator: "")
        }
        return 0
    }

    private static func runConfig(store: DiarioStore, args: [String], dbURL: URL) throws -> Int32 {
        if args.isEmpty {
            let s = try store.loadSettings()
            try printJSON(s)
            return 0
        }
        if args.count == 2 {
            try store.setSetting(key: args[0], value: args[1])
            ChangeNotifier.postDatabaseChanged(databaseURL: dbURL)
            print("已更新配置 \(args[0]) = \(args[1])")
            return 0
        }
        throw DiarioError.invalidInput("用法: diario config [key value]")
    }

    private static func runStatus(store: DiarioStore) throws -> Int32 {
        let today = DateStamp.today()
        let tasks = try store.listTasks(asOf: today)
        let trash = try store.listTrash()
        let doing = tasks.filter { $0.status(asOf: today) == .doing }.count
        let todo = tasks.filter { $0.status(asOf: today) == .todo }.count
        let done = tasks.filter { $0.status(asOf: today) == .done }.count
        print("database: \(store.databaseURL.path)")
        print("attachments: \(store.attachmentsURL.path)")
        print("tasks: doing=\(doing) todo=\(todo) done=\(done) trash=\(trash.count)")
        return 0
    }

    private static func runOpen(args: [String]) throws -> Int32 {
        let appPath = args.first ?? FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Applications/Diario.app").path
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: "/usr/bin/open")
        proc.arguments = [appPath]
        try proc.run()
        proc.waitUntilExit()
        return proc.terminationStatus
    }

    // MARK: - 参数解析辅助

    private static func extractDBOption(from args: [String]) throws -> (URL, [String]) {
        var remaining: [String] = []
        var explicitDB: String? = ProcessInfo.processInfo.environment["DIARIO_DB"]
        var i = 0
        while i < args.count {
            if args[i] == "--db" {
                explicitDB = try nextValue(args, after: &i, flag: "--db")
            } else {
                remaining.append(args[i])
            }
            i += 1
        }
        let url: URL
        if let explicitDB, !explicitDB.isEmpty {
            let expanded = (explicitDB as NSString).expandingTildeInPath
            url = URL(fileURLWithPath: expanded)
        } else {
            url = DiarioPaths.productionDatabaseURL
        }
        return (url, remaining)
    }

    private static func requireID(_ args: [String], usage: String) throws -> Int64 {
        guard let first = args.first, let id = Int64(first) else {
            throw DiarioError.invalidInput("用法: \(usage)")
        }
        return id
    }

    private static func nextValue(_ args: [String], after idx: inout Int, flag: String) throws -> String {
        idx += 1
        guard idx < args.count else {
            throw DiarioError.invalidInput("参数 \(flag) 缺少取值")
        }
        return args[idx]
    }

    /// 安全截取月-日（根治旧版 s[5:] 越界 panic）。
    private static func shortMD(_ stamp: String) -> String {
        guard stamp.count >= 10 else { return stamp }
        return String(stamp.dropFirst(5))
    }

    private static func printJSON<T: Encodable>(_ value: T) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try encoder.encode(value)
        print(String(decoding: data, as: UTF8.self))
    }

    private static func printUsage() {
        print("""
        diario — 个人待办与时间线 CLI（与 Diario.app 共用 DiarioCore）

        全局选项:
          --db <路径>             指定 SQLite 数据库路径（或用环境变量 DIARIO_DB）

        常用命令:
          add "<标题 ¥项目 #标签 @高 &今天>"    按快捷语法新建任务
          ls [--status todo|doing|done] [--project X] [--tag X] [--pri high|med|none] [--q 词] [--json]
          begin <id> / done <id> / reopen <id>  开始 / 完成 / 重开
          edit <id> [--title ...] [--pri ...] [--project ...] [--tags a,b] [--note ...] [--started ...] [--ended ...] [--done-at ...]
          rm <id> / restore <id> / purge <id> / trash [--json]
          projects [--add 名] [--rm 名 [--cascade]] [--color #HEX] [--icon 徽标] [--json]
          tags [--add 名] [--rm id] [--color #HEX] [--json]
          filters [--json]
          export json|csv [-o 文件]
          config [key value]                    查看或修改后台配置（如 density）
          open [app路径] / status               唤起桌面应用 / 查看库与统计
        """)
    }
}
