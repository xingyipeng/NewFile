# NewFile

macOS 访达（Finder）右键「新建文件」工具。

macOS 原生只能在访达里右键「新建文件夹」，没有「新建文件」。这个工具补上：在访达窗口右键 → **新建文件 ›** → 选类型，就在**当前文件夹**创建一个该类型的文件，不用先开编辑器再另存。

![右键菜单](docs/menu.png)

右键菜单里的类型来自 App 的管理窗口，可以随时增删、排序、关联模版：

![管理窗口](docs/setting.png)

顶部勾选框控制 Finder 扩展的启停，右侧一列是对选中类型的操作（新增、上移/下移、设置/编辑/清除模版、删除），底部是工作空间目录（配置与模版都放这里）。

## 功能

- 右键新建：`txt` / `md` / `csv` / `tsv` / `json` / `html` / `yml` / `py` / `sh` / 无扩展名，类型可自己增删、排序
- 文件建在**当前窗口所在目录**，重名自动编号（`未命名 2.md`），建完自动选中，回车即可改名
- **模版**：给某个类型关联一个模版文件，之后新建出来的文件直接带模版内容
- **拖拽**：把文件拖到 App 窗口（或 Dock 图标）→ 按扩展名自动建类型，并把该文件设为模版
- 管理窗口里可一键启用/停用 Finder 扩展、重新注册、检查更新

## 安装

1. 下载 `NewFile-x.y.z.dmg`（[GitHub Releases](https://github.com/xingyipeng/NewFile/releases) / [Gitee Releases](https://gitee.com/moolan_user/NewFile/releases)）
   —— 通用二进制，Apple Silicon / Intel 共用一个包，最低 macOS 11
2. 打开 dmg，把 **NewFile.app** 拖进 Applications
3. 打开 App → 勾上「扩展已启用」→ 访达里右键即可看到「新建文件 ›」

> 安装包是 ad-hoc 签名，首次打开若被系统拦下：右键 App → 打开，或
> `xattr -dr com.apple.quarantine /Applications/NewFile.app`

卸载：

```bash
pluginkit -e ignore -i com.xyp.newfile.finder
rm -rf /Applications/NewFile.app
killall Finder
```

## 配置与数据

都放在 App 工作空间（窗口里有「打开」按钮）：

```
~/Library/Application Support/NewTextFile/
├── types.json      类型列表（名称 / 扩展名 / 模版文件名）
└── templates/      模版文件
```

## 从源码构建

需要 Xcode 命令行工具（`swiftc`）。

```bash
./build.sh              # 构建 + 安装到 /Applications + 注册扩展 + 重启访达
MAKE_DMG=1 ./build.sh   # 额外产出 dist/NewFile-<版本>.dmg
ARCHS=arm64 ./build.sh  # 只编 arm64（默认 arm64 + x86_64 通用）
```

默认产出通用二进制（`lipo` 合并的 arm64 + x86_64，最低 macOS 11），文件名不带架构后缀；只编单架构时才带（如 `ARCHS=arm64 ./build.sh` → `NewFile-1.5.0-arm64.dmg`）。

名称、版本号、Bundle ID 都在 `src/AppInfo.swift` 里改。

## 实现说明

访达的右键菜单只能通过 **FinderSync 扩展**（`com.apple.FinderSync`）添加，所以本项目由两部分组成：

- `src/FinderSyncExtension.swift`：`appex` 扩展，负责右键菜单和建文件
- `src/main.swift`：宿主 App，负责类型/模版管理和扩展启停

## 版本历史

见 [CHANGELOG.md](CHANGELOG.md)。发版时会删掉中间的测试版，只保留里程碑版本。

## License

MIT
