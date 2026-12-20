# 更新日志（CHANGELOG）

本文件记录 MH Space Pro 每个版本的**新增（Added）／变更（Changed）／修复（Fixed）／移除（Removed）**。
按时间倒序排列，最新版本在最上面。

版本号说明：

- **1.0 起重新计数**，主版本号 `1` 之内的小版本由维护方自行决定（1.1、1.2、1.3……）。
- **大版本（2.0、3.0……）由项目所有者决定**，不由维护方擅自提升。
- 每次发版，本文件与 `README.md` 的「更新日志」同步追加。

---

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
