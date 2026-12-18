import Foundation

/// 从旧名 XSpace 迁移用户数据到 MH Space Pro。
///
/// 改名同时更换了包标识，系统会把它当成一个全新 App：
/// `UserDefaults` 的域、`Application Support` 目录、钥匙串条目都按包标识隔离，
/// 不迁移就会出现「升级后所有设置、NAS 密码、自定义图标全部消失」。
/// 这里在启动最早期做一次性搬运，写完标记位后不再执行。
enum LegacyMigration {
    /// 旧包标识（改名前的 XSpace），仅用于读取历史数据，不要在新代码里引用
    private static let legacyBundleID = "legacy.bundle.id.early"
    private static let legacySupportFolder = "XSpace"
    private static let legacyLaunchAgentLabel = "legacy.bundle.id.early.startup"
    private static let markerKey = "mh_space_pro.migratedFromXSpace"

    static func runIfNeeded() {
        let defaults = UserDefaults.standard
        guard !defaults.bool(forKey: markerKey) else { return }
        migratePreferences()
        migrateFolder(.applicationSupportDirectory, name: legacySupportFolder)
        migrateFolder(.libraryDirectory, name: "Logs/\(legacySupportFolder)")
        removeLegacyLaunchAgent()
        NASKeychain.migrateLegacyService()
        defaults.set(true, forKey: markerKey)
    }

    /// 把旧域里的键逐个搬到当前域；已存在的键不覆盖，避免覆盖用户改名后的新设置
    private static func migratePreferences() {
        guard let legacy = UserDefaults(suiteName: legacyBundleID) else { return }
        let defaults = UserDefaults.standard
        for (key, value) in legacy.dictionaryRepresentation() where defaults.object(forKey: key) == nil {
            defaults.set(value, forKey: key)
        }
        defaults.synchronize()
    }

    /// 目录整体搬家：新目录已存在时不动，避免吞掉已有数据
    private static func migrateFolder(_ searchPath: FileManager.SearchPathDirectory,
                                      name: String) {
        let fm = FileManager.default
        guard let base = fm.urls(for: searchPath, in: .userDomainMask).first else { return }
        let oldURL = base.appendingPathComponent(name)
        let newURL = base.appendingPathComponent(existingName(for: name))
        guard fm.fileExists(atPath: oldURL.path),
              !fm.fileExists(atPath: newURL.path) else { return }
        try? fm.createDirectory(at: newURL.deletingLastPathComponent(),
                                withIntermediateDirectories: true)
        try? fm.moveItem(at: oldURL, to: newURL)
    }

    /// 目录名里的旧名换成新名（保留 Logs/ 这样的前缀层级）
    private static func existingName(for legacyPath: String) -> String {
        let components = legacyPath.split(separator: "/").map(String.init)
        guard let lastComponent = components.last else { return legacyPath }
        let renamed = lastComponent == legacySupportFolder ? "MH Space Pro" : lastComponent
        return (components.dropLast() + [renamed]).joined(separator: "/")
    }

    /// 旧的登录项指向已经不存在的 /Applications/XSpace.app，直接卸载清理
    private static func removeLegacyLaunchAgent() {
        let fm = FileManager.default
        let plist = fm.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/LaunchAgents/\(legacyLaunchAgentLabel).plist")
        guard fm.fileExists(atPath: plist.path) else { return }
        let task = Process()
        task.launchPath = "/bin/launchctl"
        task.arguments = ["bootout", "gui/\(getuid())/\(legacyLaunchAgentLabel)"]
        try? task.run()
        task.waitUntilExit()
        try? fm.removeItem(at: plist)
    }
}
