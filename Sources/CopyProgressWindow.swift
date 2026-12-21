import AppKit

/// 文件复制/移动的线程安全状态：累计字节、暂停/取消标志。
/// 复制线程逐块写入前调用 shouldContinue（暂停时阻塞等待），每块写入后 add(bytes:)。
final class CopyProgressState {
    private let lock = NSCondition()
    private var _copied: Int64 = 0
    private var _paused = false
    private var _cancelled = false
    private var _currentFile: String = ""
    private var _currentIndex: Int = 0
    private var _currentIsFolder = false
    private var _itemStartBytes: Int64 = 0
    private var _itemTotalBytes: Int64 = 0

    var copied: Int64 {
        lock.lock(); defer { lock.unlock() }
        return _copied
    }

    var currentFile: (name: String, index: Int, isFolder: Bool) {
        lock.lock(); defer { lock.unlock() }
        return (_currentFile, _currentIndex, _currentIsFolder)
    }

    /// 当前项自己的进度：已写字节 / 该项总字节（文件夹按递归大小，与总量口径一致）
    var currentItem: (done: Int64, total: Int64) {
        lock.lock(); defer { lock.unlock() }
        return (max(0, _copied - _itemStartBytes), _itemTotalBytes)
    }

    /// 开始搬运某一项：顺手记下它的起点与总大小，用于「当前项」进度条
    func setCurrentFile(_ name: String, index: Int, total: Int64 = 0, folder: Bool = false) {
        lock.lock()
        _currentFile = name
        _currentIndex = index
        _currentIsFolder = folder
        _itemStartBytes = _copied
        _itemTotalBytes = total
        lock.unlock()
    }

    func add(_ bytes: Int64) {
        lock.lock(); _copied += bytes; lock.unlock()
    }

    var isPaused: Bool {
        lock.lock(); defer { lock.unlock() }
        return _paused
    }

    var isCancelled: Bool {
        lock.lock(); defer { lock.unlock() }
        return _cancelled
    }

    func setPaused(_ value: Bool) {
        lock.lock()
        _paused = value
        lock.broadcast()
        lock.unlock()
    }

    func togglePause() {
        setPaused(!isPaused)
    }

    func cancel() {
        lock.lock()
        _cancelled = true
        _paused = false
        lock.broadcast()
        lock.unlock()
    }

    /// 写块前调用：暂停时阻塞，直到继续或取消。返回 false 表示已取消，应中止复制。
    func waitIfPaused() -> Bool {
        lock.lock()
        while _paused && !_cancelled {
            lock.wait()
        }
        let cancelled = _cancelled
        lock.unlock()
        return !cancelled
    }
}

// MARK: - 视图小工具

/// 圆角底板：随外观切换动态颜色
private final class TintedBadgeView: NSView {
    var tint: NSColor = .controlAccentColor {
        didSet { needsDisplay = true }
    }

    override var wantsUpdateLayer: Bool { true }

    override func updateLayer() {
        guard let layer else { return }
        layer.cornerRadius = 11
        layer.cornerCurve = .continuous
        layer.backgroundColor = tint.withAlphaComponent(0.15).cgColor
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        needsDisplay = true
    }
}

/// 自绘进度条：圆角、无 AppKit 数值动画延迟，100% 一定铺满
private final class SlimProgressBar: NSView {
    var fraction: CGFloat = 0 {
        didSet { needsDisplay = true }
    }

    var tint: NSColor = .controlAccentColor {
        didSet { needsDisplay = true }
    }

    override func draw(_ dirtyRect: NSRect) {
        let height = bounds.height
        let radius = height / 2
        NSColor.labelColor.withAlphaComponent(0.12).setFill()
        NSBezierPath(roundedRect: bounds, xRadius: radius, yRadius: radius).fill()

        let clamped = min(max(fraction, 0), 1)
        guard clamped > 0 else { return }
        let width = max(bounds.width * clamped, height)
        let fillRect = NSRect(x: 0, y: 0, width: min(width, bounds.width), height: height)
        tint.setFill()
        NSBezierPath(roundedRect: fillRect, xRadius: radius, yRadius: radius).fill()
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        needsDisplay = true
    }
}

/// Esc 键等价于「取消」
private final class ProgressWindow: NSWindow {
    var onEscape: (() -> Void)?

    override func cancelOperation(_ sender: Any?) {
        onEscape?()
    }
}

// MARK: - 进度窗口

/// Windows 风格的复制/移动进度窗口。
/// 顶部图标 + 标题 + 大号百分比，中间进度条与速度/剩余时间，
/// 下方当前文件卡片，底部暂停/取消按钮。完成后（或取消后）自动关闭。
final class CopyProgressWindowController: NSWindowController, NSWindowDelegate {
    private let state: CopyProgressState
    private let totalBytes: Int64
    private let sourceName: String
    private let destinationName: String
    private let isMove: Bool
    private let itemCount: Int

    private let badgeView = TintedBadgeView()
    private let badgeIcon = NSImageView()
    private let titleLabel = NSTextField(labelWithString: "")
    private let subtitleLabel = NSTextField(labelWithString: "")
    private let percentLabel = NSTextField(labelWithString: "")
    private let progressBar = SlimProgressBar()
    private let metaLeftLabel = NSTextField(labelWithString: "")
    private let metaRightLabel = NSTextField(labelWithString: "")
    private let remainingLabel = NSTextField(labelWithString: "")
    private let itemBar = SlimProgressBar()
    private let itemIcon = NSImageView()
    private let itemNameLabel = NSTextField(labelWithString: "")
    private let itemBytesLabel = NSTextField(labelWithString: "")
    private let separator = NSBox()
    private let pauseButton = NSButton()
    private let cancelButton = NSButton()

    private var startTime: Date?
    private var lastBytes: Int64 = 0
    private var lastTime: Date?
    private var smoothedSpeed: Double = 0
    private var refreshTimer: Timer?
    private var closeTimer: Timer?

    private var isFinished = false
    private var isCancelling = false
    private var isClosed = false
    private var onCancel: (() -> Void)?

    /// 只有一项在搬的时候没有「还剩几项」可讲，窗口收矮一截
    private var showsItemDetail: Bool { itemCount > 1 }

    init(state: CopyProgressState, totalBytes: Int64, source: String, destination: String,
         move: Bool, itemCount: Int) {
        self.state = state
        self.totalBytes = totalBytes
        self.sourceName = source
        self.destinationName = destination
        self.isMove = move
        self.itemCount = itemCount

        let height: CGFloat = itemCount > 1 ? 250 : 176
        let window = ProgressWindow(contentRect: NSRect(x: 0, y: 0, width: 520, height: height),
                                    styleMask: [.titled, .closable],
                                    backing: .buffered, defer: false)
        window.title = L(move ? "移动文件" : "复制文件")
        window.isReleasedWhenClosed = false
        window.isMovableByWindowBackground = true
        super.init(window: window)
        window.delegate = self
        window.onEscape = { [weak self] in self?.handleEscape() }
        buildUI()
        startTime = Date()
        lastTime = startTime
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    deinit {
        refreshTimer?.invalidate()
        closeTimer?.invalidate()
    }

    func setCancelHandler(_ handler: @escaping () -> Void) {
        onCancel = handler
    }

    /// 居中显示并启动刷新定时器
    func show() {
        if let window {
            let screen = NSApp.keyWindow?.screen ?? NSScreen.main
            if let visible = screen?.visibleFrame {
                window.setFrameOrigin(NSPoint(x: visible.midX - window.frame.width / 2,
                                              y: visible.midY - window.frame.height / 2))
            } else {
                window.center()
            }
        }
        showWindow(nil)
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
        refreshTimer = Timer.scheduledTimer(withTimeInterval: 0.1, repeats: true) { [weak self] _ in
            self?.refresh()
        }
        refresh()
    }

    /// 复制结束：成功时先展示完成状态，随后自动关闭；失败/取消则很快关闭。
    func finish(success: Bool) {
        if Thread.isMainThread {
            applyFinish(success: success)
        } else {
            DispatchQueue.main.async { [weak self] in self?.applyFinish(success: success) }
        }
    }

    private func applyFinish(success: Bool) {
        guard !isClosed else { return }
        stopTimer()
        isFinished = true
        if success && !isCancelling {
            refreshProgress(fraction: 1)
            applyCompletedStyle()
            scheduleClose(after: 1.2)
        } else {
            isCancelling = true
            scheduleClose(after: 0.35)
        }
    }

    /// 立即关闭窗口（幂等）
    func closeWindow() {
        if Thread.isMainThread {
            performClose()
        } else {
            DispatchQueue.main.async { [weak self] in self?.performClose() }
        }
    }

    private func performClose() {
        guard !isClosed else { return }
        isClosed = true
        stopTimer()
        closeTimer?.invalidate()
        closeTimer = nil
        guard let window = self.window else { return }
        // 不用淡出动画：动画的 completion 走主队列，复制期间嵌套 runloop 里不会执行，
        // 窗口会一直留在屏幕上。直接关闭最稳。
        window.alphaValue = 1
        window.orderOut(nil)
        window.close()
    }

    /// 窗口左上角关闭按钮：等同于取消，避免复制在后台悄悄继续
    func windowShouldClose(_ sender: NSWindow) -> Bool {
        if !isFinished && !isCancelling && !isClosed {
            requestCancel()
        }
        return true
    }

    // MARK: - UI

    private func buildUI() {
        guard let root = window?.contentView else { return }

        // 图标底板
        badgeView.tint = .controlAccentColor
        root.addSubview(badgeView)

        badgeIcon.imageScaling = .scaleProportionallyUpOrDown
        badgeIcon.contentTintColor = .controlAccentColor
        badgeView.addSubview(badgeIcon)

        // 标题 / 副标题
        configure(titleLabel, text: "", size: 15, weight: .semibold, color: .labelColor)
        root.addSubview(titleLabel)

        configure(subtitleLabel, text: "", size: 12, weight: .regular, color: .secondaryLabelColor)
        root.addSubview(subtitleLabel)

        // 大号百分比（右对齐）
        percentLabel.font = .monospacedDigitSystemFont(ofSize: 30, weight: .semibold)
        percentLabel.textColor = .labelColor
        percentLabel.alignment = .right
        percentLabel.usesSingleLineMode = true
        root.addSubview(percentLabel)

        // 总进度条
        progressBar.fraction = 0
        root.addSubview(progressBar)

        // 速度（左）/ 剩余时间（右）
        configure(metaLeftLabel, text: "", size: 11, weight: .regular, color: .secondaryLabelColor)
        root.addSubview(metaLeftLabel)

        configure(metaRightLabel, text: "", size: 11, weight: .regular, color: .secondaryLabelColor)
        metaRightLabel.alignment = .right
        root.addSubview(metaRightLabel)

        // 还剩几项：只有一项在搬时不显示
        configure(remainingLabel, text: "", size: 11, weight: .regular, color: .secondaryLabelColor)
        remainingLabel.isHidden = !showsItemDetail
        root.addSubview(remainingLabel)

        // 当前项：自己的进度条 + 名字 + 已写/总大小
        itemBar.fraction = 0
        itemBar.isHidden = !showsItemDetail
        root.addSubview(itemBar)

        itemIcon.imageScaling = .scaleProportionallyUpOrDown
        itemIcon.contentTintColor = .secondaryLabelColor
        itemIcon.isHidden = !showsItemDetail
        root.addSubview(itemIcon)

        configure(itemNameLabel, text: "", size: 12, weight: .regular, color: .labelColor)
        itemNameLabel.lineBreakMode = .byTruncatingMiddle
        itemNameLabel.isHidden = !showsItemDetail
        root.addSubview(itemNameLabel)

        configure(itemBytesLabel, text: "", size: 11, weight: .regular, color: .secondaryLabelColor)
        itemBytesLabel.alignment = .right
        itemBytesLabel.isHidden = !showsItemDetail
        root.addSubview(itemBytesLabel)

        // 分割线
        separator.boxType = .separator
        root.addSubview(separator)

        // 按钮
        pauseButton.title = L("暂停")
        pauseButton.bezelStyle = .rounded
        pauseButton.controlSize = .regular
        pauseButton.target = self
        pauseButton.action = #selector(togglePause(_:))
        root.addSubview(pauseButton)

        cancelButton.title = L("取消")
        cancelButton.bezelStyle = .rounded
        cancelButton.controlSize = .regular
        cancelButton.target = self
        cancelButton.action = #selector(cancelTapped(_:))
        root.addSubview(cancelButton)

        layoutViews()

        // 初始文案
        titleLabel.stringValue = L(isMove ? "正在移动 \(itemCount) 个项目" : "正在复制 \(itemCount) 个项目")
        subtitleLabel.stringValue = L("从 \(sourceName) 到 \(destinationName)")
        badgeIcon.image = Self.symbol(isMove ? "arrow.right.square.fill" : "doc.on.doc.fill", size: 20)
        itemIcon.image = Self.symbol("doc.fill", size: 12)
        itemNameLabel.stringValue = L("正在准备…")
        remainingLabel.stringValue = showsItemDetail ? L("还剩 \(max(itemCount - 1, 0)) 项") : ""
        percentLabel.stringValue = "0%"
        refreshProgress(fraction: 0)
    }

    /// 全部视图的位置只在这里算；有「当前项」区时窗口高一截，没有时收矮
    private func layoutViews() {
        guard let root = window?.contentView else { return }
        let inset: CGFloat = 22
        let width = root.bounds.width
        let barWidth = width - inset * 2
        let top = root.bounds.height - 14
        let detail = showsItemDetail

        badgeView.frame = NSRect(x: inset, y: top - 40, width: 40, height: 40)
        badgeIcon.frame = NSRect(x: 9, y: 9, width: 22, height: 22)

        titleLabel.frame = NSRect(x: 76, y: top - 20, width: 300, height: 19)
        subtitleLabel.frame = NSRect(x: 76, y: top - 38, width: 300, height: 16)
        percentLabel.frame = NSRect(x: width - inset - 100, y: top - 38, width: 100, height: 38)

        progressBar.frame = NSRect(x: inset, y: top - 52, width: barWidth, height: 8)
        metaLeftLabel.frame = NSRect(x: inset, y: top - 75, width: 250, height: 15)
        metaRightLabel.frame = NSRect(x: width - inset - 250, y: top - 75, width: 250, height: 15)

        if detail {
            remainingLabel.frame = NSRect(x: inset, y: top - 97, width: 220, height: 15)
            itemBar.frame = NSRect(x: inset, y: top - 115, width: barWidth, height: 6)
            itemIcon.frame = NSRect(x: inset, y: top - 137, width: 14, height: 14)
            itemNameLabel.frame = NSRect(x: inset + 20, y: top - 139, width: 300, height: 17)
            itemBytesLabel.frame = NSRect(x: width - inset - 146, y: top - 138, width: 146, height: 16)
            separator.frame = NSRect(x: inset, y: top - 157, width: barWidth, height: 1)
        } else {
            separator.frame = NSRect(x: inset, y: top - 88, width: barWidth, height: 1)
        }

        pauseButton.frame = NSRect(x: width - inset - 168, y: 24, width: 80, height: 28)
        cancelButton.frame = NSRect(x: width - inset - 80, y: 24, width: 80, height: 28)
    }

    private func configure(_ field: NSTextField, text: String, size: CGFloat,
                           weight: NSFont.Weight, color: NSColor) {
        field.stringValue = text
        field.font = .systemFont(ofSize: size, weight: weight)
        field.textColor = color
        field.lineBreakMode = .byTruncatingTail
        field.usesSingleLineMode = true
        field.maximumNumberOfLines = 1
    }

    private static func symbol(_ name: String, size: CGFloat) -> NSImage? {
        let config = NSImage.SymbolConfiguration(pointSize: size, weight: .semibold)
        guard let image = NSImage(systemSymbolName: name, accessibilityDescription: nil)?
            .withSymbolConfiguration(config) else {
            return NSImage(named: NSImage.folderName)
        }
        image.isTemplate = true
        return image
    }

    // MARK: - 交互

    @objc private func togglePause(_ sender: NSButton) {
        state.togglePause()
        sender.title = state.isPaused ? L("继续") : L("暂停")
        if state.isPaused {
            metaLeftLabel.stringValue = L("已暂停")
        }
    }

    @objc private func cancelTapped(_ sender: NSButton) {
        if isFinished {
            closeWindow()
            return
        }
        requestCancel()
    }

    private func handleEscape() {
        if isFinished {
            closeWindow()
        } else {
            requestCancel()
        }
    }

    private func requestCancel() {
        guard !isClosed, !isFinished, !isCancelling else { return }
        isCancelling = true
        state.cancel()
        onCancel?()

        pauseButton.isHidden = true
        cancelButton.isEnabled = false
        titleLabel.stringValue = L("正在取消…")
        percentLabel.textColor = .secondaryLabelColor
        metaLeftLabel.stringValue = ""
        metaRightLabel.stringValue = ""
        remainingLabel.stringValue = ""
        itemNameLabel.stringValue = L("正在清理未完成的文件…")
        itemBytesLabel.stringValue = ""
        itemBar.fraction = 0
        badgeView.tint = .systemOrange
        badgeIcon.contentTintColor = .systemOrange

        // 取消后立即让窗口退出，复制线程在后台完成清理
        scheduleClose(after: 0.5)
    }

    // MARK: - 刷新

    private func stopTimer() {
        refreshTimer?.invalidate()
        refreshTimer = nil
    }

    private func scheduleClose(after delay: TimeInterval) {
        // 用主线程 Timer 而不是 main.asyncAfter：复制期间的嵌套 runloop 不派发主队列 block，
        // 但会触发 Timer，这样「取消 → 关窗」在复制线程还没退出时也能生效。
        closeTimer?.invalidate()
        // 强引用 self：copyItems 返回后控制器就没有别的持有者了，
        // 必须由定时器把它撑到窗口真正关闭（定时器触发或被取消后循环即解除）。
        closeTimer = Timer.scheduledTimer(withTimeInterval: delay, repeats: false) { [self] _ in
            closeWindow()
        }
    }

    private func refresh() {
        guard !isFinished, !isCancelling, !isClosed else { return }
        let bytes = state.copied
        let current = state.currentFile
        if !current.name.isEmpty {
            itemNameLabel.stringValue = current.name
            itemIcon.image = Self.symbol(current.isFolder ? "folder.fill" : "doc.fill", size: 12)
            itemIcon.contentTintColor = .secondaryLabelColor
            let position = min(current.index + 1, max(itemCount, 1))
            let left = max(itemCount - position, 0)
            remainingLabel.stringValue = left > 0 ? L("还剩 \(left) 项") : L("最后一项")
        }
        if showsItemDetail {
            let item = state.currentItem
            let itemFraction = item.total > 0 ? min(1.0, Double(item.done) / Double(item.total)) : 0
            itemBar.fraction = CGFloat(itemFraction)
            if item.total > 0 {
                itemBytesLabel.stringValue = L("\(Self.formatSize(item.done)) / \(Self.formatSize(item.total))")
            }
        }
        let total = max(totalBytes, 1)
        let fraction = min(1.0, Double(bytes) / Double(total))
        refreshProgress(fraction: fraction)
        updateSpeed(bytes: bytes)
    }

    private func refreshProgress(fraction: Double) {
        let clamped = min(max(fraction, 0), 1)
        let pct = Int((clamped * 100).rounded())
        progressBar.fraction = CGFloat(clamped)
        percentLabel.stringValue = "\(pct)%"
    }

    private func updateSpeed(bytes: Int64) {
        let now = Date()
        guard let last = lastTime, let start = startTime else { return }
        let dt = now.timeIntervalSince(last)
        if dt >= 0.2 {
            let db = Double(bytes - lastBytes)
            let instant = dt > 0 ? db / dt : 0
            smoothedSpeed = smoothedSpeed == 0 ? instant : smoothedSpeed * 0.6 + instant * 0.4
            lastBytes = bytes
            lastTime = now
        }
        let elapsed = max(now.timeIntervalSince(start), 0.001)
        if smoothedSpeed <= 0, elapsed > 0.5 {
            smoothedSpeed = Double(bytes) / elapsed
        }
        guard smoothedSpeed > 0 else { return }

        if state.isPaused {
            metaLeftLabel.stringValue = L("已暂停")
            metaRightLabel.stringValue = ""
            return
        }
        metaLeftLabel.stringValue = L("速度: \(Self.formatSpeed(smoothedSpeed))")
        let remaining = Double(max(0, totalBytes - bytes)) / smoothedSpeed
        metaRightLabel.stringValue = L("剩余时间: \(Self.formatTime(remaining))")
    }

    private func applyCompletedStyle() {
        badgeView.tint = .systemGreen
        badgeIcon.image = Self.symbol("checkmark.circle.fill", size: 20)
        badgeIcon.contentTintColor = .systemGreen
        titleLabel.stringValue = L(isMove ? "移动完成" : "复制完成")
        percentLabel.stringValue = "100%"
        progressBar.tint = .systemGreen
        progressBar.fraction = 1

        let elapsed = max(Date().timeIntervalSince(startTime ?? Date()), 0.001)
        let average = Double(totalBytes) / elapsed
        metaLeftLabel.stringValue = L("共 \(Self.formatSize(totalBytes))")
        metaRightLabel.stringValue = average > 0 ? L("平均 \(Self.formatSpeed(average))") : ""

        remainingLabel.stringValue = L("全部完成")
        itemNameLabel.stringValue = L("所有项目已完成")
        itemIcon.image = Self.symbol("checkmark.circle.fill", size: 12)
        itemIcon.contentTintColor = .systemGreen
        if showsItemDetail {
            itemBar.fraction = 1
            itemBar.tint = .systemGreen
            itemBytesLabel.stringValue = L("共 \(Self.formatSize(totalBytes))")
        }
        pauseButton.isHidden = true
        cancelButton.title = L("完成")
    }

    static func formatSize(_ bytes: Int64) -> String {
        let value = Double(bytes)
        if value >= 1024 * 1024 * 1024 {
            return String(format: "%.2f GB", value / (1024 * 1024 * 1024))
        } else if value >= 1024 * 1024 {
            return String(format: "%.1f MB", value / (1024 * 1024))
        } else if value >= 1024 {
            return String(format: "%.0f KB", value / 1024)
        }
        return String(format: "%.0f B", value)
    }

    // MARK: - 格式化

    static func formatSpeed(_ bytesPerSec: Double) -> String {
        if bytesPerSec >= 1024 * 1024 * 1024 {
            return String(format: "%.1f ", bytesPerSec / (1024 * 1024 * 1024)) + L("GB/秒")
        } else if bytesPerSec >= 1024 * 1024 {
            return String(format: "%.1f ", bytesPerSec / (1024 * 1024)) + L("MB/秒")
        } else if bytesPerSec >= 1024 {
            return String(format: "%.1f ", bytesPerSec / 1024) + L("KB/秒")
        }
        return String(format: "%.0f ", bytesPerSec) + L("字节/秒")
    }

    static func formatTime(_ seconds: Double) -> String {
        if seconds < 1 { return L("即将完成") }
        if seconds < 60 { return L("大约 \(Int(seconds)) 秒") }
        let mins = Int(seconds / 60)
        let secs = Int(seconds.truncatingRemainder(dividingBy: 60))
        return L("大约 \(mins) 分 \(secs) 秒")
    }
}
