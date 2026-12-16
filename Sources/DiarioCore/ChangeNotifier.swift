import Foundation

/// 跨进程数据库变更通知器：CLI 写入后广播给同数据库路径的运行中 Diario.app，实现零 HTTP 即时刷新。
public enum ChangeNotifier {
    public static let notificationName = Notification.Name("com.von.diario.databaseChanged")

    /// 发送数据库变更通知（附规范化后的数据库路径，确保测试库与正式库互不干扰）。
    public static func postDatabaseChanged(databaseURL: URL) {
        let normalizedPath = databaseURL.standardizedFileURL.path
        DistributedNotificationCenter.default().postNotificationName(
            notificationName,
            object: normalizedPath,
            userInfo: nil,
            deliverImmediately: true
        )
    }

    /// 监听指定数据库路径的外部变更通知，返回可用于取消订阅的 observer token。
    @discardableResult
    public static func observeDatabaseChanged(
        databaseURL: URL,
        handler: @escaping @Sendable () -> Void
    ) -> NSObjectProtocol {
        let normalizedPath = databaseURL.standardizedFileURL.path
        return DistributedNotificationCenter.default().addObserver(
            forName: notificationName,
            object: normalizedPath,
            queue: .main
        ) { _ in
            handler()
        }
    }
}
