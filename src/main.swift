import Cocoa
import UniformTypeIdentifiers

/// 手动排版容器：窗口怎么缩放，里面对应变；同时接收拖入的文件
final class MainContentView: NSView {
    var onLayout: ((NSRect) -> Void)?
    var onFilesDropped: (([URL]) -> Void)?
    var onDragActiveChanged: ((Bool) -> Void)?

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        registerForDraggedTypes([.fileURL])
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        registerForDraggedTypes([.fileURL])
    }

    override var isFlipped: Bool { true }

    override func layout() {
        super.layout()
        onLayout?(bounds)
    }

    override func resizeSubviews(withOldSize oldSize: NSSize) {
        super.resizeSubviews(withOldSize: oldSize)
        onLayout?(bounds)
    }

    // MARK: 拖放

    private func fileURLs(from info: NSDraggingInfo) -> [URL] {
        let objects = info.draggingPasteboard.readObjects(
            forClasses: [NSURL.self],
            options: [.urlReadingFileURLsOnly: true]
        ) as? [URL]
        return objects ?? []
    }

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        guard !fileURLs(from: sender).isEmpty else { return [] }
        onDragActiveChanged?(true)
        return .copy
    }

    override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation {
        fileURLs(from: sender).isEmpty ? [] : .copy
    }

    override func draggingExited(_ sender: NSDraggingInfo?) {
        onDragActiveChanged?(false)
    }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        onDragActiveChanged?(false)
        let urls = fileURLs(from: sender)
        guard !urls.isEmpty else { return false }
        onFilesDropped?(urls)
        return true
    }
}


/// 下载器：用 URLSessionDownloadDelegate 取进度（task.progress 在 302 跳转后会统计错）
final class DownloadProgressHandler: NSObject, URLSessionDownloadDelegate {
    var onProgress: ((Int64, Int64) -> Void)?
    var onFinish: ((Result<URL, Error>) -> Void)?

    private var session: URLSession?
    private var finished = false

    func start(_ request: URLRequest) {
        let session = URLSession(configuration: .default, delegate: self, delegateQueue: .main)
        self.session = session
        session.downloadTask(with: request).resume()
    }

    private func finish(_ result: Result<URL, Error>) {
        guard !finished else { return }
        finished = true
        session?.finishTasksAndInvalidate()
        session = nil
        onFinish?(result)
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask,
                    didWriteData bytesWritten: Int64,
                    totalBytesWritten: Int64,
                    totalBytesExpectedToWrite: Int64) {
        onProgress?(totalBytesWritten, totalBytesExpectedToWrite)
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask,
                    didFinishDownloadingTo location: URL) {
        // 必须在本回调返回前把文件搬走
        let dest = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("NewFile-download-\(UUID().uuidString.prefix(8)).dmg")
        do {
            try? FileManager.default.removeItem(at: dest)
            try FileManager.default.moveItem(at: location, to: dest)
        } catch {
            finish(.failure(error))
            return
        }
        if let http = downloadTask.response as? HTTPURLResponse, http.statusCode != 200 {
            finish(.failure(NSError(domain: "NewFile", code: http.statusCode,
                                    userInfo: [NSLocalizedDescriptionKey: "HTTP \(http.statusCode)"])))
            return
        }
        finish(.success(dest))
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        if let error { finish(.failure(error)) }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate,
                         NSTableViewDataSource, NSTableViewDelegate {

    private let extID = AppInfo.extensionBundleID

    private var window: NSWindow?
    private var types: [FileType] = []
    private var tableView: NSTableView!

    private let hintLabel = NSTextField(labelWithString: "")
    private let workspaceLabel = NSTextField(labelWithString: "")

    private var extensionSwitch: NSButton!
    private var addButton: NSButton!
    private var deleteButton: NSButton!
    private var upButton: NSButton!
    private var downButton: NSButton!
    private var templateButton: NSButton!
    private var editTemplateButton: NSButton!
    private var clearTemplateButton: NSButton!

    // MARK: - 生命周期

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
        FileTypeStore.ensureWorkspace()
        types = FileTypeStore.load()
        registerExtension(enable: nil)
        buildMenuBar()
        buildWindow()
        refreshState()
        NSApp.activate(ignoringOtherApps: true)
    }

    /// 把文件拖到 App 图标（或在访达里「打开方式」）也走同一条逻辑
    func application(_ sender: NSApplication, openFiles filenames: [String]) {
        let urls = filenames.map { URL(fileURLWithPath: $0) }
        DispatchQueue.main.async {
            self.importDroppedFiles(urls)
            sender.reply(toOpenOrPrint: .success)
        }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
    func windowWillClose(_ notification: Notification) { NSApp.terminate(nil) }

    // MARK: - pluginkit

    @discardableResult
    private func run(_ path: String, _ args: [String]) -> String {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: path)
        p.arguments = args
        let pipe = Pipe()
        p.standardOutput = pipe
        p.standardError = pipe
        do { try p.run() } catch { return "" }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        return String(data: data, encoding: .utf8) ?? ""
    }

    private var appexPath: String {
        Bundle.main.bundleURL.appendingPathComponent("Contents/PlugIns/NewTextFileFinder.appex").path
    }

    private var isExtensionEnabled: Bool {
        let out = run("/usr/bin/pluginkit", ["-m", "-i", extID])
        return out.split(separator: "\n").contains {
            $0.trimmingCharacters(in: .whitespaces).hasPrefix("+")
        }
    }

    private func registerExtension(enable: Bool?) {
        run("/usr/bin/pluginkit", ["-a", appexPath])
        if let enable {
            run("/usr/bin/pluginkit", ["-e", enable ? "use" : "ignore", "-i", extID])
        }
    }

    private func restartFinder() {
        run("/usr/bin/killall", ["Finder"])
    }

    // MARK: - 菜单栏

    private func buildMenuBar() {
        let mainMenu = NSMenu()

        // 应用菜单
        let appItem = NSMenuItem()
        let appMenu = NSMenu(title: AppInfo.name)
        appMenu.addItem(withTitle: "关于 \(AppInfo.name)",
                        action: #selector(NSApplication.orderFrontStandardAboutPanel(_:)),
                        keyEquivalent: "")
        let checkItem = NSMenuItem(title: "检查更新…",
                                   action: #selector(checkForUpdates),
                                   keyEquivalent: "u")
        checkItem.target = self
        appMenu.addItem(checkItem)
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: "隐藏 \(AppInfo.name)",
                        action: #selector(NSApplication.hide(_:)),
                        keyEquivalent: "h")
        appMenu.addItem(withTitle: "退出 \(AppInfo.name)",
                        action: #selector(NSApplication.terminate(_:)),
                        keyEquivalent: "q")
        appItem.submenu = appMenu
        mainMenu.addItem(appItem)

        // 编辑菜单（让弹窗里的输入框支持复制粘贴）
        let editItem = NSMenuItem()
        let editMenu = NSMenu(title: "编辑")
        editMenu.addItem(withTitle: "撤销", action: Selector(("undo:")), keyEquivalent: "z")
        editMenu.addItem(withTitle: "重做", action: Selector(("redo:")), keyEquivalent: "Z")
        editMenu.addItem(.separator())
        editMenu.addItem(withTitle: "剪切", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        editMenu.addItem(withTitle: "拷贝", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        editMenu.addItem(withTitle: "粘贴", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        editMenu.addItem(withTitle: "全选", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        editItem.submenu = editMenu
        mainMenu.addItem(editItem)

        NSApp.mainMenu = mainMenu
    }

    /// 一路来源的版本信息
    private struct ReleaseInfo {
        let source: String
        let tag: String
        let version: String
        let name: String
        let pageURL: String
        let dmgURL: String?
        let dmgSize: Int64?
    }

    @objc private func checkForUpdates() {
        hintLabel.stringValue = "正在检查更新…（Gitee / GitHub）"

        var gitee: ReleaseInfo?
        var github: ReleaseInfo?
        let group = DispatchGroup()

        group.enter()
        fetchRelease(source: "Gitee",
                     api: AppInfo.releaseAPI,
                     pageBase: AppInfo.releasePageBase) { gitee = $0; group.leave() }

        group.enter()
        fetchRelease(source: "GitHub",
                     api: AppInfo.githubReleaseAPI,
                     pageBase: AppInfo.githubPageBase) { github = $0; group.leave() }

        group.notify(queue: .main) { [weak self] in
            self?.evaluateReleases(gitee: gitee, github: github)
        }
    }

    private func fetchRelease(source: String, api: String, pageBase: String,
                              completion: @escaping (ReleaseInfo?) -> Void) {
        guard let url = URL(string: api) else { completion(nil); return }
        var request = URLRequest(url: url)
        request.timeoutInterval = 12
        request.setValue("NewFile/" + AppInfo.version, forHTTPHeaderField: "User-Agent")

        URLSession.shared.dataTask(with: request) { data, _, error in
            guard error == nil, let data,
                  let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let tag = json["tag_name"] as? String else {
                DispatchQueue.main.async { completion(nil) }
                return
            }
            let assets = json["assets"] as? [[String: Any]] ?? []
            let dmg = assets.first { (($0["name"] as? String) ?? "").hasSuffix(".dmg") }
            let info = ReleaseInfo(
                source: source,
                tag: tag,
                version: tag.trimmingCharacters(in: CharacterSet(charactersIn: "vV ")),
                name: (json["name"] as? String) ?? tag,
                pageURL: pageBase + tag,
                dmgURL: dmg?["browser_download_url"] as? String,
                dmgSize: (dmg?["size"] as? NSNumber)?.int64Value
            )
            DispatchQueue.main.async { completion(info) }
        }.resume()
    }

    private func evaluateReleases(gitee: ReleaseInfo?, github: ReleaseInfo?) {
        let candidates = [gitee, github].compactMap { $0 }
        let reachable = [(gitee.map { "Gitee v\($0.version)" }),
                         (github.map { "GitHub v\($0.version)" })].compactMap { $0 }.joined(separator: " / ")

        guard let best = candidates.max(by: { AppInfo.compare($0.version, $1.version) < 0 }) else {
            hintLabel.stringValue = "检查更新失败"
            showUpdateAlert(
                title: "检查更新失败",
                message: "Gitee 和 GitHub 都没连上。\n可到发布页手动查看，或稍后再试。",
                buttons: ["打开发布页", "好"],
                links: [AppInfo.repoPage + "/releases"]
            )
            return
        }

        // 下载地址优先用 GitHub 同 tag 的资产（Gitee 直链对脚本会拒绝）
        let githubForBest = (github?.tag == best.tag) ? github : nil
        let downloadURL = githubForBest?.dmgURL ?? (best.source == "GitHub" ? best.dmgURL : nil)
        let sizeValue = githubForBest?.dmgSize ?? best.dmgSize
        let sizeText = sizeValue.map { "（" + ByteCountFormatter.string(fromByteCount: $0, countStyle: .file) + "）" } ?? ""
        let sourceLine = "来源：\(best.source) ｜ 检测结果：\(reachable)"

        switch AppInfo.compare(best.version, AppInfo.version) {
        case 1:
            hintLabel.stringValue = "发现新版本 v\(best.version)（\(best.source)）"
            let alert = NSAlert()
            alert.messageText = "发现新版本 v\(best.version)"
            alert.informativeText = "\(best.name)\(sizeText)\n\(sourceLine)\n当前版本 v\(AppInfo.version)。" +
                (downloadURL == nil ? "" : "\n点「下载并安装」会在应用内下载、替换并自动重开。")
            if downloadURL != nil { alert.addButton(withTitle: "下载并安装") }
            alert.addButton(withTitle: "打开发布页")
            alert.addButton(withTitle: "稍后")

            let first = NSApplication.ModalResponse.alertFirstButtonReturn.rawValue
            let index = alert.runModal().rawValue - first
            if downloadURL != nil {
                switch index {
                case 0: downloadAndInstall(tag: best.tag, giteeAsset: best.dmgURL,
                                           preferred: downloadURL, version: best.version)
                case 1: NSWorkspace.shared.open(URL(string: best.pageURL)!)
                default: break
                }
            } else if index == 0 {
                NSWorkspace.shared.open(URL(string: best.pageURL)!)
            }

        case 0:
            hintLabel.stringValue = "已是最新版本 v\(AppInfo.version)"
            showUpdateAlert(
                title: "已是最新版本",
                message: "当前 v\(AppInfo.version)。\n\(sourceLine)",
                buttons: ["好"],
                links: []
            )

        default:
            hintLabel.stringValue = "当前版本比发布版更新（v\(AppInfo.version)）"
            showUpdateAlert(
                title: "当前版本更新",
                message: "本地 v\(AppInfo.version) 比发布版 v\(best.version) 更新（开发版）。\n\(sourceLine)",
                buttons: ["好"],
                links: []
            )
        }
    }

    // MARK: - 应用内更新

    private var isUpdating = false
    private var lastUpdateVersion = ""
    private var progressBar: NSProgressIndicator!
    private var downloader: DownloadProgressHandler?

    private func downloadAndInstall(tag: String, giteeAsset: String?,
                                    preferred: String?, version: String) {
        guard !isUpdating else { return }
        isUpdating = true
        hintLabel.stringValue = "正在准备下载 v\(version)…"

        if let preferred, let target = URL(string: preferred) {
            startDownload(url: target, version: version)
            return
        }

        resolveDownloadURL(tag: tag, giteeAsset: giteeAsset) { resolved in
            guard let resolved = resolved else {
                self.isUpdating = false
                self.hintLabel.stringValue = "下载失败"
                self.warn("拿不到可用的下载地址。\nGitee 的安装包直链对脚本请求会拒绝，可到发布页手动下载。")
                return
            }
            if let target = URL(string: resolved) {
                self.startDownload(url: target, version: version)
            } else {
                self.isUpdating = false
                self.hintLabel.stringValue = "下载失败"
                self.warn("下载地址无效：\(resolved)")
            }
        }
    }

    /// 优先用 GitHub 同 tag 的 dmg（匿名可下），拿不到再退回 Gitee 直链
    private func resolveDownloadURL(tag: String, giteeAsset: String?,
                                    completion: @escaping (String?) -> Void) {
        guard let url = URL(string: AppInfo.githubReleaseTagAPI + tag) else {
            completion(giteeAsset)
            return
        }
        var request = URLRequest(url: url)
        request.timeoutInterval = 15
        request.setValue("NewFile/" + AppInfo.version, forHTTPHeaderField: "User-Agent")

        URLSession.shared.dataTask(with: request) { data, _, _ in
            guard let data,
                  let payload = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let assets = payload["assets"] as? [[String: Any]],
                  let dmg = assets.first(where: { (($0["name"] as? String) ?? "").hasSuffix(".dmg") }),
                  let link = dmg["browser_download_url"] as? String else {
                DispatchQueue.main.async { completion(giteeAsset) }
                return
            }
            DispatchQueue.main.async { completion(link) }
        }.resume()
    }

    private func startDownload(url: URL, version: String) {
        lastUpdateVersion = version
        let startedAt = Date()
        hintLabel.stringValue = "正在下载 v\(version)…"
        progressBar.isHidden = false
        progressBar.doubleValue = 0

        var request = URLRequest(url: url)
        request.timeoutInterval = 120
        request.setValue("NewFile/" + AppInfo.version, forHTTPHeaderField: "User-Agent")

        let handler = DownloadProgressHandler()
        handler.onProgress = { [weak self] done, total in
            self?.updateDownloadProgress(done: done, total: total)
        }
        handler.onFinish = { [weak self] result in
            guard let self else { return }
            self.downloader = nil
            switch result {
            case .success(let file):
                // 包很小，保证进度条与大小文字至少能被看到 1.2 秒
                let wait = max(0, 1.2 - Date().timeIntervalSince(startedAt))
                DispatchQueue.main.asyncAfter(deadline: .now() + wait) {
                    do {
                        try self.stageAndInstall(dmg: file, version: version)
                    } catch {
                        self.isUpdating = false
                        self.hintLabel.stringValue = "安装失败"
                        self.warn("安装失败：\(error.localizedDescription)")
                    }
                }
            case .failure(let error):
                self.isUpdating = false
                self.progressBar.isHidden = true
                self.hintLabel.stringValue = "下载失败"
                self.warn("下载失败：\(error.localizedDescription)")
            }
        }
        downloader = handler
        handler.start(request)
    }

    private func updateDownloadProgress(done: Int64, total: Int64) {
        let fraction = total > 0 ? max(0, min(1, Double(done) / Double(total))) : 0
        progressBar.doubleValue = fraction

        let doneText = ByteCountFormatter.string(fromByteCount: done, countStyle: .file)
        if total > 0 {
            let totalText = ByteCountFormatter.string(fromByteCount: total, countStyle: .file)
            let percent = Int((fraction * 100).rounded())
            hintLabel.stringValue = "正在下载 v\(lastUpdateVersion)（\(doneText) / \(totalText)，\(percent)%）"
        } else {
            hintLabel.stringValue = "正在下载 v\(lastUpdateVersion)（已下载 \(doneText)）"
        }
    }

    private func stageAndInstall(dmg: URL, version: String) throws {
        let fm = FileManager.default
        progressBar.doubleValue = 1
        hintLabel.stringValue = "正在解包 v\(version)…"
        let mountPoint = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("NewFileMnt")
        try? fm.removeItem(at: mountPoint)
        try fm.createDirectory(at: mountPoint, withIntermediateDirectories: true)

        let attach = run("/usr/bin/hdiutil",
                         ["attach", dmg.path, "-nobrowse", "-noverify", "-quiet",
                          "-mountpoint", mountPoint.path])
        guard attach.contains("/Volumes") || fm.fileExists(atPath: mountPoint.path) else {
            throw NSError(domain: "NewFile", code: 1,
                          userInfo: [NSLocalizedDescriptionKey: "挂载 dmg 失败"])
        }

        defer {
            _ = run("/usr/bin/hdiutil", ["detach", mountPoint.path, "-quiet", "-force"])
            try? fm.removeItem(at: mountPoint)
            try? fm.removeItem(at: dmg)
        }

        let sourceApp = mountPoint.appendingPathComponent("NewFile.app")
        guard fm.fileExists(atPath: sourceApp.path) else {
            throw NSError(domain: "NewFile", code: 2,
                          userInfo: [NSLocalizedDescriptionKey: "dmg 里没找到 NewFile.app"])
        }

        let staged = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("NewFile-staged.app")
        try? fm.removeItem(at: staged)
        try fm.copyItem(at: sourceApp, to: staged)

        hintLabel.stringValue = "正在安装 v\(version)…（替换 App 并重注册扩展）"
        let installDir = Bundle.main.bundleURL.deletingLastPathComponent()
        try runInstallerScript(staged: staged, installDir: installDir, version: version)

        // 交给后台脚本收尾，本进程退出
        NSApp.terminate(nil)
    }

    private func runInstallerScript(staged: URL, installDir: URL, version: String) throws {
        let target = installDir.appendingPathComponent("NewFile.app")
        let extID = AppInfo.extensionBundleID
        let helper = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("newfile-update.sh")

        let script = """
        #!/bin/sh
        # NewFile 自动更新收尾脚本
        APP="\(target.path)"
        STAGED="\(staged.path)"
        PID="\(ProcessInfo.processInfo.processIdentifier)"

        # 等旧进程退出
        i=0
        while [ $i -lt 120 ]; do
          kill -0 "$PID" 2>/dev/null || break
          sleep 0.5
          i=$((i+1))
        done

        rm -rf "$APP.old"
        if [ -d "$APP" ]; then mv "$APP" "$APP.old" || exit 1; fi
        ditto "$STAGED" "$APP" || { mv "$APP.old" "$APP" 2>/dev/null; exit 1; }

        xattr -cr "$APP"
        pluginkit -a "$APP/Contents/PlugIns/NewTextFileFinder.appex"
        pluginkit -e use -i "\(extID)"
        killall Finder

        rm -rf "$APP.old" "$STAGED" "$0"
        open -a "$APP"
        """

        try script.write(to: helper, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: helper.path)

        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/sh")
        process.arguments = [helper.path]
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        try process.run()
    }

    /// links 与按钮一一对应：点哪个按钮就打开对应的链接，最后一个按钮通常表示「稍后/好」
    private func showUpdateAlert(title: String, message: String,
                                 buttons: [String], links: [String]) {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = message
        for button in buttons { alert.addButton(withTitle: button) }

        let response = alert.runModal()
        let index = response.rawValue - NSApplication.ModalResponse.alertFirstButtonReturn.rawValue
        guard index >= 0, index < buttons.count else { return }

        // 只有真正「打开类」按钮才跳转（最后一个是关闭类按钮）
        guard buttons.count > 1, index < buttons.count - 1 else { return }
        if index < links.count, let url = URL(string: links[index]) {
            NSWorkspace.shared.open(url)
        }
    }

    // MARK: - 界面

    private func buildWindow() {
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 760, height: 800),
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered, defer: false
        )
        window.title = AppInfo.name
        window.minSize = NSSize(width: 660, height: 620)
        window.isReleasedWhenClosed = false
        window.delegate = self
        window.center()

        // 固定高度元素
        let versionLabel = text("v\(AppInfo.version)", size: 10, color: .tertiaryLabelColor)
        let workspaceTitle = text("工作空间", size: 12, weight: .semibold)

        addButton = symbolButton("新增", symbol: "plus", action: #selector(addType))
        addButton.font = .systemFont(ofSize: 13, weight: .medium)
        addButton.bezelColor = .controlAccentColor
        extensionSwitch = NSButton(checkboxWithTitle: "扩展已启用",
                                   target: self, action: #selector(toggleExtension))
        extensionSwitch.font = .systemFont(ofSize: 12)
        extensionSwitch.toolTip = "勾选＝启用 Finder 扩展，取消＝停用"
        let updateButton = symbolButton("更新", symbol: "arrow.clockwise", action: #selector(updateExtension))
        updateButton.toolTip = "重新注册扩展并重启访达，让改动立即生效"
        let openWorkspaceButton = symbolButton("打开", symbol: "folder", action: #selector(openWorkspace))

        upButton = symbolButton("上移", symbol: "arrow.up", action: #selector(moveUp))
        downButton = symbolButton("下移", symbol: "arrow.down", action: #selector(moveDown))
        templateButton = symbolButton("设置模版…", symbol: "doc.badge.gearshape", action: #selector(setTemplate))
        editTemplateButton = symbolButton("编辑模版", symbol: "square.and.pencil", action: #selector(editTemplate))
        clearTemplateButton = symbolButton("清除模版", symbol: "xmark.circle", action: #selector(clearTemplate))
        deleteButton = symbolButton("删除类型", symbol: "trash", action: #selector(deleteType))

        let actionButtons: [NSButton] = [addButton, upButton, downButton, templateButton,
                                         editTemplateButton, clearTemplateButton, deleteButton]

        tableView = NSTableView()
        tableView.dataSource = self
        tableView.delegate = self
        tableView.headerView = NSTableHeaderView()
        tableView.usesAlternatingRowBackgroundColors = true
        tableView.allowsMultipleSelection = false
        tableView.rowHeight = 24
        tableView.columnAutoresizingStyle = .firstColumnOnlyAutoresizingStyle

        let nameColumn = NSTableColumn(identifier: .init("name"))
        nameColumn.title = "类型名称"
        nameColumn.width = 280
        nameColumn.minWidth = 140
        let extColumn = NSTableColumn(identifier: .init("ext"))
        extColumn.title = "扩展名"
        extColumn.width = 100
        extColumn.minWidth = 80
        let templateColumn = NSTableColumn(identifier: .init("template"))
        templateColumn.title = "模版"
        templateColumn.width = 160
        templateColumn.minWidth = 110
        tableView.addTableColumn(nameColumn)
        tableView.addTableColumn(extColumn)
        tableView.addTableColumn(templateColumn)

        let scroll = NSScrollView()
        scroll.documentView = tableView
        scroll.hasVerticalScroller = true
        scroll.borderType = .bezelBorder

        hintLabel.font = .systemFont(ofSize: 11)
        hintLabel.textColor = .tertiaryLabelColor
        hintLabel.lineBreakMode = .byTruncatingTail
        hintLabel.stringValue = "右键菜单会实时读取这里的配置，改完无需重启访达"

        workspaceLabel.font = .monospacedSystemFont(ofSize: 10, weight: .regular)
        workspaceLabel.textColor = .secondaryLabelColor
        workspaceLabel.lineBreakMode = .byTruncatingMiddle
        workspaceLabel.stringValue = FileTypeStore.workspaceURL.path

        let separators = (0..<2).map { _ -> NSBox in
            let box = NSBox()
            box.boxType = .separator
            return box
        }

        progressBar = NSProgressIndicator()
        progressBar.style = .bar
        progressBar.isIndeterminate = false
        progressBar.minValue = 0
        progressBar.maxValue = 1
        progressBar.doubleValue = 0
        progressBar.isHidden = true

        let content = MainContentView()
        let allViews: [NSView] = [progressBar, versionLabel, addButton,
                                  scroll, hintLabel,
                                  workspaceTitle, workspaceLabel, openWorkspaceButton,
                                  extensionSwitch, updateButton] + actionButtons + separators
        for view in allViews { content.addSubview(view) }

        let addButtonView = addButton!
        let switchView = extensionSwitch!
        let progressView = progressBar!
        let hintView = hintLabel
        let workspaceView = workspaceLabel

        content.onLayout = { bounds in
            let margin: CGFloat = 22
            let contentWidth = max(320, bounds.width - margin * 2)
            let actionWidth: CGFloat = 132
            let buttonHeight: CGFloat = 26
            let rowGap: CGFloat = 6

            // —— 顶部：扩展控制 + 创建类型 ——
            let updateWidth: CGFloat = 90
            let addHeight: CGFloat = 30
            let rowHeight: CGFloat = 30

            // 顶部一行：扩展开关 + [更新]
            var y: CGFloat = 14
            let updateX = margin + contentWidth - updateWidth
            switchView.frame = NSRect(x: margin, y: y + 5, width: 190, height: 20)
            updateButton.frame = NSRect(x: updateX, y: y + 2, width: updateWidth, height: 26)
            y += rowHeight + 10

            // 分隔线之后直接就是表格
            separators[0].frame = NSRect(x: margin, y: y, width: contentWidth, height: 1)
            let tableTop = y + 10

            // —— 底部：工作空间 + 提示/版本 ——
            var cursor = bounds.height - 14
            cursor -= 14
            hintView.frame = NSRect(x: margin, y: cursor, width: contentWidth - 70, height: 14)
            versionLabel.frame = NSRect(x: margin + contentWidth - 60, y: cursor, width: 60, height: 14)
            cursor -= 6
            progressView.frame = NSRect(x: margin, y: cursor, width: contentWidth, height: 6)
            cursor -= 6

            cursor -= buttonHeight
            workspaceView.frame = NSRect(x: margin, y: cursor + 5, width: contentWidth - 100, height: 16)
            openWorkspaceButton.frame = NSRect(x: margin + contentWidth - 84, y: cursor,
                                               width: 84, height: buttonHeight)
            cursor -= rowGap

            cursor -= 16
            workspaceTitle.frame = NSRect(x: margin, y: cursor, width: contentWidth, height: 16)
            cursor -= 10

            cursor -= 1
            separators[1].frame = NSRect(x: margin, y: cursor, width: contentWidth, height: 1)
            let tableBottom = cursor - 10

            // —— 表格与操作列按剩余空间伸缩 ——
            let tableHeight = max(240, tableBottom - tableTop)
            scroll.frame = NSRect(x: margin, y: tableTop,
                                  width: contentWidth - actionWidth - 10, height: tableHeight)

            var buttonY = tableTop
            for button in actionButtons {
                let height: CGFloat = (button === addButtonView) ? addHeight : buttonHeight
                button.frame = NSRect(x: margin + contentWidth - actionWidth, y: buttonY,
                                      width: actionWidth, height: height)
                buttonY += height + rowGap
            }
        }

        content.onFilesDropped = { [weak self] urls in
            self?.importDroppedFiles(urls)
        }
        content.onDragActiveChanged = { [weak self] active in
            guard let self else { return }
            self.hintLabel.stringValue = active
                ? "松手即可：按扩展名自动建类型，并把该文件设为模版"
                : "右键菜单会实时读取这里的配置，改完无需重启访达"
        }

        window.contentView = content
        window.setContentSize(NSSize(width: 760, height: 800))
        window.center()
        window.makeKeyAndOrderFront(nil)
        self.window = window
    }

    private func refreshState() {
        let enabled = isExtensionEnabled
        extensionSwitch.state = enabled ? .on : .off
        extensionSwitch.title = enabled ? "扩展已启用" : "扩展未启用（右键菜单不出现）"

        tableView.reloadData()
        updateButtonStates()
    }

    private func updateButtonStates() {
        let row = tableView.selectedRow
        let hasSelection = row >= 0 && row < types.count
        addButton.isEnabled = true
        deleteButton.isEnabled = hasSelection && types.count > 1
        upButton.isEnabled = hasSelection && row > 0
        downButton.isEnabled = hasSelection && row < types.count - 1
        let hasTemplate = hasSelection && types[row].template != nil
        templateButton.isEnabled = hasSelection
        templateButton.title = hasTemplate ? "更换模版…" : "设置模版…"
        editTemplateButton.isEnabled = hasTemplate
        clearTemplateButton.isEnabled = hasTemplate
    }

    // MARK: - 小工具

    private func text(_ value: String, size: CGFloat,
                      weight: NSFont.Weight = .regular,
                      color: NSColor = .labelColor) -> NSTextField {
        let field = NSTextField(labelWithString: value)
        field.font = .systemFont(ofSize: size, weight: weight)
        field.textColor = color
        field.alignment = .left
        field.lineBreakMode = .byTruncatingTail
        return field
    }

    private func symbolButton(_ title: String, symbol: String, action: Selector) -> NSButton {
        let button = NSButton(title: title, target: self, action: action)
        button.bezelStyle = .rounded
        button.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)
        button.imagePosition = .imageLeading
        return button
    }

    private func persist() {
        do {
            try FileTypeStore.save(types)
        } catch {
            warn("保存失败：\(error.localizedDescription)")
        }
    }

    private func warn(_ message: String) {
        let alert = NSAlert()
        alert.messageText = message
        alert.addButton(withTitle: "好")
        alert.runModal()
    }

    // MARK: - 扩展状态

    @objc private func toggleExtension() {
        let enable = extensionSwitch.state == .on
        registerExtension(enable: enable)
        restartFinder()
        refreshState()
        hintLabel.stringValue = enable ? "已启用扩展，访达已重启" : "已停用扩展，访达已重启"
    }

    @objc private func updateExtension() {
        types = FileTypeStore.load()
        registerExtension(enable: isExtensionEnabled ? true : nil)
        restartFinder()
        refreshState()
        let stamp = DateFormatter.localizedString(from: Date(), dateStyle: .none, timeStyle: .medium)
        hintLabel.stringValue = "已更新：扩展重新注册、访达重启（\(stamp)）"
    }

    @objc private func openWorkspace() {
        FileTypeStore.ensureWorkspace()
        NSWorkspace.shared.open(FileTypeStore.workspaceURL)
    }

    // MARK: - 类型增删排序

    @objc private func addType() {
        guard let parent = window else { return }

        let sheet = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 400, height: 200),
            styleMask: [.titled], backing: .buffered, defer: false
        )
        sheet.title = "新增文件类型"

        let content = NSView()
        let nameField = NSTextField(frame: NSRect(x: 20, y: 140, width: 360, height: 24))
        nameField.placeholderString = "例如：会议记录"
        let extField = NSTextField(frame: NSRect(x: 20, y: 90, width: 360, height: 24))
        extField.placeholderString = "例如：md，留空表示无扩展名"

        let nameLabel = text("名称", size: 11, color: .secondaryLabelColor)
        nameLabel.frame = NSRect(x: 20, y: 168, width: 200, height: 14)
        let extLabel = text("扩展名（不带点）", size: 11, color: .secondaryLabelColor)
        extLabel.frame = NSRect(x: 20, y: 118, width: 200, height: 14)

        let cancel = NSButton(title: "取消", target: SheetActions.shared,
                              action: #selector(SheetActions.cancel(_:)))
        cancel.bezelStyle = .rounded
        cancel.frame = NSRect(x: 210, y: 22, width: 80, height: 26)
        cancel.keyEquivalent = "\u{1b}"

        let confirm = NSButton(title: "新增", target: SheetActions.shared,
                                action: #selector(SheetActions.confirm(_:)))
        confirm.bezelStyle = .rounded
        confirm.frame = NSRect(x: 300, y: 22, width: 80, height: 26)
        confirm.keyEquivalent = "\r"

        for view in [nameLabel, nameField, extLabel, extField, cancel, confirm] as [NSView] {
            content.addSubview(view)
        }

        sheet.contentView = content
        sheet.initialFirstResponder = nameField

        SheetActions.shared.onCancel = { [weak parent, weak sheet] in
            guard let sheet else { return }
            parent?.endSheet(sheet, returnCode: .cancel)
        }
        SheetActions.shared.onConfirm = { [weak parent, weak sheet] in
            guard let sheet, let parent else { return }
            parent.endSheet(sheet, returnCode: .OK)
            self.commitNewType(name: nameField.stringValue, ext: extField.stringValue)
        }

        parent.beginSheet(sheet) { _ in }
    }

    private func commitNewType(name rawName: String, ext rawExt: String) {
        let name = rawName.trimmingCharacters(in: .whitespacesAndNewlines)
        var ext = rawExt.trimmingCharacters(in: .whitespacesAndNewlines)
        if ext.hasPrefix(".") { ext.removeFirst() }

        guard !name.isEmpty else { warn("名称不能为空"); return }
        guard !types.contains(where: { $0.name == name && $0.ext == ext }) else {
            warn("这个类型已经存在了")
            return
        }

        types.append(FileType(name: name, ext: ext))
        persist()
        refreshState()
        select(row: types.count - 1)
        hintLabel.stringValue = "已新增「\(name)」，右键菜单立即生效"
    }

    @objc private func deleteType() {
        let row = tableView.selectedRow
        guard row >= 0, row < types.count else { return }
        guard types.count > 1 else { warn("至少要保留一个类型"); return }

        let removed = types.remove(at: row)
        if let name = removed.template { FileTypeStore.removeTemplate(named: name) }
        persist()
        refreshState()
        select(row: min(row, types.count - 1))
        hintLabel.stringValue = "已删除「\(removed.name)」"
    }

    @objc private func moveUp() {
        let row = tableView.selectedRow
        guard row > 0, row < types.count else { return }
        types.swapAt(row, row - 1)
        persist()
        refreshState()
        select(row: row - 1)
        hintLabel.stringValue = "顺序已更新，右键菜单立即生效"
    }

    @objc private func moveDown() {
        let row = tableView.selectedRow
        guard row >= 0, row < types.count - 1 else { return }
        types.swapAt(row, row + 1)
        persist()
        refreshState()
        select(row: row + 1)
        hintLabel.stringValue = "顺序已更新，右键菜单立即生效"
    }

    private func select(row: Int) {
        guard row >= 0, row < types.count else { return }
        tableView.selectRowIndexes(IndexSet(integer: row), byExtendingSelection: false)
        tableView.scrollRowToVisible(row)
        updateButtonStates()
    }

    // MARK: - 拖入文件即建类型

    private func typeDisplayName(for url: URL) -> String {
        let ext = url.pathExtension.lowercased()
        // 系统给的类型名（中文系统里通常是「纯文本」「Excel 电子表格」）
        if let described = UTType(filenameExtension: ext)?.localizedDescription,
           described.contains(where: { $0.unicodeScalars.contains { $0.value >= 0x4E00 && $0.value <= 0x9FFF } }) {
            return described
        }
        return ext.isEmpty ? url.deletingPathExtension().lastPathComponent : "\(ext.uppercased()) 文件"
    }

    private func importDroppedFiles(_ urls: [URL]) {
        var messages: [String] = []
        var lastIndex: Int?

        for url in urls {
            var isDir: ObjCBool = false
            guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir),
                  !isDir.boolValue else { continue }

            let ext = url.pathExtension.lowercased()
            guard !ext.isEmpty else {
                messages.append("跳过无扩展名文件「\(url.lastPathComponent)」")
                continue
            }

            if let index = types.firstIndex(where: { $0.ext == ext }) {
                if let old = types[index].template { FileTypeStore.removeTemplate(named: old) }
                if let template = try? FileTypeStore.importTemplate(from: url, for: types[index]) {
                    types[index].template = template
                    messages.append("「\(types[index].name)」改用拖入的模版")
                    lastIndex = index
                }
            } else {
                var type = FileType(name: typeDisplayName(for: url), ext: ext)
                if let template = try? FileTypeStore.importTemplate(from: url, for: type) {
                    type.template = template
                }
                types.append(type)
                messages.append("已新增「\(type.menuTitle)」")
                lastIndex = types.count - 1
            }
        }

        guard !messages.isEmpty else {
            warn("拖入的不是可选的文件")
            return
        }

        persist()
        refreshState()
        if let lastIndex { select(row: lastIndex) }
        hintLabel.stringValue = messages.joined(separator: "；")
    }

    // MARK: - 模版

    @objc private func setTemplate() {
        let row = tableView.selectedRow
        guard row >= 0, row < types.count, let window else { return }

        let panel = NSOpenPanel()
        panel.message = "选一个文件作为「\(types[row].name)」的模版，会复制到工作空间的 templates/ 里"
        panel.prompt = "设为模版"
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.canCreateDirectories = false

        panel.beginSheetModal(for: window) { response in
            guard response == .OK, let source = panel.url else { return }
            do {
                if let old = self.types[row].template { FileTypeStore.removeTemplate(named: old) }
                let name = try FileTypeStore.importTemplate(from: source, for: self.types[row])
                self.types[row].template = name
                self.persist()
                self.refreshState()
                self.select(row: row)
                self.hintLabel.stringValue = "已关联模版「\(source.lastPathComponent)」"
            } catch {
                self.warn("导入模版失败：\(error.localizedDescription)")
            }
        }
    }

    @objc private func editTemplate() {
        let row = tableView.selectedRow
        guard row >= 0, row < types.count, let name = types[row].template else { return }
        let url = FileTypeStore.templateURL(named: name)
        guard FileManager.default.fileExists(atPath: url.path) else {
            warn("模版文件不存在了")
            return
        }
        NSWorkspace.shared.open(url)
    }

    @objc private func clearTemplate() {
        let row = tableView.selectedRow
        guard row >= 0, row < types.count, let name = types[row].template else { return }
        types[row].template = nil
        FileTypeStore.removeTemplate(named: name)
        persist()
        refreshState()
        select(row: row)
        hintLabel.stringValue = "已清除模版，该类型改为创建空文件"
    }

    // MARK: - 表格

    func numberOfRows(in tableView: NSTableView) -> Int { types.count }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        guard let column = tableColumn else { return nil }
        let type = types[row]

        let value: String
        switch column.identifier.rawValue {
        case "ext": value = type.extDisplay
        case "template": value = type.template == nil ? "—" : "✓ 已关联"
        default: value = type.name
        }

        let field = NSTextField(labelWithString: value)
        field.font = .systemFont(ofSize: 12)
        field.lineBreakMode = .byTruncatingTail
        field.textColor = column.identifier.rawValue == "template" && type.template == nil
            ? .tertiaryLabelColor : .labelColor

        let cell = NSTableCellView()
        cell.addSubview(field)
        field.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            field.leadingAnchor.constraint(equalTo: cell.leadingAnchor, constant: 4),
            field.trailingAnchor.constraint(equalTo: cell.trailingAnchor, constant: -4),
            field.centerYAnchor.constraint(equalTo: cell.centerYAnchor)
        ])
        return cell
    }

    func tableViewSelectionDidChange(_ notification: Notification) {
        updateButtonStates()
    }
}

/// 把 sheet 上的按钮动作转发给闭包
final class SheetActions: NSObject {
    static let shared = SheetActions()
    var onCancel: (() -> Void)?
    var onConfirm: (() -> Void)?
    @objc func cancel(_ sender: Any?) { onCancel?() }
    @objc func confirm(_ sender: Any?) { onConfirm?() }
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.run()
