import Cocoa
import FinderSync

class FinderSync: FIFinderSync {

    /// 每次弹菜单都重新读配置，App 里改了类型立即生效
    private var fileTypes: [FileType] { FileTypeStore.load() }

    override init() {
        super.init()
        // 挂载到整个磁盘，这样任何目录右键都有菜单
        FIFinderSyncController.default().directoryURLs = [URL(fileURLWithPath: "/")]
    }

    override var toolbarItemName: String { "新建文件" }
    override var toolbarItemToolTip: String { "在当前文件夹新建文件" }
    override var toolbarItemImage: NSImage {
        NSImage(systemSymbolName: "doc.badge.plus", accessibilityDescription: "新建文件")
            ?? NSImage(named: NSImage.addTemplateName)!
    }

    override func menu(for menuKind: FIMenuKind) -> NSMenu {
        let menu = NSMenu(title: "")
        guard menuKind == .contextualMenuForContainer
            || menuKind == .contextualMenuForItems
            || menuKind == .toolbarItemMenu else { return menu }

        let types = fileTypes

        // 只有一个入口：新建文件 ›（子菜单是文件类型）
        let root = NSMenuItem(title: "新建文件", action: nil, keyEquivalent: "")
        let typesMenu = NSMenu(title: "新建文件")
        for (index, type) in types.enumerated() {
            let item = NSMenuItem(title: type.menuTitle,
                                  action: #selector(newFile(_:)),
                                  keyEquivalent: "")
            item.target = self
            item.tag = index
            typesMenu.addItem(item)
        }
        root.submenu = typesMenu
        menu.addItem(root)
        return menu
    }

    @objc func newFile(_ sender: AnyObject?) {
        let types = fileTypes
        guard let item = sender as? NSMenuItem, item.tag >= 0, item.tag < types.count else {
            NSSound.beep()
            return
        }
        createFile(type: types[item.tag])
    }

    // MARK: - 核心逻辑

    /// 永远落在「当前窗口所在目录」，即使选中了别的文件夹也不往里钻。
    private func currentDirectory() -> URL? {
        let controller = FIFinderSyncController.default()

        if let target = controller.targetedURL() {
            var isDir: ObjCBool = false
            if FileManager.default.fileExists(atPath: target.path, isDirectory: &isDir), isDir.boolValue {
                return target
            }
        }

        // 兜底：没有目标窗口时（工具栏按钮等），用选中项所在的父目录
        if let first = controller.selectedItemURLs()?.first {
            return first.deletingLastPathComponent()
        }
        return nil
    }

    private func uniqueURL(in dir: URL, type: FileType) -> URL {
        let fm = FileManager.default
        var index = 1
        while true {
            let candidate = dir.appendingPathComponent(type.fileName(index: index))
            if !fm.fileExists(atPath: candidate.path) { return candidate }
            index += 1
        }
    }

    private func createFile(type: FileType) {
        guard let dir = currentDirectory() else {
            NSSound.beep()
            return
        }

        let url = uniqueURL(in: dir, type: type)
        let content = FileTypeStore.templateContents(of: type) ?? Data()
        do {
            try content.write(to: url, options: .withoutOverwriting)
        } catch {
            NSLog("新建文件失败: %@ -> %@", url.path, String(describing: error))
            NSSound.beep()
            return
        }

        // 选中新建的文件，直接按回车即可重命名
        NSWorkspace.shared.activateFileViewerSelecting([url])
    }
}
