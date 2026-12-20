import AppKit

/// 预览区顶部的拖动条：按住上下拖动即可调整预览区高度
final class PreviewResizeGrip: NSView {
    /// 按下时回调，用于记录起始高度
    var onDragBegan: (() -> Void)?
    /// 拖动中回调，参数为相对按下位置的垂直位移（向上为正，单位 pt）
    var onDragMoved: ((CGFloat) -> Void)?
    /// 松开时回调，用于把最终高度写回偏好
    var onDragEnded: (() -> Void)?

    private var startWindowY: CGFloat = 0

    override func resetCursorRects() {
        addCursorRect(bounds, cursor: .resizeUpDown)
    }

    override func mouseDown(with event: NSEvent) {
        startWindowY = event.locationInWindow.y
        onDragBegan?()
    }

    override func mouseDragged(with event: NSEvent) {
        onDragMoved?(event.locationInWindow.y - startWindowY)
    }

    override func mouseUp(with event: NSEvent) {
        onDragEnded?()
    }
}

/// 侧栏左下角的迷你预览区：固定高度、可收起，不参与文件列表的滚动与挤压。
final class PreviewPanelView: NSView {
    /// 展开时的默认高度（100% 缩放下的 pt）
    static let defaultExpandedHeight: CGFloat = 372
    /// 展开时允许的最小高度（100% 缩放下的 pt）
    static let minimumExpandedHeight: CGFloat = 160

    /// 展开 / 收起状态变化时回调（侧栏据此重排并写偏好）
    var onToggleExpanded: ((Bool) -> Void)?
    /// 拖动结束后回调，参数为新的展开高度（100% 缩放下的 pt）
    var onHeightCommitted: ((CGFloat) -> Void)?
    /// 当前窗口剩余空间允许的最大高度，由侧栏每次布局时写入
    var maximumPreferredHeight: CGFloat = .greatestFiniteMagnitude

    private(set) var isExpanded = true

    private let resizeGrip = PreviewResizeGrip()
    /// 拖动过程中的临时高度（100% 缩放下的 pt），松开后清空
    private var liveBaseHeight: CGFloat?
    /// 拖动开始时的高度（100% 缩放下的 pt）
    private var dragStartBaseHeight: CGFloat?
    /// 上一次请求缩略图用的最大像素边长
    private var requestedPixels: Int = 0

    private let titleLabel = NSTextField(labelWithString: L("预览"))
    private let toggleButton = NSButton()
    private let thumbBox = NSView()
    private let thumbView = NSImageView()
    private let nameLabel = NSTextField(labelWithString: "")
    private let metaLabel = NSTextField(labelWithString: "")
    private let detailLabel = NSTextField(labelWithString: "")
    private let textLabel = NSTextField(labelWithString: "")
    private let emptyLabel = NSTextField(labelWithString: L("未选择文件"))
    private var observer: AppearanceObserverView?

    private var urls: [URL] = []
    private var snapshot: PreviewSnapshot?
    private var isLoading = false

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        layer?.masksToBounds = true

        titleLabel.font = NSFont.systemFont(ofSize: 11 * AppSettings.uiScale, weight: .semibold)
        titleLabel.textColor = .secondaryLabelColor
        addSubview(titleLabel)

        toggleButton.bezelStyle = .inline
        toggleButton.isBordered = false
        toggleButton.imagePosition = .imageOnly
        toggleButton.target = self
        toggleButton.action = #selector(toggleTapped)
        toggleButton.toolTip = L("收起预览")
        addSubview(toggleButton)

        thumbBox.wantsLayer = true
        thumbBox.layer?.cornerRadius = 6
        thumbBox.layer?.masksToBounds = true
        addSubview(thumbBox)

        thumbView.imageScaling = .scaleProportionallyUpOrDown
        thumbView.imageAlignment = .alignCenter
        thumbBox.addSubview(thumbView)

        nameLabel.font = NSFont.systemFont(ofSize: 11.5 * AppSettings.uiScale, weight: .semibold)
        nameLabel.lineBreakMode = .byTruncatingMiddle
        nameLabel.maximumNumberOfLines = 1
        addSubview(nameLabel)

        metaLabel.font = NSFont.systemFont(ofSize: 10 * AppSettings.uiScale)
        metaLabel.textColor = .secondaryLabelColor
        metaLabel.lineBreakMode = .byTruncatingTail
        addSubview(metaLabel)

        detailLabel.font = NSFont.systemFont(ofSize: 10 * AppSettings.uiScale)
        detailLabel.textColor = .secondaryLabelColor
        detailLabel.maximumNumberOfLines = 3
        detailLabel.lineBreakMode = .byTruncatingTail
        detailLabel.cell?.wraps = true
        addSubview(detailLabel)

        textLabel.font = NSFont.monospacedSystemFont(ofSize: 9.5 * AppSettings.uiScale, weight: .regular)
        textLabel.textColor = .tertiaryLabelColor
        textLabel.maximumNumberOfLines = 2
        textLabel.lineBreakMode = .byTruncatingTail
        textLabel.cell?.wraps = true
        addSubview(textLabel)

        emptyLabel.font = NSFont.systemFont(ofSize: 10.5 * AppSettings.uiScale)
        emptyLabel.textColor = .tertiaryLabelColor
        emptyLabel.alignment = .center
        addSubview(emptyLabel)

        // 顶部拖动条：上下拖动调整预览区高度，松手后记住
        resizeGrip.onDragBegan = { [weak self] in
            guard let self else { return }
            self.dragStartBaseHeight = self.bounds.height / self.scale
        }
        resizeGrip.onDragMoved = { [weak self] delta in
            guard let self, let start = self.dragStartBaseHeight else { return }
            let maxBase = max(Self.minimumExpandedHeight, self.maximumPreferredHeight / self.scale)
            let value = min(max(start + delta / self.scale, Self.minimumExpandedHeight), maxBase)
            self.liveBaseHeight = value
            self.needsLayout = true
            self.superview?.needsLayout = true
        }
        resizeGrip.onDragEnded = { [weak self] in
            guard let self else { return }
            if let value = self.liveBaseHeight {
                self.onHeightCommitted?(value)
            }
            self.liveBaseHeight = nil
            self.dragStartBaseHeight = nil
            self.needsLayout = true
            self.superview?.needsLayout = true
        }
        addSubview(resizeGrip)

        installAppearanceObserver()
        applyExpandedState()
        refreshColors()
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    // MARK: - 尺寸

    private var scale: CGFloat { AppSettings.uiScale }

    /// 展开时的固定高度：内容再多也不长，保证文件列表不被挤压。
    /// 取用户拖动记住的高度，没有则用默认高度，并夹在「最小高度」与当前可用空间之间。
    var preferredHeight: CGFloat {
        guard isExpanded else { return 26 * scale }
        let stored = AppSettings.previewPanelHeight
        let base = liveBaseHeight ?? (stored > 0 ? stored : Self.defaultExpandedHeight)
        let minimum = Self.minimumExpandedHeight * scale
        let maximum = max(minimum, maximumPreferredHeight)
        return min(max(base * scale, minimum), maximum)
    }

    // MARK: - 状态

    func setExpanded(_ expanded: Bool, notify: Bool) {
        guard expanded != isExpanded else { return }
        isExpanded = expanded
        applyExpandedState()
        needsLayout = true
        superview?.needsLayout = true
        if notify { onToggleExpanded?(expanded) }
        if expanded { reload() }
    }

    func applyScale() {
        titleLabel.font = NSFont.systemFont(ofSize: 11 * scale, weight: .semibold)
        nameLabel.font = NSFont.systemFont(ofSize: 11.5 * scale, weight: .semibold)
        metaLabel.font = NSFont.systemFont(ofSize: 10 * scale)
        detailLabel.font = NSFont.systemFont(ofSize: 10 * scale)
        textLabel.font = NSFont.monospacedSystemFont(ofSize: 9.5 * scale, weight: .regular)
        emptyLabel.font = NSFont.systemFont(ofSize: 10.5 * scale)
        needsLayout = true
        superview?.needsLayout = true
    }

    func refreshColors() {
        applyLayerBackground(NSColor.controlBackgroundColor, alpha: 0.92)
        applyLayerBorder(NSColor.separatorColor)
        layer?.borderWidth = 1
        thumbBox.applyLayerBackground(NSColor.textBackgroundColor, alpha: 0.5)
        thumbBox.applyLayerBorder(NSColor.separatorColor, alpha: 0.6)
        thumbBox.layer?.borderWidth = 1
        needsDisplay = true
    }

    /// 选中项变化：多选时只报数量，单选时异步读预览
    func update(urls selected: [URL]) {
        urls = selected
        guard isExpanded else { return }
        reload()
    }

    func clear() {
        urls = []
        FilePreviewLoader.shared.cancel()
        snapshot = nil
        isLoading = false
        applySnapshot()
    }

    private func reload() {
        guard isExpanded else { return }
        guard let first = urls.first else {
            FilePreviewLoader.shared.cancel()
            snapshot = nil
            isLoading = false
            applyEmpty(L("未选择文件"))
            return
        }
        if urls.count > 1 {
            FilePreviewLoader.shared.cancel()
            snapshot = nil
            isLoading = false
            applyMultiSelection()
            return
        }
        isLoading = true
        snapshot = nil
        applyEmpty(L("读取中…"))
        let pixels = thumbnailPixelTarget()
        requestedPixels = pixels
        FilePreviewLoader.shared.load(url: first, scale: scale, pixels: pixels) { [weak self] result in
            guard let self else { return }
            // 最后一道保险：回来的结果必须还是当前选中的那个文件
            guard self.urls.first == result?.url else { return }
            self.isLoading = false
            self.snapshot = result
            self.applySnapshot()
        }
    }

    /// 缩略图需要的最大像素边长：跟随缩略图框的实际尺寸与屏幕缩放
    private func thumbnailPixelTarget() -> Int {
        let backing = window?.backingScaleFactor ?? 2
        let side = max(thumbBox.bounds.width, thumbBox.bounds.height)
        if side < 8 { return max(64, Int(320 * scale)) }
        return max(64, Int(side * backing))
    }

    /// 尺寸变化后按新尺寸重取缩略图：保留当前画面，读到再替换，避免闪烁
    private func reloadForNewSize() {
        guard isExpanded, urls.count == 1, let first = urls.first, !isLoading else { return }
        let pixels = thumbnailPixelTarget()
        requestedPixels = pixels
        FilePreviewLoader.shared.load(url: first, scale: scale, pixels: pixels) { [weak self] result in
            guard let self else { return }
            guard self.urls.first == result?.url else { return }
            self.isLoading = false
            self.snapshot = result
            self.applySnapshot()
        }
    }

    private func applyMultiSelection() {
        thumbView.image = nil
        thumbBox.isHidden = true
        emptyLabel.stringValue = L("已选择 \(urls.count) 项")
        emptyLabel.isHidden = false
        nameLabel.isHidden = true
        metaLabel.isHidden = true
        detailLabel.isHidden = true
        textLabel.isHidden = true
        needsLayout = true
    }

    private func applyEmpty(_ text: String) {
        thumbView.image = nil
        thumbBox.isHidden = true
        emptyLabel.stringValue = text
        emptyLabel.isHidden = false
        nameLabel.isHidden = true
        metaLabel.isHidden = true
        detailLabel.isHidden = true
        textLabel.isHidden = true
        needsLayout = true
    }

    private func applySnapshot() {
        guard let snapshot else {
            applyEmpty(L("未选择文件"))
            return
        }
        emptyLabel.isHidden = true
        nameLabel.isHidden = false
        metaLabel.isHidden = false

        nameLabel.stringValue = snapshot.displayName
        var meta = snapshot.kindText
        if !snapshot.sizeText.isEmpty { meta += " · " + snapshot.sizeText }
        meta += " · " + snapshot.modifiedText
        metaLabel.stringValue = meta

        let details = snapshot.details.map { "\($0.label)：\($0.value)" }.joined(separator: "  ·  ")
        detailLabel.stringValue = details
        detailLabel.isHidden = details.isEmpty

        if snapshot.textLines.isEmpty {
            textLabel.isHidden = true
            textLabel.stringValue = ""
        } else {
            textLabel.isHidden = false
            textLabel.stringValue = snapshot.textLines.joined(separator: "\n")
        }

        if let thumbnail = snapshot.thumbnail {
            thumbView.image = thumbnail
            thumbBox.isHidden = false
        } else {
            thumbView.image = nil
            thumbBox.isHidden = true
        }

        if let note = snapshot.note, !note.isEmpty {
            metaLabel.stringValue = meta + " · " + note
        }
        needsLayout = true
    }

    // MARK: - 交互

    @objc private func toggleTapped() {
        setExpanded(!isExpanded, notify: true)
    }

    private func applyExpandedState() {
        let name = isExpanded ? "chevron.down" : "chevron.up"
        toggleButton.image = NSImage(systemSymbolName: name, accessibilityDescription: isExpanded ? L("收起预览") : L("展开预览"))
        toggleButton.toolTip = isExpanded ? L("收起预览") : L("展开预览")
        let showContent = isExpanded
        [thumbBox, nameLabel, metaLabel, detailLabel, textLabel, emptyLabel].forEach { $0.isHidden = !showContent }
        if showContent { applySnapshot() }
        needsLayout = true
    }

    private func installAppearanceObserver() {
        let observer = AppearanceObserverView(frame: .zero)
        observer.onChange = { [weak self] in self?.refreshColors() }
        addSubview(observer)
        self.observer = observer
    }

    // MARK: - 布局

    override func layout() {
        super.layout()
        let width = bounds.width
        let height = bounds.height
        let padding: CGFloat = 10
        guard isExpanded else {
            resizeGrip.isHidden = true
            titleLabel.frame = NSRect(x: padding, y: (height - 16 * scale) / 2, width: width - 40 * scale, height: 16 * scale)
            toggleButton.frame = NSRect(x: width - 28 * scale, y: (height - 18 * scale) / 2, width: 18 * scale, height: 18 * scale)
            return
        }

        resizeGrip.isHidden = false
        resizeGrip.frame = NSRect(x: 0, y: height - 8, width: width, height: 8)

        let headerHeight = 20 * scale
        let nameHeight = 17 * scale
        let metaHeight = 14 * scale
        let detailHeight = 42 * scale
        let textHeight = 32 * scale
        let gapSmall = 3 * scale
        let gapMid = 4 * scale
        let gapBig = 8 * scale

        var y = height - padding - headerHeight
        titleLabel.frame = NSRect(x: padding, y: y + 1, width: width - 40 * scale, height: headerHeight - 2)
        toggleButton.frame = NSRect(x: width - padding - 18 * scale, y: y, width: 18 * scale, height: headerHeight)

        // 缩略图吃掉面板里除文字信息以外的全部剩余高度：拖高面板，图片就跟着变大
        let hasDetails = !(snapshot?.details.isEmpty ?? true)
        let hasText = !(snapshot?.textLines.isEmpty ?? true)
        var showDetail = hasDetails
        var showText = hasText

        func bottomHeight() -> CGFloat {
            var total = nameHeight + gapSmall + metaHeight + padding
            if showDetail { total += gapMid + detailHeight }
            if showText { total += gapSmall + textHeight }
            return total
        }

        let topBlock = padding + headerHeight + gapBig
        var thumbHeight = height - topBlock - gapBig - bottomHeight()
        let minimumThumb = 56 * scale
        if thumbHeight < minimumThumb, showText {
            showText = false
            thumbHeight = height - topBlock - gapBig - bottomHeight()
        }
        if thumbHeight < minimumThumb, showDetail {
            showDetail = false
            thumbHeight = height - topBlock - gapBig - bottomHeight()
        }
        thumbHeight = max(36 * scale, thumbHeight)

        if snapshot != nil {
            detailLabel.isHidden = !showDetail
            textLabel.isHidden = !showText
        }

        y -= (gapBig + thumbHeight)
        let thumbWidth = width - padding * 2
        thumbBox.frame = NSRect(x: padding, y: y, width: thumbWidth, height: thumbHeight)
        thumbView.frame = thumbBox.bounds.insetBy(dx: 4, dy: 4)

        y -= (gapBig + nameHeight)
        nameLabel.frame = NSRect(x: padding, y: y, width: width - padding * 2, height: nameHeight)

        y -= (gapSmall + metaHeight)
        metaLabel.frame = NSRect(x: padding, y: y, width: width - padding * 2, height: metaHeight)

        if showDetail {
            y -= (gapMid + detailHeight)
            detailLabel.frame = NSRect(x: padding, y: y, width: width - padding * 2, height: detailHeight)
        }

        if showText {
            y -= (gapSmall + textHeight)
            textLabel.frame = NSRect(x: padding, y: max(padding, y), width: width - padding * 2, height: textHeight)
        }

        emptyLabel.frame = NSRect(x: padding, y: (height - 16 * scale) / 2, width: width - padding * 2, height: 16 * scale)

        // 缩略图框尺寸变了（拖动高度、窗口缩放）就按新像素尺寸重取一次缩略图
        if snapshot != nil, thumbBox.isHidden == false {
            let target = thumbnailPixelTarget()
            let last = max(1, requestedPixels)
            if abs(target - last) > max(48, last / 10) {
                reloadForNewSize()
            }
        }
    }
}
