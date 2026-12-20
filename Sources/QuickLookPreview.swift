import AppKit
import QuickLookUI

/// 「空格快速查看」：直接使用系统的 QLPreviewPanel（Finder 同款浮层）。
///
/// 预览内容、缩放、音视频播放、右上角操作按钮全部由系统 QuickLook 生成器负责，
/// 本类只做四件事：
/// 1. 把当前激活窗格的选中项交给面板；
/// 2. 面板开着时接管方向键，改成在窗格里选中上一项 / 下一项（连续浏览）；
/// 3. 选中项、目录内容变化时同步面板内容，文件不在了就关掉；
/// 4. 切窗格、切 App、窗口隐藏 / 最小化时关掉面板。
final class QuickLookPreviewController: NSObject, QLPreviewPanelDataSource, QLPreviewPanelDelegate {

    static let shared = QuickLookPreviewController()

    /// 当前向面板提供内容的窗格（以激活窗格为准）
    private weak var pane: PaneViewController?
    /// 交给系统的预览项。单项时方向键由本类接管；多选时交给面板自己翻页。
    private var urls: [URL] = []
    /// 正在关闭面板，避免「关面板 → 恢复焦点 → 窗格再次激活 → 又关一次」的重入
    private var isClosing = false
    /// 宿主窗口的生命周期观察，换了窗口要重挂
    private weak var hostWindow: NSWindow?
    private var windowObservers: [NSObjectProtocol] = []

    private override init() {
        super.init()
        let center = NotificationCenter.default
        center.addObserver(
            self, selector: #selector(selectionChanged(_:)),
            name: .mhSpaceProSelectionChanged, object: nil
        )
        center.addObserver(
            self, selector: #selector(appResignedActive),
            name: NSApplication.didResignActiveNotification, object: nil
        )
        center.addObserver(
            self, selector: #selector(appResignedActive),
            name: NSApplication.didHideNotification, object: nil
        )
    }

    var isVisible: Bool {
        QLPreviewPanel.sharedPreviewPanelExists() && (QLPreviewPanel.shared()?.isVisible ?? false)
    }

    // MARK: - 开关

    /// 空格 / 菜单：开着就关，没开就预览当前激活窗格的选中项。
    /// 返回是否真的做了动作（没选中任何项目时返回 false，不弹空面板）。
    @discardableResult
    func toggle(from pane: PaneViewController?, in window: NSWindow?) -> Bool {
        if isVisible {
            close(restoreFocus: true)
            return true
        }
        guard let pane, let window else { return false }
        guard !pane.selectedURLs().isEmpty else { return false }
        guard let panel = QLPreviewPanel.shared() else { return false }
        watch(window)
        self.pane = pane
        urls = pane.selectedURLs()
        panel.dataSource = self
        panel.delegate = self
        panel.makeKeyAndOrderFront(nil)
        panel.reloadData()
        panel.currentPreviewItemIndex = 0
        return true
    }

    /// 关掉面板。restoreFocus 为真时把键盘焦点还给文件列表，
    /// 这样关掉预览后方向键 / Delete 等快捷键立刻可以用，不用再点一下窗格。
    func close(restoreFocus: Bool = false) {
        guard !isClosing else { return }
        isClosing = true
        defer { isClosing = false }

        let owner = pane
        if let panel = QLPreviewPanel.shared() {
            panel.orderOut(nil)
            panel.dataSource = nil
            panel.delegate = nil
        }
        urls = []
        pane = nil
        unwatch()
        if restoreFocus, let owner, owner.view.window?.isVisible == true {
            owner.restoreFileListFocus()
        }
    }

    // MARK: - 外部状态变化

    /// 激活窗格变了：面板跟着换内容没有意义（用户已经去看别的窗格了），直接关。
    func paneDidActivate(_ pane: PaneViewController) {
        guard isVisible, !isClosing else { return }
        if self.pane !== pane { close() }
    }

    /// 窗格重读了目录：正在预览的文件被删除 / 改名 / 目录被切走时，面板不能继续显示旧内容。
    func paneDidReload(_ pane: PaneViewController) {
        guard isVisible, !isClosing, self.pane === pane else { return }
        let alive = urls.filter { FileManager.default.fileExists(atPath: $0.path) }
        if alive.isEmpty {
            close()
            return
        }
        if alive.count != urls.count {
            urls = alive
            if let panel = QLPreviewPanel.shared() {
                panel.reloadData()
                panel.currentPreviewItemIndex = 0
            }
        }
    }

    // MARK: - 选中变化（鼠标点击 / 方向键都会走到这里）

    @objc private func selectionChanged(_ note: Notification) {
        guard isVisible, !isClosing,
              let source = note.object as? PaneViewController,
              source === pane else { return }
        let selection = source.selectedURLs()
        guard !selection.isEmpty else {
            close()
            return
        }
        urls = selection
        if let panel = QLPreviewPanel.shared() {
            panel.reloadData()
            panel.currentPreviewItemIndex = 0
        }
    }

    @objc private func appResignedActive() {
        close()
    }

    // MARK: - 宿主窗口生命周期

    private func watch(_ window: NSWindow) {
        guard hostWindow !== window else { return }
        unwatch()
        hostWindow = window
        let center = NotificationCenter.default
        // 独立窗口真正关闭 / 主窗口被隐藏（红叉，见 windowShouldClose 里的显式 close）/
        // 最小化到 Dock，三种情况都不能让面板孤零零留在屏幕上
        windowObservers.append(center.addObserver(
            forName: NSWindow.willCloseNotification, object: window, queue: .main
        ) { [weak self] _ in self?.close() })
        windowObservers.append(center.addObserver(
            forName: NSWindow.didMiniaturizeNotification, object: window, queue: .main
        ) { [weak self] _ in self?.close() })
    }

    private func unwatch() {
        let center = NotificationCenter.default
        windowObservers.forEach { center.removeObserver($0) }
        windowObservers.removeAll()
        hostWindow = nil
    }

    // MARK: - QLPreviewPanelDataSource

    func numberOfPreviewItems(in panel: QLPreviewPanel!) -> Int { urls.count }

    func previewPanel(_ panel: QLPreviewPanel!, previewItemAt index: Int) -> QLPreviewItem! {
        guard index >= 0, index < urls.count else { return nil }
        return urls[index] as NSURL
    }

    // MARK: - QLPreviewPanelDelegate

    /// 面板没处理的事件会先送到这里：空格 / Esc 关闭，方向键换选中项。
    func previewPanel(_ panel: QLPreviewPanel!, handle event: NSEvent!) -> Bool {
        guard event.type == .keyDown else { return false }
        let flags = event.modifierFlags.intersection([.command, .control, .option, .shift])
        guard flags.isEmpty else { return false }
        switch event.keyCode {
        case 49, 53: // Space / Esc
            close(restoreFocus: true)
            return true
        case 126, 125, 123, 124: // ↑ ↓ ← →
            // 多选时保留面板自己的翻页行为，不改动窗格里的多选状态
            guard urls.count == 1, let pane else { return false }
            let vertical = event.keyCode == 126 || event.keyCode == 125
            let delta = (event.keyCode == 126 || event.keyCode == 123) ? -1 : 1
            // stepSelectionForQuickLook 内部会改窗格选中并广播，面板内容由 selectionChanged 同步
            return pane.stepSelectionForQuickLook(delta: delta, vertical: vertical) != nil
        default:
            return false
        }
    }
}
