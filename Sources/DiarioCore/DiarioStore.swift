import Foundation

/// Diario 纯净新版 SQLite 存储层（App 与 CLI 唯一数据源）。
public final class DiarioStore: @unchecked Sendable {
    public let databaseURL: URL
    public let attachmentsURL: URL
    let conn: SQLiteConnection

    private static let schemaSQL = """
    CREATE TABLE IF NOT EXISTS projects (
      id    INTEGER PRIMARY KEY,
      name  TEXT NOT NULL UNIQUE COLLATE NOCASE,
      color TEXT NOT NULL DEFAULT '',
      icon  TEXT NOT NULL DEFAULT ''
    );
    CREATE TABLE IF NOT EXISTS tags (
      id    INTEGER PRIMARY KEY,
      name  TEXT NOT NULL UNIQUE COLLATE NOCASE,
      color TEXT NOT NULL DEFAULT ''
    );
    CREATE TABLE IF NOT EXISTS tasks (
      id         INTEGER PRIMARY KEY,
      title      TEXT NOT NULL,
      priority   TEXT NOT NULL DEFAULT 'none',
      project_id INTEGER REFERENCES projects(id) ON DELETE SET NULL,
      note       TEXT NOT NULL DEFAULT '',
      created    TEXT NOT NULL,
      started    TEXT NOT NULL DEFAULT '',
      ended      TEXT NOT NULL DEFAULT '',
      done_at    TEXT NOT NULL DEFAULT '',
      sort       INTEGER NOT NULL DEFAULT 0,
      deleted    INTEGER NOT NULL DEFAULT 0
    );
    CREATE TABLE IF NOT EXISTS task_tags (
      task_id INTEGER NOT NULL REFERENCES tasks(id) ON DELETE CASCADE,
      tag_id  INTEGER NOT NULL REFERENCES tags(id) ON DELETE CASCADE,
      PRIMARY KEY (task_id, tag_id)
    );
    CREATE TABLE IF NOT EXISTS task_subtasks (
      id      INTEGER PRIMARY KEY,
      task_id INTEGER NOT NULL REFERENCES tasks(id) ON DELETE CASCADE,
      title   TEXT NOT NULL,
      note    TEXT NOT NULL DEFAULT '',
      done    INTEGER NOT NULL DEFAULT 0,
      sort    INTEGER NOT NULL DEFAULT 0
    );
    CREATE TABLE IF NOT EXISTS task_attachments (
      id            INTEGER PRIMARY KEY,
      task_id       INTEGER NOT NULL REFERENCES tasks(id) ON DELETE CASCADE,
      subtask_id    INTEGER REFERENCES task_subtasks(id) ON DELETE CASCADE,
      filename      TEXT NOT NULL,
      original_name TEXT NOT NULL DEFAULT '',
      created_at    TEXT NOT NULL,
      sort          INTEGER NOT NULL DEFAULT 0
    );
    CREATE TABLE IF NOT EXISTS filters (
      id    INTEGER PRIMARY KEY,
      name  TEXT NOT NULL,
      query TEXT NOT NULL
    );
    CREATE TABLE IF NOT EXISTS settings (
      key   TEXT PRIMARY KEY,
      value TEXT NOT NULL
    );
    CREATE INDEX IF NOT EXISTS idx_tasks_deleted_sort ON tasks(deleted, priority, sort, id DESC);
    CREATE INDEX IF NOT EXISTS idx_subtasks_task_sort ON task_subtasks(task_id, sort, id);
    CREATE INDEX IF NOT EXISTS idx_attachments_task_sort ON task_attachments(task_id, sort, id);
    """

    /// 打开或初始化指定路径的 Diario 数据库（自动平滑升级 v3 -> v4，零数据丢失）。
    public init(databaseURL: URL) throws {
        self.databaseURL = databaseURL.standardizedFileURL
        self.attachmentsURL = DiarioPaths.attachmentsDirectory(for: self.databaseURL)
        self.conn = try SQLiteConnection(path: self.databaseURL.path, readOnly: false)
        try conn.execute(Self.schemaSQL)
        try migrateSchemaIfNeeded()
        try conn.execute("PRAGMA user_version = 4;")
    }

    /// 幂等补齐 v4 新增列（task_subtasks.note 与 task_attachments.subtask_id）。
    private func migrateSchemaIfNeeded() throws {
        let subCols = Set(try conn.query("PRAGMA table_info(task_subtasks);") { $0.text(1) })
        if !subCols.contains("note") {
            try conn.execute("ALTER TABLE task_subtasks ADD COLUMN note TEXT NOT NULL DEFAULT '';")
        }
        let attCols = Set(try conn.query("PRAGMA table_info(task_attachments);") { $0.text(1) })
        if !attCols.contains("subtask_id") {
            try conn.execute("ALTER TABLE task_attachments ADD COLUMN subtask_id INTEGER REFERENCES task_subtasks(id) ON DELETE CASCADE;")
        }
        try conn.execute("CREATE INDEX IF NOT EXISTS idx_attachments_subtask_sort ON task_attachments(subtask_id, sort, id);")
    }

    /// 便捷路径初始化。
    public convenience init(path: String) throws {
        try self.init(databaseURL: URL(fileURLWithPath: path))
    }

    /// 执行 WAL checkpoint，确保全部数据刷入主库文件。
    public func checkpoint() throws {
        try conn.checkpointTruncate()
    }

    // MARK: - 任务增删改查

    /// 直接通过原始多行语法文本创建任务（单一解析器入口，App 速记窗与 CLI add 共用）。
    public func createFromInput(
        _ rawInput: String,
        now: Date = Date(),
        calendar: Calendar = .current
    ) throws -> TaskItem {
        let parsed = InputParser.parse(rawInput, now: now, calendar: calendar)
        guard !parsed.title.isEmpty else {
            throw DiarioError.invalidInput("任务标题不能为空")
        }
        let today = DateStamp.string(from: now, calendar: calendar)
        return try createTask(
            title: parsed.title,
            priority: parsed.priority ?? .none,
            projectName: parsed.project,
            tags: parsed.tags,
            note: parsed.note,
            subtasks: parsed.subtasks,
            created: today,
            started: parsed.started,
            ended: "",
            doneAt: ""
        )
    }

    /// 创建结构化任务（新任务在所属分组置顶，sort = min(sort) - 1）。
    public func createTask(
        title: String,
        priority: TaskPriority = .none,
        projectName: String = "",
        tags: [String] = [],
        note: String = "",
        subtasks: [ParsedSubtask] = [],
        created: String = DateStamp.today(),
        started: String = "",
        ended: String = "",
        doneAt: String = ""
    ) throws -> TaskItem {
        let cleanTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanTitle.isEmpty else {
            throw DiarioError.invalidInput("任务标题不能为空")
        }
        let validCreated = try DateStamp.validateOptional(created)
        let finalCreated = validCreated.isEmpty ? DateStamp.today() : validCreated
        let validStarted = try DateStamp.validateOptional(started)
        let validEnded = try DateStamp.validateOptional(ended)
        let validDoneAt = try DateStamp.validateOptional(doneAt)

        let taskID: Int64 = try conn.transaction {
            let projectID = try ensureProjectIDIfNeeded(projectName)
            let minSort = try conn.queryOne(
                "SELECT COALESCE(MIN(sort), 1) FROM tasks WHERE deleted = 0 AND priority = ?;",
                [.text(priority.rawValue)]
            ) { $0.int(0) } ?? 1
            let newSort = minSort - 1

            let id = try conn.insert(
                """
                INSERT INTO tasks(title, priority, project_id, note, created, started, ended, done_at, sort, deleted)
                VALUES(?, ?, ?, ?, ?, ?, ?, ?, ?, 0);
                """,
                [
                    .text(cleanTitle),
                    .text(priority.rawValue),
                    projectID.map(SQLValue.int) ?? .null,
                    .text(note),
                    .text(finalCreated),
                    .text(validStarted),
                    .text(validEnded),
                    .text(validDoneAt),
                    .int(Int64(newSort)),
                ]
            )
            try replaceTaskTags(taskID: id, tagNames: tags)
            for (idx, sub) in subtasks.enumerated() {
                let cleanSubTitle = sub.title.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !cleanSubTitle.isEmpty else { continue }
                _ = try conn.insert(
                    "INSERT INTO task_subtasks(task_id, title, note, done, sort) VALUES(?, ?, ?, ?, ?);",
                    [
                        .int(id),
                        .text(cleanSubTitle),
                        .text(sub.note),
                        .int(sub.done ? 1 : 0),
                        .int(Int64(idx + 1)),
                    ]
                )
            }
            return id
        }
        return try getTask(id: taskID)
    }

    /// 精确查询单条任务（不再全表扫描，含标签/子任务/附图）。
    public func getTask(id: Int64, includeDeleted: Bool = true) throws -> TaskItem {
        let sql = baseTaskSelectSQL + (includeDeleted ? " WHERE t.id = ?;" : " WHERE t.id = ? AND t.deleted = 0;")
        guard var task = try conn.queryOne(sql, [.int(id)], map: mapTaskRow) else {
            throw DiarioError.notFound("任务 #\(id) 不存在")
        }
        try hydrateRelations(tasks: &task)
        return task
    }

    /// 列出全部未删除任务（支持状态与筛选查询，按 sort ASC, id DESC）。
    public func listTasks(
        status: TaskStatus? = nil,
        filter: FilterQuery = FilterQuery(),
        asOf today: String = DateStamp.today()
    ) throws -> [TaskItem] {
        var tasks = try conn.query(
            baseTaskSelectSQL + " WHERE t.deleted = 0 ORDER BY t.sort ASC, t.id DESC;",
            [],
            map: mapTaskRow
        )
        try hydrateRelations(tasks: &tasks)
        return tasks.filter { task in
            if let status, task.status(asOf: today) != status { return false }
            return filter.matches(task)
        }
    }

    /// 列出回收站中已软删除的任务。
    public func listTrash() throws -> [TaskItem] {
        var tasks = try conn.query(
            baseTaskSelectSQL + " WHERE t.deleted = 1 ORDER BY t.id DESC;",
            [],
            map: mapTaskRow
        )
        try hydrateRelations(tasks: &tasks)
        return tasks
    }

    /// 增量修改单条任务字段（created 不可改）。
    @discardableResult
    public func updateTask(id: Int64, patch: TaskPatch) throws -> TaskItem {
        try conn.transaction {
            let existing = try getTask(id: id, includeDeleted: true)

            let nextTitle: String
            if let t = patch.title {
                let clean = t.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !clean.isEmpty else {
                    throw DiarioError.invalidInput("任务标题不能为空")
                }
                nextTitle = clean
            } else {
                nextTitle = existing.title
            }

            let nextPriority = patch.priority ?? existing.priority
            let nextProjectID: Int64?
            switch patch.projectName {
            case .unchanged:
                nextProjectID = existing.projectID
            case .clear:
                nextProjectID = nil
            case .set(let name):
                nextProjectID = try ensureProjectIDIfNeeded(name)
            }

            let nextNote = patch.note ?? existing.note
            let nextStarted = try resolveDateChange(patch.started, current: existing.started)
            let nextEnded = try resolveDateChange(patch.ended, current: existing.ended)
            let nextDoneAt = try resolveDateChange(patch.doneAt, current: existing.doneAt)

            let changed = try conn.run(
                """
                UPDATE tasks
                SET title = ?, priority = ?, project_id = ?, note = ?, started = ?, ended = ?, done_at = ?
                WHERE id = ?;
                """,
                [
                    .text(nextTitle),
                    .text(nextPriority.rawValue),
                    nextProjectID.map(SQLValue.int) ?? .null,
                    .text(nextNote),
                    .text(nextStarted),
                    .text(nextEnded),
                    .text(nextDoneAt),
                    .int(id),
                ]
            )
            guard changed > 0 else { throw DiarioError.notFound("任务 #\(id) 不存在") }

            if let newTags = patch.tags {
                try replaceTaskTags(taskID: id, tagNames: newTags)
            }
        }
        return try getTask(id: id, includeDeleted: true)
    }

    /// 标记任务开始（写入今天到 started，且若已完成则同时清空 done_at 恢复进行中）。
    @discardableResult
    public func beginTask(id: Int64, asOf today: String = DateStamp.today()) throws -> TaskItem {
        try updateTask(id: id, patch: TaskPatch(started: .set(today), doneAt: .clear))
    }

    /// 标记任务完成（写入今天到 done_at，不改动 ended DDL）。
    @discardableResult
    public func completeTask(id: Int64, asOf today: String = DateStamp.today()) throws -> TaskItem {
        try updateTask(id: id, patch: TaskPatch(doneAt: .set(today)))
    }

    /// 重开已完成任务（根治旧版 Bug：精确清空 done_at，绝不触碰 ended 截止日期）。
    @discardableResult
    public func reopenTask(id: Int64) throws -> TaskItem {
        try updateTask(id: id, patch: TaskPatch(doneAt: .clear))
    }

    /// 软删除任务进入回收站。
    public func softDeleteTask(id: Int64) throws {
        let changed = try conn.run("UPDATE tasks SET deleted = 1 WHERE id = ? AND deleted = 0;", [.int(id)])
        guard changed > 0 else {
            throw DiarioError.notFound("未找到可删除的任务 #\(id)")
        }
    }

    /// 从回收站恢复任务。
    @discardableResult
    public func restoreTask(id: Int64) throws -> TaskItem {
        let changed = try conn.run("UPDATE tasks SET deleted = 0 WHERE id = ? AND deleted = 1;", [.int(id)])
        guard changed > 0 else {
            throw DiarioError.notFound("回收站中不存在任务 #\(id)")
        }
        return try getTask(id: id, includeDeleted: false)
    }

    /// 彻底删除任务并同步清理本地附件文件。
    public func purgeTask(id: Int64) throws {
        let filenames: [String] = try conn.transaction {
            let files = try conn.query(
                "SELECT filename FROM task_attachments WHERE task_id = ?;",
                [.int(id)]
            ) { $0.text(0) }
            let changed = try conn.run("DELETE FROM tasks WHERE id = ?;", [.int(id)])
            guard changed > 0 else { throw DiarioError.notFound("任务 #\(id) 不存在") }
            return files
        }
        for name in filenames {
            removeAttachmentFileQuietly(filename: name)
        }
    }

    /// 清空整个回收站并清理关联附件文件，返回清理条数。
    @discardableResult
    public func emptyTrash() throws -> Int {
        let (count, filenames): (Int, [String]) = try conn.transaction {
            let files = try conn.query(
                """
                SELECT a.filename FROM task_attachments a
                JOIN tasks t ON t.id = a.task_id
                WHERE t.deleted = 1;
                """
            ) { $0.text(0) }
            let deletedCount = try conn.run("DELETE FROM tasks WHERE deleted = 1;")
            return (deletedCount, files)
        }
        for name in filenames {
            removeAttachmentFileQuietly(filename: name)
        }
        return count
    }

    // MARK: - 同组与跨组拖拽排序

    /// 按目标分组全量重排任务（根治旧版 Bug：正在做持久化 sort，且支持跨分组拖拽自动切换优先级/开始日）。
    public func reorderGroup(
        orderedIDs: [Int64],
        targetGroup: BoardGroup,
        asOf today: String = DateStamp.today()
    ) throws {
        try conn.transaction {
            for (index, id) in orderedIDs.enumerated() {
                let current = try getTask(id: id, includeDeleted: false)
                var nextPriority = current.priority
                var nextStarted = current.started

                switch targetGroup {
                case .doing:
                    // 拖入正在做：若尚未开始或为未来日期，自动打上今天
                    if nextStarted.isEmpty || nextStarted > today {
                        nextStarted = today
                    }
                case .high, .med, .none:
                    nextPriority = (targetGroup == .high) ? .high : (targetGroup == .med ? .med : .none)
                    // 从正在做拖回待办：清空已生效的 started，保留未来计划日期（如有）
                    if !nextStarted.isEmpty && nextStarted <= today {
                        nextStarted = ""
                    }
                }

                try conn.run(
                    "UPDATE tasks SET priority = ?, started = ?, sort = ? WHERE id = ? AND deleted = 0;",
                    [
                        .text(nextPriority.rawValue),
                        .text(nextStarted),
                        .int(Int64(index + 1)),
                        .int(id),
                    ]
                )
            }
        }
    }

    // MARK: - 批量操作与 6 秒撤销快照

    /// 批量标记完成，返回撤销快照。
    public func batchComplete(taskIDs: [Int64], asOf today: String = DateStamp.today()) throws -> [TaskSnapshot] {
        try batchEdit(taskIDs: taskIDs, patch: BatchEditPatch(doneAt: .set(today)))
    }

    /// 批量软删除进回收站，返回撤销快照。
    public func batchSoftDelete(taskIDs: [Int64]) throws -> [TaskSnapshot] {
        guard !taskIDs.isEmpty else { return [] }
        return try conn.transaction {
            let snaps = try captureSnapshots(taskIDs: taskIDs)
            for id in taskIDs {
                try conn.run("UPDATE tasks SET deleted = 1 WHERE id = ?;", [.int(id)])
            }
            return snaps
        }
    }

    /// 批量编辑（项目 / 标签追加·移除·覆盖 / 优先级 / 开始·截止·完成日期），返回撤销快照。
    public func batchEdit(taskIDs: [Int64], patch: BatchEditPatch) throws -> [TaskSnapshot] {
        guard !taskIDs.isEmpty else { return [] }
        return try conn.transaction {
            let snaps = try captureSnapshots(taskIDs: taskIDs)
            let resolvedProjectID: Int64?
            let shouldUpdateProject: Bool
            switch patch.projectName {
            case .unchanged:
                resolvedProjectID = nil
                shouldUpdateProject = false
            case .clear:
                resolvedProjectID = nil
                shouldUpdateProject = true
            case .set(let name):
                resolvedProjectID = try ensureProjectIDIfNeeded(name)
                shouldUpdateProject = true
            }

            let tagIDsForOp: [Int64]
            if patch.tagMode != .unchanged {
                tagIDsForOp = try patch.tags.compactMap { raw in
                    let clean = raw.trimmingCharacters(in: .whitespacesAndNewlines)
                    guard !clean.isEmpty else { return nil }
                    if patch.tagMode == .remove {
                        return try findTagID(name: clean)
                    }
                    return try ensureTagID(name: clean)
                }
            } else {
                tagIDsForOp = []
            }

            for id in taskIDs {
                let cur = try getTask(id: id, includeDeleted: true)
                let nextPriority = patch.priority ?? cur.priority
                let nextProjectID = shouldUpdateProject ? resolvedProjectID : cur.projectID
                let nextStarted = try resolveDateChange(patch.started, current: cur.started)
                let nextEnded = try resolveDateChange(patch.ended, current: cur.ended)
                let nextDoneAt = try resolveDateChange(patch.doneAt, current: cur.doneAt)

                try conn.run(
                    """
                    UPDATE tasks
                    SET priority = ?, project_id = ?, started = ?, ended = ?, done_at = ?
                    WHERE id = ?;
                    """,
                    [
                        .text(nextPriority.rawValue),
                        nextProjectID.map(SQLValue.int) ?? .null,
                        .text(nextStarted),
                        .text(nextEnded),
                        .text(nextDoneAt),
                        .int(id),
                    ]
                )

                switch patch.tagMode {
                case .unchanged:
                    break
                case .add:
                    for tid in tagIDsForOp {
                        try conn.run(
                            "INSERT OR IGNORE INTO task_tags(task_id, tag_id) VALUES(?, ?);",
                            [.int(id), .int(tid)]
                        )
                    }
                case .remove:
                    for tid in tagIDsForOp {
                        try conn.run(
                            "DELETE FROM task_tags WHERE task_id = ? AND tag_id = ?;",
                            [.int(id), .int(tid)]
                        )
                    }
                case .replace:
                    try conn.run("DELETE FROM task_tags WHERE task_id = ?;", [.int(id)])
                    for tid in tagIDsForOp {
                        try conn.run(
                            "INSERT OR IGNORE INTO task_tags(task_id, tag_id) VALUES(?, ?);",
                            [.int(id), .int(tid)]
                        )
                    }
                }
            }
            return snaps
        }
    }

    /// 按快照一键全量还原（用于 6 秒撤销气泡）。
    public func restoreSnapshots(_ snapshots: [TaskSnapshot]) throws {
        guard !snapshots.isEmpty else { return }
        try conn.transaction {
            for snap in snapshots {
                try conn.run(
                    """
                    UPDATE tasks
                    SET priority = ?, project_id = ?, started = ?, ended = ?, done_at = ?, deleted = ?
                    WHERE id = ?;
                    """,
                    [
                        .text(snap.priority.rawValue),
                        snap.projectID.map(SQLValue.int) ?? .null,
                        .text(snap.started),
                        .text(snap.ended),
                        .text(snap.doneAt),
                        .int(snap.deleted ? 1 : 0),
                        .int(snap.id),
                    ]
                )
                try conn.run("DELETE FROM task_tags WHERE task_id = ?;", [.int(snap.id)])
                for tid in snap.tagIDs {
                    try conn.run(
                        "INSERT OR IGNORE INTO task_tags(task_id, tag_id) VALUES(?, ?);",
                        [.int(snap.id), .int(tid)]
                    )
                }
            }
        }
    }

    // MARK: - 子任务检查清单（与普通备注可共存，支持可选描述与附图）

    /// 新增子任务（支持可选描述）。
    @discardableResult
    public func addSubtask(taskID: Int64, title: String, note: String = "") throws -> Subtask {
        let clean = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else {
            throw DiarioError.invalidInput("子任务内容不能为空")
        }
        let nextSort = (try conn.queryOne(
            "SELECT COALESCE(MAX(sort), 0) FROM task_subtasks WHERE task_id = ?;",
            [.int(taskID)]
        ) { $0.int(0) } ?? 0) + 1
        let id = try conn.insert(
            "INSERT INTO task_subtasks(task_id, title, note, done, sort) VALUES(?, ?, ?, 0, ?);",
            [.int(taskID), .text(clean), .text(note), .int(Int64(nextSort))]
        )
        return Subtask(id: id, taskID: taskID, title: clean, note: note, done: false, sort: nextSort)
    }

    /// 切换子任务完成状态。
    public func toggleSubtask(id: Int64, done: Bool) throws {
        let changed = try conn.run(
            "UPDATE task_subtasks SET done = ? WHERE id = ?;",
            [.int(done ? 1 : 0), .int(id)]
        )
        guard changed > 0 else { throw DiarioError.notFound("子任务 #\(id) 不存在") }
    }

    /// 修改子任务标题与可选描述。
    public func updateSubtask(id: Int64, title: String? = nil, note: String? = nil) throws {
        var sets: [String] = []
        var params: [SQLValue] = []
        if let title {
            let clean = title.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !clean.isEmpty else { throw DiarioError.invalidInput("子任务内容不能为空") }
            sets.append("title = ?")
            params.append(.text(clean))
        }
        if let note {
            sets.append("note = ?")
            params.append(.text(note))
        }
        guard !sets.isEmpty else { return }
        params.append(.int(id))
        let changed = try conn.run(
            "UPDATE task_subtasks SET \(sets.joined(separator: ", ")) WHERE id = ?;",
            params
        )
        guard changed > 0 else { throw DiarioError.notFound("子任务 #\(id) 不存在") }
    }

    /// 修改子任务标题（兼容旧调用方）。
    public func renameSubtask(id: Int64, title: String) throws {
        try updateSubtask(id: id, title: title)
    }

    /// 删除单条子任务，并同步清理该子任务下关联的本地附图文件。
    public func deleteSubtask(id: Int64) throws {
        let filenames: [String] = try conn.transaction {
            let files = try conn.query(
                "SELECT filename FROM task_attachments WHERE subtask_id = ?;",
                [.int(id)]
            ) { $0.text(0) }
            let changed = try conn.run("DELETE FROM task_subtasks WHERE id = ?;", [.int(id)])
            guard changed > 0 else { throw DiarioError.notFound("子任务 #\(id) 不存在") }
            return files
        }
        for name in filenames {
            removeAttachmentFileQuietly(filename: name)
        }
    }

    // MARK: - 本地附图管理

    /// 为任务（普通备注）或指定子任务添加本地图片附件（文件写入同级 attachments/ 目录，数据库只存相对文件名）。
    @discardableResult
    public func addAttachment(
        taskID: Int64,
        subtaskID: Int64? = nil,
        data: Data,
        originalName: String,
        asOf today: String = DateStamp.today()
    ) throws -> TaskAttachment {
        guard !data.isEmpty else {
            throw DiarioError.invalidInput("图片内容为空")
        }
        do {
            try FileManager.default.createDirectory(at: attachmentsURL, withIntermediateDirectories: true)
        } catch {
            throw DiarioError.io("无法创建附件目录: \(error.localizedDescription)")
        }

        let ext = URL(fileURLWithPath: originalName).pathExtension.lowercased()
        let safeExt = ext.isEmpty ? "png" : ext
        let filename = "\(UUID().uuidString.lowercased()).\(safeExt)"
        let fileURL = attachmentsURL.appendingPathComponent(filename)
        do {
            try data.write(to: fileURL, options: .atomic)
        } catch {
            throw DiarioError.io("保存图片失败: \(error.localizedDescription)")
        }

        do {
            let nextSort = (try conn.queryOne(
                "SELECT COALESCE(MAX(sort), 0) FROM task_attachments WHERE task_id = ?;",
                [.int(taskID)]
            ) { $0.int(0) } ?? 0) + 1
            let id = try conn.insert(
                """
                INSERT INTO task_attachments(task_id, subtask_id, filename, original_name, created_at, sort)
                VALUES(?, ?, ?, ?, ?, ?);
                """,
                [
                    .int(taskID),
                    subtaskID.map(SQLValue.int) ?? .null,
                    .text(filename),
                    .text(originalName.isEmpty ? filename : originalName),
                    .text(today),
                    .int(Int64(nextSort)),
                ]
            )
            return TaskAttachment(
                id: id,
                taskID: taskID,
                subtaskID: subtaskID,
                filename: filename,
                originalName: originalName.isEmpty ? filename : originalName,
                createdAt: today,
                sort: nextSort
            )
        } catch {
            // 写库失败时回滚已落盘文件，不留孤儿附件
            try? FileManager.default.removeItem(at: fileURL)
            throw error
        }
    }

    /// 删除单张附件并清理对应磁盘文件。
    public func deleteAttachment(id: Int64) throws {
        let filenameOpt = try conn.queryOne(
            "SELECT filename FROM task_attachments WHERE id = ?;",
            [.int(id)],
            map: { $0.text(0) }
        )
        guard let filename = filenameOpt else {
            throw DiarioError.notFound("附件 #\(id) 不存在")
        }
        try conn.run("DELETE FROM task_attachments WHERE id = ?;", [.int(id)])
        removeAttachmentFileQuietly(filename: filename)
    }

    /// 返回指定附件的本地绝对文件 URL。
    public func fileURL(for attachment: TaskAttachment) -> URL {
        attachmentsURL.appendingPathComponent(attachment.filename)
    }

    // MARK: - 总览时间线与纯件数统计

    /// 生成总览页按天时间线与区间纯件数统计：
    /// - 包含全部未删除任务（已完成 + 正在做 + 未开始纯待办）
    /// - 归属日优先级：完成日 done_at > 开始日 started > 记录日 created
    /// - 选「今天」时，跨天仍在「正在做」的任务也一并归入今天显示
    public func reviewData(
        range: ReviewRange,
        filter: FilterQuery = FilterQuery(),
        asOf today: String = DateStamp.today(),
        calendar: Calendar = .current
    ) throws -> (groups: [ReviewDayGroup], stats: ReviewStats) {
        let bounds: (start: String, end: String)?
        switch range {
        case .today:
            bounds = (today, today)
        case .week:
            bounds = DateStamp.weekBounds(around: today, calendar: calendar)
        case .month:
            bounds = DateStamp.monthBounds(around: today, calendar: calendar)
        case .all:
            bounds = nil
        case .custom(let start, let end):
            let s = try DateStamp.validateOptional(start)
            let e = try DateStamp.validateOptional(end)
            bounds = (s.isEmpty ? "0000-01-01" : s, e.isEmpty ? "9999-12-31" : e)
        }

        let allActive = try listTasks(status: nil, filter: filter, asOf: today)
        var dayBuckets: [String: [TaskItem]] = [:]
        var matchedTasks: [TaskItem] = []

        for task in allActive {
            let archiveDay: String
            if case .today = range, task.status(asOf: today) == .doing, task.started <= today {
                // 终版约定：总览选「今天」时，跨天仍在做的任务一并归入今天
                archiveDay = today
            } else {
                archiveDay = task.primaryArchiveDate
            }

            if let b = bounds {
                guard archiveDay >= b.start && archiveDay <= b.end else { continue }
            }
            matchedTasks.append(task)
            dayBuckets[archiveDay, default: []].append(task)
        }

        // 天内排序：正在做在前，再按开始日/记录日与 sort
        let sortedDays = dayBuckets.keys.sorted(by: >)
        let groups = sortedDays.map { day -> ReviewDayGroup in
            let sortedTasks = (dayBuckets[day] ?? []).sorted { a, b in
                let sa = a.status(asOf: today)
                let sb = b.status(asOf: today)
                if sa != sb {
                    let rank: (TaskStatus) -> Int = { $0 == .doing ? 0 : ($0 == .todo ? 1 : 2) }
                    return rank(sa) < rank(sb)
                }
                if a.sort != b.sort { return a.sort < b.sort }
                return a.id > b.id
            }
            return ReviewDayGroup(
                date: day,
                weekday: DateStamp.weekdayLabel(for: day, calendar: calendar),
                tasks: sortedTasks
            )
        }

        // 纯件数统计（不展示任何时长）
        var doneCount = 0
        var doingCount = 0
        var todoCount = 0
        var multiDayCount = 0

        var projMap: [String: StatCountItem] = [:]
        var tagMap: [String: StatCountItem] = [:]

        for t in matchedTasks {
            let st = t.status(asOf: today)
            switch st {
            case .done: doneCount += 1
            case .doing: doingCount += 1
            case .todo: todoCount += 1
            }
            let isMultiDay = t.spanDays(asOf: today) > 1
            if isMultiDay { multiDayCount += 1 }

            let projName = t.projectName.isEmpty ? "无项目" : t.projectName
            var pStat = projMap[projName] ?? StatCountItem(
                name: projName,
                color: t.projectColor,
                icon: t.projectIcon,
                totalCount: 0,
                doneCount: 0,
                multiDayCount: 0
            )
            pStat.totalCount += 1
            if st == .done { pStat.doneCount += 1 }
            if isMultiDay { pStat.multiDayCount += 1 }
            projMap[projName] = pStat

            for tag in t.tags {
                var tStat = tagMap[tag.name] ?? StatCountItem(
                    name: tag.name,
                    color: tag.color,
                    icon: "",
                    totalCount: 0,
                    doneCount: 0,
                    multiDayCount: 0
                )
                tStat.totalCount += 1
                if st == .done { tStat.doneCount += 1 }
                if isMultiDay { tStat.multiDayCount += 1 }
                tagMap[tag.name] = tStat
            }
        }

        let sortStats: (StatCountItem, StatCountItem) -> Bool = { a, b in
            if a.totalCount != b.totalCount { return a.totalCount > b.totalCount }
            return a.name.localizedStandardCompare(b.name) == .orderedAscending
        }

        let stats = ReviewStats(
            totalCount: matchedTasks.count,
            doneCount: doneCount,
            doingCount: doingCount,
            todoCount: todoCount,
            multiDayCount: multiDayCount,
            byProject: projMap.values.sorted(by: sortStats),
            byTag: tagMap.values.sorted(by: sortStats)
        )
        return (groups, stats)
    }

    // MARK: - 项目与标签管理（严格过滤软删）

    /// 列出当前在用项目（根治旧版 Bug：严格过滤 t.deleted = 0，回收站不泄漏进侧边栏）。
    public func activeProjects() throws -> [Project] {
        try conn.query(
            """
            SELECT p.id, p.name, p.color, p.icon, COUNT(t.id) AS cnt
            FROM projects p
            JOIN tasks t ON t.project_id = p.id AND t.deleted = 0
            GROUP BY p.id
            ORDER BY cnt DESC, p.name COLLATE NOCASE ASC;
            """
        ) { row in
            Project(id: row.int64(0), name: row.text(1), color: row.text(2), icon: row.text(3), taskCount: row.int(4))
        }
    }

    /// 列出全部项目（供管理页与候选使用，计数仍仅统计未删任务）。
    public func allProjects() throws -> [Project] {
        try conn.query(
            """
            SELECT p.id, p.name, p.color, p.icon, COUNT(t.id) AS cnt
            FROM projects p
            LEFT JOIN tasks t ON t.project_id = p.id AND t.deleted = 0
            GROUP BY p.id
            ORDER BY cnt DESC, p.name COLLATE NOCASE ASC;
            """
        ) { row in
            Project(id: row.int64(0), name: row.text(1), color: row.text(2), icon: row.text(3), taskCount: row.int(4))
        }
    }

    /// 创建或更新项目（大小写不敏感查重）。
    @discardableResult
    public func createProject(name: String, color: String = "", icon: String = "") throws -> Project {
        let clean = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { throw DiarioError.invalidInput("项目名不能为空") }
        let validColor = try AppSettings.validateOptionalHexColor(color)
        let validIcon = try validateProjectIcon(icon)
        if try findProjectID(name: clean) != nil {
            throw DiarioError.conflict("项目「\(clean)」已存在")
        }
        let id = try conn.insert(
            "INSERT INTO projects(name, color, icon) VALUES(?, ?, ?);",
            [.text(clean), .text(validColor), .text(validIcon)]
        )
        return Project(id: id, name: clean, color: validColor, icon: validIcon, taskCount: 0)
    }

    /// 更新项目名称、颜色或徽标（nil 表示不变，空串表示清空颜色/徽标）。
    @discardableResult
    public func updateProject(id: Int64, name: String? = nil, color: String? = nil, icon: String? = nil) throws -> Project {
        try conn.transaction {
            let existingOpt = try conn.queryOne(
                "SELECT id, name, color, icon FROM projects WHERE id = ?;",
                [.int(id)],
                map: { Project(id: $0.int64(0), name: $0.text(1), color: $0.text(2), icon: $0.text(3)) }
            )
            guard let existing = existingOpt else {
                throw DiarioError.notFound("项目 #\(id) 不存在")
            }

            let nextName: String
            if let name {
                let clean = name.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !clean.isEmpty else { throw DiarioError.invalidInput("项目名不能为空") }
                if let dup = try findProjectID(name: clean), dup != id {
                    throw DiarioError.conflict("项目名「\(clean)」已被占用")
                }
                nextName = clean
            } else {
                nextName = existing.name
            }

            let nextColor = try color.map { try AppSettings.validateOptionalHexColor($0) } ?? existing.color
            let nextIcon = try icon.map { try validateProjectIcon($0) } ?? existing.icon

            try conn.run(
                "UPDATE projects SET name = ?, color = ?, icon = ? WHERE id = ?;",
                [.text(nextName), .text(nextColor), .text(nextIcon), .int(id)]
            )
            return Project(id: id, name: nextName, color: nextColor, icon: nextIcon)
        }
    }

    /// 删除项目：cascade = true 时关联任务一并软删进回收站，否则仅解除归属。
    public func deleteProject(id: Int64, cascade: Bool) throws {
        try conn.transaction {
            let exists = try conn.queryOne("SELECT id FROM projects WHERE id = ?;", [.int(id)], map: { $0.int64(0) })
            guard exists != nil else {
                throw DiarioError.notFound("项目 #\(id) 不存在")
            }
            if cascade {
                try conn.run("UPDATE tasks SET deleted = 1, project_id = NULL WHERE project_id = ?;", [.int(id)])
            } else {
                try conn.run("UPDATE tasks SET project_id = NULL WHERE project_id = ?;", [.int(id)])
            }
            try conn.run("DELETE FROM projects WHERE id = ?;", [.int(id)])
        }
    }

    /// 按名称删除项目（大小写不敏感，根治旧版 CLI `==` 大小写不一致 Bug）。
    public func deleteProject(named name: String, cascade: Bool) throws {
        guard let id = try findProjectID(name: name) else {
            throw DiarioError.notFound("项目「\(name)」不存在")
        }
        try deleteProject(id: id, cascade: cascade)
    }

    /// 列出当前在用标签（严格过滤 t.deleted = 0）。
    public func activeTags() throws -> [Tag] {
        try conn.query(
            """
            SELECT g.id, g.name, g.color, COUNT(t.id) AS cnt
            FROM tags g
            JOIN task_tags tt ON tt.tag_id = g.id
            JOIN tasks t ON t.id = tt.task_id AND t.deleted = 0
            GROUP BY g.id
            ORDER BY cnt DESC, g.name COLLATE NOCASE ASC;
            """
        ) { row in
            Tag(id: row.int64(0), name: row.text(1), color: row.text(2), taskCount: row.int(3))
        }
    }

    /// 列出全部标签（供管理页与候选使用）。
    public func allTags() throws -> [Tag] {
        try conn.query(
            """
            SELECT g.id, g.name, g.color, COUNT(t.id) AS cnt
            FROM tags g
            LEFT JOIN task_tags tt ON tt.tag_id = g.id
            LEFT JOIN tasks t ON t.id = tt.task_id AND t.deleted = 0
            GROUP BY g.id
            ORDER BY cnt DESC, g.name COLLATE NOCASE ASC;
            """
        ) { row in
            Tag(id: row.int64(0), name: row.text(1), color: row.text(2), taskCount: row.int(3))
        }
    }

    /// 新建标签。
    @discardableResult
    public func createTag(name: String, color: String = "") throws -> Tag {
        let clean = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { throw DiarioError.invalidInput("标签名不能为空") }
        let validColor = try AppSettings.validateOptionalHexColor(color)
        if try findTagID(name: clean) != nil {
            throw DiarioError.conflict("标签「\(clean)」已存在")
        }
        let id = try conn.insert(
            "INSERT INTO tags(name, color) VALUES(?, ?);",
            [.text(clean), .text(validColor)]
        )
        return Tag(id: id, name: clean, color: validColor, taskCount: 0)
    }

    /// 更新标签名或颜色。
    @discardableResult
    public func updateTag(id: Int64, name: String? = nil, color: String? = nil) throws -> Tag {
        try conn.transaction {
            let existingOpt = try conn.queryOne(
                "SELECT id, name, color FROM tags WHERE id = ?;",
                [.int(id)],
                map: { Tag(id: $0.int64(0), name: $0.text(1), color: $0.text(2)) }
            )
            guard let existing = existingOpt else {
                throw DiarioError.notFound("标签 #\(id) 不存在")
            }

            let nextName: String
            if let name {
                let clean = name.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !clean.isEmpty else { throw DiarioError.invalidInput("标签名不能为空") }
                if let dup = try findTagID(name: clean), dup != id {
                    throw DiarioError.conflict("标签名「\(clean)」已被占用")
                }
                nextName = clean
            } else {
                nextName = existing.name
            }
            let nextColor = try color.map { try AppSettings.validateOptionalHexColor($0) } ?? existing.color
            try conn.run(
                "UPDATE tags SET name = ?, color = ? WHERE id = ?;",
                [.text(nextName), .text(nextColor), .int(id)]
            )
            return Tag(id: id, name: nextName, color: nextColor)
        }
    }

    /// 删除标签（仅解除任务关联）。
    public func deleteTag(id: Int64) throws {
        let changed = try conn.run("DELETE FROM tags WHERE id = ?;", [.int(id)])
        guard changed > 0 else { throw DiarioError.notFound("标签 #\(id) 不存在") }
    }

    // MARK: - 保存的筛选

    public func listFilters() throws -> [SavedFilter] {
        let decoder = JSONDecoder()
        return try conn.query("SELECT id, name, query FROM filters ORDER BY id ASC;") { row in
            let rawQuery = row.text(2)
            let query = (try? decoder.decode(FilterQuery.self, from: Data(rawQuery.utf8))) ?? FilterQuery()
            return SavedFilter(id: row.int64(0), name: row.text(1), query: query)
        }
    }

    @discardableResult
    public func createFilter(name: String, query: FilterQuery) throws -> SavedFilter {
        let finalName = name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? query.autoSummary
            : name.trimmingCharacters(in: .whitespacesAndNewlines)
        let data = try JSONEncoder().encode(query)
        let raw = String(decoding: data, as: UTF8.self)
        let id = try conn.insert(
            "INSERT INTO filters(name, query) VALUES(?, ?);",
            [.text(finalName), .text(raw)]
        )
        return SavedFilter(id: id, name: finalName, query: query)
    }

    @discardableResult
    public func updateFilter(id: Int64, name: String, query: FilterQuery) throws -> SavedFilter {
        let finalName = name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? query.autoSummary
            : name.trimmingCharacters(in: .whitespacesAndNewlines)
        let data = try JSONEncoder().encode(query)
        let raw = String(decoding: data, as: UTF8.self)
        let changed = try conn.run(
            "UPDATE filters SET name = ?, query = ? WHERE id = ?;",
            [.text(finalName), .text(raw), .int(id)]
        )
        guard changed > 0 else { throw DiarioError.notFound("筛选器 #\(id) 不存在") }
        return SavedFilter(id: id, name: finalName, query: query)
    }

    public func deleteFilter(id: Int64) throws {
        let changed = try conn.run("DELETE FROM filters WHERE id = ?;", [.int(id)])
        guard changed > 0 else { throw DiarioError.notFound("筛选器 #\(id) 不存在") }
    }

    // MARK: - 偏好设置

    public func loadSettings() throws -> AppSettings {
        let pairs = try conn.query("SELECT key, value FROM settings;") { ($0.text(0), $0.text(1)) }
        let map = Dictionary(uniqueKeysWithValues: pairs)
        var settings = AppSettings()
        if let v = map["accentColor"], !v.isEmpty { settings.accentColor = v }
        if let v = map["pinShade"], let d = Double(v) { settings.pinShade = min(0.92, max(0.08, d)) }
        if let v = map["density"], !v.isEmpty { settings.density = v }
        if let v = map["launchAtLogin"] { settings.launchAtLogin = (v == "1" || v == "true") }
        if let v = map["sidebarCollapsed"] { settings.sidebarCollapsed = (v == "1" || v == "true") }
        if let v = map["sidebarWidth"], let d = Double(v) { settings.sidebarWidth = min(380, max(190, d)) }
        if let v = map["quickX"], let d = Double(v) { settings.quickX = d }
        if let v = map["quickY"], let d = Double(v) { settings.quickY = d }
        if let v = map["quickW"], let d = Double(v) { settings.quickW = d }
        if let v = map["quickH"], let d = Double(v) { settings.quickH = d }
        if let v = map["pinX"], let d = Double(v) { settings.pinX = d }
        if let v = map["pinY"], let d = Double(v) { settings.pinY = d }
        if let v = map["pinW"], let d = Double(v) { settings.pinW = d }
        if let v = map["pinH"], let d = Double(v) { settings.pinH = d }
        if let v = map["pinDockedEdge"] { settings.pinDockedEdge = v }
        return settings
    }

    public func saveSettings(_ settings: AppSettings) throws {
        let validAccent = try AppSettings.validateOptionalHexColor(settings.accentColor)
        let finalAccent = validAccent.isEmpty ? AppSettings.defaultAccentHex : validAccent
        let kv: [(String, String)] = [
            ("accentColor", finalAccent),
            ("pinShade", String(format: "%.3f", min(0.92, max(0.08, settings.pinShade)))),
            ("density", settings.density.isEmpty ? "standard" : settings.density),
            ("launchAtLogin", settings.launchAtLogin ? "1" : "0"),
            ("sidebarCollapsed", settings.sidebarCollapsed ? "1" : "0"),
            ("sidebarWidth", String(format: "%.1f", settings.sidebarWidth)),
            ("quickX", settings.quickX.map { String(format: "%.1f", $0) } ?? ""),
            ("quickY", settings.quickY.map { String(format: "%.1f", $0) } ?? ""),
            ("quickW", settings.quickW.map { String(format: "%.1f", $0) } ?? ""),
            ("quickH", settings.quickH.map { String(format: "%.1f", $0) } ?? ""),
            ("pinX", settings.pinX.map { String(format: "%.1f", $0) } ?? ""),
            ("pinY", settings.pinY.map { String(format: "%.1f", $0) } ?? ""),
            ("pinW", settings.pinW.map { String(format: "%.1f", $0) } ?? ""),
            ("pinH", settings.pinH.map { String(format: "%.1f", $0) } ?? ""),
            ("pinDockedEdge", settings.pinDockedEdge),
        ]
        try conn.transaction {
            for (k, v) in kv {
                guard !k.isEmpty else { continue }
                if v.isEmpty {
                    try conn.run("DELETE FROM settings WHERE key = ?;", [.text(k)])
                } else {
                    try conn.run(
                        """
                        INSERT INTO settings(key, value) VALUES(?, ?)
                        ON CONFLICT(key) DO UPDATE SET value = excluded.value;
                        """,
                        [.text(k), .text(v)]
                    )
                }
            }
        }
    }

    /// 按单键写入后台设置（如 CLI/后台调整 density）。
    public func setSetting(key: String, value: String) throws {
        let cleanKey = key.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanKey.isEmpty else { throw DiarioError.invalidInput("设置键名不能为空") }
        try conn.run(
            """
            INSERT INTO settings(key, value) VALUES(?, ?)
            ON CONFLICT(key) DO UPDATE SET value = excluded.value;
            """,
            [.text(cleanKey), .text(value)]
        )
    }

    // MARK: - 内部辅助方法

    private var baseTaskSelectSQL: String {
        """
        SELECT
          t.id, t.title, t.priority, t.project_id,
          COALESCE(p.name, ''), COALESCE(p.color, ''), COALESCE(p.icon, ''),
          t.note, t.created, t.started, t.ended, t.done_at, t.sort, t.deleted
        FROM tasks t
        LEFT JOIN projects p ON p.id = t.project_id
        """
    }

    private func mapTaskRow(_ row: SQLRow) -> TaskItem {
        TaskItem(
            id: row.int64(0),
            title: row.text(1),
            priority: TaskPriority(rawValue: row.text(2)) ?? .none,
            projectID: row.optionalInt64(3),
            projectName: row.text(4),
            projectColor: row.text(5),
            projectIcon: row.text(6),
            note: row.text(7),
            created: row.text(8),
            started: row.text(9),
            ended: row.text(10),
            doneAt: row.text(11),
            sort: row.int(12),
            deleted: row.bool(13)
        )
    }

    private func hydrateRelations(tasks: inout TaskItem) throws {
        var arr = [tasks]
        try hydrateRelations(tasks: &arr)
        tasks = arr[0]
    }

    private func hydrateRelations(tasks: inout [TaskItem]) throws {
        guard !tasks.isEmpty else { return }
        let ids = tasks.map(\.id)
        let placeholders = Array(repeating: "?", count: ids.count).joined(separator: ",")
        let params = ids.map(SQLValue.int)

        var tagsByTask: [Int64: [Tag]] = [:]
        let tagRows = try conn.query(
            """
            SELECT tt.task_id, g.id, g.name, g.color
            FROM task_tags tt
            JOIN tags g ON g.id = tt.tag_id
            WHERE tt.task_id IN (\(placeholders))
            ORDER BY g.name COLLATE NOCASE ASC;
            """,
            params
        ) { row in
            (row.int64(0), Tag(id: row.int64(1), name: row.text(2), color: row.text(3)))
        }
        for (tid, tag) in tagRows {
            tagsByTask[tid, default: []].append(tag)
        }

        var attachmentsByTask: [Int64: [TaskAttachment]] = [:]
        var attachmentsBySubtask: [Int64: [TaskAttachment]] = [:]
        let attRows = try conn.query(
            """
            SELECT id, task_id, subtask_id, filename, original_name, created_at, sort
            FROM task_attachments
            WHERE task_id IN (\(placeholders))
            ORDER BY sort ASC, id ASC;
            """,
            params
        ) { row in
            TaskAttachment(
                id: row.int64(0),
                taskID: row.int64(1),
                subtaskID: row.optionalInt64(2),
                filename: row.text(3),
                originalName: row.text(4),
                createdAt: row.text(5),
                sort: row.int(6)
            )
        }
        for att in attRows {
            if let sid = att.subtaskID {
                attachmentsBySubtask[sid, default: []].append(att)
            } else {
                attachmentsByTask[att.taskID, default: []].append(att)
            }
        }

        var subtasksByTask: [Int64: [Subtask]] = [:]
        let subRows = try conn.query(
            """
            SELECT id, task_id, title, note, done, sort
            FROM task_subtasks
            WHERE task_id IN (\(placeholders))
            ORDER BY sort ASC, id ASC;
            """,
            params
        ) { row in
            let sid = row.int64(0)
            return Subtask(
                id: sid,
                taskID: row.int64(1),
                title: row.text(2),
                note: row.text(3),
                done: row.bool(4),
                sort: row.int(5),
                attachments: attachmentsBySubtask[sid] ?? []
            )
        }
        for sub in subRows {
            subtasksByTask[sub.taskID, default: []].append(sub)
        }

        for idx in tasks.indices {
            let tid = tasks[idx].id
            tasks[idx].tags = tagsByTask[tid] ?? []
            tasks[idx].subtasks = subtasksByTask[tid] ?? []
            tasks[idx].attachments = attachmentsByTask[tid] ?? []
        }
    }

    private func captureSnapshots(taskIDs: [Int64]) throws -> [TaskSnapshot] {
        var result: [TaskSnapshot] = []
        for id in taskIDs {
            let task = try getTask(id: id, includeDeleted: true)
            result.append(TaskSnapshot(
                id: task.id,
                priority: task.priority,
                projectID: task.projectID,
                tagIDs: task.tags.map(\.id),
                started: task.started,
                ended: task.ended,
                doneAt: task.doneAt,
                deleted: task.deleted
            ))
        }
        return result
    }

    private func resolveDateChange(_ change: FieldChange<String>, current: String) throws -> String {
        switch change {
        case .unchanged:
            return current
        case .clear:
            return ""
        case .set(let raw):
            return try DateStamp.validateOptional(raw)
        }
    }

    private func validateProjectIcon(_ raw: String) throws -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.count > 6 {
            throw DiarioError.invalidInput("项目徽标最多 6 个字符")
        }
        return trimmed
    }

    func findProjectID(name: String) throws -> Int64? {
        let clean = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { return nil }
        return try conn.queryOne(
            "SELECT id FROM projects WHERE name = ? COLLATE NOCASE;",
            [.text(clean)]
        ) { $0.int64(0) }
    }

    func ensureProjectIDIfNeeded(_ name: String) throws -> Int64? {
        let clean = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { return nil }
        if let existing = try findProjectID(name: clean) { return existing }
        return try conn.insert("INSERT INTO projects(name) VALUES(?);", [.text(clean)])
    }

    func findTagID(name: String) throws -> Int64? {
        let clean = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { return nil }
        return try conn.queryOne(
            "SELECT id FROM tags WHERE name = ? COLLATE NOCASE;",
            [.text(clean)]
        ) { $0.int64(0) }
    }

    func ensureTagID(name: String) throws -> Int64 {
        let clean = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if let existing = try findTagID(name: clean) { return existing }
        return try conn.insert("INSERT INTO tags(name) VALUES(?);", [.text(clean)])
    }

    private func replaceTaskTags(taskID: Int64, tagNames: [String]) throws {
        try conn.run("DELETE FROM task_tags WHERE task_id = ?;", [.int(taskID)])
        var seen: Set<Int64> = []
        for raw in tagNames {
            let clean = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !clean.isEmpty else { continue }
            let tid = try ensureTagID(name: clean)
            if seen.insert(tid).inserted {
                try conn.run(
                    "INSERT OR IGNORE INTO task_tags(task_id, tag_id) VALUES(?, ?);",
                    [.int(taskID), .int(tid)]
                )
            }
        }
    }

    private func removeAttachmentFileQuietly(filename: String) {
        let url = attachmentsURL.appendingPathComponent(filename)
        try? FileManager.default.removeItem(at: url)
    }
}
