# MH Space Pro

为 macOS 打造的多窗格文件管理器：一个窗口里并排浏览多个目录，内置 7-Zip 压缩与归档浏览、批量重命名、截图标注和 SMB（NAS）挂载。

- 版本：1.0（版本号自 1.0 起重新计数）
- 要求：macOS 12.0 及以上，Apple Silicon（内置 `7zz` 为 arm64 可执行文件）
- 构建方式：`swiftc` 一次性编译，无 Xcode 工程、无第三方依赖

---

## 功能

### 多窗格浏览

- 一个窗口内可显示 1~4 个窗格（偏好设置 → 布局 里切换），每个窗格有独立的目录、前进/后退历史、排序方式与视图模式。
- 窗格之间可拖拽文件：默认移动，按住 `Option` 拖则为复制。
- 支持多开窗口，每个窗口有自己的一套窗格与目录。

### 浏览与导航

- 双视图：列表（⌘2）、图标（⌘1），表头可点列排序，支持按名称 / 修改日期 / 大小 / 类型排序与升降序切换。
- 侧边栏分区：**快速访问**（个人、桌面、文稿、下载、应用程序、根目录，可自定义增删）、**位置**（磁盘卷、容量显示、废纸篓）、**书签**、NAS 挂载点。
- 路径栏支持 bash 风格输入与补全，`⌘L` 直接前往任意路径。
- 导航：`⌘[` 后退、`⌘]` 前进、`⌘↑` 上层；鼠标侧键 X1/X2 同样对应后退/前进；触控板左右滑动有效。
- 搜索框（`⌘F`）按名称过滤当前目录；`⇧⌘.` 切换显示隐藏文件。

### 文件操作与撤销

- 新建窗口 `⌘N`、新建文件夹 `⇧⌘N`、打开 `⌘O`、在新窗格打开 `⌥⌘O`、重命名 `F2`、移到废纸篓 `Delete`、在终端打开。
- 剪切 / 复制 / 粘贴（`⌘X` / `⌘C` / `⌘V`）按焦点分发：焦点在输入框时是文本操作，在文件列表时才是文件操作。
- 撤销栈默认保留 5 步、最多 20 步（快捷键页可调），可撤销最近的文件操作。
- 复制大文件时显示独立进度窗口，支持取消；SMB 卷走流式复制并带进度。

### 批量重命名（`⌥⌘R`）

规则可叠加并实时预览：

- 定位：前缀、后缀、指定位置、替换当前名称。
- 大小写：每个单词大写、全部小写、全部大写、反转大小写、首字母大写、句首大写、保留大小写。
- 序号：十进制、八进制、十六进制、大小写字母、罗马数字；作用范围可选全部 / 首个 / 末个。
- 查找替换、清除指定范围内的字符（任意位置 / 前缀 / 后缀）。
- 冲突检测与错误提示，执行前可逐项核对结果。

### 7-Zip 集成

- 内置 7-Zip 25.01（arm64），随包分发在 `Contents/Resources/7zz`。
- 创建：7z（推荐）/ ZIP / TAR，压缩级别 0（存储）、1、3、5、7、9。
- 解压：RAR、RAR5、ISO、CAB、ZST、ARJ、LZH、LHA、WIM 等常见格式均可解压。
- 双击压缩包打开内置浏览窗口，像文件夹一样逐层进入；可从归档窗口把文件拖出。
- 右键菜单提供「压缩」「解压到此处」，压缩时可在 Dock 中显示独立进度图标（`SevenZipDock` 助手进程）。
- 偏好设置 → 7-ZIP → 文件关联：把常见压缩格式的默认打开方式指向 MH Space Pro。

### 截图与标注

- 全局快捷键默认 `⇧⌘S`（快捷键页可改，全屏播放器内也可触发）。
- 区域框选后进入标注编辑器：颜色切换、矩形、椭圆、画笔、箭头、马赛克、文字、撤销。
- 保存到指定目录（默认「文稿」，可在常规页改）或直接「完成」复制到剪贴板。

### NAS（SMB）挂载

- 偏好设置 → NAS 里添加 `smb://主机/共享`，可填账号密码；密码存 macOS 钥匙串，不写进配置文件。
- 挂载点位于本应用数据目录下，侧边栏「位置」分区统一展示，可重命名显示名称、推出、移除。
- 后台定时保活，断线后自动重连；支持同一主机不同共享使用不同账号。

### 外观

- 全局壁纸 + 每个窗格可单独设置壁纸（含模糊强度与填充方式：填充 / 拉伸 / 平铺 / 居中）。
- 每个窗格可单独设置图标尺寸、文字大小；文件列表的间距（0~60）全局可调。
- 窗格内按住修饰键（默认 `Control`，可在快捷键页改）滚动滚轮可缩放图标。

### 其他

- 文件图标：可为指定扩展名设置自定义图标，也可恢复默认。
- 右键菜单：常用项目可勾选启用/禁用并排序，新版本新增项对老用户自动可见。
- 中英双语界面，切换后重启生效。
- 开机自启（写入 `~/Library/LaunchAgents`，需把 App 放在 `/Applications`）。
- 关闭窗口即隐藏到后台，截图与全局快捷键仍可用；菜单「彻底退出」才真正退出。

---

## 快捷键

| 操作 | 快捷键 |
| --- | --- |
| 新建窗口 / 新建文件夹 | `⌘N` / `⇧⌘N` |
| 打开 / 在新窗格打开 | `⌘O` / `⌥⌘O` |
| 重命名 / 移到废纸篓 | `F2` / `Delete` |
| 剪切 / 复制 / 粘贴 | `⌘X` / `⌘C` / `⌘V` |
| 全选（可改） | `⌘A` |
| 撤销（可改） | `⌘Z` |
| 批量重命名 | `⌥⌘R` |
| 后退 / 前进 / 上层 | `⌘[` / `⌘]` / `⌘↑` |
| 前往路径 / 查找 | `⌘L` / `⌘F` |
| 刷新 | `⌘R` |
| 显示隐藏文件 | `⇧⌘.` |
| 图标视图 / 列表视图 | `⌘1` / `⌘2` |
| 显示/隐藏侧边栏 | `⌥⌘S` |
| 显示简介 | `⌘I` |
| 截图（可改） | `⇧⌘S` |
| 关闭窗口 / 最小化 | `⌘W` / `⌘M` |

截图、撤销、全选的键位可在「偏好设置 → 快捷键」里重录。

---

## 偏好设置

共 7 页：**常规**（磁盘容量显示、语言、开机自启、截图目录）、**快捷键**、**布局**（窗格数量与排布）、**外观**（壁纸与每窗格的显示参数）、**右键菜单**、**7-ZIP**、**图标**。

---

## 构建与运行

```bash
# 编译（约 20 秒）
./build.sh

# 运行
open "build/MH Space Pro.app"
```

要求本机安装 Xcode Command Line Tools（提供 `swiftc`）。产物为 ad-hoc 签名的 App，未做公证；首次打开若被 Gatekeeper 拦截，右键 →「打开」即可。

---

## 项目结构

```
MHSpace/
├── build.sh                  # 编译 App、拷贝资源、签名助手与主程序
├── release-dmg.sh            # 打 DMG 并发布到 GitHub Release
├── Info.plist                # 应用清单（名称、标识、版本、归档文件关联）
├── Sources/                  # 全部 Swift 源码，按文件职责拆分
│   ├── main.swift            # AppDelegate：窗口、菜单、偏好设置各页、全局快捷键
│   ├── MainViewController.swift  # 窗口容器：窗格排布与侧边栏
│   ├── PaneViewController.swift  # 单个窗格：列表/图标视图、拖放、右键菜单、操作分发
│   ├── SidebarViewController.swift
│   ├── FileModel.swift       # 文件条目的读取、排序与图标
│   ├── Utilities.swift       # 文件操作引擎、截图与标注、哈希、壁纸渲染
│   ├── BulkRename.swift / BulkRenameUI.swift
│   ├── SevenZip.swift / SevenZipUI.swift / SevenZipDockIcon.swift
│   ├── NASMount.swift / NASSettingsView.swift
│   ├── FileIcons.swift / FileInfoUI.swift / CopyProgressWindow.swift
│   ├── Store.swift           # 全部偏好设置读写（UserDefaults）
│   ├── Localization.swift    # 中英文案映射
│   ├── LaunchAtLogin.swift   # 登录项
│   ├── LegacyMigration.swift # 旧版本数据迁移
│   └── …
├── Helper/SevenZipDock/      # 压缩进度用的独立 Dock 图标助手
├── Assets/                   # 图标、图标源集、壁纸、7z 类型图标、FileIcons 图标
├── Resources/7zz             # 内置 7-Zip 可执行文件（arm64）
└── Vendor/7zip/              # 7-Zip 源码包与许可说明
```

---

## 数据与配置

| 内容 | 位置 |
| --- | --- |
| 偏好设置 | `UserDefaults` 域 `com.workbuddy.mh_space_pro`，键前缀 `qspacelite.` |
| 目录大小缓存、自定义图标 | `~/Library/Application Support/MH Space Pro/` |
| NAS 挂载点 | `~/Library/Application Support/MH Space Pro/NASMounts/` |
| NAS 密码 | 钥匙串，服务名 `com.workbuddy.mh_space_pro.nas` |
| 日志 | `~/Library/Logs/MH Space Pro/` |
| 登录项 | `~/Library/LaunchAgents/com.workbuddy.mh_space_pro.startup.plist` |

从更早的版本升级时，`LegacyMigration` 会在首次启动把旧域设置、数据目录、NAS 钥匙串条目搬过来，只执行一次。

---

## 开发说明

- 编译单位是 `Sources/*.swift` 全量 + `Helper/SevenZipDock/main.swift`，改一行也是全量编译（约 20 秒）。
- 调试用环境变量：`MHSPACE_PREFS_TAB=general|shortcuts|layout|appearance|contextMenu|sevenZip|fileIcons` 可直接定位偏好设置页；命令行参数 `--launch-background` 模拟登录项后台启动。
- 版本号统一改 `Info.plist` 的 `CFBundleShortVersionString` 与 `CFBundleVersion`，同时更新 `release-dmg.sh` 里的 `VERSION` 默认值；版本号自 1.0 起。
- 提交信息用约定式前缀（`feat:` / `fix:` / `refactor:` / `chore:`）+ 中文说明。

## 发布

```bash
./release-dmg.sh 1.0      # 打包 dist/MH_Space_Pro-1.0-macos-arm64.dmg 并创建/更新 Release
```

脚本依赖钥匙串里 `github.com` 的访问令牌（仓库级已配置 `credential.helper=osxkeychain`）。GitHub 直连在国内网络下不稳定，本仓库已配置 `http.proxy=http://127.0.0.1:7897` 与 `http.version=HTTP/1.1`，偶发 TLS 报错重试即可。

---

## 第三方组件

- **7-Zip 25.01 / LZMA SDK** — Igor Pavlov，LGPL-2.1+，见 `Vendor/7zip/`。

## 已知限制

- RAR 为专有格式，开源版 7-Zip 只能解压、不能创建。
- 内置 `7zz` 仅 arm64；Intel Mac 上压缩/解压功能不可用。
- 「显示 → 图标/列表」的 `⌘1`/`⌘2` 与「窗口 → 聚焦窗格 1/2」的键位重复，实际生效的是视图切换。
- 没有自动化测试，改动依赖编译通过 + 手工回归。
- 未做 Apple 开发者签名与公证，分发后首次打开需要用户手动放行。
- 本仓库未附开源许可证文件，默认保留所有权利。
