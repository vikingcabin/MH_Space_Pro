import Foundation
import AppKit

// MARK: - 7-Zip 界面：压缩参数 / 解压参数 / 压缩包浏览

enum SevenZipIcon {
    static func image(_ name: String) -> NSImage? {
        // 7z 使用随包提供的多尺寸 ICO，其余菜单图标继续用 PNG
        let ext = name == "7z" ? "ico" : "png"
        guard let url = Bundle.main.url(forResource: name, withExtension: ext, subdirectory: "sevenzip"),
              let image = NSImage(contentsOf: url) else { return nil }
        image.size = NSSize(width: 16, height: 16)
        return image
    }
    static var archive: NSImage? { image("7z") ?? image("RAR") }
    static var add: NSImage? { image("Add") }
    static var extract: NSImage? { image("Extract") }
    static var extractTo: NSImage? { image("ExtractTo") }
    static var view: NSImage? { image("View") }
}

// MARK: - 通用面板构建工具

private enum PanelUI {
    static func label(_ text: String, frame: NSRect, bold: Bool = false) -> NSTextField {
        let f = NSTextField(labelWithString: text)
        f.frame = frame
        f.font = bold ? .boldSystemFont(ofSize: 13) : .systemFont(ofSize: 13)
        f.alignment = .right
        return f
    }

    static func field(_ value: String, frame: NSRect) -> NSTextField {
        let f = NSTextField(string: value)
        f.frame = frame
        f.font = .systemFont(ofSize: 13)
        f.bezelStyle = .roundedBezel
        return f
    }

    static func secureField(_ value: String, frame: NSRect) -> NSSecureTextField {
        let f = NSSecureTextField(string: value)
        f.frame = frame
        f.font = .systemFont(ofSize: 13)
        f.bezelStyle = .roundedBezel
        return f
    }

    static func popup(_ items: [String], frame: NSRect) -> NSPopUpButton {
        let p = NSPopUpButton(frame: frame, pullsDown: false)
        p.addItems(withTitles: items)
        p.font = .systemFont(ofSize: 13)
        return p
    }

    static func button(_ title: String, frame: NSRect, target: Any?, action: Selector) -> NSButton {
        let b = NSButton(title: title, target: target, action: action)
        b.frame = frame
        b.bezelStyle = .rounded
        b.font = .systemFont(ofSize: 13)
        return b
    }

    static func checkbox(_ title: String, frame: NSRect) -> NSButton {
        let b = NSButton(frame: frame)
        b.setButtonType(.switch)
        b.title = title
        b.font = .systemFont(ofSize: 13)
        return b
    }
}

// MARK: - 压缩参数面板

final class SevenZipCompressPanel: NSObject {
    var onConfirm: ((URL, SevenZip.CompressOptions) -> Void)?

    private var window: NSWindow!
    private var nameField: NSTextField!
    private var formatPopup: NSPopUpButton!
    private var levelPopup: NSPopUpButton!
    private var dictPopup: NSPopUpButton!
    private var volumeField: NSTextField!
    private var passwordField: NSSecureTextField!
    private var storedPicker: StoredPasswordPicker!
    private var deleteCheck: NSButton!
    private var directory: URL
    private var defaultBaseName: String

    init(directory: URL, defaultBaseName: String) {
        self.directory = directory
        self.defaultBaseName = defaultBaseName
    }

    func run() {
        buildWindow()
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
        window.center()
        SevenZipDockIcon.show(for: window)
        NSApp.runModal(for: window)
        SevenZipDockIcon.hide(for: window)
    }

    private func buildWindow() {
        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 520, height: 400),
                          styleMask: [.titled, .closable], backing: .buffered, defer: false)
        window.title = L("压缩文件名和参数")
        window.isReleasedWhenClosed = false

        let root = NSView(frame: window.contentView!.bounds)
        window.contentView = root

        func addLabel(_ text: String, _ x: CGFloat, _ y: CGFloat, _ w: CGFloat, bold: Bool = false) {
            let l = PanelUI.label(text, frame: NSRect(x: x, y: y, width: w, height: 22), bold: bold)
            root.addSubview(l)
        }

        addLabel(L("压缩文件名："), 24, 350, 90)
        nameField = PanelUI.field("\(defaultBaseName).7z", frame: NSRect(x: 120, y: 348, width: 300, height: 24))
        root.addSubview(nameField)
        let hint = NSTextField(labelWithString: L("保存在：\(directory.path)"))
        hint.frame = NSRect(x: 24, y: 326, width: 470, height: 18)
        hint.font = .systemFont(ofSize: 11)
        hint.textColor = .secondaryLabelColor
        hint.lineBreakMode = .byTruncatingMiddle
        root.addSubview(hint)

        addLabel(L("压缩格式："), 24, 286, 90)
        formatPopup = PanelUI.popup([L("7z（推荐）"), "ZIP", "TAR"], frame: NSRect(x: 120, y: 284, width: 180, height: 24))
        let formatIndex = ["7z", "zip", "tar"].firstIndex(of: AppSettings.sevenZipFormat) ?? 0
        formatPopup.selectItem(at: formatIndex)
        let defaultExt = ["7z", "zip", "tar"][formatIndex]
        nameField.stringValue = "\(defaultBaseName).\(defaultExt)"
        root.addSubview(formatPopup)

        addLabel(L("压缩级别："), 24, 250, 90)
        levelPopup = PanelUI.popup([L("0 - 存储"), L("1 - 最快"), L("3 - 快速"), L("5 - 标准"), L("7 - 最大"), L("9 - 极限")],
                                   frame: NSRect(x: 120, y: 248, width: 180, height: 24))
        let levelValues = [0, 1, 3, 5, 7, 9]
        levelPopup.selectItem(at: levelValues.firstIndex(of: AppSettings.sevenZipLevel) ?? 3)
        root.addSubview(levelPopup)

        addLabel(L("字典大小："), 24, 214, 90)
        dictPopup = PanelUI.popup(["8 MB", "16 MB", "32 MB", "64 MB", "128 MB", "256 MB"],
                                  frame: NSRect(x: 120, y: 212, width: 180, height: 24))
        dictPopup.selectItem(at: 2)
        root.addSubview(dictPopup)

        addLabel(L("分卷大小："), 24, 178, 90)
        volumeField = PanelUI.field("", frame: NSRect(x: 120, y: 176, width: 180, height: 24))
        volumeField.placeholderString = L("不分卷（如 100 表示 100MB）")
        root.addSubview(volumeField)

        addLabel(L("密码："), 24, 142, 90)
        passwordField = PanelUI.secureField("", frame: NSRect(x: 120, y: 140, width: 180, height: 24))
        passwordField.placeholderString = L("留空则不加密")
        root.addSubview(passwordField)

        // 已存密码：只列昵称，选中后把口令填进上面的输入框（保持掩码）
        let usage = NSTextField(labelWithString: "")
        usage.frame = NSRect(x: 120, y: 164, width: 240, height: 14)
        usage.font = .systemFont(ofSize: 10)
        usage.textColor = .secondaryLabelColor
        usage.isHidden = true
        root.addSubview(usage)
        let popup = PanelUI.popup([], frame: NSRect(x: 310, y: 138, width: 180, height: 24))
        root.addSubview(popup)
        storedPicker = StoredPasswordPicker(popup: popup, usageLabel: usage, passwordField: passwordField)

        deleteCheck = PanelUI.checkbox(L("压缩后删除原文件"), frame: NSRect(x: 120, y: 106, width: 220, height: 22))
        root.addSubview(deleteCheck)

        let cancel = PanelUI.button(L("取消"), frame: NSRect(x: 300, y: 36, width: 90, height: 30),
                                    target: self, action: #selector(cancel(_:)))
        let ok = PanelUI.button(L("确定"), frame: NSRect(x: 400, y: 36, width: 90, height: 30),
                                target: self, action: #selector(confirm(_:)))
        ok.keyEquivalent = "\r"
        root.addSubview(cancel)
        root.addSubview(ok)

        let note = NSTextField(labelWithString: L("开源版 7-Zip 支持 7z / ZIP / TAR；RAR 为专有格式，仅支持解压。"))
        note.frame = NSRect(x: 24, y: 10, width: 470, height: 18)
        note.font = .systemFont(ofSize: 10)
        note.textColor = .tertiaryLabelColor
        root.addSubview(note)

        window.initialFirstResponder = nameField
    }

    @objc private func confirm(_ sender: Any) {
        let rawName = nameField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !rawName.isEmpty else {
            Dialog.alert(title: L("请输入压缩文件名"), message: L("压缩文件名不能为空。"), window: window)
            return
        }
        let formats = ["7z", "zip", "tar"]
        let format = formats[min(max(formatPopup.indexOfSelectedItem, 0), formats.count - 1)]
        let levels = [0, 1, 3, 5, 7, 9]
        let dicts = [8, 16, 32, 64, 128, 256]
        var options = SevenZip.CompressOptions()
        options.format = format
        options.level = levels[min(max(levelPopup.indexOfSelectedItem, 0), levels.count - 1)]
        options.dictionaryMB = dicts[min(max(dictPopup.indexOfSelectedItem, 0), dicts.count - 1)]
        options.volumeMB = Int(volumeField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)) ?? 0
        options.password = passwordField.stringValue
        options.deleteSource = deleteCheck.state == .on

        var name = rawName
        let wantedExt = options.fileExtension
        if (name as NSString).pathExtension.lowercased() != wantedExt {
            name = "\(name).\(wantedExt)"
        }
        let archive = directory.appendingPathComponent(name)
        onConfirm?(archive, options)
        NSApp.stopModal()
        window.orderOut(nil)
    }

    @objc private func cancel(_ sender: Any) {
        NSApp.stopModal()
        window.orderOut(nil)
    }
}

// MARK: - 解压参数面板

final class SevenZipExtractPanel: NSObject {
    var onConfirm: ((URL, String) -> Void)?

    private var window: NSWindow!
    private var pathField: NSTextField!
    private var passwordField: NSSecureTextField!
    private var storedPicker: StoredPasswordPicker!
    private var modePopup: NSPopUpButton!
    private var initialPath: String

    init(initialPath: String) { self.initialPath = initialPath }

    func run() {
        buildWindow()
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
        window.center()
        SevenZipDockIcon.show(for: window)
        NSApp.runModal(for: window)
        SevenZipDockIcon.hide(for: window)
    }

    private func buildWindow() {
        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 520, height: 230),
                          styleMask: [.titled, .closable], backing: .buffered, defer: false)
        window.title = L("解压文件")
        window.isReleasedWhenClosed = false
        let root = NSView(frame: window.contentView!.bounds)
        window.contentView = root

        let l1 = PanelUI.label(L("目标路径："), frame: NSRect(x: 24, y: 172, width: 90, height: 22))
        root.addSubview(l1)
        pathField = PanelUI.field(initialPath, frame: NSRect(x: 120, y: 170, width: 370, height: 24))
        root.addSubview(pathField)

        let browse = PanelUI.button(L("选择…"), frame: NSRect(x: 120, y: 136, width: 80, height: 26),
                                    target: self, action: #selector(chooseDirectory(_:)))
        root.addSubview(browse)

        let l2 = PanelUI.label(L("密码："), frame: NSRect(x: 24, y: 104, width: 90, height: 22))
        root.addSubview(l2)
        passwordField = PanelUI.secureField("", frame: NSRect(x: 120, y: 102, width: 180, height: 24))
        passwordField.placeholderString = L("加密压缩包时填写")
        root.addSubview(passwordField)
        let usage = NSTextField(labelWithString: "")
        usage.frame = NSRect(x: 120, y: 126, width: 340, height: 14)
        usage.font = .systemFont(ofSize: 10)
        usage.textColor = .secondaryLabelColor
        usage.isHidden = true
        root.addSubview(usage)
        let popup = PanelUI.popup([], frame: NSRect(x: 306, y: 100, width: 184, height: 24))
        root.addSubview(popup)
        storedPicker = StoredPasswordPicker(popup: popup, usageLabel: usage, passwordField: passwordField)

        let l3 = PanelUI.label(L("覆盖模式："), frame: NSRect(x: 24, y: 70, width: 90, height: 22))
        root.addSubview(l3)
        modePopup = PanelUI.popup([L("替换已有文件"), L("跳过已有文件")], frame: NSRect(x: 120, y: 68, width: 200, height: 24))
        root.addSubview(modePopup)

        let cancel = PanelUI.button(L("取消"), frame: NSRect(x: 300, y: 20, width: 90, height: 30),
                                    target: self, action: #selector(cancel(_:)))
        let ok = PanelUI.button(L("确定"), frame: NSRect(x: 400, y: 20, width: 90, height: 30),
                                target: self, action: #selector(confirm(_:)))
        ok.keyEquivalent = "\r"
        root.addSubview(cancel)
        root.addSubview(ok)
        window.initialFirstResponder = pathField
    }

    @objc private func chooseDirectory(_ sender: Any) {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = true
        panel.allowsMultipleSelection = false
        panel.prompt = L("选择")
        panel.beginSheetModal(for: window) { [weak self] response in
            guard response == .OK, let url = panel.url else { return }
            self?.pathField.stringValue = url.path
        }
    }

    @objc private func confirm(_ sender: Any) {
        let path = pathField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !path.isEmpty else {
            Dialog.alert(title: L("请输入目标路径"), message: L("目标路径不能为空。"), window: window)
            return
        }
        onConfirm?(URL(fileURLWithPath: path), passwordField.stringValue)
        NSApp.stopModal()
        window.orderOut(nil)
    }

    @objc private func cancel(_ sender: Any) {
        NSApp.stopModal()
        window.orderOut(nil)
    }
}

// MARK: - 「用已存密码」下拉（压缩 / 解压面板共用）
//
// 下拉里只放昵称，不放口令本身；选中后把口令填进上面的输入框，并且输入框是安全输入框，
// 屏幕上只会显示圆点。选之前需要先解锁密码库。

final class StoredPasswordPicker: NSObject {
    private let popup: NSPopUpButton
    private let usageLabel: NSTextField
    private weak var passwordField: NSSecureTextField?

    init(popup: NSPopUpButton, usageLabel: NSTextField, passwordField: NSSecureTextField) {
        self.popup = popup
        self.usageLabel = usageLabel
        self.passwordField = passwordField
        super.init()
        popup.target = self
        popup.action = #selector(selectionChanged(_:))
        refresh()
    }

    private var vault: ArchivePasswordVault { .shared }

    func refresh() {
        let selected = popup.indexOfSelectedItem
        popup.removeAllItems()
        popup.addItem(withTitle: L("用已存密码"))
        for record in vault.records {
            popup.addItem(withTitle: record.nickname)
        }
        if selected > 0, selected <= vault.records.count {
            popup.selectItem(at: selected)
        } else {
            popup.selectItem(at: 0)
        }
    }

    @objc private func selectionChanged(_ sender: NSPopUpButton) {
        let index = sender.indexOfSelectedItem
        guard index > 0, vault.records.indices.contains(index - 1) else {
            // 回到「用已存密码」：清空输入框，让用户自己手输
            passwordField?.stringValue = ""
            usageLabel.stringValue = ""
            usageLabel.isHidden = true
            return
        }
        let record = vault.records[index - 1]
        guard ensureUnlocked() else {
            sender.selectItem(at: 0)
            return
        }
        do {
            passwordField?.stringValue = try vault.password(for: record.id)
            usageLabel.stringValue = L("使用：\(record.nickname)")
            usageLabel.isHidden = false
        } catch {
            sender.selectItem(at: 0)
            let alert = NSAlert()
            alert.messageText = L("无法取出该密码")
            alert.informativeText = error.localizedDescription
            alert.alertStyle = .warning
            alert.runModal()
        }
    }

    private func ensureUnlocked() -> Bool {
        // 没设总口令（明文库或刚要用）时直接放行，密码照常可取
        if vault.mode != .encrypted { return true }
        if vault.isUnlocked { return true }
        return ArchivePasswordSheets.promptUnlock()
    }
}
