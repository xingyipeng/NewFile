import Foundation

/// 应用元信息：改名 / 改版本号 / 换更新源只动这里
enum AppInfo {
    /// 英文名（app 文件名、菜单标题都用它）
    static let name = "NewFile"
    static let version = "1.6.1"
    static let bundleID = "com.xyp.newfile"
    static let extensionBundleID = "com.xyp.newfile.finder"

    /// 检查更新：Gitee 优先，GitHub 兜底/取更高版本（两个都是公开接口，无需 token）
    static let releaseAPI = "https://gitee.com/api/v5/repos/moolan_user/NewFile/releases/latest"
    static let githubReleaseAPI = "https://api.github.com/repos/xingyipeng/NewFile/releases/latest"
    static let githubPageBase = "https://github.com/xingyipeng/NewFile/releases/tag/"
    /// Release 页面地址前缀，用于「打开发布页」
    static let releasePageBase = "https://gitee.com/moolan_user/NewFile/releases/tag/"
    /// 仓库主页
    static let repoPage = "https://gitee.com/moolan_user/NewFile"
    /// 下载地址解析：Gitee 的 release 附件对匿名脚本会 403/404，改从 GitHub 同 tag 取 dmg
    static let githubReleaseTagAPI = "https://api.github.com/repos/xingyipeng/NewFile/releases/tags/"

    /// 语义化版本比较：lhs > rhs 返回 1，相等 0，小于 -1
    static func compare(_ lhs: String, _ rhs: String) -> Int {
        func parts(_ v: String) -> [Int] {
            v.trimmingCharacters(in: CharacterSet(charactersIn: "vV "))
                .split(separator: ".")
                .map { Int($0.prefix(while: { $0.isNumber })) ?? 0 }
        }
        let a = parts(lhs), b = parts(rhs)
        for i in 0..<max(a.count, b.count) {
            let x = i < a.count ? a[i] : 0
            let y = i < b.count ? b[i] : 0
            if x != y { return x > y ? 1 : -1 }
        }
        return 0
    }
}
