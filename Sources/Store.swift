import Foundation
import AppKit

/// 可录制的快捷键（按键码 + 修饰键），用于截图等功能
struct KeyShortcut: Codable, Equatable {
    var keyCode: UInt16
    var modifiers: UInt
    var keyTitle: String

    static let defaultScreenshot = KeyShortcut(
        keyCode: 1, // 美式键盘 S
        modifiers: NSEvent.ModifierFlags.command.union(.shift).rawValue,
        keyTitle: "S"
    )

    /// 撤销默认 ⌘Z
    static let defaultUndo = KeyShortcut(
        keyCode: 6, // 美式键盘 Z
        modifiers: NSEvent.ModifierFlags.command.rawValue,
        keyTitle: "Z"
    )

    /// 当前窗口全选默认 ⌘A
    static let defaultSelectAll = KeyShortcut(
        keyCode: 0, // 美式键盘 A
        modifiers: NSEvent.ModifierFlags.command.rawValue,
        keyTitle: "A"
    )

    var flags: NSEvent.ModifierFlags { NSEvent.ModifierFlags(rawValue: modifiers) }

    /// 菜单里可用的 keyEquivalent（单字符按键；功能键交给键盘监听处理）
    var menuKey: String { keyTitle.count == 1 ? keyTitle.lowercased() : "" }

    func conflicts(with other: KeyShortcut) -> Bool {
        keyCode == other.keyCode && modifiers == other.modifiers
    }

    var displayString: String {
        var parts: [String] = []
        let flags = self.flags
        if flags.contains(.control) { parts.append("⌃") }
        if flags.contains(.option) { parts.append("⌥") }
        if flags.contains(.shift) { parts.append("⇧") }
        if flags.contains(.command) { parts.append("⌘") }
        parts.append(keyTitle)
        return parts.joined()
    }
}

/// 「快速访问」里的一项：可排序、可增删，随设置持久化
struct QuickAccessItem: Codable, Equatable {
    var title: String
    var path: String
    var icon: String

    var url: URL { URL(fileURLWithPath: path) }
}

/// 侧边栏容量条文字显示的内容：剩余可用空间或已使用空间
enum SidebarCapacityMode: String {
    case available
    case used
}

/// “修饰键 + 滚轮调整图标大小”中可使用的修饰键
enum IconResizeModifier: String, CaseIterable {
    case control
    case option
    case shift
    case command
    case function

    var title: String {
        switch self {
        case .control: return "Control (⌃)"
        case .option: return "Option (⌥)"
        case .shift: return "Shift (⇧)"
        case .command: return "Command (⌘)"
        case .function: return "Fn"
        }
    }

    var flags: NSEvent.ModifierFlags {
        switch self {
        case .control: return .control
        case .option: return .option
        case .shift: return .shift
        case .command: return .command
        case .function: return .function
        }
    }

    var index: Int { IconResizeModifier.allCases.firstIndex(of: self) ?? 0 }

    static func at(_ index: Int) -> IconResizeModifier {
        allCases.indices.contains(index) ? allCases[index] : .control
    }
}

/// 右键菜单中可自定义的菜单项；声明顺序即偏好设置右侧「可用功能」列表的展示顺序。
/// 「恢复默认」使用的顺序见 AppSettings.defaultContextMenuItems。
enum ContextMenuItemID: String, CaseIterable {
    // 默认菜单顺序，与用户截图一致：
    // 打开组 → 重命名/剪切/复制/粘贴 → 移到废纸篓/直接删除 → 显示简介 →（空白处）新建文件夹/刷新
    case open
    case openAlways
    case openInTerminal
    case separatorAfterOpen
    case rename
    case cut
    case copy
    case paste
    /// 移动到相邻窗格（标题与二级菜单随窗格布局变化）
    case moveToPane
    // 以下两个分隔符沿用旧的 rawValue，分别位于「粘贴」之后和「直接删除」之后
    case separatorAfterHash
    case trash
    case deletePermanently
    case separatorAfterRename
    case showInfo
    // 以下只在空白处右键出现
    case newFolder
    case refresh
    /// 排序子菜单（按名称 / 修改日期 / 大小 / 类型 + 递增 / 递减）
    case sort
    // 默认不在菜单里，可在偏好设置中自行添加（保留旧值以兼容已存设置）
    case openInOtherPane
    case openInNewWindow
    case computeHash
    case separatorAfterPaste
    case separatorBeforeRefresh
    case copyPath
    case revealInFinder
    /// 7-Zip 子菜单（压缩包显示解压组，其余显示压缩组）
    case sevenZip

    var title: String {
        switch self {
        case .open: return L("打开")
        case .openAlways: return L("始终以此方式打开")
        case .openInOtherPane: return L("在新窗格中打开")
        case .openInNewWindow: return L("新窗口打开")
        case .openInTerminal: return L("在终端打开")
        case .separatorAfterOpen, .separatorAfterHash, .separatorAfterRename,
             .separatorAfterPaste, .separatorBeforeRefresh: return L("—— 分割线 ——")
        case .newFolder: return L("新建文件夹")
        case .deletePermanently: return L("直接删除")
        case .computeHash: return L("计算哈希值")
        case .rename: return L("重命名")
        case .cut: return L("剪切")
        case .copy: return L("复制")
        case .paste: return L("粘贴到此处")
        case .moveToPane: return L("移动到相邻窗格")
        case .trash: return L("移到废纸篓")
        case .copyPath: return L("拷贝路径")
        case .revealInFinder: return L("在访达中显示")
        case .showInfo: return L("显示简介")
        case .refresh: return L("刷新")
        case .sort: return L("排序方式")
        case .sevenZip: return "7-Zip"
        }
    }

    var isSeparator: Bool { title.hasPrefix("——") }
}

/// 主窗口的窗格布局（1~4 个窗格）
enum PaneLayout: String, CaseIterable {
    case single          // 单窗口
    case twoRows         // 双窗口（上下）
    case twoColumns      // 双窗口（左右）
    case threeLeftOne    // 三窗口（左一右二）
    case threeLeftTwo    // 三窗口（左二右一）
    case four            // 四窗口

    /// 最多支持的窗格数
    static let maxPanes = 4

    var paneCount: Int {
        switch self {
        case .single: return 1
        case .twoRows, .twoColumns: return 2
        case .threeLeftOne, .threeLeftTwo: return 3
        case .four: return 4
        }
    }

    var title: String {
        switch self {
        case .single: return L("单窗口")
        case .twoRows: return L("双窗口（上下）")
        case .twoColumns: return L("双窗口（左右）")
        case .threeLeftOne: return L("三窗口（左一右二）")
        case .threeLeftTwo: return L("三窗口（左二右一）")
        case .four: return L("四窗口")
        }
    }

    var index: Int { PaneLayout.allCases.firstIndex(of: self) ?? 0 }

    static func at(_ index: Int) -> PaneLayout {
        allCases.indices.contains(index) ? allCases[index] : .threeLeftOne
    }
}

enum WallpaperFillMode: String, CaseIterable {
    case stretch
    case tile
    case center
    case fill

    var title: String {
        switch self {
        case .stretch: return L("拉伸")
        case .tile: return L("平铺")
        case .center: return L("居中")
        case .fill: return L("填充")
        }
    }

    static func mode(at index: Int) -> WallpaperFillMode {
        let modes = WallpaperFillMode.allCases
        guard modes.indices.contains(index) else { return .stretch }
        return modes[index]
    }

    var index: Int { WallpaperFillMode.allCases.firstIndex(of: self) ?? 0 }
}

enum AppSettings {
    private static let defaults = UserDefaults.standard
    private static let paneKey = "qspacelite.panes"
    private static let defaultPathsKey = "qspacelite.defaultPaths"
    private static let bookmarksKey = "qspacelite.bookmarks"
    private static let quickAccessKey = "qspacelite.quickAccess"
    private static let legacyCustomPathsKey = "qspacelite.customPaths"   // 旧版只存自定义路径，仅用于迁移
    private static let hiddenKey = "qspacelite.showHiddenFiles"
    private static let hideKnownExtensionsKey = "qspacelite.hideKnownExtensions"
    private static let blankDoubleClickUpKey = "qspacelite.blankDoubleClickUp"
    private static let sidebarKey = "qspacelite.sidebarVisible"
    private static let sidebarCapacityModeKey = "qspacelite.sidebarCapacityMode"
    private static let previewPanelKey = "qspacelite.previewPanelExpanded"
    private static let findScopeKey = "qspacelite.findScope"
    private static let previewPanelEnabledKey = "qspacelite.previewPanelEnabled"
    private static let previewPanelHeightKey = "qspacelite.previewPanelHeight"
    private static let languageKey = "qspacelite.language"
    private static let confirmTrashKey = "qspacelite.confirmTrash"
    private static let confirmDeleteKey = "qspacelite.confirmDelete"
    private static let modesKey = "qspacelite.viewModes"
    private static let sortsKey = "qspacelite.sortKeys"
    private static let iconSizesKey = "qspacelite.iconSizes"
    private static let textSizesKey = "qspacelite.textSizes"
    private static let uiScaleKey = "mhspace.uiScale"
    private static let fileSpacingKey = "qspacelite.fileSpacing"
    private static let iconResizeModifierKey = "qspacelite.iconResizeModifier"
    private static let screenshotShortcutKey = "qspacelite.screenshotShortcut"
    private static let undoShortcutKey = "qspacelite.undoShortcut"
    private static let selectAllShortcutKey = "qspacelite.selectAllShortcut"
    private static let undoLimitKey = "qspacelite.undoLimit"
    private static let screenshotDirectoryKey = "qspacelite.screenshotDirectory"
    private static let globalWallpaperKey = "qspacelite.globalWallpaper"
    private static let globalWallpaperDisabledKey = "qspacelite.globalWallpaperDisabled"
    private static let globalBlurKey = "qspacelite.globalBlur"
    private static let paneWallpapersKey = "qspacelite.paneWallpapers"
    private static let paneBlursKey = "qspacelite.paneBlurs"
    private static let globalWallpaperModeKey = "qspacelite.globalWallpaperMode"
    private static let paneWallpaperModesKey = "qspacelite.paneWallpaperModes"
    private static let contextMenuItemsKey = "qspacelite.contextMenuItems"
    private static let paneLayoutKey = "qspacelite.paneLayout"
    private static let contextMenuMigratedKey = "qspacelite.contextMenuMigratedNewWindow"
    private static let contextMenuMigratedSevenZipKey = "qspacelite.contextMenuMigratedSevenZip"
    private static let contextMenuMigratedSortKey = "qspacelite.contextMenuMigratedSort"
    private static let contextMenuMigratedMovePaneKey = "qspacelite.contextMenuMigratedMovePane"
    private static let sevenZipFormatKey = "qspacelite.sevenZipFormat"
    private static let sevenZipLevelKey = "qspacelite.sevenZipLevel"
    private static let nasMountsKey = "qspacelite.nasMounts"

    static var defaultPaneURLs: [URL] {
        let fm = FileManager.default
        let home = fm.homeDirectoryForCurrentUser
        let documents = fm.urls(for: .documentDirectory, in: .userDomainMask).first
            ?? home.appendingPathComponent("Documents")
        let downloads = fm.urls(for: .downloadsDirectory, in: .userDomainMask).first
            ?? home.appendingPathComponent("Downloads")
        // 窗格 1 文稿 / 窗格 2 根目录 / 窗格 3 下载 / 窗格 4 个人
        return [documents, URL(fileURLWithPath: "/"), downloads, home]
    }

    /// 按需要的窗格数量返回对应目录；未保存或目录已失效时回退到默认路径
    static func paneURLs(count: Int) -> [URL] {
        let fallback = defaultPaths()
        let saved = defaults.stringArray(forKey: paneKey) ?? []
        return (0..<max(0, count)).map { index in
            if let raw = saved[safe: index], !raw.isEmpty {
                let url = URL(fileURLWithPath: raw)
                var isDirectory: ObjCBool = false
                if FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory), isDirectory.boolValue {
                    return url
                }
            }
            return fallback[safe: index] ?? FileManager.default.homeDirectoryForCurrentUser
        }
    }

    /// 每个窗格用户设定的默认路径；未设置时回退到内置默认目录
    static func defaultPaths() -> [URL] {
        let base = defaultPaneURLs
        guard let strings = defaults.stringArray(forKey: defaultPathsKey) else { return base }
        return base.enumerated().map { index, fallback in
            guard let raw = strings[safe: index] else { return fallback }
            let url = URL(fileURLWithPath: raw)
            var isDirectory: ObjCBool = false
            return FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory) && isDirectory.boolValue
                ? url
                : fallback
        }
    }

    static func setDefaultPath(_ url: URL, for index: Int) {
        guard index >= 0, index < PaneLayout.maxPanes else { return }
        var paths = defaultPaths()
        paths[index] = url
        defaults.set(paths.map(\.path), forKey: defaultPathsKey)
    }

    /// 只更新前 N 个窗格，保留其余已保存路径，切换布局时不丢目录
    static func savePaneURLs(_ urls: [URL]) {
        var saved = defaults.stringArray(forKey: paneKey) ?? []
        while saved.count < urls.count { saved.append("") }
        for (index, url) in urls.enumerated() { saved[index] = url.path }
        defaults.set(saved, forKey: paneKey)
    }

    static var bookmarks: [URL] {
        get {
            (defaults.stringArray(forKey: bookmarksKey) ?? []).map { URL(fileURLWithPath: $0) }.filter {
                FileManager.default.fileExists(atPath: $0.path)
            }
        }
        set { defaults.set(newValue.map(\.path), forKey: bookmarksKey) }
    }

    // MARK: - 快速访问

    /// 内置默认的「快速访问」条目
    static var defaultQuickAccessItems: [QuickAccessItem] {
        let fm = FileManager.default
        let home = fm.homeDirectoryForCurrentUser
        func dir(_ kind: FileManager.SearchPathDirectory, _ fallback: String) -> String {
            fm.urls(for: kind, in: .userDomainMask).first?.path ?? home.appendingPathComponent(fallback).path
        }
        return [
            QuickAccessItem(title: L("个人"), path: home.path, icon: "house"),
            QuickAccessItem(title: L("桌面"), path: dir(.desktopDirectory, "Desktop"), icon: "rectangle.on.rectangle"),
            QuickAccessItem(title: L("文稿"), path: dir(.documentDirectory, "Documents"), icon: "doc.text.fill"),
            QuickAccessItem(title: L("下载"), path: dir(.downloadsDirectory, "Downloads"), icon: "arrow.down.circle"),
            QuickAccessItem(title: L("图片"), path: dir(.picturesDirectory, "Pictures"), icon: "photo"),
            QuickAccessItem(title: L("应用程序"), path: "/Applications", icon: "app.dashed")
        ]
    }

    /// 侧边栏「快速访问」的完整列表（顺序即显示顺序）
    static var quickAccessItems: [QuickAccessItem] {
        get {
            if let data = defaults.data(forKey: quickAccessKey),
               let items = try? JSONDecoder().decode([QuickAccessItem].self, from: data) {
                return items
            }
            // 首次运行：默认项 + 把旧版“自定义路径”迁移进列表
            var items = defaultQuickAccessItems
            for raw in defaults.stringArray(forKey: legacyCustomPathsKey) ?? [] {
                let url = URL(fileURLWithPath: raw).standardizedFileURL
                guard !items.contains(where: { $0.path == url.path }) else { continue }
                var isDirectory: ObjCBool = false
                guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory),
                      isDirectory.boolValue else { continue }
                items.append(QuickAccessItem(title: url.lastPathComponent, path: url.path, icon: "folder"))
            }
            return items
        }
        set {
            if let data = try? JSONEncoder().encode(newValue) {
                defaults.set(data, forKey: quickAccessKey)
            }
            NotificationCenter.default.post(name: .mhSpaceProCustomPathsChanged, object: nil)
        }
    }

    static func removeQuickAccess(path: String) {
        var items = quickAccessItems
        let target = URL(fileURLWithPath: path).standardizedFileURL.path
        items.removeAll { URL(fileURLWithPath: $0.path).standardizedFileURL.path == target }
        quickAccessItems = items
    }

    /// 某个目录是否已经在「快速访问」里（按路径比对，不受 URL 的「是目录」标记影响）
    static func isInQuickAccess(path: String) -> Bool {
        let target = URL(fileURLWithPath: path).standardizedFileURL.path
        return quickAccessItems.contains { URL(fileURLWithPath: $0.path).standardizedFileURL.path == target }
    }

    /// 把目录加进「快速访问」，已在列表里则什么都不做
    @discardableResult
    static func addQuickAccess(path: String, title: String? = nil, icon: String = "folder") -> Bool {
        let url = URL(fileURLWithPath: path).standardizedFileURL
        guard !isInQuickAccess(path: url.path) else { return false }
        var items = quickAccessItems
        let name = url.lastPathComponent.isEmpty ? "/" : url.lastPathComponent
        items.append(QuickAccessItem(title: title ?? name, path: url.path, icon: icon))
        quickAccessItems = items
        return true
    }

    /// 已配置的 NAS 挂载点（不含密码，密码在 Keychain）
    static var nasMounts: [NASMount] {
        get {
            guard let data = defaults.data(forKey: nasMountsKey),
                  let items = try? JSONDecoder().decode([NASMount].self, from: data) else { return [] }
            return items
        }
        set {
            if let data = try? JSONEncoder().encode(newValue) {
                defaults.set(data, forKey: nasMountsKey)
            }
            NotificationCenter.default.post(name: .mhSpaceProCustomPathsChanged, object: nil)
        }
    }

    static var showHiddenFiles: Bool {
        get { defaults.bool(forKey: hiddenKey) }
        set { defaults.set(newValue, forKey: hiddenKey) }
    }

    /// 查找面板上次使用的范围（0 当前目录 / 1 含子目录 / 2 按内容），下次打开沿用
    static var findScope: Int {
        get {
            let value = defaults.object(forKey: findScopeKey) as? Int ?? 0
            return max(0, min(2, value))
        }
        set {
            defaults.set(max(0, min(2, newValue)), forKey: findScopeKey)
        }
    }

    /// 隐藏常用后缀名：对常见类型（图片 / 音视频 / 压缩包 / 文档 / 安装包）隐藏扩展名。
    /// 默认关闭，即默认完整显示后缀名；只有用户手动勾选后才隐藏。
    static var hideKnownExtensions: Bool {
        get { defaults.object(forKey: hideKnownExtensionsKey) as? Bool ?? false }
        set { defaults.set(newValue, forKey: hideKnownExtensionsKey) }
    }

    /// 双击文件列表的空白处返回上一级（列表与图标视图共用这一个开关）。
    /// 默认开启；关掉后双击空白不再导航，其余行为不变。
    static var blankDoubleClickGoesUp: Bool {
        get { defaults.object(forKey: blankDoubleClickUpKey) as? Bool ?? true }
        set { defaults.set(newValue, forKey: blankDoubleClickUpKey) }
    }

    static var sidebarVisible: Bool {
        get { defaults.object(forKey: sidebarKey) as? Bool ?? true }
        set { defaults.set(newValue, forKey: sidebarKey) }
    }

    /// 侧栏左下角迷你预览区是否展开，默认展开
    static var previewPanelExpanded: Bool {
        get { defaults.object(forKey: previewPanelKey) as? Bool ?? true }
        set { defaults.set(newValue, forKey: previewPanelKey) }
    }

    /// 侧栏左下角迷你预览区是否整体显示（偏好设置里可关闭），默认显示
    static var previewPanelEnabled: Bool {
        get { defaults.object(forKey: previewPanelEnabledKey) as? Bool ?? true }
        set {
            defaults.set(newValue, forKey: previewPanelEnabledKey)
            NotificationCenter.default.post(name: .mhSpaceProPreviewPanelChanged, object: nil)
        }
    }

    /// 用户拖动调整后的预览区展开高度（按 100% 缩放记录的 pt），0 表示尚未调整、用默认高度
    static var previewPanelHeight: CGFloat {
        get { CGFloat(defaults.double(forKey: previewPanelHeightKey)) }
        set { defaults.set(Double(newValue), forKey: previewPanelHeightKey) }
    }

    /// 侧边栏容量条显示剩余可用空间还是已使用空间，默认可用
    static var sidebarCapacityMode: SidebarCapacityMode {
        get {
            SidebarCapacityMode(rawValue: defaults.string(forKey: sidebarCapacityModeKey) ?? "") ?? .available
        }
        set {
            defaults.set(newValue.rawValue, forKey: sidebarCapacityModeKey)
            NotificationCenter.default.post(name: .mhSpaceProSidebarCapacityModeChanged, object: nil)
        }
    }

    /// 界面语言。默认中文，切换时会发通知让界面立即刷新。
    static var language: AppLanguage {
        get { AppLanguage(rawValue: defaults.string(forKey: languageKey) ?? "") ?? .chinese }
        set {
            defaults.set(newValue.rawValue, forKey: languageKey)
            NotificationCenter.default.post(name: .mhSpaceProLanguageChanged, object: nil)
        }
    }

    /// 主窗口的窗格布局，默认保持原来的「三窗口（左一右二）」
    static var paneLayout: PaneLayout {
        get { PaneLayout(rawValue: defaults.string(forKey: paneLayoutKey) ?? "") ?? .threeLeftOne }
        set { defaults.set(newValue.rawValue, forKey: paneLayoutKey) }
    }

    /// 移到废纸篓前是否弹窗确认，默认关闭（右键直接移到废纸篓）
    static var confirmBeforeTrash: Bool {
        get { defaults.object(forKey: confirmTrashKey) as? Bool ?? false }
        set { defaults.set(newValue, forKey: confirmTrashKey) }
    }

    /// 永久删除前是否弹窗确认，默认开启（此操作不可恢复）
    static var confirmBeforeDelete: Bool {
        get { defaults.object(forKey: confirmDeleteKey) as? Bool ?? true }
        set { defaults.set(newValue, forKey: confirmDeleteKey) }
    }

    static func viewModes() -> [PaneViewMode] {
        let raw = defaults.stringArray(forKey: modesKey) ?? []
        return (0..<PaneLayout.maxPanes).map { index in
            if let value = raw[safe: index], let mode = PaneViewMode(rawValue: value) { return mode }
            return index == 2 ? .list : .icon
        }
    }

    static func saveViewModes(_ modes: [PaneViewMode]) {
        var saved = defaults.stringArray(forKey: modesKey) ?? []
        while saved.count < modes.count { saved.append("") }
        for (index, mode) in modes.enumerated() { saved[index] = mode.rawValue }
        defaults.set(saved, forKey: modesKey)
    }

    static func sortKeys() -> [PaneSortKey] {
        let raw = defaults.stringArray(forKey: sortsKey) ?? []
        return (0..<PaneLayout.maxPanes).map { index in
            PaneSortKey(rawValue: raw[safe: index] ?? "") ?? .name
        }
    }

    static func saveSortKeys(_ keys: [PaneSortKey]) {
        var saved = defaults.stringArray(forKey: sortsKey) ?? []
        while saved.count < keys.count { saved.append("") }
        for (index, key) in keys.enumerated() { saved[index] = key.rawValue }
        defaults.set(saved, forKey: sortsKey)
    }

    // MARK: - 外观：每个窗格的图标与文字大小

    /// 图标大小默认值（pt）：三个窗格统一 56pt
    static let defaultIconSize: CGFloat = 56

    static func iconSize(for index: Int) -> CGFloat {
        let values = defaults.array(forKey: iconSizesKey) as? [Double] ?? [defaultIconSize, defaultIconSize, defaultIconSize]
        return CGFloat(values[safe: index] ?? defaultIconSize)
    }

    static func setIconSize(_ size: CGFloat, for index: Int) {
        var values = (defaults.array(forKey: iconSizesKey) as? [Double] ?? [defaultIconSize, defaultIconSize, defaultIconSize])
        while values.count < PaneLayout.maxPanes { values.append(defaultIconSize) }
        guard values.indices.contains(index) else { return }
        values[index] = Double(size)
        defaults.set(values, forKey: iconSizesKey)
    }

    static func textSize(for index: Int) -> CGFloat {
        let values = defaults.array(forKey: textSizesKey) as? [Double] ?? [12, 12, 12]
        return CGFloat(values[safe: index] ?? 12)
    }

    static func setTextSize(_ size: CGFloat, for index: Int) {
        var values = (defaults.array(forKey: textSizesKey) as? [Double] ?? [12, 12, 12])
        while values.count < PaneLayout.maxPanes { values.append(12) }
        guard values.indices.contains(index) else { return }
        values[index] = Double(size)
        defaults.set(values, forKey: textSizesKey)
    }

    /// 图标视图里文件名实际使用的字号：图标变小后文字跟着小 1~2 号，
    /// 图标放大时不跟着放大（仍是设置里的字号），避免大字挤满格子。
    static func iconTextSize(for index: Int) -> CGFloat {
        let base = textSize(for: index)
        let icon = iconSize(for: index)
        let drop: CGFloat
        if icon < 48 {
            drop = 2          // 最小档图标：文字小两号
        } else if icon < defaultIconSize {
            drop = 1          // 比默认图标小一点：文字小一号
        } else {
            drop = 0
        }
        return max(9, base - drop)
    }

    // MARK: - 界面缩放（⌘+ / ⌘- / ⌘0）

    /// 全局界面缩放倍数：乘在窗格字号、图标大小和侧边栏字号/行高之上。
    /// 偏好设置里保存的基础字号、图标大小不变，缩放是额外的倍数，两者相乘生效。
    static let uiScaleRange: ClosedRange<CGFloat> = 0.75...1.75
    static let uiScaleStep: CGFloat = 0.1

    static var uiScale: CGFloat {
        let stored = defaults.object(forKey: uiScaleKey) as? Double ?? 1.0
        return min(uiScaleRange.upperBound, max(uiScaleRange.lowerBound, CGFloat(stored)))
    }

    static func setUIScale(_ scale: CGFloat) {
        let clamped = min(uiScaleRange.upperBound, max(uiScaleRange.lowerBound, scale))
        defaults.set(Double(clamped), forKey: uiScaleKey)
    }

    /// 窗格实际渲染用的字号（基础字号 × 缩放）
    static func scaledTextSize(for index: Int) -> CGFloat {
        max(9, textSize(for: index) * uiScale)
    }

    /// 窗格实际渲染用的图标大小（基础图标 × 缩放）
    static func scaledIconSize(for index: Int) -> CGFloat {
        max(28, min(320, iconSize(for: index) * uiScale))
    }

    /// 图标视图里文件名实际渲染用的字号（基础字号 × 缩放）
    static func scaledIconTextSize(for index: Int) -> CGFloat {
        max(8, iconTextSize(for: index) * uiScale)
    }

    /// 图标视图里“文件与文件之间”的间距（横向），默认 1.5pt（原 6pt 的四分之一）。
    /// 上下两行间距为横向的 1/3，默认 0.5pt（原 8pt 再减少四分之三）。
    static var fileSpacing: CGFloat {
        get {
            let value = defaults.object(forKey: fileSpacingKey) as? Double ?? 1.5
            return CGFloat(min(60, max(0, value)))
        }
        set { defaults.set(min(60, max(0, Double(newValue))), forKey: fileSpacingKey) }
    }

    /// 滚轮调整图标大小时使用的修饰键，默认为 Control
    static var iconResizeModifier: IconResizeModifier {
        get { IconResizeModifier(rawValue: defaults.string(forKey: iconResizeModifierKey) ?? "") ?? .control }
        set { defaults.set(newValue.rawValue, forKey: iconResizeModifierKey) }
    }

    /// 截图快捷键，默认 ⇧⌘S
    static var screenshotShortcut: KeyShortcut {
        get {
            guard let data = defaults.data(forKey: screenshotShortcutKey),
                  let shortcut = try? JSONDecoder().decode(KeyShortcut.self, from: data) else {
                return .defaultScreenshot
            }
            return shortcut
        }
        set {
            if let data = try? JSONEncoder().encode(newValue) {
                defaults.set(data, forKey: screenshotShortcutKey)
            }
            NotificationCenter.default.post(name: .mhSpaceProShortcutChanged, object: nil)
        }
    }

    /// 撤销快捷键，默认 ⌘Z
    static var undoShortcut: KeyShortcut {
        get {
            guard let data = defaults.data(forKey: undoShortcutKey),
                  let shortcut = try? JSONDecoder().decode(KeyShortcut.self, from: data) else {
                return .defaultUndo
            }
            return shortcut
        }
        set {
            if let data = try? JSONEncoder().encode(newValue) {
                defaults.set(data, forKey: undoShortcutKey)
            }
            NotificationCenter.default.post(name: .mhSpaceProUndoSettingsChanged, object: nil)
        }
    }

    /// 当前窗口全选快捷键，默认 ⌘A；仅在文件浏览器区域生效，文字编辑态交给系统
    static var selectAllShortcut: KeyShortcut {
        get {
            guard let data = defaults.data(forKey: selectAllShortcutKey),
                  let shortcut = try? JSONDecoder().decode(KeyShortcut.self, from: data) else {
                return .defaultSelectAll
            }
            return shortcut
        }
        set {
            if let data = try? JSONEncoder().encode(newValue) {
                defaults.set(data, forKey: selectAllShortcutKey)
            }
            NotificationCenter.default.post(name: .mhSpaceProSelectAllShortcutChanged, object: nil)
        }
    }

    /// 撤销栈保留的最大步数，默认 5，范围 1~20
    static var undoLimit: Int {
        get {
            guard defaults.object(forKey: undoLimitKey) != nil else { return 5 }
            return min(20, max(1, defaults.integer(forKey: undoLimitKey)))
        }
        set {
            defaults.set(min(20, max(1, newValue)), forKey: undoLimitKey)
            NotificationCenter.default.post(name: .mhSpaceProUndoSettingsChanged, object: nil)
        }
    }

    // MARK: - 截图保存目录

    /// 默认保存到「文稿」
    static var defaultScreenshotDirectory: URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first
            ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Documents", isDirectory: true)
    }

    /// 截图存放目录；未设置时使用「文稿」
    static var screenshotDirectory: URL {
        get {
            guard let path = defaults.string(forKey: screenshotDirectoryKey), !path.isEmpty else {
                return defaultScreenshotDirectory
            }
            return URL(fileURLWithPath: path, isDirectory: true)
        }
        set {
            let standardized = newValue.standardizedFileURL
            if standardized.path == defaultScreenshotDirectory.standardizedFileURL.path {
                defaults.removeObject(forKey: screenshotDirectoryKey)
            } else {
                defaults.set(standardized.path, forKey: screenshotDirectoryKey)
            }
        }
    }

    static var isUsingDefaultScreenshotDirectory: Bool {
        (defaults.string(forKey: screenshotDirectoryKey) ?? "").isEmpty
    }

    // MARK: - 界面外观

    private static let followSystemAppearanceKey = "qspacelite.followSystemAppearance"
    private static let darkAppearanceKey = "qspacelite.darkAppearance"

    /// 是否跟随系统外观：勾选时浅色 / 深色两项不可选
    static var followSystemAppearance: Bool {
        get { defaults.object(forKey: followSystemAppearanceKey) as? Bool ?? false }
        set { defaults.set(newValue, forKey: followSystemAppearanceKey) }
    }

    /// 关闭“跟随系统”后用户的选择：true = 深色，false = 浅色。默认深色，保留原有观感
    static var prefersDarkAppearance: Bool {
        get { defaults.object(forKey: darkAppearanceKey) as? Bool ?? true }
        set { defaults.set(newValue, forKey: darkAppearanceKey) }
    }

    /// 当前生效的外观
    static var appAppearance: AppAppearance {
        if followSystemAppearance { return .system }
        return prefersDarkAppearance ? .dark : .light
    }

    // MARK: - 壁纸

    /// 全局壁纸：只使用用户自己选择的图片；没有选过（含首次启动）就是空白，不回退到任何内置图
    static var globalWallpaperPath: String? {
        get {
            if defaults.bool(forKey: globalWallpaperDisabledKey) { return nil }
            return defaults.string(forKey: globalWallpaperKey)
        }
        set {
            if let newValue {
                defaults.set(newValue, forKey: globalWallpaperKey)
                defaults.set(false, forKey: globalWallpaperDisabledKey)
            } else {
                defaults.removeObject(forKey: globalWallpaperKey)
                defaults.set(true, forKey: globalWallpaperDisabledKey)
            }
        }
    }

    static var globalWallpaperBlur: Int {
        get { defaults.object(forKey: globalBlurKey) as? Int ?? 100 }
        set { defaults.set(newValue, forKey: globalBlurKey) }
    }

    static func paneWallpaperPath(for index: Int) -> String? {
        let values = defaults.stringArray(forKey: paneWallpapersKey) ?? ["", "", ""]
        let value = values[safe: index] ?? ""
        return value.isEmpty ? nil : value
    }

    static func setPaneWallpaperPath(_ path: String?, for index: Int) {
        var values = defaults.stringArray(forKey: paneWallpapersKey) ?? ["", "", ""]
        while values.count < PaneLayout.maxPanes { values.append("") }
        guard values.indices.contains(index) else { return }
        values[index] = path ?? ""
        defaults.set(values, forKey: paneWallpapersKey)
    }

    static func paneWallpaperBlur(for index: Int) -> Int {
        let values = defaults.array(forKey: paneBlursKey) as? [Int] ?? [20, 20, 20]
        return values[safe: index] ?? 20
    }

    static func setPaneWallpaperBlur(_ blur: Int, for index: Int) {
        var values = defaults.array(forKey: paneBlursKey) as? [Int] ?? [20, 20, 20]
        while values.count < PaneLayout.maxPanes { values.append(20) }
        guard values.indices.contains(index) else { return }
        values[index] = blur
        defaults.set(values, forKey: paneBlursKey)
    }

    // MARK: - 壁纸填充模式

    static var globalWallpaperMode: WallpaperFillMode {
        get { WallpaperFillMode(rawValue: defaults.string(forKey: globalWallpaperModeKey) ?? "") ?? .stretch }
        set { defaults.set(newValue.rawValue, forKey: globalWallpaperModeKey) }
    }

    static func paneWallpaperMode(for index: Int) -> WallpaperFillMode {
        let values = defaults.stringArray(forKey: paneWallpaperModesKey) ?? ["stretch", "stretch", "stretch"]
        return WallpaperFillMode(rawValue: values[safe: index] ?? "") ?? .stretch
    }

    static func setPaneWallpaperMode(_ mode: WallpaperFillMode, for index: Int) {
        var values = defaults.stringArray(forKey: paneWallpaperModesKey) ?? ["stretch", "stretch", "stretch"]
        while values.count < PaneLayout.maxPanes { values.append("stretch") }
        guard values.indices.contains(index) else { return }
        values[index] = mode.rawValue
        defaults.set(values, forKey: paneWallpaperModesKey)
    }

    // MARK: - 右键菜单自定义

    /// 默认右键菜单顺序（2026-11-25 按用户设置页截图调整）：
    /// 打开 / 始终以此方式打开 / 新窗口打开 / 分割线 /
    /// 重命名 / 剪切 / 复制 / 粘贴到此处 / 分割线 /
    /// 移到废纸篓 / 直接删除 / 在终端打开 / 7-Zip / 分割线 /
    /// 新建文件夹 / 显示简介 / 刷新 / 排序
    /// 未包含「在新窗格中打开 / 计算哈希值 / 拷贝路径 / 在访达中显示」。
    /// 注意：分隔符只关心位置，rawValue 沿用旧值以兼容用户已保存的设置。
    static var defaultContextMenuItems: [ContextMenuItemID] {
        [.open, .openAlways, .openInNewWindow, .separatorAfterOpen,
         .rename, .cut, .copy, .paste, .moveToPane, .separatorAfterHash,
         .trash, .deletePermanently, .openInTerminal, .sevenZip, .separatorAfterRename,
         .newFolder, .showInfo, .refresh, .sort]
    }

    /// 当前启用的右键菜单项（含顺序）；未配置时使用默认项
    static var contextMenuItems: [ContextMenuItemID] {
        get {
            guard let raw = defaults.stringArray(forKey: contextMenuItemsKey) else {
                return defaultContextMenuItems
            }
            var items = raw.compactMap(ContextMenuItemID.init(rawValue:))
            guard !items.isEmpty else { return defaultContextMenuItems }
            // 一次性迁移：旧版本保存的菜单里没有「新窗口打开」，自动补到「打开」组之后
            if !defaults.bool(forKey: contextMenuMigratedKey) {
                if !items.contains(.openInNewWindow) {
                    let anchor = items.firstIndex(of: .openAlways) ?? items.firstIndex(of: .open)
                    items.insert(.openInNewWindow, at: (anchor.map { $0 + 1 }) ?? items.count)
                    defaults.set(items.map(\.rawValue), forKey: contextMenuItemsKey)
                }
                defaults.set(true, forKey: contextMenuMigratedKey)
            }
            // 一次性迁移：7-Zip 现在是可自定义的菜单项，老配置补到末尾（保持原先固定在末尾的效果）
            if !defaults.bool(forKey: contextMenuMigratedSevenZipKey) {
                if !items.contains(.sevenZip) {
                    items.append(.sevenZip)
                    defaults.set(items.map(\.rawValue), forKey: contextMenuItemsKey)
                }
                defaults.set(true, forKey: contextMenuMigratedSevenZipKey)
            }
            // 一次性迁移：排序子菜单默认开启，老配置补到末尾（可在右键菜单设置页移除）
            if !defaults.bool(forKey: contextMenuMigratedSortKey) {
                if !items.contains(.sort) {
                    items.append(.sort)
                    defaults.set(items.map(\.rawValue), forKey: contextMenuItemsKey)
                }
                defaults.set(true, forKey: contextMenuMigratedSortKey)
            }
            // 一次性迁移：新增「移动到相邻窗格」，老配置补到「粘贴到此处」之后（默认启用）
            if !defaults.bool(forKey: contextMenuMigratedMovePaneKey) {
                if !items.contains(.moveToPane) {
                    let anchor = items.firstIndex(of: .paste) ?? items.firstIndex(of: .copy)
                    items.insert(.moveToPane, at: (anchor.map { $0 + 1 }) ?? items.count)
                    defaults.set(items.map(\.rawValue), forKey: contextMenuItemsKey)
                }
                defaults.set(true, forKey: contextMenuMigratedMovePaneKey)
            }
            return items
        }
        set { defaults.set(newValue.map(\.rawValue), forKey: contextMenuItemsKey) }
    }

    static func resetContextMenuItems() {
        defaults.removeObject(forKey: contextMenuItemsKey)
    }

    // MARK: - 7-ZIP 设置

    /// 默认压缩格式：7z / zip / tar
    static var sevenZipFormat: String {
        get {
            let value = defaults.string(forKey: sevenZipFormatKey)?.lowercased() ?? "7z"
            return ["7z", "zip", "tar"].contains(value) ? value : "7z"
        }
        set { defaults.set(newValue.lowercased(), forKey: sevenZipFormatKey) }
    }

    /// 默认压缩级别：0~9，默认 5（标准）
    static var sevenZipLevel: Int {
        get {
            guard defaults.object(forKey: sevenZipLevelKey) != nil else { return 5 }
            return min(9, max(0, defaults.integer(forKey: sevenZipLevelKey)))
        }
        set { defaults.set(min(9, max(0, newValue)), forKey: sevenZipLevelKey) }
    }
}

private extension Array {
    subscript(safe index: Int) -> Element? {
        index >= 0 && index < count ? self[index] : nil
    }
}

extension Notification.Name {
    static let mhSpaceProAppearanceChanged = Notification.Name("mhspacepro.appearanceChanged")
    static let mhSpaceProCustomPathsChanged = Notification.Name("mhspacepro.customPathsChanged")
    static let mhSpaceProSidebarCapacityModeChanged = Notification.Name("mhspacepro.sidebarCapacityModeChanged")
    static let mhSpaceProPreviewPanelChanged = Notification.Name("mhspacepro.previewPanelChanged")
    static let mhSpaceProShortcutChanged = Notification.Name("mhspacepro.shortcutChanged")
    static let mhSpaceProScreenshotSaved = Notification.Name("mhspacepro.screenshotSaved")
    static let mhSpaceProLayoutChanged = Notification.Name("mhspacepro.layoutChanged")
    static let mhSpaceProUndoStackChanged = Notification.Name("mhspacepro.undoStackChanged")
    static let mhSpaceProUndoSettingsChanged = Notification.Name("mhspacepro.undoSettingsChanged")
    static let mhSpaceProSelectAllShortcutChanged = Notification.Name("mhspacepro.selectAllShortcutChanged")
    static let mhSpaceProLanguageChanged = Notification.Name("mhspacepro.languageChanged")
    /// 窗格里的选中项发生变化（userInfo["urls"] 为 [URL]，object 为发出通知的窗格控制器）
    static let mhSpaceProSelectionChanged = Notification.Name("mhspacepro.selectionChanged")
    /// 压缩密码库的锁定 / 解锁 / 内容变化（界面据此刷新）
    static let mhSpaceProVaultStateChanged = Notification.Name("mhspacepro.vaultStateChanged")
}
