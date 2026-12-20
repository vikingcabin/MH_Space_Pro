import AppKit

/// 侧栏左下角的迷你预览区：固定高度、可收起，不参与文件列表的滚动与挤压。
final class PreviewPanelView: NSView {
    /// 展开 / 收起状态变化时回调（侧栏据此重排并写偏好）
    var onToggleExpanded: ((Bool) -> Void)?

    private(set) var isExpanded = true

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

        installAppearanceObserver()
        applyExpandedState()
        refreshColors()
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    // MARK: - 尺寸

    private var scale: CGFloat { AppSettings.uiScale }

    /// 展开时的固定高度：内容再多也不长，保证文件列表不被挤压
    var preferredHeight: CGFloat {
        isExpanded ? 232 * scale : 26 * scale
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
        FilePreviewLoader.shared.load(url: first, scale: scale) { [weak self] result in
            guard let self else { return }
            // 最后一道保险：回来的结果必须还是当前选中的那个文件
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
            titleLabel.frame = NSRect(x: padding, y: (height - 16 * scale) / 2, width: width - 40 * scale, height: 16 * scale)
            toggleButton.frame = NSRect(x: width - 28 * scale, y: (height - 18 * scale) / 2, width: 18 * scale, height: 18 * scale)
            return
        }

        let headerHeight = 20 * scale
        var y = height - padding - headerHeight
        titleLabel.frame = NSRect(x: padding, y: y + 1, width: width - 40 * scale, height: headerHeight - 2)
        toggleButton.frame = NSRect(x: width - padding - 18 * scale, y: y, width: 18 * scale, height: headerHeight)

        let thumbHeight = 68 * scale
        y -= (6 * scale + thumbHeight)
        let thumbWidth = min(width - padding * 2, 200 * scale)
        // 缩略图居中，避免右侧留出一条突兀的空白
        thumbBox.frame = NSRect(x: (width - thumbWidth) / 2, y: y, width: thumbWidth, height: thumbHeight)
        thumbView.frame = thumbBox.bounds.insetBy(dx: 3, dy: 3)

        y -= (6 * scale + 16 * scale)
        nameLabel.frame = NSRect(x: padding, y: y, width: width - padding * 2, height: 16 * scale)

        y -= (2 * scale + 14 * scale)
        metaLabel.frame = NSRect(x: padding, y: y, width: width - padding * 2, height: 14 * scale)

        y -= (3 * scale + 42 * scale)
        detailLabel.frame = NSRect(x: padding, y: y, width: width - padding * 2, height: 42 * scale)

        y -= (2 * scale + 26 * scale)
        textLabel.frame = NSRect(x: padding, y: max(padding, y), width: width - padding * 2, height: 26 * scale)

        emptyLabel.frame = NSRect(x: padding, y: (height - 16 * scale) / 2, width: width - padding * 2, height: 16 * scale)
    }
}
