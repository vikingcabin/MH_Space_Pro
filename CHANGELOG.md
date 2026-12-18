# 更新日志（CHANGELOG）

本文件记录 MH Space Pro 每个版本的**新增（Added）／变更（Changed）／修复（Fixed）／移除（Removed）**。
按时间倒序排列，最新版本在最上面。

版本号说明：

- **1.0 起重新计数**，主版本号 `1` 之内的小版本由维护方自行决定（1.1、1.2、1.3……）。
- **大版本（2.0、3.0……）由项目所有者决定**，不由维护方擅自提升。
- 每次发版，本文件与 `README.md` 的「更新日志」同步追加。

---

## [1.2.2] — 2026-12-18

### 变更

- **仓库解除 fork 关系，成为独立项目**：`vikingcabin/MH_Space_Pro` 已在 GitHub 设置里执行「Leave fork network」，不再显示「forked from xbiceberg/XSpace」，不再能同步上游、也不再向上游提交 Pull Request。此行不可逆（无法重新加入 fork network）。解绑后核对：`fork: false`、Release `v1.2.2` 与 DMG 资产、标签、仓库简介与 Topics 均保留。
- README 顶部摘要信息更正：版本号 1.0 → 1.2.2，「macOS 12.0 及以上」→「macOS 26.0 及以上、仅 Apple Silicon」（与二进制 `minos 26.0`、`Info.plist` 的 `LSMinimumSystemVersion` 保持一致）。
- 本文件各版本日期年份笔误更正（2025 → 2026）。

### 修复

- **Dock 右键「退出」无法退出应用**（只能 ⌥ 强制退出）。原因：`applicationShouldTerminate(_:)` 以前把用户主动退出改写成「隐藏到后台」，以保留全局截图热键；结果在 Dock 里点退出毫无反馈。现在**用户主动退出（Dock 退出、`⌘Q`、菜单「退出」、AppleScript quit）一律真正结束进程**；只关闭窗口时仍然隐藏到后台，截图热键继续可用。
- 应用菜单缺少标准 `⌘Q`：此前按下没有任何反应。现在补上「退出 MH Space Pro」（`⌘Q`），状态栏菜单里的「彻底退出」也统一改名为「退出 MH Space Pro」。
- **App 图标在 Finder / Dock 中显示为空白通用图标**。
- 系统要求描述更正：此前发布说明里写的「最低系统版本」是一个**并不存在的 macOS 大版本号**（macOS 只有 15 / 26 / 27）。该数值其实来自 `swiftc` 未显式指定部署目标时的默认值，我未加核实就当成了真实系统版本，属于错误，已更正为 macOS 26.0。
- 现在 `build.sh` 显式传入 `-target arm64-apple-macosx26.0`，二进制 `minos` 与 `Info.plist` 的 `LSMinimumSystemVersion` 统一为 **26.0**；以 26.0 为部署目标编译无任何 availability 报错，说明代码没有使用比 26 更新的 API。
- 首个 DMG 发行版发布到 GitHub Releases（`v1.2.2`，资产 `MH_Space_Pro-1.2.2-macos-arm64.dmg`），`release-dmg.sh` 的说明模板改为通用内容并固定标注「仅 Apple Silicon / 最低 macOS 26.0」，打包时同时在 `dist/` 与 `build/` 各留一份 DMG。
排查结果：包内 `Assets/MH Space Pro.icns` 有效（1024×1024，`CFBundleIconFile` 指向正确），用 `lsregister -f` 重新注册后 `NSWorkspace.icon(forFile:)` 能取到紫色 MH 图标 —— 属于反复重建同一路径后 LaunchServices / Finder 的图标缓存未刷新。`build.sh` 现在收尾会 `touch` 包体并执行 `lsregister -f`，此后重建不再出现该现象。

## [1.2.1] — 2026-12-18

### 修复

- **浅色模式下每个窗格顶部的路径栏（面包屑条）仍是灰黑色**（用户截图：三窗格布局下三条路径栏都是深灰，白字）。根因与 1.2 同类，但位置在 `PaneViewController.setActive(_:)`：那里用 `NSColor.controlBackgroundColor.withAlphaComponent(0.70/0.45).cgColor` 直接给 layer 上色，启动时（深色）就把语义色烘焙成固定 RGB，之后切浅色只会换 `alpha`，底色仍停在深灰。现在窗格路径栏的底色与边框、窗格工具条边框、工具条按钮高亮全部改走 `applyLayerBackground / applyLayerBorder(_:alpha:)`，在目标外观内解析后再叠透明度。
- 偏好设置里快捷键／修饰键录制框的边框也改用同一套取色方式（原先前一次「就绪」状态会把分隔线色烘焙成固定值）。

## [1.2] — 2026-12-18

### 修复

- **浅色模式下顶部区域仍残留深灰／黑块（用户复现路径：先选「浅色」→ 再勾选「跟随系统」→ 再取消勾选）**。这次找到的是真正的最终根因，而不是上一版修的那一处：
  - 上一版只修了「语义色直接取 `.cgColor` 会按 App 默认外观解析」。
  - 真正的坑在于 **`NSColor.controlBackgroundColor.withAlphaComponent(0.85)`**：一旦先调用 `withAlphaComponent`，AppKit 就当场按当时的外观把语义色解析成**固定 RGB**（深色下就是 0.118 灰），之后即使在外观上下文里再取 `cgColor` 也拿不到新值，于是切换浅色后顶部工具条永远是深灰。
  - 现在 `applyLayerBackground(_:alpha:)` / `applyLayerBorder(_:alpha:)` 改为**先在本外观内解析基色，再在同一个外观上下文里叠加透明度**，透明度不再由调用方提前烘焙。
  - 受影响并已修正的位置：全局顶部工具条（路径文字、前进/后退、右侧整排功能图标所在区域）、窗格工具条的导航按钮组与操作按钮组、路径栏、路径编辑框描边。
- 顺带清理同样会「烘焙」颜色的地方：偏好设置中的快捷键录制框、滚轮修饰键录制框改为在外观变化时重新取色；截图编辑器的分隔线改用系统分隔线控件（`NSBox` 分隔线样式），浅色下不再是一条看不见的白线。
- 外观刷新链路加固：新增 `Theme.resolvedAppearance`（按设置推算目标外观，不依赖视图缓存的 `effectiveAppearance`）；`Theme.applyAppearance()` 内**立即广播 + 下一轮 RunLoop 再广播一次**外观变化通知，避免 `NSApp.appearance` 刚赋值时视图外观未稳定导致刷新取到旧值；主界面、各窗格、侧栏分别监听并重刷，表头、滚动区、子视图一并强制重绘。

### 新增

- 新增本文件 `CHANGELOG.md`，逐版本记录新增／变更／修复，由维护方长期维护。

---

## [1.1] — 2026-12-18

### 修复

- **浅色模式下文件列表整块仍是黑底**：根因是 `NSColor.windowBackgroundColor`、`NSColor.controlBackgroundColor` 等语义色被直接取 `.cgColor` 赋给 `CALayer`，解析时用的是 App 默认（深色）外观，赋上去就固定成深色 RGB，运行时切换外观不会重算。现在统一经 `applyLayerBackground / applyLayerBorder` 在目标外观下解析，并在外观变化时重刷，浅色 / 深色来回切换都能正确跟随。

### 变更

- 「隐藏常用后缀名」改为**默认关闭**，即**默认完整显示文件后缀**（图片、音视频、压缩包、文档、安装包等常见后缀不再被自动省略），需要隐藏时再手动开启。

---

## [1.0] — 2026-12-18

首个正式版本，同时是改名＋大幅精简后的重新起算版本。

### 变更

- **全项目更名为 MH Space Pro**：仓库、App 名称、包标识（`com.workbuddy.mh_space_pro`）、可执行文件、资源文件、通知名、环境变量、偏好设置域名全部同步；旧版本遗留的用户数据由 `LegacyMigration` 自动搬迁，不会因为改名丢配置。

### 新增

- 新应用图标：紫色渐变文件夹（与 QSpace 同色系）+ 白色 **MH** 字标，16~1024 全套尺寸重新导出。
- 外观新增 **浅色 / 深色 / 跟随系统** 三态开关（设置 → 外观 → 界面外观）：
  - 勾选「跟随系统」：界面跟随系统深浅色自动切换，此时「浅色」「深色」置灰不可选。
  - 取消勾选：由用户自行指定，「浅色」全天候浅色、「深色」全天候深色。
  - 深色仍为默认观感。

### 移除

- **移除光标主题功能**：应用不再修改系统鼠标指针主题，偏好设置中的「光标」页及相关逻辑全部删除。
- **移除自定义文件图标功能**：文件图标统一使用系统图标（`UTType` + `NSWorkspace.icon`），偏好设置中的「图标」页、内置图标库与写入 Finder 图标的逻辑全部删除。
- **移除所有内置壁纸**：首次启动即为空白背景，不再默认套用任何图片；用户仍可自行选择壁纸（全局或单窗格）。

### 其他

- 版本号从 1.0 重新起算（此前的历史版本不再沿用旧编号）。
