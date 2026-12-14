import Foundation

/// 应用元信息：改名 / 改版本号 / 换更新源只动这里
enum AppInfo {
    /// 英文名（app 文件名、菜单标题都用它）
    static let name = "NewFile"
    static let version = "1.2.1"
    static let bundleID = "com.xyp.newfile"
    static let extensionBundleID = "com.xyp.newfile.finder"

    /// 检查更新用的地址：返回 JSON，例如
    /// { "version": "1.2.0", "url": "https://example.com/NewFile-1.2.0.dmg" }
    /// 留空则「检查更新」只提示当前版本
    static let updateCheckURL = ""
}
