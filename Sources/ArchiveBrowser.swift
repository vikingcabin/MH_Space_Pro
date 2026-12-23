import Foundation
import AppKit
import UniformTypeIdentifiers

// MARK: - 压缩包内置预览浏览窗
//
// 双击可解压格式（zip / rar / 7z / tar / gz / bz2 / xz / tgz …）后在这里虚拟浏览：
// 先用 `7zz l -slt` 列出条目组成内存目录树，不先整包解压；进子目录只是虚拟跳转，
// 真正要文件时才提取。底部四个按钮：解压选中 / 解压选中到其他文件夹… / 全部解压到当前文件夹 / 取消预览。

final class ArchiveBrowserController: NSWindowController, NSTableViewDataSource, NSTableViewDelegate, NSWindowDelegate {
    /// 强引用持有所有打开的浏览窗口，避免控制器被释放导致表格代理失效
    private static var openBrowsers: [ArchiveBrowserController] = []

    private let archive: URL
    /// 解压落点默认目录（压缩包所在文件夹）；解压完成后通过回调刷新并定位 MH 对应窗格
    private let sourceDirectory: URL
    /// 解压完成回调：参数为最终落盘的文件 / 文件夹
    var onExtracted: ((URL) -> Void)?

    private var password: String = ""
    private var rootChildren: [ArchiveVirtualNode] = []
    /// 上次解压请求（密码补填后重试用）
    private var pendingPaths: [String]?
    private var pendingDestination: URL?
    /// 面包屑：从根目录到当前目录的节点链
    private var breadcrumb: [ArchiveVirtualNode] = []
    private var items: [ArchiveVirtualNode] = []
    /// 当前排序键与升降序（会话内生效，与主窗格同一套比较规则）
    private var sortKey: PaneSortKey = .name
    private var sortAscending = true

    private var tableView: NSTableView!
    private var pathLabel: NSTextField!
    private var statusLabel: NSTextField!
    private var passwordBar: NSView!
    private var passwordField: NSSecureTextField!
    private var passwordPopup: NSPopUpButton!
    private var passwordUsage: NSTextField!
    private var storedPicker: StoredPasswordPicker?

    init(archive: URL, sourceDirectory: URL) {
        self.archive = archive
        self.sourceDirectory = sourceDirectory
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 860, height: 560),
                              styleMask: [.titled, .closable, .resizable, .miniaturizable],
                              backing: .buffered, defer: false)
        window.title = "7-Zip — \(archive.lastPathComponent)"
        super.init(window: window)
        window.delegate = self
        centerOnScreen()
        buildUI()
        Self.openBrowsers.append(self)
        reloadListing()
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    private func centerOnScreen() {
        guard let window, let screen = window.screen ?? NSScreen.main else { return }
        let frame = window.frame
        let screenFrame = screen.frame
        window.setFrameOrigin(NSPoint(x: screenFrame.midX - frame.width / 2,
                                      y: screenFrame.midY - frame.height / 2))
    }

    private func buildUI() {
        guard let window else { return }
        let root = NSView(frame: window.contentView!.bounds)
        root.autoresizingMask = [.width, .height]
        window.contentView = root

        let topBarHeight: CGFloat = 44
        let buttonBarHeight: CGFloat = 52
        let barMargin: CGFloat = 12
        let contentWidth = root.bounds.width
        let contentHeight = root.bounds.height

        // 顶部：上级 + 路径
        let back = NSButton(title: L("← 上级"), target: self, action: #selector(goUp(_:)))
        back.frame = NSRect(x: barMargin, y: contentHeight - topBarHeight, width: 80, height: 28)
        back.bezelStyle = .rounded
        back.autoresizingMask = [.minYMargin]
        root.addSubview(back)

        pathLabel = NSTextField(labelWithString: "")
        pathLabel.frame = NSRect(x: 100, y: contentHeight - topBarHeight + 3, width: contentWidth - 112, height: 22)
        pathLabel.font = .systemFont(ofSize: 12)
        pathLabel.lineBreakMode = .byTruncatingMiddle
        pathLabel.textColor = .secondaryLabelColor
        pathLabel.autoresizingMask = [.minYMargin, .width]
        root.addSubview(pathLabel)

        // 密码栏（表头加密 / 口令错误时才显示）
        passwordBar = NSView(frame: NSRect(x: 0, y: contentHeight - topBarHeight - 34, width: contentWidth, height: 34))
        passwordBar.autoresizingMask = [.minYMargin, .width]
        passwordBar.isHidden = true
        root.addSubview(passwordBar)

        passwordField = NSSecureTextField(string: "")
        passwordField.frame = NSRect(x: 12, y: 5, width: 220, height: 24)
        passwordField.bezelStyle = .roundedBezel
        passwordField.placeholderString = L("压缩包密码")
        passwordBar.addSubview(passwordField)

        passwordPopup = NSPopUpButton(frame: NSRect(x: 240, y: 5, width: 140, height: 24), pullsDown: false)
        passwordBar.addSubview(passwordPopup)
        passwordUsage = NSTextField(labelWithString: "")
        passwordUsage.frame = NSRect(x: 386, y: 9, width: 180, height: 16)
        passwordUsage.font = .systemFont(ofSize: 10)
        passwordUsage.textColor = .secondaryLabelColor
        passwordUsage.isHidden = true
        passwordBar.addSubview(passwordUsage)
        storedPicker = StoredPasswordPicker(popup: passwordPopup, usageLabel: passwordUsage, passwordField: passwordField)

        let retry = NSButton(title: L("重试"), target: self, action: #selector(retryPassword(_:)))
        retry.frame = NSRect(x: 572, y: 5, width: 70, height: 24)
        retry.bezelStyle = .rounded
        passwordBar.addSubview(retry)
        let cancelPwd = NSButton(title: L("取消"), target: self, action: #selector(cancelPassword(_:)))
        cancelPwd.frame = NSRect(x: 650, y: 5, width: 70, height: 24)
        cancelPwd.bezelStyle = .rounded
        passwordBar.addSubview(cancelPwd)

        // 表格（背景透明，与主窗格一致）
        let tableTop = contentHeight - topBarHeight - 34
        let scroll = NSScrollView(frame: NSRect(x: 0, y: buttonBarHeight, width: contentWidth,
                                               height: tableTop - buttonBarHeight))
        scroll.hasVerticalScroller = true
        scroll.autoresizingMask = [.width, .height]
        scroll.borderType = .noBorder
        scroll.drawsBackground = false
        tableView = NSTableView(frame: scroll.bounds)
        tableView.dataSource = self
        tableView.delegate = self
        tableView.rowHeight = 24
        tableView.backgroundColor = .clear
        tableView.intercellSpacing = NSSize(width: 1, height: 3)
        tableView.headerView = NSTableHeaderView()
        tableView.allowsMultipleSelection = true
        tableView.allowsEmptySelection = true
        tableView.selectionHighlightStyle = .regular
        tableView.doubleAction = #selector(doubleClick(_:))
        tableView.target = self
        for (identifier, title, width) in [("name", L("名称"), CGFloat(420)), ("size", L("大小"), CGFloat(110)), ("kind", L("类型"), CGFloat(130)), ("modified", L("修改日期"), CGFloat(170))] as [(String, String, CGFloat)] {
            let col = NSTableColumn(identifier: NSUserInterfaceItemIdentifier(identifier))
            col.title = title
            col.width = width
            col.sortDescriptorPrototype = NSSortDescriptor(key: identifier, ascending: true)
            if identifier == "name" { col.resizingMask = [.autoresizingMask] }
            tableView.addTableColumn(col)
        }
        tableView.sortDescriptors = [NSSortDescriptor(key: PaneSortKey.name.rawValue, ascending: true)]
        scroll.documentView = tableView
        root.addSubview(scroll)

        // 底部状态
        statusLabel = NSTextField(labelWithString: "")
        statusLabel.frame = NSRect(x: barMargin, y: 18, width: 300, height: 16)
        statusLabel.font = .systemFont(ofSize: 10)
        statusLabel.textColor = .tertiaryLabelColor
        statusLabel.autoresizingMask = [.minYMargin]
        root.addSubview(statusLabel)

        // 底部四个按钮：按文字实际宽度测算，右对齐排布，互不重叠
        let buttonSpecs: [(title: String, action: Selector)] = [
            (L("解压选中"), #selector(extractSelected(_:))),
            (L("解压选中到其他文件夹…"), #selector(extractSelectedToOther(_:))),
            (L("全部解压到当前文件夹"), #selector(extractAll(_:))),
            (L("取消预览"), #selector(closePreview(_:))),
        ]
        var right = contentWidth - barMargin
        let gap: CGFloat = 10
        for spec in buttonSpecs.reversed() {
            let button = NSButton(title: spec.title, target: self, action: spec.action)
            button.bezelStyle = .rounded
            let fit = button.sizeThatFits(NSMakeSize(.greatestFiniteMagnitude, 28))
            let width = max(90, fit.width + 16)
            right -= width
            button.frame = NSRect(x: right, y: 12, width: width, height: 28)
            button.autoresizingMask = [.minYMargin, .minXMargin]
            root.addSubview(button)
            right -= gap
        }
    }

    // MARK: - 列条目（虚拟目录树）

    private func reloadListing() {
        statusLabel.stringValue = L("正在读取压缩包…")
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            guard let self else { return }
            let result = SevenZip.listDetailed(self.archive, password: self.password)
            DispatchQueue.main.async {
                if let error = result.error {
                    self.showPasswordBar(error: error)
                    return
                }
                self.passwordBar.isHidden = true
                self.rootChildren = Self.buildTree(result.entries)
                self.breadcrumb = []
                self.showCurrent()
            }
        }
    }

    private static func buildTree(_ entries: [SevenZip.Entry]) -> [ArchiveVirtualNode] {
        var roots: [ArchiveVirtualNode] = []
        var dirIndex: [String: ArchiveVirtualNode] = [:]

        func normalize(_ path: String) -> [String] {
            path.replacingOccurrences(of: "\\", with: "/")
                .split(separator: "/").map(String.init).filter { !$0.isEmpty }
        }

        for entry in entries {
            let segs = normalize(entry.path)
            guard !segs.isEmpty else { continue }
            let key = segs.joined(separator: "/")
            // 显式目录条目若已从内部文件路径补建过，跳过，避免重复挂载
            if entry.isDirectory && dirIndex[key] != nil { continue }
            var acc = ""
            // 补齐祖先目录（归档可能不列显式文件夹条目）
            for i in 0..<(segs.count - 1) {
                let seg = segs[i]
                acc = acc.isEmpty ? seg : acc + "/" + seg
                if dirIndex[acc] != nil { continue }
                let dir = ArchiveVirtualNode(name: seg, path: acc, isDirectory: true,
                                             size: 0, modified: entry.modified, children: [])
                if i == 0 {
                    roots.append(dir)
                } else {
                    let parentAcc = segs[0..<i].joined(separator: "/")
                    dirIndex[parentAcc]?.children.append(dir)
                }
                dirIndex[acc] = dir
            }
            let leaf = ArchiveVirtualNode(name: segs.last!, path: entry.path, isDirectory: entry.isDirectory,
                                         size: entry.size, modified: entry.modified, children: [])
            if segs.count == 1 {
                roots.append(leaf)
            } else {
                let parentAcc = segs[0..<(segs.count - 1)].joined(separator: "/")
                dirIndex[parentAcc]?.children.append(leaf)
            }
            // 显式文件夹条目也要登记索引，避免再从内部文件路径补建出同名重复目录
            if entry.isDirectory { dirIndex[key] = leaf }
        }
        sortChildren(roots)
        return roots
    }

    private static let inDateFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd HH:mm:ss"
        return f
    }()

    /// 7zz 输出带毫秒小数（2026-12-23 19:28:44.598…），统一成主窗格的 yyyy/MM/dd HH:mm
    private static func displayDate(_ raw: String) -> String {
        guard !raw.isEmpty else { return "--" }
        let short = raw.components(separatedBy: ".").first ?? raw
        guard let date = inDateFormatter.date(from: short) else { return raw }
        return DateFormatterStore.medium.string(from: date)
    }

    private static func sortChildren(_ nodes: [ArchiveVirtualNode]) {        nodes.forEach { node in
            node.children.sort { a, b in
                if a.isDirectory != b.isDirectory { return a.isDirectory }
                return NameSort.less(a.name, b.name)
            }
            sortChildren(node.children)
        }
    }

    private func showCurrent() {
        items = breadcrumb.last?.children ?? rootChildren
        applySort()
        let relative = breadcrumb.map(\.name).joined(separator: " / ")
        pathLabel.stringValue = relative.isEmpty ? L("压缩包根目录") : L("压缩包根目录 / \(relative)")
        statusLabel.stringValue = L("\(items.count) 项")
    }

    /// 目录始终排在文件前面；再按当前排序键比较
    private func applySort() {
        items.sort { compare(lhs: $0, rhs: $1) }
        tableView.reloadData()
    }

    private func compare(lhs: ArchiveVirtualNode, rhs: ArchiveVirtualNode) -> Bool {
        if lhs.isDirectory != rhs.isDirectory { return lhs.isDirectory }
        switch sortKey {
        case .name:
            return sortAscending ? NameSort.less(lhs.name, rhs.name) : NameSort.less(rhs.name, lhs.name)
        case .size:
            return sortAscending ? lhs.size < rhs.size : lhs.size > rhs.size
        case .kind:
            let order = Self.kindText(lhs).localizedStandardCompare(Self.kindText(rhs))
            return sortAscending ? order == .orderedAscending : order == .orderedDescending
        case .modified:
            let left = Self.parseDate(lhs.modified)
            let right = Self.parseDate(rhs.modified)
            return sortAscending ? left < right : left > right
        }
    }

    private static func parseDate(_ raw: String) -> Date {
        let short = raw.components(separatedBy: ".").first ?? raw
        return inDateFormatter.date(from: short) ?? .distantPast
    }

    func tableView(_ tableView: NSTableView, sortDescriptorsDidChange oldDescriptors: [NSSortDescriptor]) {
        guard let descriptor = tableView.sortDescriptors.first else { return }
        sortKey = PaneSortKey(rawValue: descriptor.key ?? "") ?? .name
        sortAscending = descriptor.ascending
        applySort()
    }

    @objc private func goUp(_ sender: Any) {
        guard !breadcrumb.isEmpty else { return }
        breadcrumb.removeLast()
        showCurrent()
    }

    @objc private func doubleClick(_ sender: Any) {
        let row = tableView.clickedRow
        guard row >= 0, row < items.count else { return }
        let node = items[row]
        if node.isDirectory {
            breadcrumb.append(node)
            showCurrent()
        } else {
            openVirtualFile(node)
        }
    }

    /// 双击文件：按需提取到临时目录再用系统程序打开
    private func openVirtualFile(_ node: ArchiveVirtualNode) {
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            guard let self else { return }
            guard let url = SevenZip.extractItem(self.archive, path: node.path, password: self.password) else {
                DispatchQueue.main.async {
                    Dialog.alert(title: L("无法打开"), message: L("提取「\(node.name)」失败。"), window: self.window)
                }
                return
            }
            DispatchQueue.main.async {
                NSWorkspace.shared.open(url)
            }
        }
    }

    // MARK: - 密码栏

    private func showPasswordBar(error: String) {
        passwordBar.isHidden = false
        passwordUsage.stringValue = error
        passwordUsage.isHidden = false
        statusLabel.stringValue = L("压缩包需要密码")
    }

    @objc private func retryPassword(_ sender: Any) {
        password = passwordField.stringValue
        if rootChildren.isEmpty {
            reloadListing()
        } else if let destination = pendingDestination {
            runExtraction(paths: pendingPaths, destination: destination)
        }
    }

    @objc private func cancelPassword(_ sender: Any) {
        window?.orderOut(nil)
    }

    // MARK: - 解压（选中 / 全部，统一收纳规则与逐项冲突处理）

    private func selectedNodes() -> [ArchiveVirtualNode] {
        tableView.selectedRowIndexes.compactMap { row in
            row < items.count ? items[row] : nil
        }
    }

    @objc private func extractSelected(_ sender: Any) {
        let nodes = selectedNodes()
        guard !nodes.isEmpty else {
            Dialog.alert(title: L("请先选择文件或文件夹"), message: "", window: window)
            return
        }
        runExtraction(paths: nodes.map(\.path), destination: sourceDirectory)
    }

    @objc private func extractSelectedToOther(_ sender: Any) {
        let nodes = selectedNodes()
        guard !nodes.isEmpty else {
            Dialog.alert(title: L("请先选择文件或文件夹"), message: "", window: window)
            return
        }
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = true
        panel.allowsMultipleSelection = false
        panel.prompt = L("解压到这里")
        panel.message = L("将选中的 \(nodes.count) 项解压到：")
        guard let window else { return }
        panel.beginSheetModal(for: window) { [weak self] response in
            guard response == .OK, let destination = panel.url else { return }
            self?.runExtraction(paths: nodes.map(\.path), destination: destination)
        }
    }

    @objc private func extractAll(_ sender: Any) {
        runExtraction(paths: nil, destination: sourceDirectory)
    }

    /// 1. 后台先暂存到全新临时目录；2. 主线程按收纳规则落盘，逐项询问同名冲突。
    private func runExtraction(paths: [String]?, destination: URL) {
        pendingPaths = paths
        pendingDestination = destination
        statusLabel.stringValue = L("正在解压…")
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            guard let self else { return }
            guard let staging = SevenZip.extractToStaging(self.archive, password: self.password, paths: paths) else {
                DispatchQueue.main.async {
                    // 列条目成功但提取失败：多半是内容加密缺密码，弹出密码栏让用户补口令后重试
                    self.showPasswordBar(error: L("7-Zip 无法提取所选内容；如压缩包已加密，请填写密码后重试。"))
                }
                return
            }
            DispatchQueue.main.async {
                self.moveStaging(staging, destination: destination)
            }
        }
    }

    private func moveStaging(_ staging: URL, destination: URL) {
        let fm = FileManager.default
        let stagingTop = (try? fm.contentsOfDirectory(at: staging, includingPropertiesForKeys: [.isDirectoryKey],
                                                      options: [.skipsHiddenFiles])) ?? []
        // 收纳规则：≥2 个顶层条目 → 新建包名文件夹塞入；只有 1 个条目 → 直接落到目标位置
        // （顶层单个文件夹原样保留，不再套二层包名文件夹）
        let baseName = archive.deletingPathExtension().lastPathComponent
        let wrapper: URL
        if stagingTop.count >= 2 {
            wrapper = FileOperations.uniqueURL(for: destination.appendingPathComponent(baseName))
            try? fm.createDirectory(at: wrapper, withIntermediateDirectories: true)
        } else {
            wrapper = destination
        }

        var landed: [URL] = []
        for item in stagingTop {
            let desired = wrapper.appendingPathComponent(item.lastPathComponent)
            let choice: ConflictChoice
            if fm.fileExists(atPath: desired.path) {
                choice = Dialog.chooseConflict(fileName: item.lastPathComponent,
                                              existingName: desired.lastPathComponent)
            } else {
                choice = .replace
            }
            switch choice {
            case .replace:
                try? fm.removeItem(at: desired)
                try? fm.moveItem(at: item, to: desired)
                landed.append(desired)
            case .rename:
                let alt = FileOperations.uniqueURL(for: desired)
                try? fm.moveItem(at: item, to: alt)
                landed.append(alt)
            case .cancel:
                break
            }
        }
        try? fm.removeItem(at: staging)

        let result: URL = stagingTop.count >= 2 ? wrapper : (landed.first ?? destination)
        statusLabel.stringValue = L("已解压到：\(result.lastPathComponent)")
        onExtracted?(result)
    }

    @objc private func closePreview(_ sender: Any) {
        window?.orderOut(nil)
    }

    // MARK: - 数据源

    func numberOfRows(in tableView: NSTableView) -> Int { items.count }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        guard row < items.count, let column = tableColumn else { return nil }
        let node = items[row]
        let id = column.identifier
        let cell = NSTableCellView(frame: NSRect(x: 0, y: 0, width: column.width, height: 24))
        cell.wantsLayer = false
        switch id.rawValue {
        case "name":
            let iv = ArchiveCellImageView(frame: NSRect(x: 2, y: 3, width: 18, height: 18))
            let fakeURL = URL(fileURLWithPath: "/\(node.name)")
            iv.image = IconCache.icon(for: fakeURL, isDirectory: node.isDirectory)
            iv.imageScaling = .scaleProportionallyUpOrDown
            cell.addSubview(iv)
            let tf = ArchiveCellTextField(labelWithString: node.name)
            tf.frame = NSRect(x: 24, y: 3, width: column.width - 28, height: 18)
            tf.lineBreakMode = .byTruncatingMiddle
            tf.autoresizingMask = [.width]
            cell.addSubview(tf)
        case "size":
            let tf = ArchiveCellTextField(labelWithString: node.isDirectory ? "--" : FileSizeFormatter.string(node.size))
            tf.frame = NSRect(x: 4, y: 3, width: column.width - 8, height: 18)
            cell.addSubview(tf)
        case "kind":
            let tf = ArchiveCellTextField(labelWithString: Self.kindText(node))
            tf.frame = NSRect(x: 4, y: 3, width: column.width - 8, height: 18)
            cell.addSubview(tf)
        default:
            let tf = ArchiveCellTextField(labelWithString: Self.displayDate(node.modified))
            tf.frame = NSRect(x: 4, y: 3, width: column.width - 8, height: 18)
            cell.addSubview(tf)
        }
        return cell
    }

    /// 类型文案与主窗格同一套：优先系统 UTI 描述，取不到再走扩展名兜底
    private static func kindText(_ node: ArchiveVirtualNode) -> String {
        if node.isDirectory { return L("文件夹") }
        let ext = (node.name as NSString).pathExtension
        if let ut = UTType(filenameExtension: ext), let desc = ut.localizedDescription, !desc.isEmpty {
            return desc
        }
        return FileKindResolver.fallbackDescription(for: ext)
    }

    func windowWillClose(_ notification: Notification) {
        Self.openBrowsers.removeAll { $0 === self }
    }
}

// MARK: - 虚拟目录节点

private final class ArchiveVirtualNode {
    let name: String
    let path: String
    let isDirectory: Bool
    let size: Int64
    let modified: String
    var children: [ArchiveVirtualNode]

    init(name: String, path: String, isDirectory: Bool, size: Int64, modified: String, children: [ArchiveVirtualNode]) {
        self.name = name
        self.path = path
        self.isDirectory = isDirectory
        self.size = size
        self.modified = modified
        self.children = children
    }
}

// MARK: - 不拦截鼠标事件的表格单元格子视图

private final class ArchiveCellImageView: NSImageView {
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
}

private final class ArchiveCellTextField: NSTextField {
    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        isSelectable = false
        isEditable = false
        refusesFirstResponder = true
        isBordered = false
        drawsBackground = false
        backgroundColor = .clear
        font = .systemFont(ofSize: 13)
    }
    required init?(coder: NSCoder) { super.init(coder: coder) }
    convenience init(labelWithString stringValue: String) {
        self.init(frame: .zero)
        self.stringValue = stringValue
    }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
}
