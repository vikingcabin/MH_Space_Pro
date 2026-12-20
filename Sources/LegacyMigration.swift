import Foundation

/// 跨包标识的一次性数据搬运。
///
/// App 的身份由包标识决定，换标识后系统会把它当成一个全新 App：
/// `UserDefaults` 的域、`Application Support` 目录、钥匙串条目、登录项、NAS 挂载点
/// 都跟着旧标识走。不迁移就会出现「升级后设置、NAS 密码、登录项全部消失」。
/// 这里在启动最早期按「从新到旧」的顺序搬运一遍，写完标记位后不再执行。
enum LegacyMigration {
    /// 当前身份由 Info.plist 的 `CFBundleIdentifier`（io.github.vikingcabin.mhspacepro）决定，
    /// 下面几组常量是历史包标识，仅用于读取旧数据，不要在新功能里引用。
    /// 历史包标识，越新越靠前
    private static let legacyBundleIDs = [
        "legacy.bundle.id",
        "legacy.bundle.id.early"
    ]
    /// 历史上用过的 App 支持目录名（与包标识一一对应，顺序同上）
    private static let legacySupportFolders = [
        "MH Space Pro",
        "XSpace"
    ]
    private static let currentSupportFolder = "MH Space Pro"
    private static let markerKey = "mhspacepro.migratedFromLegacy"

    static func runIfNeeded() {
        let defaults = UserDefaults.standard
        guard !defaults.bool(forKey: markerKey) else { return }
        migratePreferences()
        migrateSupportFolders()
        removeLegacyLaunchAgents()
        migrateNASMountRoot()
        // NAS 密码不做启动期搬家：读旧服务名会弹系统钥匙串询问，挂在启动阶段会把整个
        // applicationDidFinishLaunching 卡在弹窗上（实测：窗口出不来）。改由
        // NASKeychain.load 在真正要用密码时读一次旧服务名，读到即顺手写入新服务名。
        defaults.set(true, forKey: markerKey)
    }

    /// 把旧域里的键逐个搬到当前域；已存在的键不覆盖，避免覆盖用户改名后的新设置
    private static func migratePreferences() {
        let defaults = UserDefaults.standard
        for oldID in legacyBundleIDs {
            guard let legacy = UserDefaults(suiteName: oldID) else { continue }
            for (key, value) in legacy.dictionaryRepresentation() where defaults.object(forKey: key) == nil {
                defaults.set(value, forKey: key)
            }
        }
        defaults.synchronize()
    }

    /// App 支持目录与日志目录：旧的 XSpace 目录搬成当前目录名；
    /// 已经叫「MH Space Pro」的（上一个标识用的名）原地沿用，不重复搬家。
    private static func migrateSupportFolders() {
        let fm = FileManager.default
        guard let supportBase = fm.urls(for: .applicationSupportDirectory, in: .userDomainMask).first,
              let libraryBase = fm.urls(for: .libraryDirectory, in: .userDomainMask).first else { return }
        for name in legacySupportFolders where name != currentSupportFolder {
            moveIfNeeded(from: supportBase.appendingPathComponent(name),
                         to: supportBase.appendingPathComponent(currentSupportFolder))
            moveIfNeeded(from: libraryBase.appendingPathComponent("Logs/\(name)"),
                         to: libraryBase.appendingPathComponent("Logs/\(currentSupportFolder)"))
        }
    }

    /// 目录整体搬家：新目录已存在时不动，避免吞掉已有数据
    private static func moveIfNeeded(from oldURL: URL, to newURL: URL) {
        let fm = FileManager.default
        guard fm.fileExists(atPath: oldURL.path),
              !fm.fileExists(atPath: newURL.path) else { return }
        try? fm.createDirectory(at: newURL.deletingLastPathComponent(),
                                withIntermediateDirectories: true)
        try? fm.moveItem(at: oldURL, to: newURL)
    }

    /// 旧登录项指向的标签已经不生效，逐条 bootout 并删除文件（开启状态由用户在偏好设置里重开）
    private static func removeLegacyLaunchAgents() {
        let fm = FileManager.default
        for label in LaunchAtLogin.legacyLabels {
            let plist = fm.homeDirectoryForCurrentUser
                .appendingPathComponent("Library/LaunchAgents/\(label).plist")
            guard fm.fileExists(atPath: plist.path) else { continue }
            let task = Process()
            task.launchPath = "/bin/launchctl"
            task.arguments = ["bootout", "gui/\(getuid())/\(label)"]
            try? task.run()
            task.waitUntilExit()
            try? fm.removeItem(at: plist)
        }
    }

    /// NAS 挂载根目录从 `MH_Space_Pro/NASMounts` 换成了 `MHSpace.NAS`。
    /// 已挂载的 SMB 卷没法改路径，只能先卸掉旧挂载点、删掉旧目录；
    /// 随后 NAS 保活（启动 5 秒一次）会按新路径把配置里的挂载点重新挂上。
    private static func migrateNASMountRoot() {
        let fm = FileManager.default
        let oldRoot = NASManager.legacyMountRootURL
        var isDirectory: ObjCBool = false
        guard fm.fileExists(atPath: oldRoot.path, isDirectory: &isDirectory), isDirectory.boolValue else { return }
        if let names = try? fm.contentsOfDirectory(atPath: oldRoot.path) {
            for name in names {
                let path = (oldRoot.path as NSString).appendingPathComponent(name)
                NASManager.shared.unmountPath(path)
                try? fm.removeItem(atPath: path)
            }
        }
        try? fm.removeItem(at: oldRoot)
        // 旧根目录的上一级（MH_Space_Pro）只为本功能存在，空掉就一并清掉
        let parent = oldRoot.deletingLastPathComponent()
        if let rest = try? fm.contentsOfDirectory(atPath: parent.path), rest.isEmpty {
            try? fm.removeItem(at: parent)
        }
    }
}
