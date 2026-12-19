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
        // 视图层的 effectiveAppearance 要等这一轮布局之后才稳定，
        // 立刻取色会拿到旧外观（浅色 <-> 跟随系统来回切时尤其明显），
        // 因此这里补一次下一轮 runloop 的重刷。
        NotificationCenter.default.post(name: .mhSpaceProAppearanceChanged, object: nil)
        DispatchQueue.main.async {
            NotificationCenter.default.post(name: .mhSpaceProAppearanceChanged, object: nil)
        }
    }

    /// 解析颜色时应使用的外观：按设置推算，不依赖视图里可能还没更新的 effectiveAppearance
    static var resolvedAppearance: NSAppearance {
        switch AppSettings.appAppearance {
        case .light: return NSAppearance(named: .aqua) ?? NSApp.effectiveAppearance
        case .dark: return NSAppearance(named: .darkAqua) ?? NSApp.effectiveAppearance
        case .system: return NSApp.effectiveAppearance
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

    /// 激活窗格的描边：目标观感等于参考图里的 #007CE7。
    /// 直接写 #007CE7 抓屏会偏亮（读回 #0091EC），这里按实测偏差预先压暗一档。
    static func activePaneBorder(appearance: NSAppearance? = nil) -> NSColor {
        color(dark: NSColor(srgbRed: 0.24, green: 0.58, blue: 0.97, alpha: 1.0),
              light: NSColor(srgbRed: 0.0, green: 0.404, blue: 0.888, alpha: 1.0),
              appearance: appearance)
    }

    /// 激活窗格头部那条浅蓝底：目标观感等于参考图里的 #BFDFFF，同样按实测偏差压暗一档
    static func activePaneHeader(appearance: NSAppearance? = nil) -> NSColor {
        color(dark: NSColor(srgbRed: 0.10, green: 0.21, blue: 0.36, alpha: 1.0),
              light: NSColor(srgbRed: 0.710, green: 0.851, blue: 1.0, alpha: 1.0),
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
    func applyLayerBackground(_ color: NSColor?, alpha: CGFloat = 1) {
        guard let color else { layer?.backgroundColor = nil; return }
        // 关键：透明度必须在本外观内再叠加。
        // 若调用方先 color.withAlphaComponent(x) 再取 cgColor，语义色会被按“当前默认外观”
        // 提前解析成固定 RGB，之后切浅色也刷不回白（曾导致顶部工具条一直是深灰）。
        var resolved = color.cgColor
        Theme.resolvedAppearance.performAsCurrentDrawingAppearance {
            let base = NSColor(cgColor: color.cgColor) ?? color
            resolved = alpha >= 1 ? base.cgColor : base.withAlphaComponent(alpha).cgColor
        }
        layer?.backgroundColor = resolved
    }

    func applyLayerBorder(_ color: NSColor?, alpha: CGFloat = 1) {
        guard let color else { layer?.borderColor = nil; return }
        var resolved = color.cgColor
        Theme.resolvedAppearance.performAsCurrentDrawingAppearance {
            let base = NSColor(cgColor: color.cgColor) ?? color
            resolved = alpha >= 1 ? base.cgColor : base.withAlphaComponent(alpha).cgColor
        }
        layer?.borderColor = resolved
    }
}
