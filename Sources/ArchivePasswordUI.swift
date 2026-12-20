import Foundation
import AppKit

// MARK: - 偏好设置「压缩密码」页
//
// 列表永远显示昵称 + 备注（这两项在库文件的明文区，锁定状态下也能看）；
// 口令列默认掩码，点眼睛或进入编辑都要先解锁。解锁后也不把整份明文列表放进内存，
// 只有被点开的那一条会临时解出来，上锁时清空。

private extension NSPasteboard.PasteboardType {
    static let vaultRow = NSPasteboard.PasteboardType("com.mhspacepro.vaultrow")
}

final class ArchivePasswordSettingsView: NSView, NSTableViewDataSource, NSTableViewDelegate {
    private let tableView = NSTableView()
    private let scrollView = NSScrollView()
    private let statusLabel = NSTextField(labelWithString: "")
    private var setupButton: NSButton!
    private var unlockButton: NSButton!
    private var lockButton: NSButton!
    private var changeButton: NSButton!
    private var addButton: NSButton!
    private var editButton: NSButton!
    private var deleteButton: NSButton!
    private var exportButton: NSButton!
    private var importButton: NSButton!
    private var hintLabel: NSTextField!
    private var plainHintLabel: NSTextField!

    /// 当前点开明文的那几条（上锁立刻清空）
    private var revealed: [UUID: String] = [:]
    /// 明文库模式下的口令（本来就是明文，直接显示，不再掩码）
    private var plainValues: [UUID: String] = [:]

    private var vault: ArchivePasswordVault { .shared }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        build()
        NotificationCenter.default.addObserver(self, selector: #selector(vaultStateChanged),
                                              name: .mhSpaceProVaultStateChanged, object: nil)
        refresh()
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    // MARK: 布局

    private func build() {
        let titleFont = NSFont.systemFont(ofSize: 12, weight: .semibold)

        // 卡片一：状态与总口令
        addSubview(SettingCardView(frame: NSRect(x: 8, y: 396, width: 528, height: 116)))
        let stateTitle = label(L("总口令"), frame: NSRect(x: 34, y: 474, width: 76, height: 20), alignment: .right)
        stateTitle.font = titleFont
        addSubview(stateTitle)
        statusLabel.frame = NSRect(x: 118, y: 474, width: 400, height: 20)
        statusLabel.font = NSFont.systemFont(ofSize: 12, weight: .medium)
        statusLabel.lineBreakMode = .byTruncatingTail
        addSubview(statusLabel)

        setupButton = button(L("设置总口令…"), NSRect(x: 118, y: 438, width: 120, height: 28), #selector(setupTapped))
        unlockButton = button(L("解锁…"), NSRect(x: 118, y: 438, width: 120, height: 28), #selector(unlockTapped))
        lockButton = button(L("立即锁定"), NSRect(x: 244, y: 438, width: 96, height: 28), #selector(lockTapped))
        changeButton = button(L("修改总口令…"), NSRect(x: 346, y: 438, width: 120, height: 28), #selector(changeTapped))
        addSubview(setupButton)
        addSubview(unlockButton)
        addSubview(lockButton)
        addSubview(changeButton)

        // 紧跟在「设置总口令…」后面的一行说明：不设口令也能用，只是条目是明文
        plainHintLabel = NSTextField(wrappingLabelWithString: L("不设置也能用：条目以明文保存在本机（仅当前账户可读），任何人看到该文件即可读到口令；设置总口令后自动转成加密库。"))
        plainHintLabel.frame = NSRect(x: 118, y: 412, width: 406, height: 24)
        plainHintLabel.font = NSFont.systemFont(ofSize: 10)
        plainHintLabel.textColor = .systemOrange
        plainHintLabel.maximumNumberOfLines = 2
        plainHintLabel.isSelectable = false
        addSubview(plainHintLabel)

        let note = label(L("总口令只在本机使用，不读系统登录密码、不用 Touch ID；库里存的是加密文件，不写系统钥匙串。"),
                         frame: NSRect(x: 34, y: 396, width: 490, height: 14))
        note.font = NSFont.systemFont(ofSize: 10)
        note.textColor = .tertiaryLabelColor
        addSubview(note)

        // 卡片二：条目列表
        addSubview(SettingCardView(frame: NSRect(x: 8, y: 8, width: 528, height: 376)))

        scrollView.frame = NSRect(x: 22, y: 66, width: 500, height: 296)
        scrollView.hasVerticalScroller = true
        scrollView.autohidesScrollers = true
        scrollView.borderType = .bezelBorder
        scrollView.drawsBackground = true

        let nameColumn = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("name"))
        nameColumn.title = L("昵称")
        nameColumn.width = 150
        let noteColumn = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("note"))
        noteColumn.title = L("备注")
        noteColumn.width = 210
        let valueColumn = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("value"))
        valueColumn.title = L("口令")
        valueColumn.width = 138
        tableView.addTableColumn(nameColumn)
        tableView.addTableColumn(noteColumn)
        tableView.addTableColumn(valueColumn)
        tableView.rowHeight = 30
        tableView.intercellSpacing = NSSize(width: 0, height: 1)
        tableView.allowsMultipleSelection = false
        tableView.allowsEmptySelection = true
        tableView.dataSource = self
        tableView.delegate = self
        tableView.target = self
        tableView.doubleAction = #selector(editTapped)
        tableView.registerForDraggedTypes([.vaultRow])
        tableView.setDraggingSourceOperationMask(.move, forLocal: true)
        scrollView.documentView = tableView
        addSubview(scrollView)

        addButton = button(L("新增…"), NSRect(x: 22, y: 30, width: 80, height: 28), #selector(addTapped))
        editButton = button(L("修改…"), NSRect(x: 108, y: 30, width: 80, height: 28), #selector(editTapped))
        deleteButton = button(L("删除"), NSRect(x: 194, y: 30, width: 70, height: 28), #selector(deleteTapped))
        exportButton = button(L("导出加密备份…"), NSRect(x: 270, y: 30, width: 130, height: 28), #selector(exportTapped))
        importButton = button(L("导入备份…"), NSRect(x: 406, y: 30, width: 110, height: 28), #selector(importTapped))
        for item in [addButton, editButton, deleteButton, exportButton, importButton] {
            addSubview(item!)
        }

        hintLabel = label("", frame: NSRect(x: 22, y: 12, width: 500, height: 16))
        hintLabel.font = NSFont.systemFont(ofSize: 10)
        hintLabel.textColor = .tertiaryLabelColor
        addSubview(hintLabel)
    }

    private func label(_ text: String, frame: NSRect, alignment: NSTextAlignment = .left) -> NSTextField {
        let field = NSTextField(labelWithString: text)
        field.frame = frame
        field.font = NSFont.systemFont(ofSize: 12)
        field.alignment = alignment
        field.lineBreakMode = .byTruncatingTail
        return field
    }

    private func button(_ title: String, _ frame: NSRect, _ action: Selector) -> NSButton {
        let item = NSButton(title: title, target: self, action: action)
        item.frame = frame
        item.bezelStyle = .rounded
        item.font = NSFont.systemFont(ofSize: 12)
        return item
    }

    // MARK: 刷新

    @objc private func vaultStateChanged() {
        refresh()
    }

    private func refresh() {
        if !vault.isUnlocked { revealed.removeAll() }
        let configured = vault.isConfigured
        plainValues = vault.mode == .plain ? vault.plainPasswordMap() : [:]
        if !configured && vault.mode == .plain {
            // 无总口令模式：明文库可用，条目照常增删改
            if vault.quarantineNotice != nil {
                statusLabel.stringValue = L("原明文库文件已损坏，已另存坏件副本，当前是空列表")
                statusLabel.textColor = .secondaryLabelColor
            } else {
                statusLabel.stringValue = L("未设置总口令 · 明文保存 · \(vault.records.count) 条")
                statusLabel.textColor = .systemOrange
            }
            hintLabel.stringValue = L("不设置总口令也能记密码：条目以明文存在本机，任何人看到文件即可读到口令。设置总口令后会自动搬进加密库。")
        } else if !configured {
            statusLabel.stringValue = vault.quarantineNotice == nil
                ? L("尚未设置总口令，密码库还不存在")
                : L("原密码库文件已损坏，已另存坏件副本并停下，请重新设置总口令")
            statusLabel.textColor = .secondaryLabelColor
            hintLabel.stringValue = L("不设置总口令也能用：直接点「新增…」即可开始记录；想加密再设置总口令。")
        } else if vault.isUnlocked {
            statusLabel.stringValue = vault.hint.isEmpty
                ? L("已解锁 · \(vault.records.count) 条")
                : L("已解锁 · \(vault.records.count) 条 · 提示：\(vault.hint)")
            statusLabel.textColor = .labelColor
            hintLabel.stringValue = L("拖动行可调整顺序；点眼睛查看明文，再次点击收起。")
        } else {
            statusLabel.stringValue = L("已锁定 · \(vault.records.count) 条（只显示昵称与备注）")
            statusLabel.textColor = .secondaryLabelColor
            hintLabel.stringValue = L("已锁定：查看口令或编辑前需要输入总口令。")
        }
        plainHintLabel.isHidden = configured
        setupButton.isHidden = configured
        unlockButton.isHidden = !(configured && !vault.isUnlocked)
        lockButton.isHidden = !(configured && vault.isUnlocked)
        changeButton.isHidden = !(configured && vault.isUnlocked)
        changeButton.frame.origin.x = (configured && vault.isUnlocked) ? 346 : 244
        // 明文库或还没建库时，新增/修改/删除都可用；加密库要解锁后才行
        let editable = !configured || vault.isUnlocked
        addButton.isEnabled = editable
        editButton.isEnabled = editable
        deleteButton.isEnabled = editable
        exportButton.isEnabled = configured && vault.isUnlocked
        importButton.isEnabled = true
        tableView.reloadData()
    }

    // MARK: 表格

    func numberOfRows(in tableView: NSTableView) -> Int { vault.records.count }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        guard row < vault.records.count, let column = tableColumn else { return nil }
        let record = vault.records[row]
        let identifier = column.identifier
        let cell = tableView.makeView(withIdentifier: identifier, owner: self) as? NSTableCellView
            ?? makeCell(identifier)
        switch identifier.rawValue {
        case "name":
            cell.textField?.stringValue = record.nickname
        case "note":
            cell.textField?.stringValue = record.note
        default:
            // 明文库模式没有锁，按设计直接显示口令（界面已明确告知）
            if let plain = plainValues[record.id] {
                cell.textField?.stringValue = plain
                cell.textField?.textColor = .labelColor
                cell.subviews.compactMap { $0 as? NSButton }.first?.isHidden = true
                return cell
            }
            let visible = revealed[record.id]
            cell.textField?.stringValue = visible ?? String(repeating: "•", count: 8)
            cell.textField?.textColor = visible == nil ? .secondaryLabelColor : .labelColor
            if let eye = cell.subviews.compactMap({ $0 as? NSButton }).first {
                eye.isHidden = false
                eye.tag = row
                eye.image = NSImage(systemSymbolName: visible == nil ? "eye" : "eye.slash",
                                    accessibilityDescription: visible == nil ? L("显示口令") : L("收起口令"))
            }
        }
        return cell
    }

    private func makeCell(_ identifier: NSUserInterfaceItemIdentifier) -> NSTableCellView {
        let cell = NSTableCellView(frame: NSRect(x: 0, y: 0, width: 120, height: 30))
        cell.identifier = identifier
        let text = NSTextField(labelWithString: "")
        text.font = NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .regular)
        text.lineBreakMode = .byTruncatingTail
        if identifier.rawValue == "value" {
            text.frame = NSRect(x: 4, y: 6, width: 96, height: 18)
            let eye = NSButton(frame: NSRect(x: 100, y: 3, width: 24, height: 24))
            eye.bezelStyle = .inline
            eye.isBordered = false
            eye.imagePosition = .imageOnly
            eye.target = self
            eye.action = #selector(toggleReveal(_:))
            eye.image = NSImage(systemSymbolName: "eye", accessibilityDescription: L("显示口令"))
            cell.addSubview(eye)
        } else {
            text.frame = NSRect(x: 4, y: 6, width: 140, height: 18)
        }
        cell.textField = text
        cell.addSubview(text)
        return cell
    }

    // 拖动排序
    func tableView(_ tableView: NSTableView, pasteboardWriterForRow row: Int) -> NSPasteboardWriting? {
        let item = NSPasteboardItem()
        item.setString("\(row)", forType: .vaultRow)
        return item
    }

    func tableView(_ tableView: NSTableView, validateDrop info: NSDraggingInfo,
                   proposedRow row: Int, proposedDropOperation dropOperation: NSTableView.DropOperation) -> NSDragOperation {
        dropOperation == .above ? .move : []
    }

    func tableView(_ tableView: NSTableView, acceptDrop info: NSDraggingInfo,
                   row: Int, dropOperation: NSTableView.DropOperation) -> Bool {
        guard let text = info.draggingPasteboard.string(forType: .vaultRow),
              let from = Int(text), from < vault.records.count else { return false }
        guard requireUnlocked() else { return false }
        do {
            try vault.move(id: vault.records[from].id, to: row)
            refresh()
            return true
        } catch {
            present(error)
            return false
        }
    }

    // MARK: 按钮

    @objc private func toggleReveal(_ sender: NSButton) {
        let row = sender.tag
        guard row >= 0, row < vault.records.count else { return }
        let record = vault.records[row]
        if revealed[record.id] != nil {
            revealed.removeValue(forKey: record.id)
            refresh()
            return
        }
        guard requireUnlocked() else { return }
        do {
            revealed[record.id] = try vault.password(for: record.id)
            refresh()
        } catch {
            present(error)
        }
    }

    @objc private func setupTapped() {
        guard ArchivePasswordSheets.promptSetupMasterPassword() else { return }
        refresh()
    }

    @objc private func unlockTapped() {
        _ = ArchivePasswordSheets.promptUnlock()
        refresh()
    }

    @objc private func lockTapped() {
        vault.lock()
        refresh()
    }

    @objc private func changeTapped() {
        guard vault.isUnlocked else { return unlockTapped() }
        if ArchivePasswordSheets.promptChangeMasterPassword() { refresh() }
    }

    @objc private func addTapped() {
        guard requireUnlocked() else { return }
        if let entry = ArchivePasswordSheets.promptEntry(title: L("新增密码")) {
            do {
                try vault.add(nickname: entry.nickname, note: entry.note, password: entry.password)
                refresh()
            } catch {
                present(error)
            }
        }
    }

    @objc private func editTapped() {
        let row = tableView.selectedRow
        guard row >= 0, row < vault.records.count else { return }
        let record = vault.records[row]
        guard requireUnlocked() else { return }
        if let entry = ArchivePasswordSheets.promptEntry(title: L("修改密码"),
                                                         nickname: record.nickname,
                                                         note: record.note) {
            do {
                try vault.update(id: record.id, nickname: entry.nickname,
                                 note: entry.note, password: entry.password)
                revealed.removeValue(forKey: record.id)
                refresh()
            } catch {
                present(error)
            }
        }
    }

    @objc private func deleteTapped() {
        let row = tableView.selectedRow
        guard row >= 0, row < vault.records.count else { return }
        let record = vault.records[row]
        guard requireUnlocked() else { return }
        let alert = NSAlert()
        alert.messageText = L("删除「\(record.nickname)」？")
        alert.informativeText = L("这一条会从密码库里移除，无法撤销。")
        alert.alertStyle = .warning
        alert.addButton(withTitle: L("删除"))
        alert.addButton(withTitle: L("取消"))
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        do {
            try vault.delete(id: record.id)
            revealed.removeValue(forKey: record.id)
            refresh()
        } catch {
            present(error)
        }
    }

    @objc private func exportTapped() {
        guard vault.mode == .encrypted else {
            let alert = NSAlert()
            alert.messageText = L("还没有加密库")
            alert.informativeText = L("导出的是加密备份，需要先设置总口令；明文库直接复制文件即可，注意里面有明文口令。")
            alert.alertStyle = .informational
            alert.runModal()
            return
        }
        guard requireUnlocked() else { return }
        let panel = NSSavePanel()
        panel.title = L("导出加密备份")
        panel.nameFieldStringValue = defaultExportName()
        panel.allowedContentTypes = []
        panel.allowsOtherFileTypes = true
        panel.canCreateDirectories = true
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            try vault.exportBackup(to: url)
            let alert = NSAlert()
            alert.messageText = L("已导出加密备份")
            alert.informativeText = L("备份文件用的是同一套总口令，导入时需要再输入一次。")
            alert.alertStyle = .informational
            alert.runModal()
        } catch {
            present(error)
        }
    }

    @objc private func importTapped() {
        let panel = NSOpenPanel()
        panel.title = L("导入备份")
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        guard panel.runModal() == .OK, let url = panel.url else { return }
        guard let password = ArchivePasswordSheets.promptBackupPassword() else { return }
        do {
            let count = try vault.importBackup(from: url, password: password)
            let alert = NSAlert()
            alert.messageText = L("已导入备份")
            alert.informativeText = L("共 \(count) 条，导入后需要重新输入总口令解锁。")
            alert.alertStyle = .informational
            alert.runModal()
            refresh()
        } catch {
            present(error)
        }
    }

    private func defaultExportName() -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyyMMdd-HHmm"
        return "MH Space Pro 密码库备份-\(formatter.string(from: Date())).mhsvaultbackup"
    }

    // MARK: 辅助

    /// 需要解锁的操作统一走这里：没设口令 / 已锁定都会先处理再返回结果
    private func requireUnlocked() -> Bool {
        // 明文库（以及刚要开始明文记录）没有锁的概念，直接放行
        if vault.mode != .encrypted { return true }
        if vault.isUnlocked { return true }
        return ArchivePasswordSheets.promptUnlock()
    }

    private func present(_ error: Error) {
        let alert = NSAlert()
        alert.messageText = L("操作未完成")
        alert.informativeText = error.localizedDescription
        alert.alertStyle = .warning
        alert.runModal()
    }
}

// MARK: - 各种小弹窗（总口令 / 解锁 / 新增修改条目 / 备份口令）

enum ArchivePasswordSheets {
    struct Entry {
        var nickname: String
        var note: String
        var password: String
    }

    private static func secureField(_ placeholder: String, frame: NSRect) -> NSSecureTextField {
        let field = NSSecureTextField(frame: frame)
        field.placeholderString = placeholder
        field.font = NSFont.systemFont(ofSize: 13)
        field.bezelStyle = .roundedBezel
        return field
    }

    private static func caption(_ text: String, frame: NSRect, color: NSColor = .labelColor,
                                size: CGFloat = 12) -> NSTextField {
        let label = NSTextField(labelWithString: text)
        label.frame = frame
        label.font = NSFont.systemFont(ofSize: size)
        label.textColor = color
        label.lineBreakMode = .byWordWrapping
        label.maximumNumberOfLines = 0
        return label
    }

    /// 首次设置总口令。界面上必须写明没有找回通道；同时可填一句明文提示，
    /// 连错 3 次进入冷却后会把它显示出来（提示本身不是机密，任何人都能读到）。
    @discardableResult
    static func promptSetupMasterPassword() -> Bool {
        let vault = ArchivePasswordVault.shared
        let plainCount = vault.plainRecordCount
        let accessory = NSView(frame: NSRect(x: 0, y: 0, width: 380, height: 212))
        accessory.addSubview(caption(L("总口令"), frame: NSRect(x: 0, y: 186, width: 70, height: 18)))
        let first = secureField(L("至少 6 位，建议更长"), frame: NSRect(x: 76, y: 182, width: 304, height: 24))
        accessory.addSubview(first)
        accessory.addSubview(caption(L("再输一次"), frame: NSRect(x: 0, y: 156, width: 70, height: 18)))
        let second = secureField(L("重复上面的口令"), frame: NSRect(x: 76, y: 152, width: 304, height: 24))
        accessory.addSubview(second)

        accessory.addSubview(caption(L("备忘提示"), frame: NSRect(x: 0, y: 126, width: 70, height: 18)))
        let hintField = NSTextField(frame: NSRect(x: 76, y: 122, width: 304, height: 24))
        hintField.placeholderString = L("可选，例如：老地方那串 + 年份")
        hintField.bezelStyle = .roundedBezel
        hintField.font = NSFont.systemFont(ofSize: 13)
        accessory.addSubview(hintField)
        accessory.addSubview(caption(L("提示会以明文写进库文件，忘记密码时用来提醒自己；不要在这里写口令本身。连错 3 次进入等待时会显示它。"),
                                     frame: NSRect(x: 76, y: 96, width: 304, height: 24),
                                     color: .tertiaryLabelColor, size: 10))

        if plainCount > 0 {
            accessory.addSubview(caption(L("已有 \(plainCount) 条明文密码，设置总口令后会全部搬进加密库，明文文件随即改名留存。"),
                                         frame: NSRect(x: 0, y: 64, width: 380, height: 26),
                                         color: .systemOrange, size: 10))
        }
        accessory.addSubview(caption(L("⚠️ 没有找回通道：总口令不写进系统钥匙串，也不上传任何地方。忘记就只能删掉密码库重新来。"),
                                      frame: NSRect(x: 0, y: 26, width: 380, height: 36), color: .systemOrange, size: 11))

        while true {
            let alert = NSAlert()
            alert.messageText = L("设置密码库总口令")
            alert.informativeText = L("这个口令只保护下面的密码条目，与系统登录密码无关。")
            alert.accessoryView = accessory
            alert.addButton(withTitle: L("设置"))
            alert.addButton(withTitle: L("取消"))
            alert.window.initialFirstResponder = first
            guard alert.runModal() == .alertFirstButtonReturn else { return false }
            let one = first.stringValue
            let two = second.stringValue
            if one.count < 6 {
                NSSound.beep()
                continue
            }
            if one != two {
                second.stringValue = ""
                NSSound.beep()
                continue
            }
            do {
                try vault.createVault(password: one,
                                      hint: hintField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines))
                first.stringValue = ""
                second.stringValue = ""
                hintField.stringValue = ""
                return true
            } catch {
                let failure = NSAlert()
                failure.messageText = L("设置失败")
                failure.informativeText = error.localizedDescription
                failure.runModal()
                return false
            }
        }
    }

    /// 解锁（失败原地重试）。冷却期间直接禁用输入并倒计时；
    /// 连错 3 次（即第一次 5 秒冷却）起把备忘提示显示出来。
    @discardableResult
    static func promptUnlock() -> Bool {
        let vault = ArchivePasswordVault.shared
        guard vault.isConfigured else { return false }
        if vault.isUnlocked { return true }

        let accessory = NSView(frame: NSRect(x: 0, y: 0, width: 320, height: 96))
        let field = secureField(L("输入总口令"), frame: NSRect(x: 0, y: 64, width: 320, height: 24))
        accessory.addSubview(field)
        let hintLine = caption("", frame: NSRect(x: 0, y: 38, width: 320, height: 22),
                               color: .systemOrange, size: 11)
        accessory.addSubview(hintLine)
        let coolLine = caption("", frame: NSRect(x: 0, y: 10, width: 320, height: 22),
                               color: .secondaryLabelColor, size: 11)
        accessory.addSubview(coolLine)

        var message = L("密码库已锁定，请输入总口令。")
        while true {
            let alert = NSAlert()
            alert.messageText = L("解锁密码库")
            alert.informativeText = message
            alert.accessoryView = accessory
            let ok = alert.addButton(withTitle: L("解锁"))
            alert.addButton(withTitle: L("取消"))
            alert.window.initialFirstResponder = field

            // 连错 3 次起展示提示（提示是明文，锁定状态也能读到）
            if vault.failureCount >= 3 {
                hintLine.stringValue = vault.hint.isEmpty
                    ? L("没有设置备忘提示。")
                    : L("提示：\(vault.hint)")
            } else {
                hintLine.stringValue = ""
            }

            // 冷却期：输入框和按钮直接禁用，倒计时到点再放开，免得用户白输一次
            var timer: Timer?
            if vault.cooldownRemaining > 0 {
                field.isEnabled = false
                ok.isEnabled = false
                coolLine.stringValue = L("输入已暂时禁用，请等 \(vault.cooldownRemaining) 秒")
                timer = Timer(timeInterval: 1, repeats: true) { repeating in
                    let remain = vault.cooldownRemaining
                    if remain <= 0 {
                        repeating.invalidate()
                        field.isEnabled = true
                        ok.isEnabled = true
                        coolLine.stringValue = L("可以再试了")
                        alert.window.makeFirstResponder(field)
                    } else {
                        coolLine.stringValue = L("输入已暂时禁用，请等 \(remain) 秒")
                    }
                }
                RunLoop.main.add(timer!, forMode: .modalPanel)
            } else {
                coolLine.stringValue = ""
            }

            let response = alert.runModal()
            timer?.invalidate()
            guard response == .alertFirstButtonReturn else { return false }
            do {
                try vault.unlock(password: field.stringValue)
                field.stringValue = ""
                return true
            } catch {
                field.stringValue = ""
                message = error.localizedDescription
            }
        }
    }

    /// 新增 / 修改条目。修改时口令留空表示不改。
    static func promptEntry(title: String, nickname: String = "", note: String = "") -> Entry? {
        let accessory = NSView(frame: NSRect(x: 0, y: 0, width: 360, height: 150))
        accessory.addSubview(caption(L("昵称"), frame: NSRect(x: 0, y: 124, width: 70, height: 18)))
        let nameField = NSTextField(frame: NSRect(x: 76, y: 120, width: 284, height: 24))
        nameField.stringValue = nickname
        nameField.placeholderString = L("例如：日常 / 客户资料")
        nameField.bezelStyle = .roundedBezel
        nameField.font = NSFont.systemFont(ofSize: 13)
        accessory.addSubview(nameField)

        accessory.addSubview(caption(L("备注"), frame: NSRect(x: 0, y: 94, width: 70, height: 18)))
        let noteField = NSTextField(frame: NSRect(x: 76, y: 90, width: 284, height: 24))
        noteField.stringValue = note
        noteField.placeholderString = L("可留空")
        noteField.bezelStyle = .roundedBezel
        noteField.font = NSFont.systemFont(ofSize: 13)
        accessory.addSubview(noteField)

        accessory.addSubview(caption(L("口令"), frame: NSRect(x: 0, y: 64, width: 70, height: 18)))
        let passwordField = secureField(nickname.isEmpty ? L("要保存的口令") : L("留空表示不修改"),
                                        frame: NSRect(x: 76, y: 60, width: 284, height: 24))
        accessory.addSubview(passwordField)

        let hint = caption(ArchivePasswordVault.shared.mode == .encrypted
                           ? L("口令只加密保存在本机密码库文件里；想核对内容可以先存下，再在列表里点眼睛查看。")
                           : L("还没设置总口令：这条口令会以明文保存在本机，列表里直接可见。"),
                           frame: NSRect(x: 76, y: 26, width: 284, height: 30),
                           color: .tertiaryLabelColor, size: 10)
        accessory.addSubview(hint)

        while true {
            let alert = NSAlert()
            alert.messageText = title
            alert.accessoryView = accessory
            alert.addButton(withTitle: L("保存"))
            alert.addButton(withTitle: L("取消"))
            alert.window.initialFirstResponder = nameField
            guard alert.runModal() == .alertFirstButtonReturn else { return nil }
            let finalName = nameField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
            let finalPassword = passwordField.stringValue
            if finalName.isEmpty {
                NSSound.beep()
                continue
            }
            if nickname.isEmpty && finalPassword.isEmpty {
                NSSound.beep()
                continue
            }
            return Entry(nickname: finalName,
                         note: noteField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines),
                         password: finalPassword)
        }
    }

    /// 修改总口令：新口令两遍，同时可以改备忘提示
    static func promptChangeMasterPassword() -> Bool {
        let vault = ArchivePasswordVault.shared
        let accessory = NSView(frame: NSRect(x: 0, y: 0, width: 380, height: 168))
        accessory.addSubview(caption(L("新口令"), frame: NSRect(x: 0, y: 142, width: 70, height: 18)))
        let first = secureField("", frame: NSRect(x: 76, y: 138, width: 304, height: 24))
        accessory.addSubview(first)
        accessory.addSubview(caption(L("再输一次"), frame: NSRect(x: 0, y: 112, width: 70, height: 18)))
        let second = secureField("", frame: NSRect(x: 76, y: 108, width: 304, height: 24))
        accessory.addSubview(second)

        accessory.addSubview(caption(L("备忘提示"), frame: NSRect(x: 0, y: 82, width: 70, height: 18)))
        let hintField = NSTextField(frame: NSRect(x: 76, y: 78, width: 304, height: 24))
        hintField.stringValue = vault.hint
        hintField.placeholderString = L("可选，例如：老地方那串 + 年份")
        hintField.bezelStyle = .roundedBezel
        hintField.font = NSFont.systemFont(ofSize: 13)
        accessory.addSubview(hintField)

        accessory.addSubview(caption(L("整库会用新口令重新加密；提示为明文，连错 3 次进入等待时显示。已经导出的旧备份仍然只认导出时的口令。"),
                                     frame: NSRect(x: 0, y: 8, width: 380, height: 62),
                                     color: .tertiaryLabelColor, size: 10))
        while true {
            let alert = NSAlert()
            alert.messageText = L("修改总口令")
            alert.accessoryView = accessory
            alert.addButton(withTitle: L("修改"))
            alert.addButton(withTitle: L("取消"))
            alert.window.initialFirstResponder = first
            guard alert.runModal() == .alertFirstButtonReturn else { return false }
            if first.stringValue.count < 6 || first.stringValue != second.stringValue {
                second.stringValue = ""
                NSSound.beep()
                continue
            }
            do {
                try vault.changeMasterPassword(newPassword: first.stringValue,
                                               hint: hintField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines))
                return true
            } catch {
                let failure = NSAlert()
                failure.messageText = L("修改失败")
                failure.informativeText = error.localizedDescription
                failure.runModal()
                return false
            }
        }
    }

    /// 导入备份时输入该备份对应的总口令
    static func promptBackupPassword() -> String? {
        let field = secureField(L("该备份导出时的总口令"), frame: NSRect(x: 0, y: 0, width: 300, height: 24))
        let alert = NSAlert()
        alert.messageText = L("输入备份口令")
        alert.informativeText = L("备份文件是加密的，需要用导出它的那个总口令打开。")
        alert.accessoryView = field
        alert.addButton(withTitle: L("导入"))
        alert.addButton(withTitle: L("取消"))
        alert.window.initialFirstResponder = field
        guard alert.runModal() == .alertFirstButtonReturn else { return nil }
        let value = field.stringValue
        return value.isEmpty ? nil : value
    }
}
