import Foundation

/// 可新建的文件类型。ext 为空字符串表示「无扩展名」。
/// template 是工作空间 templates 目录里的模版文件名，nil 表示空文件。
struct FileType: Codable, Equatable {
    var name: String
    var ext: String
    var template: String?

    /// 菜单里显示的名字，例如 "Markdown（.md）"
    var menuTitle: String {
        ext.isEmpty ? name : "\(name)（.\(ext)）"
    }

    /// 列表里显示的扩展名
    var extDisplay: String {
        ext.isEmpty ? "—" : ".\(ext)"
    }

    /// 新建时的默认文件名（不含扩展名），重名时自动加序号
    func fileName(index: Int) -> String {
        let base = index == 1 ? "未命名" : "未命名 \(index)"
        return ext.isEmpty ? base : "\(base).\(ext)"
    }
}

enum FileTypeStore {

    static let builtIn: [FileType] = [
        FileType(name: "纯文本", ext: "txt"),
        FileType(name: "Markdown", ext: "md"),
        FileType(name: "表格 CSV", ext: "csv"),
        FileType(name: "表格 TSV", ext: "tsv"),
        FileType(name: "JSON", ext: "json"),
        FileType(name: "HTML", ext: "html"),
        FileType(name: "YAML", ext: "yml"),
        FileType(name: "Python", ext: "py"),
        FileType(name: "Shell", ext: "sh"),
        FileType(name: "无扩展名", ext: "")
    ]

    /// 真实用户目录（沙盒里 HOME 会被重定向到容器，这里用 getpwuid 拿原始路径）
    static var realHome: String {
        guard let pw = getpwuid(getuid()), let dir = pw.pointee.pw_dir else {
            return NSHomeDirectory()
        }
        return String(cString: dir)
    }

    /// App 工作空间：配置 + 模版都放这里
    static var workspaceURL: URL {
        URL(fileURLWithPath: realHome)
            .appendingPathComponent("Library/Application Support/NewTextFile", isDirectory: true)
    }

    static var configURL: URL { workspaceURL.appendingPathComponent("types.json") }

    static var templatesURL: URL { workspaceURL.appendingPathComponent("templates", isDirectory: true) }

    static func templateURL(named name: String) -> URL { templatesURL.appendingPathComponent(name) }

    // MARK: - 配置

    static func load() -> [FileType] {
        ensureWorkspace()
        guard let data = try? Data(contentsOf: configURL),
              let types = try? JSONDecoder().decode([FileType].self, from: data),
              !types.isEmpty else {
            return builtIn
        }
        return types
    }

    static func save(_ types: [FileType]) throws {
        ensureWorkspace()
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try encoder.encode(types).write(to: configURL, options: .atomic)
    }

    // MARK: - 工作空间与模版

    static func ensureWorkspace() {
        let fm = FileManager.default
        try? fm.createDirectory(at: templatesURL, withIntermediateDirectories: true)
    }

    /// 把外部文件导入成某类型的模版，返回模版文件名
    @discardableResult
    static func importTemplate(from source: URL, for type: FileType) throws -> String {
        ensureWorkspace()
        let ext = source.pathExtension
        let unique = "\(type.name)-\(UUID().uuidString.prefix(6))" + (ext.isEmpty ? "" : ".\(ext)")
        let destination = templateURL(named: unique)
        if FileManager.default.fileExists(atPath: destination.path) {
            try FileManager.default.removeItem(at: destination)
        }
        try FileManager.default.copyItem(at: source, to: destination)
        return unique
    }

    static func removeTemplate(named name: String) {
        try? FileManager.default.removeItem(at: templateURL(named: name))
    }

    static func templateContents(of type: FileType) -> Data? {
        guard let name = type.template else { return nil }
        return try? Data(contentsOf: templateURL(named: name))
    }
}
