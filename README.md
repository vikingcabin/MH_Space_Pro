# MH Space Pro

为 macOS 打造的多窗格文件管理器：一个窗口里并排浏览多个目录，内置 7-Zip 压缩与归档浏览、批量重命名、截图标注和 SMB（NAS）挂载。

- 版本：1.3.0（版本号自 1.0 起重新计数）
- 要求：**macOS 26.0 及以上**，**仅 Apple Silicon（arm64）**（内置 `7zz` 为 arm64 可执行文件）
- 分发：`dist/` 与 `build/` 下的 DMG，同时发布到 GitHub Releases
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

- 三态外观：**浅色** / **深色** / **跟随系统**。默认深色；勾选「跟随系统」后，浅色与深色两项置灰不可选，界面随 macOS 外观自动切换。切换即时生效，无需重启。
- 壁纸：默认不设置任何壁纸，首次打开就是干净的纯色背景。需要时可自行选择全局壁纸或为单个窗格指定壁纸（含模糊强度与填充方式：填充 / 拉伸 / 平铺 / 居中）。
- 每个窗格可单独设置图标尺寸、文字大小；文件列表的间距（0~60）全局可调。
- 窗格内按住修饰键（默认 `Control`，可在快捷键页改）滚动滚轮可缩放图标。
- 文件图标一律使用 macOS 系统图标，不提供任何自定义图标或图标主题功能。

### 其他

- 「隐藏常用后缀名」：默认**关闭**，即文件名完整显示后缀。手动开启后，图片 / 音视频 / 压缩包 / 文档 / 安装包等常见类型隐藏扩展名，其余类型仍显示后缀；开关在工具栏的全局设置菜单里。
- 右键菜单：常用项目可勾选启用/禁用并排序，新版本新增项对老用户自动可见。
- 中英双语界面，切换后重启生效。
- 开机自启（写入 `~/Library/LaunchAgents`，需把 App 放在 `/Applications`）。
- 关闭窗口即隐藏到后台，截图与全局快捷键仍可用；Dock 右键「退出」/ `⌘Q` 会真正退出进程。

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
| 放大界面 / 缩小界面 / 恢复默认大小 | `⌘+`（=`⇧⌘=`） / `⌘-` / `⌘0` |

截图、撤销、全选的键位可在「偏好设置 → 快捷键」里重录。

---

## 偏好设置

共 6 页：**常规**（磁盘容量显示、语言、开机自启、截图目录）、**快捷键**、**布局**（窗格数量与排布）、**外观**（浅色 / 深色 / 跟随系统、壁纸与每窗格的显示参数）、**右键菜单**、**7-ZIP**。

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
MH Space Pro/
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
├── Assets/                   # App 图标与图标源集、7-Zip 类型图标
├── Resources/7zz             # 内置 7-Zip 可执行文件（arm64）
└── Vendor/7zip/              # 7-Zip 源码包与许可说明
```

---

## 数据与配置

| 内容 | 位置 |
| --- | --- |
| 偏好设置 | `UserDefaults` 域 `com.workbuddy.mh_space_pro`，键前缀 `qspacelite.` |
| 目录大小缓存 | `~/Library/Application Support/MH Space Pro/` |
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
- **隐私约定**：仓库只放程序本身（源码、图标、第三方组件、文档），**不得提交任何本机截图、个人文件、日志或用户数据**；`.gitignore` 已屏蔽常见截图命名（`Screenshot*` / `截屏*` / `屏幕快照*` / `CleanShot*` / `Snipaste*`）与 `.heic`、`.numbers`、`.pages`。

## 发布

```bash
./release-dmg.sh 1.2.2    # 打包 DMG（dist/ 与 build/ 各一份）并创建/更新 GitHub Release
```

产物：`dist/MH_Space_Pro-<版本>-macos-arm64.dmg`，同时复制一份到 `build/`。Release 存在则覆盖资产与说明，可反复执行。

Release 说明里固定写明运行要求：**仅 Apple Silicon（arm64）、最低 macOS 26.0**。

构建脚本显式传入 `-target arm64-apple-macosx26.0`。不指定时 `swiftc` 会用它自带的默认部署目标，而那个默认值是不存在的 macOS 大版本号，写进二进制和 `Info.plist` 就会变成错误信息——所以部署目标必须显式写死。`Info.plist` 的 `LSMinimumSystemVersion` 与二进制 `minos` 必须保持 26.0。

脚本依赖钥匙串里 `github.com` 的访问令牌（仓库级已配置 `credential.helper=osxkeychain`）。GitHub 直连在国内网络下不稳定，本仓库已配置 `http.proxy=http://127.0.0.1:7897` 与 `http.version=HTTP/1.1`，偶发 TLS 报错重试即可。

---

## 更新日志

> 完整、逐条的历史记录见 [CHANGELOG.md](CHANGELOG.md)，这里只保留摘要。

### 1.3.0

- 新增 `⌘+` / `⌘-` / `⌘0`：整体放大、缩小界面（文件名字号、图标、列表行高、侧边栏一起缩放），倍数会记住。
- 修复外接盘（ExFAT / NTFS / SMB）容量显示为 0 G。
- 修复偏好设置「右键菜单」页说明文字与卡片边框重叠的排版问题。

### 1.2.2

- **修复 Dock 右键「退出」退不掉**：此前 `applicationShouldTerminate` 把用户主动退出改写成“隐藏到后台”，所以在 Dock 里点退出看起来毫无反应，只能 ⌥ 强制退出。现在用户主动退出（Dock 退出、`⌘Q`、菜单「退出」）一律真正结束进程；只关窗口仍是隐藏后台、截图热键继续可用。
- 应用菜单补上标准 `⌘Q`「退出 MH Space Pro」项（此前菜单里没有 ⌘Q，按下没有任何反应）。
- **修复 Finder / Dock 里 App 图标显示为空白通用图标**：包内 `MH Space Pro.icns` 与 `CFBundleIconFile` 本身是正常的（重新注册后 `NSWorkspace` 能取到紫色 MH 图标），是反复重建同一路径后 LaunchServices / Finder 的图标缓存没刷新。`build.sh` 结束时现在会 `touch` 包体并 `lsregister -f`，重建后图标不再需要手动清理缓存。

### 1.2.1

- 修复浅色模式下**窗格顶部路径栏（面包屑条）仍是灰黑色**的问题（三窗格布局下三条都是深灰白字）。原因同 1.2：`setActive` 里用 `withAlphaComponent(...).cgColor` 给 layer 上色，深色启动时把颜色烘焙死了。现在路径栏底色/边框、窗格工具条边框、工具条按钮高亮统一走动态取色。

### 1.2

- **彻底修复浅色模式下列表之外仍残留深色／灰色区块的问题**（复现路径：设置里先选「浅色」→ 再勾「跟随系统」→ 再取消勾选，顶部全局工具条一直停在深灰）。根因是 `NSColor.controlBackgroundColor.withAlphaComponent(0.85)` 这种写法会在调用 `withAlphaComponent` 的瞬间按当时外观把语义色解析成**固定 RGB**，之后切换浅色也刷不回白。现在透明度一律在目标外观上下文里叠加，顶部工具条、路径栏、窗格按钮组、编辑框描边全部跟随外观变化。
- 顺带修掉偏好设置里快捷键／修饰键录制框、截图编辑器分隔线在浅色下的取色问题。
- 外观刷新链路加固：按设置推算目标外观（`Theme.resolvedAppearance`），外观切换时立即 + 下一轮 RunLoop 各广播一次变化通知，表头 / 滚动区 / 子视图统一重绘。
- 新增 `CHANGELOG.md`，逐版本记录新增／变更／修复。

### 1.1

- **修复浅色模式下文件列表区域仍为黑色的问题**：根因是 `NSColor.windowBackgroundColor` 等语义色在赋值给 `CALayer` 时按 App 默认（深色）外观解析，切换后固定成旧色。现在统一经 `applyLayerBackground / applyLayerBorder` 在视图自身外观下解析，并在外观变化时重刷颜色，浅色 / 深色来回切换都能正确跟随。
- 「隐藏常用后缀名」改为默认关闭：默认完整显示文件后缀，需要时才手动开启。

### 1.0

- 全项目更名为 **MH Space Pro**（仓库、包标识 `com.workbuddy.mh_space_pro`、可执行文件、资源、通知名、环境变量全部同步；旧名数据由 `LegacyMigration` 自动搬迁）。
- 应用图标改为紫色（与 QSpace 同色系）文件夹 + 白色 **MH** 字标，全套尺寸（16~1024）重新导出。
- **移除光标主题功能**：不再修改系统鼠标指针，偏好设置中「光标」页与相关助手进程一并删除。
- **移除自定义文件图标功能**：文件图标统一使用系统图标，偏好设置中「图标」页、内置 FileIcons 图标库与写入 Finder 图标的逻辑全部删除。
- **移除所有内置壁纸**：首次启动即空白背景，不再默认套用任何图片；仍可自行选择壁纸。
- 外观新增 **浅色 / 深色 / 跟随系统** 三态开关，切换即时生效；深色仍是默认观感。
- 版本号从 1.0 重新起算。

---

## 版本号规则

- 从 **1.0** 重新起算，`CFBundleShortVersionString` 与 `CFBundleVersion` 保持一致。
- 功能增删、界面调整 → 次版本号 +1（1.1、1.2 …）；纯修复、文案与细节微调 → 补丁号 +1（1.1.1、1.1.2 …）。
- **主版本号（2.0、3.0 …）由项目所有者决定**，不由日常开发自动提升。
- 每次发版都同步更新两处：本 README 的「更新日志」写摘要，[CHANGELOG.md](CHANGELOG.md) 写完整条目。

---

## 第三方组件

- **7-Zip 25.01 / LZMA SDK** — Igor Pavlov，Copyright (C) 1999-2025，LGPL-2.1+（RAR 相关代码另受 unRAR license restriction 约束），见 `Vendor/7zip/`。
  - `Vendor/7zip/LICENSE.txt`：许可证全文（官方原文）
  - `Vendor/7zip/unRarLicense.txt`：unRAR 代码附加限制（官方原文）
  - `Vendor/7zip/7z2501-src.tar.xz`：官方 25.01 源码包，满足 LGPL 的源码可获取要求
  - `Vendor/7zip/README.md`：组件信息与合规说明
  - 未修改 7-Zip 源码；`7zz` 作为独立可执行文件随包分发，由子进程调用，不与主程序链接。

## 已知限制

- RAR 为专有格式，开源版 7-Zip 只能解压、不能创建。
- 内置 `7zz` 仅 arm64；Intel Mac 上压缩/解压功能不可用。
- 「显示 → 图标/列表」的 `⌘1`/`⌘2` 与「窗口 → 聚焦窗格 1/2」的键位重复，实际生效的是视图切换。
- 没有自动化测试，改动依赖编译通过 + 手工回归。
- 未做 Apple 开发者签名与公证，分发后首次打开需要用户手动放行。
- 本仓库未附开源许可证文件，默认保留所有权利。
