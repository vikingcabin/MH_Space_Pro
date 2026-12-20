import AppKit

/// 查找范围：当前目录文件名 / 含子目录文件名 / 按内容（系统索引）
enum FindScope: Int {
    case currentFolder = 0
    case subfolders = 1
    case content = 2
}

/// 一条查找结果
struct FindHit {
    let url: URL
    let name: String
    /// 相对查找根目录的路径（根目录下的直接子项就是文件名本身）
    let relativePath: String
    let isDirectory: Bool
    let size: Int64
    let modified: Date?
    /// 命中类型：true 表示正文命中（系统索引给出），false 表示文件名命中
    let isContentHit: Bool
    /// 正文命中片段；系统没给出正文时为空
    let snippet: String?
}

// MARK: - 小控件

/// 查找面板的搜索框：Esc 直接收起面板
private final class FindSearchField: NSSearchField {
    var onCancel: (() -> Void)?
    override func cancelOperation(_ sender: Any?) {
        onCancel?()
    }
}

/// 结果表格：回车等同双击
private final class FindResultTable: NSTableView {
    var onCommitKey: (() -> Void)?
    override func keyDown(with event: NSEvent) {
        if event.keyCode == 36 || event.keyCode == 76 {
            onCommitKey?()
            return
        }
        super.keyDown(with: event)
    }
}

// MARK: - 查找窗口

/// 查找面板：一个窗口三种范围，结果列表可双击 / 回车跳转。
/// 扫描全部在后台队列，输入变化即取消上一轮；内容搜索走系统索引（Spotlight 元数据查询）。
final class FindWindowController: NSWindowController, NSTableViewDataSource, NSTableViewDelegate,
                                  NSSearchFieldDelegate, NSWindowDelegate {
    static let shared = FindWindowController()

    // 扫描边界：宁可给提示，也不让界面卡死
    private let maxDepth = 24
    private let maxResults = 3000
    private let maxSeconds: TimeInterval = 25

    private weak var sourcePane: PaneViewController?
    private var rootURL: URL?

    private let searchField = FindSearchField()
    private let scopeControl = NSSegmentedControl(labels: ["", "", ""], trackingMode: .selectOne, target: nil, action: nil)
    private let rootLabel = NSTextField(labelWithString: "")
    private let table = FindResultTable()
    private let scrollView = NSScrollView()
    private let statusLabel = NSTextField(wrappingLabelWithString: "")
    private let progress = NSProgressIndicator()
    private let stopButton = NSButton()

    private var hits: [FindHit] = []
    private var scanGeneration = 0
    private let scanQueue = DispatchQueue(label: "io.github.vikingcabin.mhspacepro.find", qos: .userInitiated)
    private let contentQueue = DispatchQueue(label: "io.github.vikingcabin.mhspacepro.find.index", qos: .userInitiated)
    private var contentProcess: Process?
    private var debounceTimer: Timer?
    private var isScanning = false

    private let nameColumn = NSUserInterfaceItemIdentifier("find.name")
    private let pathColumn = NSUserInterfaceItemIdentifier("find.path")
    private let snippetColumn = NSUserInterfaceItemIdentifier("find.snippet")
    private let sizeColumn = NSUserInterfaceItemIdentifier("find.size")
    private let dateColumn = NSUserInterfaceItemIdentifier("find.date")

    private static let sizeFormatter = ByteCountFormatter()
    private static let dateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy/MM/dd HH:mm"
        return formatter
    }()

    // MARK: 生命周期

    init() {
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 980, height: 580),
                              styleMask: [.titled, .closable, .resizable, .miniaturizable],
                              backing: .buffered, defer: false)
        window.title = L("查找")
        window.isReleasedWhenClosed = false
        window.minSize = NSSize(width: 760, height: 380)
        window.isMovableByWindowBackground = false
        super.init(window: window)
        window.delegate = self
        buildUI()
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    deinit {
        debounceTimer?.invalidate()
    }

    /// 打开面板：记录发起查找的窗格与它当前所在目录
    func present(sourcePane pane: PaneViewController) {
        sourcePane = pane
        rootURL = pane.currentURL
        rootLabel.stringValue = pane.currentURL.path
        if scopeControl.selectedSegment < 0 {
            scopeControl.selectedSegment = AppSettings.findScope
        }
        if let window {
            if !window.isVisible {
                let screen = pane.view.window?.screen ?? NSScreen.main
                if let visible = screen?.visibleFrame {
                    window.setFrameOrigin(NSPoint(x: visible.midX - window.frame.width / 2,
                                                  y: visible.midY - window.frame.height / 2))
                } else {
                    window.center()
                }
            }
        }
        showWindow(nil)
        window?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        window?.makeFirstResponder(searchField)
        if !searchField.stringValue.isEmpty {
            scheduleScan()
        } else {
            refreshStatusIdle()
        }
    }

    func windowWillClose(_ notification: Notification) {
        cancelActiveWork()
        restorePaneFocus()
    }

    /// 收起面板：停掉扫描、藏起来、把键盘焦点还给窗格
    private func dismissPanel() {
        cancelActiveWork()
        window?.orderOut(nil)
        restorePaneFocus()
    }

    /// 面板收起后把键盘焦点还给窗格窗口，否则输还在不可见的面板里
    private func restorePaneFocus() {
        guard let paneWindow = sourcePane?.view.window else { return }
        paneWindow.makeKeyAndOrderFront(nil)
    }

    // MARK: 界面

    private func buildUI() {
        guard let root = window?.contentView else { return }
        let width = root.bounds.width
        let height = root.bounds.height

        searchField.placeholderString = L("搜索名称或内容")
        searchField.font = NSFont.systemFont(ofSize: 13)
        searchField.delegate = self
        searchField.sendsSearchStringImmediately = false
        searchField.sendsWholeSearchString = false
        searchField.target = self
        searchField.action = #selector(searchFieldAction(_:))
        searchField.onCancel = { [weak self] in self?.dismissPanel() }
        searchField.frame = NSRect(x: 16, y: height - 48, width: max(220, width - 16 - 372 - 16), height: 28)
        searchField.autoresizingMask = [.width, .minYMargin]
        root.addSubview(searchField)

        scopeControl.segmentCount = 3
        for (index, title) in [L("当前目录"), L("含子目录"), L("按内容")].enumerated() {
            scopeControl.setLabel(title, forSegment: index)
            scopeControl.setWidth(max(84, CGFloat(title.count) * 15 + 24), forSegment: index)
        }
        scopeControl.selectedSegment = AppSettings.findScope
        scopeControl.target = self
        scopeControl.action = #selector(scopeChanged(_:))
        let scopeWidth = (0..<3).reduce(CGFloat(0)) { $0 + scopeControl.width(forSegment: $1) }
        scopeControl.frame = NSRect(x: width - scopeWidth - 16, y: height - 48, width: scopeWidth, height: 28)
        scopeControl.autoresizingMask = [.minXMargin, .minYMargin]
        root.addSubview(scopeControl)

        rootLabel.font = NSFont.systemFont(ofSize: 11)
        rootLabel.textColor = .secondaryLabelColor
        rootLabel.lineBreakMode = .byTruncatingHead
        rootLabel.frame = NSRect(x: 16, y: height - 70, width: width - 32, height: 16)
        rootLabel.autoresizingMask = [.width, .minYMargin]
        root.addSubview(rootLabel)

        // 结果表格
        table.dataSource = self
        table.delegate = self
        table.rowHeight = 21
        table.usesAlternatingRowBackgroundColors = true
        table.allowsMultipleSelection = false
        table.gridStyleMask = []
        table.headerView = NSTableHeaderView()
        table.target = self
        table.doubleAction = #selector(openSelectedHit)
        table.onCommitKey = { [weak self] in self?.openSelectedHit() }
        addColumn(nameColumn, title: L("名称"), width: 240)
        addColumn(pathColumn, title: L("相对路径"), width: 270)
        addColumn(snippetColumn, title: L("命中片段"), width: 230)
        addColumn(sizeColumn, title: L("大小"), width: 86)
        addColumn(dateColumn, title: L("修改日期"), width: 132)

        scrollView.frame = NSRect(x: 16, y: 54, width: width - 32, height: height - 142)
        scrollView.autoresizingMask = [.width, .height]
        scrollView.hasVerticalScroller = true
        scrollView.autohidesScrollers = true
        scrollView.borderType = .noBorder
        scrollView.drawsBackground = false
        scrollView.documentView = table
        root.addSubview(scrollView)

        progress.style = .bar
        progress.isIndeterminate = true
        progress.controlSize = .small
        progress.frame = NSRect(x: 16, y: 22, width: 120, height: 10)
        progress.isHidden = true
        root.addSubview(progress)

        statusLabel.font = NSFont.systemFont(ofSize: 11)
        statusLabel.textColor = .secondaryLabelColor
        statusLabel.maximumNumberOfLines = 2
        statusLabel.frame = NSRect(x: 16, y: 12, width: width - 16 - 96 - 16, height: 30)
        statusLabel.autoresizingMask = [.width]
        root.addSubview(statusLabel)

        stopButton.title = L("停止")
        stopButton.bezelStyle = .rounded
        stopButton.controlSize = .small
        stopButton.target = self
        stopButton.action = #selector(stopTapped)
        stopButton.frame = NSRect(x: width - 16 - 76, y: 14, width: 76, height: 24)
        stopButton.autoresizingMask = [.minXMargin]
        stopButton.isHidden = true
        root.addSubview(stopButton)
    }

    private func addColumn(_ identifier: NSUserInterfaceItemIdentifier, title: String, width: CGFloat) {
        let column = NSTableColumn(identifier: identifier)
        column.title = title
        column.width = width
        column.minWidth = 60
        table.addTableColumn(column)
    }

    // MARK: 用户操作

    @objc private func scopeChanged(_ sender: NSSegmentedControl) {
        AppSettings.findScope = max(0, min(2, sender.selectedSegment))
        scheduleScan()
    }

    @objc private func searchFieldAction(_ sender: NSSearchField) {
        scheduleScan()
    }

    func controlTextDidChange(_ obj: Notification) {
        scheduleScan()
    }

    /// 搜索框里的 Esc：收起面板（Esc 是从共享 field editor 上发过来的，走 cancelOperation 收不到）
    func control(_ control: NSControl, textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
        guard commandSelector == #selector(NSResponder.cancelOperation(_:)) else { return false }
        dismissPanel()
        return true
    }

    @objc private func stopTapped() {
        // cancelActiveWork 里会把 isScanning 置回 false，所以要先记住上一次的状态
        let wasScanning = isScanning
        cancelActiveWork()
        guard wasScanning else { return }
        statusLabel.textColor = .secondaryLabelColor
        statusLabel.stringValue = L("已停止，下面是停止前找到的 \(hits.count) 项")
    }

    @objc private func openSelectedHit() {
        let row = table.selectedRow
        guard row >= 0, row < hits.count else { return }
        reveal(hits[row])
    }

    /// 双击 / 回车：进入该项所在目录并选中它
    private func reveal(_ hit: FindHit) {
        guard let pane = sourcePane else { return }
        pane.revealInPane(hit.url)
        // 收起面板后要把焦点还给窗格窗口，否则键盘还留在不可见的面板上
        let paneWindow = pane.view.window
        window?.orderOut(nil)
        paneWindow?.makeKeyAndOrderFront(nil)
    }

    // MARK: 触发扫描（带防抖）

    private func scheduleScan() {
        debounceTimer?.invalidate()
        let query = searchField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let root = rootURL, !query.isEmpty else {
            cancelActiveWork()
            hits = []
            table.reloadData()
            refreshStatusIdle()
            return
        }
        debounceTimer = Timer.scheduledTimer(withTimeInterval: 0.25, repeats: false) { [weak self] _ in
            guard let self else { return }
            let scope = FindScope(rawValue: self.scopeControl.selectedSegment) ?? .currentFolder
            switch scope {
            case .currentFolder, .subfolders:
                self.startNameScan(query: query, root: root, recursive: scope == .subfolders)
            case .content:
                self.startContentSearch(query: query, root: root)
            }
        }
    }

    private func cancelActiveWork() {
        scanGeneration &+= 1
        if let process = contentProcess {
            contentProcess = nil
            if process.isRunning { process.terminate() }
        }
        setScanning(false)
    }

    private func resetResults() {
        hits = []
        table.reloadData()
    }

    private func setScanning(_ value: Bool) {
        isScanning = value
        stopButton.isHidden = !value
        progress.isHidden = !value
        if value {
            progress.startAnimation(nil)
        } else {
            progress.stopAnimation(nil)
        }
    }

    private func refreshStatusIdle() {
        statusLabel.textColor = .secondaryLabelColor
        if searchField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            statusLabel.stringValue = L("输入关键词开始查找；切换上面三个范围可改查找方式。")
        } else {
            statusLabel.stringValue = ""
        }
    }

    // MARK: 文件名扫描（当前目录 / 含子目录）

    private func startNameScan(query: String, root: URL, recursive: Bool) {
        cancelActiveWork()
        scanGeneration &+= 1
        let generation = scanGeneration
        resetResults()
        setScanning(true)
        statusLabel.textColor = .secondaryLabelColor
        statusLabel.stringValue = recursive ? L("正在扫描子目录…") : L("正在查找…")
        rootLabel.stringValue = root.path

        let started = Date()
        let depthLimit = maxDepth
        let resultLimit = maxResults
        let timeLimit = maxSeconds
        let lowered = query.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: .current)

        scanQueue.async { [weak self] in
            guard let self else { return }
            var buffer: [FindHit] = []
            var total = 0
            var scanned = 0
            var skipped = 0
            var symlinkSkipped = 0
            var depthLimited = false
            var truncated = false
            var timedOut = false
            var lastFlush = Date()

            func stillCurrent() -> Bool { generation == self.scanGeneration }

            func makeHit(_ url: URL) -> FindHit? {
                let values = try? url.resourceValues(forKeys: [.isDirectoryKey, .fileSizeKey,
                                                              .contentModificationDateKey, .isSymbolicLinkKey])
                if values?.isSymbolicLink == true {
                    symlinkSkipped += 1
                    return nil
                }
                let isDirectory = values?.isDirectory ?? false
                let relative = Self.relativePath(of: url.path, under: root)
                return FindHit(url: url,
                               name: url.lastPathComponent,
                               relativePath: relative.isEmpty ? url.lastPathComponent : relative,
                               isDirectory: isDirectory,
                               size: Int64(values?.fileSize ?? 0),
                               modified: values?.contentModificationDate,
                               isContentHit: false,
                               snippet: nil)
            }

            func flush(force: Bool) {
                guard force || buffer.count >= 40 || Date().timeIntervalSince(lastFlush) >= 0.12 else { return }
                let batch = buffer
                buffer.removeAll()
                lastFlush = Date()
                guard !batch.isEmpty else { return }
                DispatchQueue.main.async {
                    guard generation == self.scanGeneration else { return }
                    self.appendHits(batch)
                }
            }

            if recursive {
                var options: FileManager.DirectoryEnumerationOptions = [.skipsHiddenFiles, .skipsPackageDescendants]
                options.insert(.producesRelativePathURLs)
                let enumerator = FileManager.default.enumerator(at: root,
                                                               includingPropertiesForKeys: [.isDirectoryKey, .fileSizeKey,
                                                                                            .contentModificationDateKey,
                                                                                            .isSymbolicLinkKey],
                                                               options: options,
                                                               errorHandler: { _, _ in
                    // 无权限目录：静默跳过，最后统一提示数量
                    skipped += 1
                    return true
                })
                while let url = enumerator?.nextObject() as? URL {
                    if !stillCurrent() { return }
                    scanned += 1
                    if scanned % 32 == 0 && Date().timeIntervalSince(started) > timeLimit {
                        timedOut = true
                        break
                    }
                    let depth = enumerator?.level ?? 1
                    if depth > depthLimit {
                        depthLimited = true
                        enumerator?.skipDescendants()
                        continue
                    }
                    let name = url.lastPathComponent
                    guard name.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: .current).contains(lowered) else { continue }
                    guard let hit = makeHit(url) else { continue }
                    buffer.append(hit)
                    total += 1
                    if total >= resultLimit { truncated = true; break }
                    flush(force: false)
                }
            } else {
                let contents = (try? FileManager.default.contentsOfDirectory(
                    at: root,
                    includingPropertiesForKeys: [.isDirectoryKey, .fileSizeKey, .contentModificationDateKey, .isSymbolicLinkKey],
                    options: [.skipsHiddenFiles])) ?? []
                for url in contents {
                    if !stillCurrent() { return }
                    scanned += 1
                    let name = url.lastPathComponent
                    guard name.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: .current).contains(lowered) else { continue }
                    guard let hit = makeHit(url) else { continue }
                    buffer.append(hit)
                    total += 1
                    if total >= resultLimit { truncated = true; break }
                    flush(force: false)
                }
            }

            flush(force: true)
            let cancelled = !stillCurrent()
            guard !cancelled else { return }
            let elapsed = Date().timeIntervalSince(started)
            DispatchQueue.main.async {
                guard generation == self.scanGeneration else { return }
                self.setScanning(false)
                self.finishNameScan(total: total, scanned: scanned, skipped: skipped, symlinkSkipped: symlinkSkipped,
                                    timedOut: timedOut, truncated: truncated, depthLimited: depthLimited,
                                    elapsed: elapsed)
            }
        }
    }

    private func appendHits(_ batch: [FindHit]) {
        hits.append(contentsOf: batch)
        hits.sort { lhs, rhs in
            if lhs.isDirectory != rhs.isDirectory { return lhs.isDirectory }
            return NameSort.less(lhs.relativePath, rhs.relativePath)
        }
        table.reloadData()
        if table.selectedRow < 0, !hits.isEmpty {
            table.selectRowIndexes(IndexSet(integer: 0), byExtendingSelection: false)
        }
        statusLabel.textColor = .secondaryLabelColor
        statusLabel.stringValue = L("已找到 \(hits.count) 项…")
    }

    private func finishNameScan(total: Int, scanned: Int, skipped: Int, symlinkSkipped: Int,
                                timedOut: Bool, truncated: Bool, depthLimited: Bool, elapsed: TimeInterval) {
        var parts: [String] = [L("完成 · 找到 \(total) 项")]
        if skipped > 0 {
            parts.append(L("跳过 \(skipped) 个无权限目录"))
        }
        if symlinkSkipped > 0 {
            parts.append(L("跳过 \(symlinkSkipped) 个符号链接"))
        }
        if depthLimited {
            parts.append(L("已达到 \(maxDepth) 层深度上限，更深的内容未扫"))
        }
        if truncated {
            parts.append(L("结果超过 \(maxResults) 项已截断，请加长关键词"))
        }
        if timedOut {
            parts.append(L("超过 \(Int(maxSeconds)) 秒已停止，结果可能不完整"))
        }
        statusLabel.textColor = (timedOut || truncated) ? .systemOrange : .secondaryLabelColor
        statusLabel.stringValue = parts.joined(separator: " · ")
    }

    // MARK: 内容搜索（系统索引）

    /// 内容搜索走 /usr/bin/mdfind，它是 Spotlight 索引的查询前端，读的是系统索引，不扫盘。
    /// 为什么不用 NSMetadataQuery 的谓词：正文属性没有落库（mdls 读 kMDItemTextContent 是 null），
    /// 谓词里对正文写 LIKE 或 CONTAINS 一律搜索不到；索引真正支持的是裸词匹配，中文按词切分，
    /// 这一点用 mdfind 实测过，所以这里直接把裸词交给系统。
    private func startContentSearch(query: String, root: URL) {
        cancelActiveWork()
        scanGeneration &+= 1
        let generation = scanGeneration
        resetResults()
        rootLabel.stringValue = root.path
        setScanning(true)
        statusLabel.textColor = .secondaryLabelColor
        statusLabel.stringValue = L("正在通过系统索引搜索…")

        let volumeURL = Self.volumeRoot(of: root)
        // mdutil 要起子进程，放后台判定，别占主线程
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let indexed = Self.isVolumeIndexed(volumeURL)
            DispatchQueue.main.async {
                guard let self, generation == self.scanGeneration else { return }
                guard indexed else {
                    self.showIndexUnavailable()
                    return
                }
                self.runMdfind(query: query, root: root, generation: generation)
            }
        }
    }

    private func runMdfind(query: String, root: URL, generation: Int) {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/mdfind")
        // -0：结果之间用 NUL 分隔，文件名里有换行也不会切错
        process.arguments = ["-0", "-onlyin", root.path, query]
        let pipe = Pipe()
        process.standardOutput = pipe
        // stderr 直接丢进 null：如果塞进 Pipe 又不读，mdfind 的解析器日志会把管道写满而卡死
        process.standardError = FileHandle.nullDevice
        contentProcess = process
        do {
            try process.run()
        } catch {
            contentProcess = nil
            setScanning(false)
            statusLabel.textColor = .systemOrange
            statusLabel.stringValue = L("系统索引查询启动失败。") + "\n" + L("可以切到「含子目录」按文件名搜索。")
            return
        }

        contentQueue.async { [weak self] in
            guard let self else { return }
            let handle = pipe.fileHandleForReading
            var pending = Data()
            var seen = Set<String>()
            var produced = 0

            func emit(_ paths: [String]) {
                guard !paths.isEmpty else { return }
                var batch: [FindHit] = []
                for path in paths {
                    if generation != self.scanGeneration { return }
                    if produced + batch.count >= self.maxResults { break }
                    if !seen.insert(path).inserted { continue }
                    let url = URL(fileURLWithPath: path)
                    let values = try? url.resourceValues(forKeys: [.isDirectoryKey, .fileSizeKey,
                                                                   .contentModificationDateKey])
                    let isDirectory = values?.isDirectory ?? false
                    let name = url.lastPathComponent
                    let nameHit = name.range(of: query, options: [.caseInsensitive, .diacriticInsensitive]) != nil
                    // 名字里没有关键词却出现在结果里，说明是正文命中；片段自己读前一小块，能读不到就不显示
                    var snippet: String?
                    if !nameHit, !isDirectory {
                        snippet = Self.snippetFromFile(at: url, query: query)
                    }
                    let relative = Self.relativePath(of: path, under: root)
                    batch.append(FindHit(url: url,
                                         name: name,
                                         relativePath: relative.isEmpty ? name : relative,
                                         isDirectory: isDirectory,
                                         size: Int64(values?.fileSize ?? 0),
                                         modified: values?.contentModificationDate,
                                         isContentHit: !nameHit,
                                         snippet: snippet))
                }
                guard !batch.isEmpty else { return }
                produced += batch.count
                DispatchQueue.main.async {
                    guard generation == self.scanGeneration else { return }
                    self.appendHits(batch)
                }
            }

            // 阻塞式读管道：mdfind 边查边吐，这里边收边攒，界面不用等全查完
            while true {
                let chunk = handle.availableData
                if chunk.isEmpty { break }
                pending.append(chunk)
                var paths: [String] = []
                while let index = pending.firstIndex(of: 0) {
                    let slice = pending[pending.startIndex..<index]
                    pending.removeSubrange(pending.startIndex...index)
                    if let path = String(data: slice, encoding: .utf8), !path.isEmpty {
                        paths.append(path)
                    }
                }
                emit(paths)
            }
            DispatchQueue.main.async {
                guard generation == self.scanGeneration else { return }
                self.contentProcess = nil
                self.setScanning(false)
                self.finishContentSearch()
            }
        }
    }

    /// 正文命中片段：只读前 256 KB，够取上下文就行，避免把大文件整块读进内存
    private static func snippetFromFile(at url: URL, query: String) -> String? {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return nil }
        defer { try? handle.close() }
        guard let data = try? handle.read(upToCount: 256 * 1024), !data.isEmpty else { return nil }
        let text = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .isoLatin1)
        guard let text,
              let range = text.range(of: query, options: [.caseInsensitive, .diacriticInsensitive]) else {
            return nil
        }
        return snippet(around: range, in: text)
    }

    private func finishContentSearch() {
        if hits.isEmpty {
            statusLabel.textColor = .secondaryLabelColor
            statusLabel.stringValue = L("系统索引没有返回匹配项；可以切到「含子目录」按文件名再找一次。")
        } else {
            let contentCount = hits.filter { $0.isContentHit }.count
            statusLabel.textColor = .secondaryLabelColor
            statusLabel.stringValue = L("完成 · 找到 \(hits.count) 项，其中正文命中 \(contentCount) 项")
        }
    }

    private func showIndexUnavailable() {
        setScanning(false)
        resetResults()
        statusLabel.textColor = .systemOrange
        statusLabel.stringValue = L("该磁盘未建立系统索引，内容搜索不可用。") + "\n" + L("可以切到「含子目录」按文件名搜索。")
    }

    /// 拿一段命中位置的上下文，过长的正文只截一小块
    private static func snippet(around range: Range<String.Index>, in text: String) -> String {
        let lower = text.index(range.lowerBound, offsetBy: -60, limitedBy: text.startIndex) ?? text.startIndex
        let upper = text.index(range.upperBound, offsetBy: 90, limitedBy: text.endIndex) ?? text.endIndex
        var piece = String(text[lower..<upper])
        piece = piece.replacingOccurrences(of: "\n", with: " ")
        piece = piece.replacingOccurrences(of: "\r", with: " ")
        while piece.contains("  ") { piece = piece.replacingOccurrences(of: "  ", with: " ") }
        piece = piece.trimmingCharacters(in: .whitespaces)
        if lower > text.startIndex { piece = "…" + piece }
        if upper < text.endIndex { piece += "…" }
        return piece
    }

    /// 相对路径：/tmp 与 /private/tmp 这类别名要同时认，否则会退化成绝对路径
    private static func relativePath(of path: String, under root: URL) -> String {
        var prefixes = [root.path, root.resolvingSymlinksInPath().path, root.standardizedFileURL.path]
        if root.path.hasPrefix("/tmp/") {
            prefixes.append("/private" + root.path)
        }
        for prefix in prefixes where !prefix.isEmpty {
            if path == prefix { return root.lastPathComponent }
            if path.hasPrefix(prefix + "/") {
                return String(path.dropFirst(prefix.count + 1))
            }
        }
        return (path as NSString).lastPathComponent
    }

    /// 卷根：/Volumes/1T/a/b → /Volumes/1T，本地盘 → /
    /// 不能靠逐级上溯到「parent == /」，那样 /Volumes/FINDNOIDX 会被上溯成 /，
    /// 于是拿根卷的索引状态去判外接盘，未索引卷会被误判成已索引。直接跟挂载点最长前缀匹配。
    private static func volumeRoot(of url: URL) -> URL {
        let target = url.standardizedFileURL.path
        let volumes = FileManager.default.mountedVolumeURLs(includingResourceValuesForKeys: nil,
                                                           options: [.skipHiddenVolumes]) ?? []
        var best: URL?
        for volume in volumes {
            let path = volume.standardizedFileURL.path
            let matched = path == "/" ? target.hasPrefix("/") : (target == path || target.hasPrefix(path + "/"))
            guard matched else { continue }
            if let current = best, current.standardizedFileURL.path.count >= path.count { continue }
            best = volume
        }
        return best ?? url.standardizedFileURL
    }

    /// 目标卷是否建立了系统索引：读 mdutil 的状态，读不到（外接盘 / NAS 常见）一律当作未索引
    private static func isVolumeIndexed(_ volumeURL: URL) -> Bool {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/mdutil")
        process.arguments = ["-s", volumeURL.path]
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = pipe
        do {
            try process.run()
        } catch {
            return false
        }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        let output = String(data: data, encoding: .utf8) ?? ""
        if output.contains("Indexing enabled") { return true }
        return false
    }

    // MARK: 表格

    func numberOfRows(in tableView: NSTableView) -> Int { hits.count }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        guard let identifier = tableColumn?.identifier, row < hits.count else { return nil }
        let hit = hits[row]
        let cell = NSTableCellView()
        let field = NSTextField(labelWithString: "")
        field.font = NSFont.systemFont(ofSize: 12)
        field.lineBreakMode = .byTruncatingMiddle
        field.frame = NSRect(x: 2, y: 2, width: (tableColumn?.width ?? 100) - 6, height: 17)
        field.autoresizingMask = [.width]
        cell.addSubview(field)
        cell.textField = field
        cell.toolTip = hit.url.path

        switch identifier {
        case nameColumn:
            field.stringValue = hit.name
            if hit.isDirectory { field.textColor = .labelColor }
        case pathColumn:
            field.stringValue = hit.relativePath
            field.textColor = .secondaryLabelColor
        case snippetColumn:
            if hit.isContentHit {
                field.stringValue = hit.snippet ?? L("正文命中")
                field.textColor = .secondaryLabelColor
                cell.toolTip = hit.snippet
            } else {
                field.stringValue = L("文件名命中")
                field.textColor = .tertiaryLabelColor
            }
        case sizeColumn:
            field.stringValue = hit.isDirectory ? "--" : Self.sizeFormatter.string(fromByteCount: hit.size)
            field.textColor = .secondaryLabelColor
            field.alignment = .right
        case dateColumn:
            field.stringValue = hit.modified.map { Self.dateFormatter.string(from: $0) } ?? "--"
            field.textColor = .secondaryLabelColor
        default:
            field.stringValue = ""
        }
        return cell
    }

    func tableViewSelectionDidChange(_ notification: Notification) {
        // 选中只用于回车 / 双击，不必额外处理
    }
}
