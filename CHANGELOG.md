# 更新日志（CHANGELOG）

本文件记录 MH Space Pro 每个版本的**新增（Added）／变更（Changed）／修复（Fixed）／移除（Removed）**。
按时间倒序排列，最新版本在最上面。

版本号说明：

- **1.0 起重新计数**，主版本号 `1` 之内的小版本由维护方自行决定（1.1、1.2、1.3……）。
- **大版本（2.0、3.0……）由项目所有者决定**，不由维护方擅自提升。
- 每次发版，本文件与 `README.md` 的「更新日志」同步追加。

---

## [1.7.0] — 2026-12-20

### 新增（Added）

- **侧栏迷你预览区**：侧栏下方新增固定高度预览区，点击文件后显示缩略图与关键信息；可收起，默认展开，窗格高度不足时自动整块隐藏，展开后布局自动复位。
  - 图片用 `CGImageSource` 读取尺寸、色彩空间、DPI、位深并取缩略图；音视频用 AVFoundation 异步读取时长、分辨率、帧率、码率与编解码，并用 `AVAssetImageGenerator` 取首帧；PDF 用 PDFKit 渲染首页并统计页数；压缩包复用 `SevenZip` 读取条目数、解压后体积、压缩率与加密状态；文本读取头部若干 KB，给出编码、行数与前几行；其余类型显示系统图标、大小与修改时间。
  - 全程进程内自绘，**不使用 QuickLook / QLPreviewView**。
  - 读取全部异步：切换选中会取消上一次未完成任务，并校验代数与当前 URL，界面只显示最后一次选中的文件。
  - 缩略图走有界内存缓存（键＝路径＋修改时间＋目标像素，上限 48 条，LRU 淘汰），不写入用户目录。
  - 跟随「显示 → 放大界面 / 缩小界面 / 实际大小」的 75%–175% 缩放调整字号与图块。
  - 颜色统一走 `applyLayerBackground` / `applyLayerBorder`，浅色/深色切换无残留色块。
  - 开关状态记在偏好键 `qspacelite.previewPanelExpanded`，中英文案同步补齐。

### 修复（Fixed）

- **主线程被磁盘 I/O 卡死**：目录自动刷新原本在主线程同步取目录时间戳，在外接 exFAT / 网络卷上 `getxattr` 可能阻塞数十秒，窗口会一直转圈无响应。现在时间戳检查移到后台队列，回主线程前校验目录未变，卡顿不再拖住界面。
- **加密压缩包预览显示假压缩率**：无密码时拿不到真实解压体积，原先会算出「2178%」这类数值；现在只在得到合理比值时显示，并把小于 1 KB 的体积显示为字节。
- **文本行数差一**：以换行结尾的文件此前会多算一行，现按末尾换行判定。

## [1.6.1] — 2026-12-20

本版本作为发行线的首个正式版本发布：仓库与发行页不再保留更早版本的安装包、标签与历史标识，代码里也不再有面向旧标识的兼容分支。

### 变更（Changed）

- **包标识**：`io.github.vikingcabin.mhspacepro`，内置 7-Zip Dock 助手为 `io.github.vikingcabin.mhspacepro.sevenzipdock`；`SevenZipDock/main.swift` 按标识查找主 App 的判断同步更新。
- **NAS 挂载根目录**：`~/Library/Application Support/MHSpace.NAS/`，每个共享一个子目录。路径统一由 `NASManager.mountRootURL` 提供，侧边栏过滤与孤儿挂载清理都走同一处。
- **NAS 密码钥匙串服务名**：`MHSpace.NAS`（短、好记，与挂载根目录同名）。
- **登录项标签**：`io.github.vikingcabin.mhspacepro.startup`。
- **命名规范化**：全项目去掉下划线写法。通知名 `mhspacepro.*`、目录大小缓存域 `io.github.vikingcabin.mhspacepro.dirsizecache`、缩略图缓存键 `mhspacepro.thumbnail`、截图临时文件前缀 `mhspacepro_screen_`、7-Zip 临时目录 `MHSpacePro-7z-*`、窗口标识 `MHSpaceProStandalone`、通知 `MHSpaceProSevenZipDockClose`、焦点请求 `mhspacepro-sevenzip-focus.request`、粘贴板类型 `com.mhspacepro.archivebrowser.drag`。
- **发布产物命名**：`MHSpacePro-<版本>-macos-arm64.dmg`。

### 移除（Removed）

- 删除 `LegacyMigration`：不再搬运任何旧偏好域、旧数据目录、旧登录项、旧 NAS 挂载目录。
- 删除键串里的历史标识常量与旧挂载根路径，程序内不再出现旧标识字样。
- 发布历史归零：更早的 Release、标签与 DMG 全部撤下，本版本是唯一入口。

### 修复（Fixed）

- 启动流程不同步读取钥匙串。原方案会在 `applicationDidFinishLaunching` 里询问钥匙串，遇到系统权限提示会把启动卡住（无窗口）；现在只在真正挂载 NAS 时才访问。

---

本文件从本版本起重新计数：更早的版本、安装包与标签已全部撤下，不再记入。
