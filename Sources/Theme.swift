import AppKit

/// 界面外观（浅色 / 深色 / 跟随系统）
enum AppAppearance: String, CaseIterable {
    case system
    case light
    case dark
}

/// 全局主题：外观应用与少量需要随浅/深色变化的颜色。
/// 其余界面统一使用系统语义色（labelColor / controlBackgroundColor 等），系统会自动适配。
enum Theme {
    /// 把当前外观设置应用到整个 App：
    /// - 跟随系统：清掉强制外观，交给系统；
    /// - 浅色 / 深色：强制使用对应外观，不受系统设置影响。
    static func applyAppearance() {
        let appearance: NSAppearance?
        switch AppSettings.appAppearance {
        case .system: appearance = nil
        case .light: appearance = NSAppearance(named: .aqua)
        case .dark: appearance = NSAppearance(named: .darkAqua)
        }
        NSApp.appearance = appearance
        for window in NSApp.windows {
            // 窗口级外观必须同步清除，否则之前强制过的深色会一直生效
            window.appearance = appearance
            window.contentView?.needsDisplay = true
        }
    }

    private static func isDark(_ appearance: NSAppearance?) -> Bool {
        (appearance ?? NSApp.effectiveAppearance).bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
    }

    /// 深浅两套颜色按当前外观取色（供绘制时使用）
    static func color(dark: NSColor, light: NSColor, appearance: NSAppearance? = nil) -> NSColor {
        isDark(appearance) ? dark : light
    }

    /// 给 layer 赋色时必须先解析成具体颜色，浅/深切换后要重新调用
    static func cgColor(_ color: NSColor, appearance: NSAppearance?) -> CGColor {
        var resolved = color.cgColor
        let target = appearance ?? NSApp.effectiveAppearance
        target.performAsCurrentDrawingAppearance { resolved = color.cgColor }
        return resolved
    }

    // MARK: - 窗格边框

    static func paneBorder(appearance: NSAppearance? = nil) -> NSColor {
        color(dark: NSColor(srgbRed: 0, green: 0, blue: 0, alpha: 1.0),
              light: NSColor(srgbRed: 0, green: 0, blue: 0, alpha: 0.16),
              appearance: appearance)
    }

    static func activePaneBorder(appearance: NSAppearance? = nil) -> NSColor {
        color(dark: NSColor(srgbRed: 0.06, green: 0.26, blue: 0.28, alpha: 1.0),
              light: NSColor(srgbRed: 0.09, green: 0.47, blue: 0.51, alpha: 1.0),
              appearance: appearance)
    }

    // MARK: - 悬浮提示

    static func tooltipBackground(appearance: NSAppearance? = nil) -> NSColor {
        color(dark: NSColor(calibratedWhite: 0.10, alpha: 0.92),
              light: NSColor(calibratedWhite: 0.98, alpha: 0.96),
              appearance: appearance)
    }

    static func tooltipBorder(appearance: NSAppearance? = nil) -> NSColor {
        color(dark: NSColor(calibratedWhite: 1, alpha: 0.14),
              light: NSColor(calibratedWhite: 0, alpha: 0.12),
              appearance: appearance)
    }

    static func tooltipText(appearance: NSAppearance? = nil) -> NSColor {
        color(dark: .white, light: NSColor(calibratedWhite: 0.12, alpha: 1), appearance: appearance)
    }

    // MARK: - 截图编辑器工具条

    static func editorPanelBackground(appearance: NSAppearance? = nil) -> NSColor {
        color(dark: NSColor(calibratedWhite: 0.12, alpha: 0.95),
              light: NSColor(calibratedWhite: 0.96, alpha: 0.97),
              appearance: appearance)
    }

    static func editorPanelBorder(appearance: NSAppearance? = nil) -> NSColor {
        color(dark: NSColor.white.withAlphaComponent(0.12),
              light: NSColor.black.withAlphaComponent(0.10),
              appearance: appearance)
    }
}

/// 外观变化监听：NSViewController 没有 viewDidChangeEffectiveAppearance，
/// 挂一个零尺寸的辅助视图，把视图层的外观变化转发给控制器。
final class AppearanceObserverView: NSView {
    var onChange: (() -> Void)?

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        onChange?()
    }
}

extension NSView {
    /// 给 layer 上色。语义色（windowBackgroundColor 等）如果直接取 .cgColor，
    /// 会按 App 默认外观解析，切换浅/深色后就固定成旧颜色，必须在本视图外观下解析。
    func applyLayerBackground(_ color: NSColor?) {
        guard let color else { layer?.backgroundColor = nil; return }
        var resolved = color.cgColor
        effectiveAppearance.performAsCurrentDrawingAppearance { resolved = color.cgColor }
        layer?.backgroundColor = resolved
    }

    func applyLayerBorder(_ color: NSColor?) {
        guard let color else { layer?.borderColor = nil; return }
        var resolved = color.cgColor
        effectiveAppearance.performAsCurrentDrawingAppearance { resolved = color.cgColor }
        layer?.borderColor = resolved
    }
}
