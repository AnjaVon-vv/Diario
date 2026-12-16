import Foundation

/// 全量导出格式。
public enum ExportFormat: String, Sendable {
    case json
    case csv
}

/// 数据导出器（供 CLI `diario export json|csv` 直读库使用）。
public enum Exporter {
    /// 导出任务集合为 JSON 或标准 CSV 文本。
    public static func export(
        tasks: [TaskItem],
        format: ExportFormat,
        asOf today: String = DateStamp.today()
    ) throws -> String {
        switch format {
        case .json:
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            let data = try encoder.encode(tasks)
            return String(decoding: data, as: UTF8.self)

        case .csv:
            var lines: [String] = [
                "id,status,priority,project,title,tags,subtasks,attachments,created,started,ended,done_at,note"
            ]
            for t in tasks {
                let tagStr = t.tags.map(\.name).joined(separator: ";")
                let subStr = t.subtasks.isEmpty ? "" : "\(t.completedSubtaskCount)/\(t.subtasks.count)"
                let attStr = t.attachments.isEmpty ? "" : "\(t.attachments.count)"
                let fields = [
                    String(t.id),
                    t.status(asOf: today).rawValue,
                    t.priority.rawValue,
                    t.projectName,
                    t.title,
                    tagStr,
                    subStr,
                    attStr,
                    t.created,
                    t.started,
                    t.ended,
                    t.doneAt,
                    t.note,
                ]
                lines.append(fields.map(escapeCSV).joined(separator: ","))
            }
            return lines.joined(separator: "\n") + "\n"
        }
    }

    private static func escapeCSV(_ value: String) -> String {
        if value.contains(",") || value.contains("\"") || value.contains("\n") || value.contains("\r") {
            return "\"" + value.replacingOccurrences(of: "\"", with: "\"\"") + "\""
        }
        return value
    }
}
