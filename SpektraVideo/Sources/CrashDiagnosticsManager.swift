import Foundation
import MetricKit
import OSLog
import UIKit

private var spektraPreviousExceptionHandler: (@convention(c) (NSException) -> Void)?

private func spektraUncaughtExceptionHandler(_ exception: NSException) {
    CrashDiagnosticsManager.shared.handleUncaughtException(exception)
    spektraPreviousExceptionHandler?(exception)
}

/// 零联网原生崩溃与现场诊断采集器：
/// 1) 订阅苹果原生 MetricKit 接收系统落盘的真实崩溃诊断载荷（MXCrashDiagnostic）；
/// 2) 挂载未捕获 Objective-C 异常记录器，保存崩溃瞬间的报错原文、调用栈与相机/Metal 状态；
/// 3) 平时不占任何常驻界面入口，仅在检测到上次存在未处理崩溃记录时，下次启动弹窗引导用户分享纯文本诊断文件。
final class CrashDiagnosticsManager: NSObject, ObservableObject, MXMetricManagerSubscriber {
    static let shared = CrashDiagnosticsManager()

    @Published var shouldPromptCrashReport: Bool = false

    private static let logger = Logger(subsystem: "ltd.theonly.negative.cam", category: "Diagnostics")
    private let lock = NSLock()
    private var stateSnapshot: [String: String] = [:]
    private var recentEvents: [String] = []
    private let maxEventCount = 40
    private var started = false

    private var diagnosticsDirectory: URL {
        let base = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        return base.appendingPathComponent("SpektraDiagnostics", isDirectory: true)
    }

    private var pendingExceptionURL: URL {
        diagnosticsDirectory.appendingPathComponent("pending_exception.txt")
    }

    private override init() {
        super.init()
    }

    func start() {
        lock.lock()
        guard !started else {
            lock.unlock()
            return
        }
        started = true
        lock.unlock()

        try? FileManager.default.createDirectory(at: diagnosticsDirectory, withIntermediateDirectories: true)

        // 先检查上次退出是否留下了待处理的崩溃现场
        let hasPending = hasPendingCrashFiles()

        spektraPreviousExceptionHandler = NSGetUncaughtExceptionHandler()
        NSSetUncaughtExceptionHandler(spektraUncaughtExceptionHandler)
        MXMetricManager.shared.add(self)

        recordEvent("app_launch")

        if hasPending {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.7) { [weak self] in
                self?.shouldPromptCrashReport = true
            }
        }
    }

    func updateState(_ key: String, value: String) {
        lock.lock()
        stateSnapshot[key] = value
        lock.unlock()
    }

    func recordEvent(_ message: String) {
        let line = "[\(Self.isoTimestamp())] \(message)"
        lock.lock()
        recentEvents.append(line)
        if recentEvents.count > maxEventCount {
            recentEvents.removeFirst(recentEvents.count - maxEventCount)
        }
        lock.unlock()
        Self.logger.info("\(message, privacy: .public)")
    }

    func handleUncaughtException(_ exception: NSException) {
        var stateCopy: [String: String] = [:]
        var eventsCopy: [String] = []
        if lock.try() {
            stateCopy = stateSnapshot
            eventsCopy = recentEvents
            lock.unlock()
        }

        var lines: [String] = []
        lines.append("=== Uncaught NSException ===")
        lines.append("Timestamp: \(Self.isoTimestamp())")
        lines.append(Self.deviceHeader())
        lines.append("Name: \(exception.name.rawValue)")
        lines.append("Reason: \(exception.reason ?? "<none>")")
        if let info = exception.userInfo, !info.isEmpty {
            lines.append("UserInfo: \(info)")
        }
        if !stateCopy.isEmpty {
            lines.append("")
            lines.append("=== Camera & Metal State ===")
            for k in stateCopy.keys.sorted() {
                lines.append("\(k): \(stateCopy[k] ?? "")")
            }
        }
        if !eventsCopy.isEmpty {
            lines.append("")
            lines.append("=== Recent Events ===")
            lines.append(contentsOf: eventsCopy)
        }
        lines.append("")
        lines.append("=== Call Stack ===")
        lines.append(contentsOf: exception.callStackSymbols)

        let payload = lines.joined(separator: "\n")
        try? FileManager.default.createDirectory(at: diagnosticsDirectory, withIntermediateDirectories: true)
        try? payload.write(to: pendingExceptionURL, atomically: true, encoding: .utf8)
    }

    // MARK: - MXMetricManagerSubscriber（苹果系统原生崩溃载荷回调）

    func didReceive(_ payloads: [MXDiagnosticPayload]) {
        var foundCrash = false
        try? FileManager.default.createDirectory(at: diagnosticsDirectory, withIntermediateDirectories: true)

        for (idx, payload) in payloads.enumerated() {
            guard let crashes = payload.crashDiagnostics, !crashes.isEmpty else { continue }
            foundCrash = true
            let ts = Int(Date().timeIntervalSince1970 * 1000)
            let dst = diagnosticsDirectory.appendingPathComponent("pending_mx_\(ts)_\(idx).json")
            try? payload.jsonRepresentation().write(to: dst, options: .atomic)
        }

        pruneOldMetricFiles(keepingLatest: 5)

        if foundCrash {
            DispatchQueue.main.async { [weak self] in
                self?.shouldPromptCrashReport = true
            }
        }
    }

    // MARK: - 崩溃后导出与清理

    @MainActor
    func exportPendingCrashReport() {
        shouldPromptCrashReport = false
        guard let reportURL = buildCombinedReportURL() else {
            clearPendingCrashFiles()
            return
        }
        clearPendingCrashFiles()
        // 等系统确认弹窗完成收起后再拉起分享面板，避免被正在退场的 UIAlertController 拦截
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { [weak self] in
            self?.presentShareSheet(for: reportURL)
        }
    }

    @MainActor
    func dismissPendingCrashReport() {
        shouldPromptCrashReport = false
        clearPendingCrashFiles()
    }

    private func pendingCrashFileURLs() -> [URL] {
        guard let items = try? FileManager.default.contentsOfDirectory(
            at: diagnosticsDirectory,
            includingPropertiesForKeys: [.contentModificationDateKey],
            options: [.skipsHiddenFiles]
        ) else {
            return []
        }
        return items
            .filter { $0.lastPathComponent.hasPrefix("pending_") }
            .sorted { $0.lastPathComponent < $1.lastPathComponent }
    }

    private func hasPendingCrashFiles() -> Bool {
        !pendingCrashFileURLs().isEmpty
    }

    private func clearPendingCrashFiles() {
        for url in pendingCrashFileURLs() {
            try? FileManager.default.removeItem(at: url)
        }
    }

    private func pruneOldMetricFiles(keepingLatest limit: Int) {
        let mxFiles = pendingCrashFileURLs().filter { $0.lastPathComponent.hasPrefix("pending_mx_") }
        if mxFiles.count > limit {
            for old in mxFiles.prefix(mxFiles.count - limit) {
                try? FileManager.default.removeItem(at: old)
            }
        }
    }

    private func buildCombinedReportURL() -> URL? {
        lock.lock()
        let stateCopy = stateSnapshot
        let eventsCopy = recentEvents
        lock.unlock()

        var sections: [String] = []
        sections.append("SpektraVideo Diagnostics Report")
        sections.append("Generated: \(Self.isoTimestamp())")
        sections.append(Self.deviceHeader())

        if !stateCopy.isEmpty {
            sections.append("")
            sections.append("=== Current Device & Camera Snapshot ===")
            for k in stateCopy.keys.sorted() {
                sections.append("\(k): \(stateCopy[k] ?? "")")
            }
        }

        if let excText = try? String(contentsOf: pendingExceptionURL, encoding: .utf8), !excText.isEmpty {
            sections.append("")
            sections.append(excText)
        }

        let mxFiles = pendingCrashFileURLs().filter { $0.lastPathComponent.hasPrefix("pending_mx_") }
        for mxURL in mxFiles {
            if let jsonText = try? String(contentsOf: mxURL, encoding: .utf8), !jsonText.isEmpty {
                sections.append("")
                sections.append("=== MetricKit Diagnostic (\(mxURL.lastPathComponent)) ===")
                sections.append(jsonText)
            }
        }

        if !eventsCopy.isEmpty {
            sections.append("")
            sections.append("=== Current Session Events ===")
            sections.append(contentsOf: eventsCopy)
        }

        let content = sections.joined(separator: "\n")
        let stamp = Self.filenameTimestamp()
        let outURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("SpektraVideo_CrashReport_\(stamp).txt")
        do {
            try content.write(to: outURL, atomically: true, encoding: .utf8)
            return outURL
        } catch {
            return nil
        }
    }

    @MainActor
    private func presentShareSheet(for fileURL: URL) {
        guard let presenter = Self.topViewController() else { return }
        let activityVC = UIActivityViewController(activityItems: [fileURL], applicationActivities: nil)
        if let popover = activityVC.popoverPresentationController {
            popover.sourceView = presenter.view
            popover.sourceRect = CGRect(
                x: presenter.view.bounds.midX,
                y: presenter.view.bounds.midY,
                width: 1,
                height: 1
            )
            popover.permittedArrowDirections = []
        }
        presenter.present(activityVC, animated: true)
    }

    @MainActor
    private static func topViewController() -> UIViewController? {
        let scenes = UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
        let activeScene = scenes.first { $0.activationState == .foregroundActive } ?? scenes.first
        guard var top = activeScene?.windows.first(where: { $0.isKeyWindow })?.rootViewController
            ?? activeScene?.windows.first?.rootViewController else {
            return nil
        }
        while let presented = top.presentedViewController, !presented.isBeingDismissed {
            top = presented
        }
        return top
    }

    private static func deviceHeader() -> String {
        let shortVer = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "?"
        let buildVer = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "?"
        let osVer = ProcessInfo.processInfo.operatingSystemVersionString
        let hwModel = hardwareIdentifier()
        #if APP_STORE
        let channel = "AppStore"
        #else
        let channel = "OpenSource"
        #endif
        return "App: SpektraVideo \(shortVer) (\(buildVer)) [\(channel)]\nDevice: \(hwModel)\nOS: iOS \(osVer)"
    }

    private static func hardwareIdentifier() -> String {
        var systemInfo = utsname()
        uname(&systemInfo)
        return withUnsafePointer(to: &systemInfo.machine) {
            $0.withMemoryRebound(to: CChar.self, capacity: 1) {
                String(cString: $0)
            }
        }
    }

    private static func isoTimestamp() -> String {
        let fmt = ISO8601DateFormatter()
        fmt.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return fmt.string(from: Date())
    }

    private static func filenameTimestamp() -> String {
        let fmt = DateFormatter()
        fmt.locale = Locale(identifier: "en_US_POSIX")
        fmt.dateFormat = "yyyyMMdd_HHmmss"
        return fmt.string(from: Date())
    }
}
