# 新建文件（macOS 访达右键菜单）

当前版本：**v1.2.1**

## 仓库与下载

| 平台 | 仓库 | 安装包 |
|---|---|---|
| GitHub | https://github.com/xingyipeng/NewFile | [Releases](https://github.com/xingyipeng/NewFile/releases) |
| Gitee | https://gitee.com/zztting_admin/NewFile | [Releases](https://gitee.com/zztting_admin/NewFile/releases) |

> Gitee 的安装包直链对匿名脚本会返回 403（它的登录校验），在浏览器里打开 release 页面点下载即可。

在 macOS「访达」里右键就能新建文本文件 —— 原生访达没有这个功能，这里用 **FinderSync 扩展**实现。

## 使用

### 右键菜单（只有一个入口）

在访达窗口里右键 → **新建文件 ›** → 选类型：

- 文件永远建在**当前窗口所在目录**，即使你选中了某个文件夹也不会往里钻
- 默认名 `未命名.<ext>`，重名自动编号（`未命名 2.md`…），每类独立计数
- 建完自动选中，回车即可改名

### App 管理窗口

打开 `/Applications/NewFile.app`（默认 760×828，可任意缩放，布局自适应；最小 660×620）。窗口右下角显示版本号：

```
[✓ 扩展已启用]                                        [↻ 更新]
────────────────────────────────────────────────────
┌───────────────────────────────┐  [＋ 新增]
│ 类型名称 │ 扩展名 │ 模版       │  [↑ 上移]
│ 纯文本   │ .txt   │ ✓ 已关联   │  [↓ 下移]
│ …                             │  [设置模版…]
│                               │  [编辑模版]
│                               │  [清除模版]
└───────────────────────────────┘  [删除类型]
────────────────────────────────────────────────────
工作空间
~/Library/Application Support/NewTextFile        [打开]
提示文字…                                       v1.2.1
```

### 拖入文件即建类型

把一个文件**拖到窗口里**（或拖到 Dock 上的 NewFile 图标 / 在访达「打开方式」里选它）：

- 该扩展名还不存在 → 自动新建类型，名字取系统类型名（中文系统如「Markdown」「Excel 电子表格」），否则「TOML 文件」这种
- 该扩展名已存在 → 把这个文件设为该类型的**模版**（旧模版文件会被清掉）
- 拖入多个文件就一次处理多个；无扩展名的文件会跳过
- 拖到窗口上方时底部提示会变成「松手即可：按扩展名自动建类型，并把该文件设为模版」

之后右键新建出来的文件就是这个文件的内容。

菜单栏：`NewFile`（关于 / 检查更新… ⌘U / 退出）+ `编辑`（撤销 / 剪切 / 拷贝 / 粘贴）。
「检查更新」读 `src/AppInfo.swift` 的 `updateCheckURL`（留空则只提示当前版本）。

窗口用纯 Auto Layout（`isFlipped` + `layout()`）手动排版：表格吃掉多余空间，底部状态区固定贴底，类型名称列随宽度伸缩。

| 控件 | 作用 |
|---|---|
| 新增 | 弹窗填「名称 / 扩展名」，保存后右键菜单立即生效 |
| 上移 / 下移 | 调整右键菜单里的显示顺序（已实测生效） |
| 设置模版… | 选一个文件设为该类型的模版，自动复制进工作空间 `templates/`；之后新建的文件**按模版内容**写入 |
| 编辑模版 | 用默认程序打开模版文件直接改 |
| 清除模版 | 该类型退回创建空文件 |
| 删除类型 | 删除选中类型（同时清掉它的模版文件，至少保留一个） |
| 打开 | 打开工作空间目录 |
| 扩展已启用（勾选框） | 勾选/取消即启用或停用 Finder 扩展并重启访达，状态和按钮合成一个控件 |
| 更新 | 重新注册扩展 + 重启访达（签名/安装变更后用） |

关闭窗口即退出（不常驻）。

### 工作空间

```
~/Library/Application Support/NewTextFile/
├── types.json          类型配置（名称 / 扩展名 / 模版文件名）
└── templates/          模版文件
```

类型配置存于：

```
~/Library/Application Support/NewTextFile/types.json
```

扩展每次弹菜单都会重新读这个文件，所以改完不用重启访达；删掉该文件会回落到内置的 10 个类型。

## 安装 / 重新构建

```bash
./build.sh              # 构建 + 安装到 /Applications + 重注册扩展 + 重启访达
MAKE_DMG=1 ./build.sh   # 额外产出 dist/NewFile-<版本>.dmg
```

名称与版本号只在 `src/AppInfo.swift` 里改：

```swift
enum AppInfo {
    static let name = "新建文件"
    static let version = "1.0.0"
}
```

`build.sh` 会把版本号写进 `Info.plist`、dmg 文件名和窗口右下角。

脚本会：编译 → 组装 `.app` + `.appex` → ad-hoc 签名 → 安装到 `/Applications/新建文本文件.app` → 注册并启用扩展 → 重启访达。

必须是一个 `.app`（Finder 扩展只能住在 app bundle 里）。默认装到 `/Applications`（访达侧边栏「应用程序」就是它）；不想放这儿可用 `INSTALL_DIR="$HOME/Applications" ./build.sh`，扩展同样能加载，只是访达侧边栏看不到。

## 如果右键菜单里没有出现

1. 系统设置 → 通用 → 登录项与扩展 → **访达扩展** → 勾选「新建文本文件」
2. 或者命令行：

```bash
pluginkit -m -i com.xyp.newtextfile.finder       # 前面有 + 表示已启用
pluginkit -e use -i com.xyp.newtextfile.finder
killall Finder
```

## 卸载

```bash
pluginkit -e ignore -i com.xyp.newtextfile.finder
rm -rf "/Applications/NewFile.app"
killall Finder
```

## 实现要点（踩过的坑）

- 扩展必须是 **沙盒**的，否则 pkd 直接拒收：`plug-ins must be sandboxed`
- 扩展二进制必须链接 `-Xlinker -e -Xlinker _NSExtensionMain`，否则进程启动即 `exit 0`，访达里永远看不到菜单项
- 沙盒里写任意目录需要 `com.apple.security.temporary-exception.files.absolute-path.read-write = ["/"]`
- ad-hoc 签名可以正常加载，但需要通过**启动一次宿主 App** 才能被 `pkd` 收录（`pluginkit -a` 在未收录前会静默失败）
- 扩展加载后如果改了代码，要重装 + `killall Finder`
- Automator「快速操作 / 服务」做不到这件事：右键空白处时访达根本不显示「快速操作」子菜单
- 布局别用 `NSStackView` + 固定宽高：会被 AppKit 按拟合尺寸把窗口压成几十像素；改成手动 `layout()` 后就稳定了
- 宿主 App 是必须的：macOS 只从 app bundle 里加载 `.appex`。它本身是 `LSUIElement`，没有 Dock 图标、不常驻、不登录启动，启动一次注册完就退出

## 默认类型（内置）

纯文本 `.txt`、Markdown `.md`、表格 CSV `.csv`、表格 TSV `.tsv`、JSON `.json`、HTML `.html`、YAML `.yml`、Python `.py`、Shell `.sh`、无扩展名。
新建出来的文件内容都是空的（不写模板），要加默认模板改 `src/FinderSyncExtension.swift` 的 `createFile`。

## 文件

```
src/AppInfo.swift               名称 / 版本号单一来源
src/FileTypes.swift             类型模型 + 共享配置文件读写
src/FinderSyncExtension.swift   扩展：右键菜单 + 建文件逻辑
src/main.swift                  宿主 App：管理窗口（新增/删除/启用/更新）
tools/make-icon.swift           生成 AppIcon.icns
src/extension.entitlements      扩展沙盒权限
build.sh                        构建 + 安装脚本
```

App 名：`NewFile`；Bundle ID：`com.xyp.newfile`（App）/ `com.xyp.newfile.finder`（扩展）
