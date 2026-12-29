import Foundation
import AppKit

// MARK: - 菜单描述

/// 「移动到相邻窗格」菜单里的一个目标窗格
struct PaneMoveTarget {
    let paneIndex: Int
    /// 目标在菜单里的标题（只有一个目标时就是一级标题，多个目标时是二级标题）
    let title: String
    /// 目标窗格当前目录与源目录相同（或不可用）时为 false，对应菜单项置灰
    let enabled: Bool
}

/// 「移动到相邻窗格」的一级菜单：标题 + 目标列表
struct PaneMoveMenuItem {
    let title: String
    let targets: [PaneMoveTarget]
}

/// 按窗格布局推导「移动到相邻窗格」的文案与目标窗格。
/// 窗格索引约定与 MainViewController.rebuildContentArea 一致：
/// 左右 = 0 左 / 1 右；上下 = 0 上 / 1 下；
/// 左一右二 = 0 左整列 / 1 右上 / 2 右下；
/// 左二右一 = 0 左上 / 1 左下 / 2 右整列；
/// 四窗格 = 0 左上 / 1 左下 / 2 右上 / 3 右下。
enum PaneMoveGeometry {
    /// 能不能从这个窗格搬到那个窗格：自己是自己不行，两个窗格当前目录相同也不行。
    /// 右键菜单的置灰和鼠标拖放的校验都走这一处，避免两边判定分叉。
    static func canMove(from sourcePane: PaneViewController, to targetPane: PaneViewController) -> Bool {
        guard sourcePane !== targetPane else { return false }
        return targetPane.currentURL.standardizedFileURL != sourcePane.currentURL.standardizedFileURL
    }

    static func spec(layout: PaneLayout, paneIndex: Int) -> (title: String, targets: [(index: Int, title: String)])? {
        switch layout {
        case .single:
            return nil
        case .twoColumns:
            switch paneIndex {
            case 0: return (L("移动到右侧窗格"), [(1, L("移动到右侧窗格"))])
            case 1: return (L("移动到左侧窗格"), [(0, L("移动到左侧窗格"))])
            default: return nil
            }
        case .twoRows:
            switch paneIndex {
            case 0: return (L("移动到下方窗格"), [(1, L("移动到下方窗格"))])
            case 1: return (L("移动到上方窗格"), [(0, L("移动到上方窗格"))])
            default: return nil
            }
        case .threeLeftOne:
            // 左一（整列） | 右侧上下各一
            switch paneIndex {
            case 0:
                return (L("移动到右侧窗格"), [(1, L("移动到右侧上方窗格")), (2, L("移动到右侧下方窗格"))])
            case 1, 2:
                return (L("移动到左侧窗格"), [(0, L("移动到左侧窗格"))])
            default:
                return nil
            }
        case .threeLeftTwo:
            // 左侧上下各一 | 右一（整列）
            switch paneIndex {
            case 0, 1:
                return (L("移动到右侧窗格"), [(2, L("移动到右侧窗格"))])
            case 2:
                return (L("移动到左侧窗格"), [(0, L("移动到左侧上方窗格")), (1, L("移动到左侧下方窗格"))])
            default:
                return nil
            }
        case .four:
            // 左右各一列，每列上下各一
            switch paneIndex {
            case 0, 1:
                return (L("移动到右侧窗格"), [(2, L("移动到右侧上方窗格")), (3, L("移动到右侧下方窗格"))])
            case 2, 3:
                return (L("移动到左侧窗格"), [(0, L("移动到左侧上方窗格")), (1, L("移动到左侧下方窗格"))])
            default:
                return nil
            }
        }
    }
}

// MARK: - 冲突弹窗

/// 冲突时用户的选择
enum PaneMoveConflictChoice {
    case cancelMove
    case overwrite
    case skip
    case merge
}

private enum PaneMoveDialog {
    /// 同名项目冲突。按钮顺序按 macOS 习惯：左边是取消类，右边是默认按钮。
    /// 从左到右为「取消移动」「跳过此文件」「覆盖」，覆盖为默认按钮（回车触发）。
    static func askFileConflict(name: String, window: NSWindow?) -> PaneMoveConflictChoice {
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = L("目标窗格中已存在“\(name)”")
        alert.informativeText = L("目标窗格的这个位置已经有同名项目。\n\n")
            + L("取消移动：停止整次移动，源文件全部保持原样\n")
            + L("跳过此文件：这次不动它，继续移动其余项目\n")
            + L("覆盖：用源项目替换目标里的同名项目（先完整复制并核对，成功后才替换）")
        alert.addButton(withTitle: L("覆盖"))
        alert.addButton(withTitle: L("跳过此文件"))
        alert.addButton(withTitle: L("取消移动"))
        switch alert.runModal() {
        case .alertFirstButtonReturn: return .overwrite
        case .alertSecondButtonReturn: return .skip
        default: return .cancelMove
        }
    }

    /// 同名文件夹冲突：从左到右为「取消移动」「跳过此文件夹」「合并」，合并为默认按钮
    static func askFolderConflict(name: String, window: NSWindow?) -> PaneMoveConflictChoice {
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = L("目标窗格中已存在同名文件夹“\(name)”")
        alert.informativeText = L("取消移动：停止整次移动，源文件全部保持原样\n")
            + L("跳过此文件夹：这次不动这个文件夹，继续移动其余项目\n")
            + L("合并：把源文件夹里的内容移进目标文件夹，里面再遇到同名项目会逐项询问")
        alert.addButton(withTitle: L("合并"))
        alert.addButton(withTitle: L("跳过此文件夹"))
        alert.addButton(withTitle: L("取消移动"))
        switch alert.runModal() {
        case .alertFirstButtonReturn: return .merge
        case .alertSecondButtonReturn: return .skip
        default: return .cancelMove
        }
    }
}

// MARK: - 移动引擎

/// 「移动到相邻窗格」的执行引擎。
/// 移动策略：同一卷内（含 SMB 等网络挂载）直接发服务端改名——原子、不搬运字节、不产生删除记录；
/// 只有跨卷、或服务端拒绝改名时，才退回收「复制到目标 → 逐项核对 → 删源」。
/// 覆盖同名项目仍走「先复制到隐藏临时名、核对通过再替换」，任何一步失败都不会丢数据。
enum PaneMoveEngine {
    struct Result {
        var movedCount: Int = 0
        var skipped: [String] = []
        var cancelled = false
        var failures: [String] = []

        var hasChanges: Bool { movedCount > 0 }
    }

    private enum Step {
        /// 同一文件系统内直接改名：不搬运字节，瞬间完成
        case rename(source: URL, destination: URL)
        /// 复制一项到目标路径；replacing 表示目标已存在、需要在核对通过后替换
        case copy(source: URL, destination: URL, replacing: Bool, size: Int64)
        /// 合并结束后，源文件夹若已空则删掉它
        case removeSourceFolderIfEmpty(URL)
    }

    /// 冲突决策方式：正常运行时弹窗询问，自检时可以注入固定答案
    typealias ConflictResolver = (_ name: String, _ isFolderConflict: Bool) -> PaneMoveConflictChoice

    /// 把 items 移动到 directory 里
    static func move(_ items: [URL], into directory: URL, window: NSWindow?,
                     resolver: ConflictResolver? = nil) -> Result {
        var result = Result()
        guard !items.isEmpty else { return result }

        // 只读卷上的项目删不掉源文件，提前拦下，避免搬了一半才发现
        if let readOnly = items.first(where: { FileOperations.isOnReadOnlyVolume($0) }) {
            result.failures.append(L("“\(readOnly.lastPathComponent)”位于只读卷上，无法移动"))
            return result
        }
        // 目标目录必须存在（正常情况就是目标窗格的当前目录）
        var isDirectory: ObjCBool = false
        if !FileManager.default.fileExists(atPath: directory.path, isDirectory: &isDirectory) || !isDirectory.boolValue {
            result.failures.append(L("目标位置不存在或不是文件夹：\(directory.path)"))
            return result
        }
        // 不能把文件夹移进它自己内部
        for item in items where directory.standardizedFileURL.path.hasPrefix(item.standardizedFileURL.path + "/") {
            result.failures.append(L("不能把“\(item.lastPathComponent)”移动到它自己里面"))
            return result
        }

        // ===== 阶段 1：主线程把所有冲突问清楚，生成执行计划（此时还没有动任何文件）=====
        let planner = PaneMovePlanner(window: window, resolver: resolver)
        for item in items {
            let destination = directory.appendingPathComponent(item.lastPathComponent)
            // 目标就是它自己（两个窗格在同一目录）不做任何事
            if destination.standardizedFileURL == item.standardizedFileURL { continue }
            if !planner.plan(source: item, destination: destination) { break }
        }
        result.skipped = planner.skipped
        if planner.cancelled {
            result.cancelled = true
            return result
        }
        guard !planner.steps.isEmpty else { return result }

        // ===== 阶段 2：按计划搬运（后台线程 + 进度窗，主线程嵌套 runloop 保持响应）=====
        let state = CopyProgressState()
        // 全部走改名时不开进度窗：改名没有进度可讲，开窗只会闪一下
        let showProgress = planner.hasCopyStep &&
            (planner.totalBytes >= 4 * 1024 * 1024 || planner.moveStepCount >= 20)
        var controller: CopyProgressWindowController?
        if showProgress {
            let sourceLabel = items.first?.deletingLastPathComponent().lastPathComponent ?? L("项目")
            let progress = CopyProgressWindowController(state: state,
                                                       totalBytes: max(planner.totalBytes, 1),
                                                       source: sourceLabel,
                                                       destination: directory.lastPathComponent,
                                                       move: true,
                                                       itemCount: planner.moveStepCount)
            progress.setCancelHandler { state.cancel() }
            progress.show()
            controller = progress
        }

        let steps = planner.steps
        let doneLock = NSLock()
        var done = false
        var moved = 0
        var cancelled = false
        var failures: [String] = []

        DispatchQueue.global(qos: .userInitiated).async {
            var copied = 0
            var stop = false
            for step in steps {
                if state.isCancelled { stop = true; break }
                switch step {
                case .rename(let source, let destination):
                    if FileOperations.renameDirect(source, to: destination) {
                        copied += 1
                    } else {
                        // 服务端拒绝改名（权限 / 目标被占 / 对方文件系统不支持）→ 退回复制 + 校验 + 删源
                        do {
                            try copyVerified(source: source, destination: destination,
                                             replacing: false, state: state)
                            copied += 1
                        } catch {
                            if !state.isCancelled {
                                failures.append("\(source.lastPathComponent)：\(error.localizedDescription)")
                            }
                            stop = true
                        }
                    }
                case .copy(let source, let destination, let replacing, let size):
                    state.setCurrentFile(source.lastPathComponent, index: copied, total: size,
                                         folder: isRealFolder(source))
                    do {
                        try copyVerified(source: source, destination: destination,
                                         replacing: replacing, state: state)
                        copied += 1
                    } catch {
                        // 用户点取消不是失败：不弹「移动失败」，只在状态栏说已取消
                        if !state.isCancelled {
                            failures.append("\(source.lastPathComponent)：\(error.localizedDescription)")
                        }
                        stop = true
                    }
                case .removeSourceFolderIfEmpty(let folder):
                    let children = (try? FileManager.default.contentsOfDirectory(
                        at: folder, includingPropertiesForKeys: nil, options: [])) ?? []
                    if children.isEmpty { try? FileManager.default.removeItem(at: folder) }
                }
                if stop { break }
            }
            doneLock.lock()
            done = true
            moved = copied
            cancelled = stop
            doneLock.unlock()
        }

        // 主线程跑嵌套 runloop：进度刷新、暂停、取消都能响应（与 copyItems 同一套做法）
        let deadline = Date().addingTimeInterval(3600)
        while true {
            RunLoop.current.run(mode: .default, before: Date().addingTimeInterval(0.05))
            doneLock.lock()
            let finished = done
            doneLock.unlock()
            if finished { break }
            if Date() > deadline {
                state.cancel()
                controller?.closeWindow()
                result.failures.append(L("操作超时，已停止"))
                return result
            }
        }
        doneLock.lock()
        result.movedCount = moved
        result.failures.append(contentsOf: failures)
        doneLock.unlock()

        // 用户点了取消，或中途因出错停下，都算「没有全部完成」
        let userCancelled = state.isCancelled
        result.cancelled = cancelled || userCancelled
        controller?.finish(success: failures.isEmpty && !result.cancelled)
        return result
    }

    // MARK: - 计划

    private final class PaneMovePlanner {
        private let window: NSWindow?
        private let resolver: ConflictResolver?
        private(set) var steps: [Step] = []
        private(set) var skipped: [String] = []
        private(set) var cancelled = false
        private(set) var totalBytes: Int64 = 0

        var copyStepCount: Int { steps.filter { if case .copy = $0 { return true }; return false }.count }
        /// 需要真正搬运字节的步骤只有 copy；全是 rename 时不必开进度窗
        var hasCopyStep: Bool { copyStepCount > 0 }
        /// 实际要动文件的步骤数（合并收尾的空目录清理不算）
        var moveStepCount: Int {
            steps.filter { if case .removeSourceFolderIfEmpty = $0 { return false }; return true }.count
        }

        init(window: NSWindow?, resolver: ConflictResolver?) {
            self.window = window
            self.resolver = resolver
        }

        private func ask(name: String, isFolderConflict: Bool) -> PaneMoveConflictChoice {
            if let resolver { return resolver(name, isFolderConflict) }
            return isFolderConflict
                ? PaneMoveDialog.askFolderConflict(name: name, window: window)
                : PaneMoveDialog.askFileConflict(name: name, window: window)
        }

        /// 规划把 source 放到 destination；返回 false 表示用户要求取消整次移动
        func plan(source: URL, destination: URL) -> Bool {
            let fm = FileManager.default
            let exists = fm.fileExists(atPath: destination.path)

            if !exists {
                appendCopy(source: source, destination: destination, replacing: false)
                return true
            }

            var destinationIsDir: ObjCBool = false
            _ = fm.fileExists(atPath: destination.path, isDirectory: &destinationIsDir)
            let sourceIsFolder = PaneMoveEngine.isRealFolder(source)

            if sourceIsFolder && destinationIsDir.boolValue {
                switch ask(name: source.lastPathComponent, isFolderConflict: true) {
                case .cancelMove:
                    cancelled = true
                    return false
                case .skip:
                    skipped.append(source.lastPathComponent)
                    return true
                case .merge:
                    let children = (try? fm.contentsOfDirectory(at: source,
                                                                includingPropertiesForKeys: nil,
                                                                options: [])) ?? []
                    for child in children.sorted(by: { $0.lastPathComponent < $1.lastPathComponent }) {
                        let target = destination.appendingPathComponent(child.lastPathComponent)
                        if !plan(source: child, destination: target) { return false }
                    }
                    steps.append(.removeSourceFolderIfEmpty(source))
                    return true
                case .overwrite:
                    appendCopy(source: source, destination: destination, replacing: true)
                    return true
                }
            }

            switch ask(name: source.lastPathComponent, isFolderConflict: false) {
            case .cancelMove:
                cancelled = true
                return false
            case .skip:
                skipped.append(source.lastPathComponent)
                return true
            case .overwrite, .merge:
                appendCopy(source: source, destination: destination, replacing: true)
                return true
            }
        }

        private func appendCopy(source: URL, destination: URL, replacing: Bool) {
            // 同卷且目标位置还是空的：直接记一条改名，连大小都不用统计
            // （网络卷上递归统计大小才是拖个文件夹就卡死的主因）
            if !replacing && FileOperations.sameVolume(source, destination.deletingLastPathComponent()) {
                steps.append(.rename(source: source, destination: destination))
                return
            }
            let size = FileOperations.recursiveSize(of: source)
            totalBytes += size
            steps.append(.copy(source: source, destination: destination, replacing: replacing, size: size))
        }
    }

    // MARK: - 执行与校验

    /// 复制一项并核对，核对通过才删源。
    /// 覆盖目标时先复制到隐藏临时名，核对通过后替换，避免中途失败把目标弄丢。
    private static func copyVerified(source: URL, destination: URL, replacing: Bool,
                                     state: CopyProgressState?) throws {
        let fm = FileManager.default
        if !replacing {
            // 目标原本不存在：中途取消或出错时，这份半成品必须清掉，
            // 不能在目标窗格里留下一个看似完整、实则截断的文件。
            let existedBefore = fm.fileExists(atPath: destination.path)
            do {
                try FileOperations.copyRobust(from: source, to: destination, state: state)
            } catch {
                if !existedBefore { try? fm.removeItem(at: destination) }
                throw error
            }
            if let problem = verify(source: source, copy: destination) {
                try? fm.removeItem(at: destination)
                throw NSError(domain: "PaneMove", code: 1,
                              userInfo: [NSLocalizedDescriptionKey: problem])
            }
            try fm.removeItem(at: source)
            return
        }

        let parent = destination.deletingLastPathComponent()
        let temporary = parent.appendingPathComponent(".mhspace-move-\(UUID().uuidString)")
        do {
            try FileOperations.copyRobust(from: source, to: temporary, state: state)
            if let problem = verify(source: source, copy: temporary) {
                throw NSError(domain: "PaneMove", code: 2,
                              userInfo: [NSLocalizedDescriptionKey: problem])
            }
            if fm.fileExists(atPath: destination.path) {
                try fm.removeItem(at: destination)
            }
            try fm.moveItem(at: temporary, to: destination)
            try fm.removeItem(at: source)
        } catch {
            // 临时副本没用了，清掉；源文件与目标都保持原样
            try? fm.removeItem(at: temporary)
            throw error
        }
    }

    /// 复制结果核对：返回 nil 表示完全一致，否则返回问题描述
    private static func verify(source: URL, copy: URL) -> String? {
        let fm = FileManager.default
        // 符号链接：目标必须是指向同一位置的链接
        if let link = try? fm.destinationOfSymbolicLink(atPath: source.path) {
            guard let copiedLink = try? fm.destinationOfSymbolicLink(atPath: copy.path) else {
                return L("符号链接没有正确复制")
            }
            return copiedLink == link ? nil : L("符号链接指向与原项目不一致")
        }

        var isDir: ObjCBool = false
        guard fm.fileExists(atPath: source.path, isDirectory: &isDir) else {
            return L("源项目已不存在")
        }
        if isDir.boolValue {
            guard let origin = treeSnapshot(of: source) else { return L("无法读取源文件夹") }
            guard let copied = treeSnapshot(of: copy) else { return L("无法读取目标文件夹") }
            // 只要求源侧项目全部到位且大小一致；目标里多出的项目（如 .DS_Store）不算失败
            for (relative, size) in origin {
                guard let copiedSize = copied[relative] else {
                    return L("目标缺少项目：\(relative)")
                }
                if copiedSize != size {
                    return L("项目大小不一致：\(relative)")
                }
            }
            return nil
        }

        guard let sourceSize = fileSize(source), let copySize = fileSize(copy) else {
            return L("无法读取目标文件大小")
        }
        return sourceSize == copySize ? nil : L("文件大小与源不一致")
    }

    private static func fileSize(_ url: URL) -> Int64? {
        guard let number = try? FileManager.default.attributesOfItem(atPath: url.path)[.size] as? NSNumber else {
            return nil
        }
        return number.int64Value
    }

    /// 目录树快照：相对路径 → 字节数（文件夹记 -1）
    private static func treeSnapshot(of root: URL) -> [String: Int64]? {
        let fm = FileManager.default
        let keys: [URLResourceKey] = [.isDirectoryKey, .fileSizeKey]
        guard let enumerator = fm.enumerator(at: root, includingPropertiesForKeys: keys,
                                             options: [], errorHandler: { _, _ in true }) else {
            return nil
        }
        var snapshot: [String: Int64] = [:]
        let rootComponents = root.standardizedFileURL.pathComponents
        for case let url as URL in enumerator {
            let values = try? url.resourceValues(forKeys: Set(keys))
            let relative = url.standardizedFileURL.pathComponents.dropFirst(rootComponents.count)
                .joined(separator: "/")
            guard !relative.isEmpty else { continue }
            snapshot[relative] = values?.isDirectory == true ? -1 : Int64(values?.fileSize ?? 0)
        }
        return snapshot
    }

    /// 真正的文件夹（.app 等包按单个项目对待，与列表里的显示一致）
    static func isRealFolder(_ url: URL) -> Bool {
        guard let values = try? url.resourceValues(forKeys: [.isDirectoryKey, .isPackageKey]) else {
            return false
        }
        return values.isDirectory == true && values.isPackage != true
    }
}
