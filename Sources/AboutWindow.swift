import Foundation
import AppKit

// MARK: - 关于窗（自定义窗口，仿 PAZ 样式：图标 / 标题 / 描述 / 版本 / 第三方清单 / 许可链接 / 署名）

final class AboutWindow: NSWindowController {
    /// 强引用持有，避免关闭后控制器被释放
    private static var instance: AboutWindow?

    private let windowWidth: CGFloat = 420
    private let windowHeight: CGFloat = 580
    private var licenseWindow: NSWindow?

    /// 首发年份钉死；结束年份随当前年份自动推进（2026–2026，明年打开即 2026–2027）
    private static let firstYear = 2026
    private static var currentYear: Int {
        Calendar.current.component(.year, from: Date())
    }

    private override init(window: NSWindow?) {
        super.init(window: window)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    static func show() {
        if let existing = instance {
            existing.showWindow(nil)
            existing.window?.makeKeyAndOrderFront(nil)
            return
        }
        let controller = AboutWindow(window: nil)
        controller.buildWindow()
        instance = controller
        controller.showWindow(nil)
        NSApp.activate(ignoringOtherApps: true)
        controller.window?.makeKeyAndOrderFront(nil)
    }

    private func buildWindow() {
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: windowWidth, height: windowHeight),
                              styleMask: [.titled, .closable, .miniaturizable],
                              backing: .buffered, defer: false)
        window.title = L("关于 MH Space Pro")
        window.isReleasedWhenClosed = false
        window.center()
        self.window = window

        let root = NSView(frame: window.contentView!.bounds)
        root.autoresizingMask = [.width, .height]
        window.contentView = root

        let margin: CGFloat = 32
        let contentWidth = windowWidth - margin * 2

        // 应用图标（顶部居中）
        let icon = NSImageView(frame: NSRect(x: (windowWidth - 88) / 2, y: windowHeight - 120, width: 88, height: 88))
        if let iconURL = Bundle.main.url(forResource: "MH Space Pro", withExtension: "icns"),
           let image = NSImage(contentsOf: iconURL) {
            icon.image = image
        }
        icon.imageScaling = .scaleProportionallyUpOrDown
        root.addSubview(icon)

        var y = windowHeight - 140

        // 大标题（居中）
        let title = NSTextField(labelWithString: "MH Space Pro")
        title.font = .boldSystemFont(ofSize: 22)
        title.alignment = .center
        title.frame = NSRect(x: margin, y: y - 30, width: contentWidth, height: 30)
        root.addSubview(title)
        y -= 52

        // 描述（左对齐，自动折行）
        let description = NSTextField(wrappingLabelWithString: L("一个 Mac 上轻量级的多窗格文件管理器，集成截图与 7-Zip 功能。"))
        description.font = .systemFont(ofSize: 13)
        description.alignment = .left
        description.frame = NSRect(x: margin, y: y - 56, width: contentWidth, height: 56)
        root.addSubview(description)
        y -= 76

        // 版本
        let version = NSTextField(labelWithString: L("版本 \(AppInfo.version)"))
        version.font = .systemFont(ofSize: 13)
        version.frame = NSRect(x: margin, y: y - 20, width: contentWidth, height: 20)
        root.addSubview(version)
        y -= 34

        // 第三方清单
        let heading = NSTextField(labelWithString: L("使用的第三方项目代码 / 参考："))
        heading.font = .systemFont(ofSize: 13)
        heading.frame = NSRect(x: margin, y: y - 20, width: contentWidth, height: 20)
        root.addSubview(heading)
        y -= 26

        let thirdParty = NSTextField(wrappingLabelWithString: L("· 7-Zip / LZMA SDK — Igor Pavlov（LGPL-2.1+，含 unRAR 许可限制）"))
        thirdParty.font = .systemFont(ofSize: 13)
        thirdParty.frame = NSRect(x: margin, y: y - 40, width: contentWidth, height: 40)
        root.addSubview(thirdParty)
        y -= 52

        // 许可链接（链接样式按钮，点开内嵌许可弹窗）
        let licenseLink = NSButton(title: L("第三方许可与免责声明…"), target: self,
                                   action: #selector(showLicense(_:)))
        licenseLink.isBordered = false
        licenseLink.font = .systemFont(ofSize: 13)
        licenseLink.contentTintColor = .controlAccentColor
        licenseLink.frame = NSRect(x: margin, y: y - 20, width: 260, height: 22)
        root.addSubview(licenseLink)
        y -= 40

        // 好按钮（整宽，强调色）
        // 上移为底部三行签名让出空间：按钮 106~142，签名区 16~70，两者留 36pt 呼吸位
        let ok = NSButton(title: L("好"), target: self, action: #selector(closeAbout(_:)))
        ok.bezelStyle = .rounded
        ok.font = .boldSystemFont(ofSize: 14)
        ok.keyEquivalent = "\r"
        ok.frame = NSRect(x: margin, y: 106, width: contentWidth, height: 36)
        root.addSubview(ok)

        // 底部三行（灰色居中）：版权 / 作者 / 免责声明
        // 行高 18、行距 18，与 12pt 字号匹配；底部留 16pt，不贴窗口圆角
        let yearRange = Self.currentYear > Self.firstYear
            ? "\(Self.firstYear)–\(Self.currentYear)"
            : "\(Self.firstYear)"
        let footerLineHeight: CGFloat = 18

        let copyrightLine = NSTextField(labelWithString: L("Copyright © \(yearRange) vikingcabin"))
        copyrightLine.font = .systemFont(ofSize: 12)
        copyrightLine.alignment = .center
        copyrightLine.textColor = .secondaryLabelColor
        copyrightLine.frame = NSRect(x: margin, y: 52, width: contentWidth, height: footerLineHeight)
        root.addSubview(copyrightLine)

        let authorLine = NSTextField(labelWithString: L("作者：GitHub 上的vikingcabin"))
        authorLine.font = .systemFont(ofSize: 12)
        authorLine.alignment = .center
        authorLine.textColor = .secondaryLabelColor
        authorLine.frame = NSRect(x: margin, y: 34, width: contentWidth, height: footerLineHeight)
        root.addSubview(authorLine)

        let disclaimerLine = NSTextField(labelWithString: L("本程序按现状提供，不提供任何担保。"))
        disclaimerLine.font = .systemFont(ofSize: 12)
        disclaimerLine.alignment = .center
        disclaimerLine.textColor = .secondaryLabelColor
        disclaimerLine.frame = NSRect(x: margin, y: 16, width: contentWidth, height: footerLineHeight)
        root.addSubview(disclaimerLine)
    }

    @objc private func closeAbout(_ sender: Any) {
        window?.orderOut(nil)
    }

    /// 内嵌弹窗展示 7-Zip 许可全文（LICENSE.txt + unRAR 许可限制文本）
    @objc private func showLicense(_ sender: Any) {
        if let existing = licenseWindow {
            existing.makeKeyAndOrderFront(nil)
            return
        }

        var licenseText = ""
        if let licenseURL = Bundle.main.url(forResource: "7zip-LICENSE", withExtension: "txt"),
           let text = try? String(contentsOf: licenseURL, encoding: .utf8) {
            licenseText = text
        } else {
            licenseText = L("未在应用包内找到 7-Zip 许可文本。")
        }
        if let unrarURL = Bundle.main.url(forResource: "unRar-License", withExtension: "txt"),
           let text = try? String(contentsOf: unrarURL, encoding: .utf8) {
            licenseText += "\n\n————————————————————\n\n" + text
        }

        let panel = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 560, height: 420),
                             styleMask: [.titled, .closable, .resizable],
                             backing: .buffered, defer: false)
        panel.title = L("第三方许可与免责声明")
        panel.isReleasedWhenClosed = false
        panel.center()

        let root = NSView(frame: panel.contentView!.bounds)
        root.autoresizingMask = [.width, .height]
        panel.contentView = root

        let scroll = NSScrollView(frame: NSRect(x: 16, y: 52, width: 528, height: 340))
        scroll.hasVerticalScroller = true
        scroll.autoresizingMask = [.width, .height]
        let textView = NSTextView(frame: scroll.bounds)
        textView.isEditable = false
        textView.isSelectable = true
        textView.font = .systemFont(ofSize: 11)
        textView.string = licenseText
        scroll.documentView = textView
        root.addSubview(scroll)

        let ok = NSButton(title: L("好"), target: nil, action: #selector(NSWindow.close))
        ok.bezelStyle = .rounded
        ok.frame = NSRect(x: 220, y: 12, width: 120, height: 28)
        root.addSubview(ok)

        licenseWindow = panel
        panel.isReleasedWhenClosed = false
        panel.makeKeyAndOrderFront(nil)
    }
}

/// 版本号（Info.plist 的 CFBundleShortVersionString），关于窗与别处共用
enum AppInfo {
    static var version: String {
        let short = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0.0"
        let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "1"
        return "\(short)（Build \(build)）"
    }
}
