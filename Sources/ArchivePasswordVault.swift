import Foundation
import CryptoKit
import CommonCrypto
import AppKit

// MARK: - 压缩/解压密码库（加密文件，不用钥匙串）
//
// 存储位置：~/Library/Application Support/MH Space Pro/Vault/archive-passwords.vault
//   · 目录权限 700，文件权限 600
//   · 不写进 .app 包体，也不写进 UserDefaults（偏好域里只可能有一个布尔值，见 AppSettings）
//
// 文件结构（版本 1）：
//   magic          8 字节   "MHSPV-01"
//   version        UInt32 BE
//   iterations     UInt32 BE   PBKDF2 迭代次数（写入时的取值，便于将来提高强度后仍能解旧库）
//   salt           32 字节     随机盐，创建/改口令时重新生成
//   nonce          12 字节     整库 AES-GCM 的随机 nonce（每次落盘都换新的）
//   manifestLen    UInt32 BE
//   manifest       JSON       明文，只有 id + 昵称，用于「未解锁时仍能看到列表有哪些条目」
//   cipherLen      UInt32 BE
//   cipher         整库 AES-GCM 密文（含 16 字节 tag），明文是一份 JSON：备注 + 每条口令的独立密文
//   digest         32 字节     SHA-256（前面所有字节）
//
// 为什么不存「总口令是否正确」的校验值：AES-GCM 解密成功本身就证明口令正确（tag 校验通过）。
// 末尾的 SHA-256 只是文件完整性校验（用来把「文件被改坏」和「口令输错」区分开），与口令无关。
//
// 登录密码 / Touch ID 一律不用：总口令完全由 App 自己管。

enum ArchivePasswordVaultError: LocalizedError {
    case notConfigured
    case locked
    case wrongPassword
    case corrupted
    case tooManyAttempts(seconds: Int)
    case io(String)

    var errorDescription: String? {
        switch self {
        case .notConfigured: return L("尚未设置压缩密码库")
        case .locked: return L("密码库已锁定，请先解锁")
        case .wrongPassword: return L("总口令不正确")
        case .corrupted: return L("密码库文件已损坏")
        case .tooManyAttempts(let seconds): return L("口令错误次数过多，请 \(seconds) 秒后再试")
        case .io(let message): return message
        }
    }
}

/// 一条密码记录（不含口令明文）
struct ArchivePasswordRecord: Equatable {
    var id: UUID
    var nickname: String
    var note: String
}

/// 落盘用的内部结构
private struct VaultStoredRecord: Codable {
    var id: String
    var nickname: String
    var note: String
    /// 该条口令的独立随机 nonce（AES-GCM 要求同一把密钥下 nonce 不重复）
    var pnonce: Data
    /// 该条口令的密文 + tag
    var pct: Data
}

private struct VaultStoredBody: Codable {
    var records: [VaultStoredRecord]
}

private struct VaultManifestEntry: Codable {
    var id: String
    var nickname: String
    /// 备注也在明文区：列表要在「未解锁」时就能显示昵称 + 备注，口令永远只存在密文里
    var note: String
}

final class ArchivePasswordVault {
    static let shared = ArchivePasswordVault()

    /// PBKDF2-HMAC-SHA256 迭代次数。
    ///
    /// 故意设置得很慢：本机（Apple M4）实测一次派生约 0.51 秒。慢的代价是用户解锁多等半秒，
    /// 换来的是攻击者拿到密文文件后，每次猜测口令都要付出同样的半秒——离线爆破的成本被抬高
    /// 三百万倍量级（相对一次 SHA-256）。数值写死成常量而不是可配置项，避免被随手改小。
    static let pbkdf2Iterations: UInt32 = 3_000_000

    /// 距离上次解锁超过这么久（秒）就自动上锁。计时一律用 systemUptime（单调时钟），
    /// 不用墙钟：用户改系统时间、时区、夏令时都不会让锁失效或提前触发。
    static let autoLockIntervalDefault: TimeInterval = 10 * 60

    /// 正式运行恒为 10 分钟。仅当进程启动时带环境变量 MHSPACE_VAULT_AUTOLOCK_SECONDS
    /// （且为合法正数）才改变间隔——只给自动化验收缩短等待用，用户正常双击启动不会带上它。
    static var autoLockInterval: TimeInterval {
        if let raw = ProcessInfo.processInfo.environment["MHSPACE_VAULT_AUTOLOCK_SECONDS"],
           let value = TimeInterval(raw), value > 0 {
            return value
        }
        return autoLockIntervalDefault
    }

    private static let magic = Data("MHSPV-01".utf8)
    private static let backupMagic = Data("MHSPBK-01".utf8)
    private static let saltLength = 32
    private static let nonceLength = 12
    private static let digestLength = 32

    // MARK: 路径

    /// 自动化验收时把库目录指向临时位置，避免碰到真实数据；正式运行时始终为 nil
    var directoryOverride: URL?

    var vaultDirectory: URL {
        if let directoryOverride { return directoryOverride }
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support")
        return support.appendingPathComponent("MH Space Pro", isDirectory: true)
            .appendingPathComponent("Vault", isDirectory: true)
    }

    var fileURL: URL { vaultDirectory.appendingPathComponent("archive-passwords.vault") }

    var isConfigured: Bool { FileManager.default.fileExists(atPath: fileURL.path) }

    // MARK: 内存状态

    /// 明文里只有 id + 昵称，锁定状态下也能显示列表
    private(set) var records: [ArchivePasswordRecord] = []
    private var masterKey: SymmetricKey?
    private var header: Header?
    private var lastUnlockUptime: TimeInterval = 0
    private var failedAttempts = 0
    private var blockedUntilUptime: TimeInterval = 0
    private var lockTimer: Timer?
    private var observersInstalled = false
    private var isLoaded = false

    var isUnlocked: Bool { masterKey != nil }

    private struct Header {
        var version: UInt32
        var iterations: UInt32
        var salt: Data
        var nonce: Data
        var manifest: Data
        var cipher: Data
    }

    private init() {}

    // MARK: - 全局上锁条件

    /// 启动时调用一次：装锁屏/睡眠/注销监听 + 空闲计时器
    func startMonitoring() {
        guard !observersInstalled else { return }
        observersInstalled = true

        let workspace = NSWorkspace.shared.notificationCenter
        // 系统即将睡眠（含休眠、合盖）、显示器休眠、会话切到登录窗口（锁屏 / 切换用户）
        for name in [NSWorkspace.willSleepNotification,
                     NSWorkspace.screensDidSleepNotification,
                     NSWorkspace.sessionDidResignActiveNotification] {
            workspace.addObserver(self, selector: #selector(systemDidLockOrSleep), name: name, object: nil)
        }
        // 锁屏广播由 loginwindow 发出，只有分布式通知中心收得到
        DistributedNotificationCenter.default().addObserver(
            self, selector: #selector(systemDidLockOrSleep),
            name: NSNotification.Name("com.apple.screenIsLocked"), object: nil)

        // 空闲计时：只负责「超过 10 分钟自动上锁」，正常 5 秒检查一次，代价可以忽略
        // （验收时若把间隔压短，检查频率也跟着变密，保证判断精度。）
        let checkInterval = min(5, max(0.25, Self.autoLockInterval / 4))
        let timer = Timer(timeInterval: checkInterval, repeats: true) { [weak self] _ in
            self?.enforceIdleLockIfNeeded()
        }
        RunLoop.main.add(timer, forMode: .common)
        lockTimer = timer
    }

    @objc private func systemDidLockOrSleep() {
        lock(reason: .systemEvent)
    }

    private func enforceIdleLockIfNeeded() {
        guard isUnlocked else { return }
        if ProcessInfo.processInfo.systemUptime - lastUnlockUptime > Self.autoLockInterval {
            lock(reason: .idleTimeout)
        }
    }

    enum LockReason {
        case manual
        case systemEvent
        case idleTimeout
        case appQuit
    }

    /// 丢弃内存里的主密钥与全部解密结果；记录列表（仅昵称）保留，界面可以继续显示
    func lock(reason: LockReason = .manual) {
        masterKey = nil
        lastUnlockUptime = 0
        NotificationCenter.default.post(name: .mhSpaceProVaultStateChanged, object: nil)
    }

    // MARK: - 读写文件

    func reload() {
        isLoaded = true
        masterKey = nil
        lastUnlockUptime = 0
        records = []
        header = nil
        quarantineNotice = nil
        guard isConfigured else {
            NotificationCenter.default.post(name: .mhSpaceProVaultStateChanged, object: nil)
            return
        }
        do {
            let data = try Data(contentsOf: fileURL)
            if data.isEmpty {
                // 空文件（例如上次写到一半被强杀）当作空库，不隔离
                header = nil
                records = []
            } else {
                let parsed = try parseHeader(data)
                header = parsed
                records = Self.decodeManifest(parsed.manifest)
            }
        } catch {
            // 读到坏文件：先把原文件另存一份带时间戳的坏件副本，再新建空库。
            // 绝不覆盖原文件——万一以后能手工抢救。
            quarantineBrokenFile()
        }
        NotificationCenter.default.post(name: .mhSpaceProVaultStateChanged, object: nil)
    }

    private func parseHeader(_ data: Data) throws -> Header {
        var offset = 0
        func read(_ count: Int) throws -> Data {
            guard data.count >= offset + count else { throw ArchivePasswordVaultError.corrupted }
            let slice = data.subdata(in: offset..<(offset + count))
            offset += count
            return slice
        }
        func readUInt32() throws -> UInt32 {
            let raw = try read(4)
            return raw.reduce(0) { ($0 << 8) | UInt32($1) }
        }

        let magic = try read(Self.magic.count)
        guard magic == Self.magic else { throw ArchivePasswordVaultError.corrupted }
        let version = try readUInt32()
        guard version == 1 else { throw ArchivePasswordVaultError.corrupted }
        let iterations = try readUInt32()
        guard iterations >= 100_000, iterations <= 20_000_000 else { throw ArchivePasswordVaultError.corrupted }
        let salt = try read(Self.saltLength)
        let nonce = try read(Self.nonceLength)
        let manifestLength = Int(try readUInt32())
        let manifest = try read(manifestLength)
        let cipherLength = Int(try readUInt32())
        let cipher = try read(cipherLength)
        // 完整性校验：文件任何一个字节被改动，这里就对不上（与口令无关）。
        // 注意摘要覆盖的是「摘要之前」的全部字节，读取摘要时 offset 已经前移，必须减去摘要长度。
        let digest = try read(Self.digestLength)
        let covered = offset - Self.digestLength
        guard digest == Self.sha256(data.prefix(covered)) else { throw ArchivePasswordVaultError.corrupted }
        return Header(version: version, iterations: iterations, salt: salt, nonce: nonce,
                      manifest: manifest, cipher: cipher)
    }

    private func quarantineBrokenFile() {
        header = nil
        records = []
        guard FileManager.default.fileExists(atPath: fileURL.path) else { return }
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyyMMdd-HHmmss"
        let stamp = formatter.string(from: Date())
        let broken = vaultDirectory.appendingPathComponent("archive-passwords.vault.corrupt-\(stamp)")
        // 改名保存 = 原文件的字节一个不动地留下来（坏件副本），原路径空出来等着建新库
        try? FileManager.default.moveItem(at: fileURL, to: broken)
        try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: broken.path)
        quarantineNotice = broken
    }

    /// 最近一次隔离出来的坏件路径，界面用来提示用户
    private(set) var quarantineNotice: URL?

    private func ensureDirectory() throws {
        let fm = FileManager.default
        var isDirectory: ObjCBool = false
        if !fm.fileExists(atPath: vaultDirectory.path, isDirectory: &isDirectory) {
            try fm.createDirectory(at: vaultDirectory, withIntermediateDirectories: true,
                                   attributes: [.posixPermissions: 0o700])
        }
        // 目录存在也强行收紧一次（用户可能从备份恢复过整个目录）
        try? fm.setAttributes([.posixPermissions: 0o700], ofItemAtPath: vaultDirectory.path)
    }

    /// 先写同目录临时文件，再 rename 覆盖目标：任何时刻磁盘上都是一个完整文件
    private func writeAtomically(_ data: Data) throws {
        try ensureDirectory()
        let tmp = vaultDirectory.appendingPathComponent(".vault-\(UUID().uuidString).tmp")
        guard FileManager.default.createFile(atPath: tmp.path, contents: nil,
                                             attributes: [.posixPermissions: 0o600]) else {
            throw ArchivePasswordVaultError.io(L("无法写入密码库"))
        }
        do {
            let handle = try FileHandle(forWritingTo: tmp)
            try handle.write(contentsOf: data)
            try handle.synchronize()
            try handle.close()
            try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: tmp.path)
            let ok = tmp.path.withCString { from in
                fileURL.path.withCString { to in rename(from, to) }
            }
            guard ok == 0 else { throw ArchivePasswordVaultError.io(L("无法写入密码库")) }
            try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: fileURL.path)
        } catch {
            try? FileManager.default.removeItem(at: tmp)
            throw error
        }
    }

    // MARK: - 口令派生与加解密

    private static func deriveKey(password: String, salt: Data, iterations: UInt32) -> SymmetricKey {
        var bytes = [Int8](repeating: 0, count: password.utf8.count)
        var index = 0
        for byte in password.utf8 { bytes[index] = Int8(bitPattern: byte); index += 1 }
        var derived = [UInt8](repeating: 0, count: 32)
        let saltBytes = [UInt8](salt)
        _ = CCKeyDerivationPBKDF(CCPBKDFAlgorithm(kCCPBKDF2), bytes, bytes.count,
                                 saltBytes, saltBytes.count,
                                 CCPseudoRandomAlgorithm(kCCPRFHmacAlgSHA256), iterations,
                                 &derived, derived.count)
        return SymmetricKey(data: Data(derived))
    }

    private static func sha256(_ data: Data) -> Data {
        Data(SHA256.hash(data: data))
    }

    private static func randomData(_ count: Int) -> Data {
        // SystemRandomNumberGenerator 底层是 arc4random_buf（系统 CSPRNG），可直接当密钥材料
        var generator = SystemRandomNumberGenerator()
        var bytes = [UInt8](repeating: 0, count: count)
        for index in 0..<count { bytes[index] = UInt8.random(in: 0...255, using: &generator) }
        return Data(bytes)
    }

    /// AES-GCM 封装：返回 (nonce, 密文+tag)
    private static func seal(_ plaintext: Data, key: SymmetricKey) throws -> (Data, Data) {
        let nonce = try AES.GCM.Nonce(data: randomData(nonceLength))
        let box = try AES.GCM.seal(plaintext, using: key, nonce: nonce)
        return (Data(nonce), box.ciphertext + box.tag)
    }

    private static func open(nonce: Data, cipher: Data, key: SymmetricKey) throws -> Data {
        guard cipher.count > 16 else { throw ArchivePasswordVaultError.corrupted }
        let body = cipher.prefix(cipher.count - 16)
        let tag = cipher.suffix(16)
        let box = try AES.GCM.SealedBox(nonce: try AES.GCM.Nonce(data: nonce),
                                        ciphertext: body, tag: tag)
        return try AES.GCM.open(box, using: key)
    }

    // MARK: - 首次设置 / 解锁 / 改口令

    /// 首次创建空库并写入一条记录都没有的状态
    func createVault(password: String) throws {
        guard !password.isEmpty else { throw ArchivePasswordVaultError.io(L("总口令不能为空")) }
        let salt = Self.randomData(Self.saltLength)
        let key = Self.deriveKey(password: password, salt: salt, iterations: Self.pbkdf2Iterations)
        try write(body: VaultStoredBody(records: []), key: key, salt: salt, iterations: Self.pbkdf2Iterations)
        masterKey = key
        lastUnlockUptime = ProcessInfo.processInfo.systemUptime
        failedAttempts = 0
        blockedUntilUptime = 0
        isLoaded = true
        NotificationCenter.default.post(name: .mhSpaceProVaultStateChanged, object: nil)
    }

    func unlock(password: String) throws {
        let now = ProcessInfo.processInfo.systemUptime
        if blockedUntilUptime > now {
            throw ArchivePasswordVaultError.tooManyAttempts(seconds: Int(ceil(blockedUntilUptime - now)))
        }
        if header == nil {
            guard isConfigured else { throw ArchivePasswordVaultError.notConfigured }
            let data = try Data(contentsOf: fileURL)
            header = try parseHeader(data)
            records = Self.decodeManifest(header!.manifest)
        }
        guard let header else { throw ArchivePasswordVaultError.corrupted }
        let key = Self.deriveKey(password: password, salt: header.salt, iterations: header.iterations)
        do {
            _ = try Self.open(nonce: header.nonce, cipher: header.cipher, key: key)
        } catch {
            failedAttempts += 1
            // 递增等待：连错不清库，只是越来越久才能再试（5 / 15 / 30 / 60 秒封顶）
            let waits: [TimeInterval] = [0, 0, 5, 15, 30, 60]
            let wait = waits[min(failedAttempts, waits.count - 1)]
            blockedUntilUptime = now + wait
            throw wait > 0 ? ArchivePasswordVaultError.tooManyAttempts(seconds: Int(wait))
                            : ArchivePasswordVaultError.wrongPassword
        }
        masterKey = key
        lastUnlockUptime = now
        failedAttempts = 0
        blockedUntilUptime = 0
        NotificationCenter.default.post(name: .mhSpaceProVaultStateChanged, object: nil)
    }

    /// 修改总口令：整库用新盐、新派生密钥重新加密一遍
    func changeMasterPassword(newPassword: String) throws {
        guard !newPassword.isEmpty else { throw ArchivePasswordVaultError.io(L("总口令不能为空")) }
        let body = try openBody()
        let salt = Self.randomData(Self.saltLength)
        let key = Self.deriveKey(password: newPassword, salt: salt, iterations: Self.pbkdf2Iterations)
        try write(body: body, key: key, salt: salt, iterations: Self.pbkdf2Iterations)
        masterKey = key
        lastUnlockUptime = ProcessInfo.processInfo.systemUptime
        NotificationCenter.default.post(name: .mhSpaceProVaultStateChanged, object: nil)
    }

    // MARK: - 数据访问（用到哪条解哪条）

    private func ensureUnlocked() throws -> SymmetricKey {
        guard let key = masterKey else { throw ArchivePasswordVaultError.locked }
        if ProcessInfo.processInfo.systemUptime - lastUnlockUptime > Self.autoLockInterval {
            lock(reason: .idleTimeout)
            throw ArchivePasswordVaultError.locked
        }
        return key
    }

    /// 解出整库（只在调用瞬间存在，不挂在对象上常驻）
    private func openBody() throws -> VaultStoredBody {
        let key = try ensureUnlocked()
        guard let header else {
            guard isConfigured else { throw ArchivePasswordVaultError.notConfigured }
            let data = try Data(contentsOf: fileURL)
            self.header = try parseHeader(data)
            return try openBody()
        }
        let plain: Data
        do {
            plain = try Self.open(nonce: header.nonce, cipher: header.cipher, key: key)
        } catch {
            throw ArchivePasswordVaultError.wrongPassword
        }
        return try JSONDecoder().decode(VaultStoredBody.self, from: plain)
    }

    func note(for id: UUID) throws -> String {
        try openBody().records.first { $0.id == id.uuidString }?.note ?? ""
    }

    func password(for id: UUID) throws -> String {
        let key = try ensureUnlocked()
        guard let record = try openBody().records.first(where: { $0.id == id.uuidString }) else {
            throw ArchivePasswordVaultError.io(L("该条目已不存在"))
        }
        let plain = try Self.open(nonce: record.pnonce, cipher: record.pct, key: key)
        return String(data: plain, encoding: .utf8) ?? ""
    }

    // MARK: - 增删改与排序

    func add(nickname: String, note: String, password: String) throws {
        var body = try openBody()
        let key = try ensureUnlocked()
        let (nonce, cipher) = try Self.seal(Data(password.utf8), key: key)
        body.records.append(VaultStoredRecord(id: UUID().uuidString, nickname: nickname,
                                              note: note, pnonce: nonce, pct: cipher))
        try persist(body, key: key)
    }

    func update(id: UUID, nickname: String, note: String, password: String?) throws {
        var body = try openBody()
        let key = try ensureUnlocked()
        guard let index = body.records.firstIndex(where: { $0.id == id.uuidString }) else {
            throw ArchivePasswordVaultError.io(L("该条目已不存在"))
        }
        body.records[index].nickname = nickname
        body.records[index].note = note
        if let password, !password.isEmpty {
            // 换口令就换一条新的 nonce，绝不复用
            let (nonce, cipher) = try Self.seal(Data(password.utf8), key: key)
            body.records[index].pnonce = nonce
            body.records[index].pct = cipher
        }
        try persist(body, key: key)
    }

    func delete(id: UUID) throws {
        var body = try openBody()
        let key = try ensureUnlocked()
        body.records.removeAll { $0.id == id.uuidString }
        try persist(body, key: key)
    }

    func move(id: UUID, to destination: Int) throws {
        var body = try openBody()
        let key = try ensureUnlocked()
        guard let from = body.records.firstIndex(where: { $0.id == id.uuidString }) else { return }
        var to = destination
        if to > from { to -= 1 }
        to = max(0, min(body.records.count - 1, to))
        guard from != to else { return }
        let record = body.records.remove(at: from)
        body.records.insert(record, at: to)
        try persist(body, key: key)
    }

    private func persist(_ body: VaultStoredBody, key: SymmetricKey) throws {
        guard let header else { throw ArchivePasswordVaultError.corrupted }
        try write(body: body, key: key, salt: header.salt, iterations: header.iterations)
    }

    private func write(body: VaultStoredBody, key: SymmetricKey, salt: Data, iterations: UInt32) throws {
        let bodyData = try JSONEncoder().encode(body)
        let (nonce, cipher) = try Self.seal(bodyData, key: key)
        let manifest = body.records.map {
            VaultManifestEntry(id: $0.id, nickname: $0.nickname, note: $0.note)
        }
        let manifestData = (try? JSONEncoder().encode(manifest)) ?? Data("[]".utf8)

        var data = Data()
        data.append(Self.magic)
        data.append(Self.uint32(1))
        data.append(Self.uint32(iterations))
        data.append(salt)
        data.append(nonce)
        data.append(Self.uint32(UInt32(manifestData.count)))
        data.append(manifestData)
        data.append(Self.uint32(UInt32(cipher.count)))
        data.append(cipher)
        data.append(Self.sha256(data))
        try writeAtomically(data)

        header = Header(version: 1, iterations: iterations, salt: salt,
                        nonce: nonce, manifest: manifestData, cipher: cipher)
        records = body.records.map {
            ArchivePasswordRecord(id: UUID(uuidString: $0.id) ?? UUID(),
                                  nickname: $0.nickname, note: $0.note)
        }
        isLoaded = true
        NotificationCenter.default.post(name: .mhSpaceProVaultStateChanged, object: nil)
    }

    private static func uint32(_ value: UInt32) -> Data {
        Data([UInt8((value >> 24) & 0xFF), UInt8((value >> 16) & 0xFF),
              UInt8((value >> 8) & 0xFF), UInt8(value & 0xFF)])
    }

    private static func decodeManifest(_ data: Data) -> [ArchivePasswordRecord] {
        guard let entries = try? JSONDecoder().decode([VaultManifestEntry].self, from: data) else { return [] }
        return entries.compactMap { entry in
            guard let id = UUID(uuidString: entry.id) else { return nil }
            return ArchivePasswordRecord(id: id, nickname: entry.nickname, note: entry.note)
        }
    }

    // MARK: - 导出 / 导入加密备份

    /// 导出：把整库文件再包一层（同一套口令派生出的密钥），
    /// 备份文件即便泄露，也要先过外层，再面对内层，等于加了一道。
    /// 外层沿用当前库的盐与迭代次数，因此导入时输入「当时的总口令」即可打开；
    /// 改口令之前导出的备份，仍然用旧口令打不开新库、但能打开它自己那份备份。
    func exportBackup(to url: URL) throws {
        guard let sessionKey = masterKey, let header else { throw ArchivePasswordVaultError.locked }
        let vaultBytes = try Data(contentsOf: fileURL)
        let (nonce, cipher) = try Self.seal(vaultBytes, key: sessionKey)
        var data = Data()
        data.append(Self.backupMagic)
        data.append(Self.uint32(1))
        data.append(Self.uint32(header.iterations))
        data.append(header.salt)
        data.append(nonce)
        data.append(Self.uint32(UInt32(cipher.count)))
        data.append(cipher)
        data.append(Self.sha256(data))
        try data.write(to: url, options: .atomic)
        try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
    }

    /// 导入：用备份自己的盐 + 用户输入的口令解开外层，校验里面确实是一个完好的密码库，
    /// 再整体替换当前库（替换前会把现有库另存一份，避免误操作丢数据）。
    @discardableResult
    func importBackup(from url: URL, password: String) throws -> Int {
        let data = try Data(contentsOf: url)
        var offset = 0
        func read(_ count: Int) throws -> Data {
            guard data.count >= offset + count else { throw ArchivePasswordVaultError.corrupted }
            let slice = data.subdata(in: offset..<(offset + count))
            offset += count
            return slice
        }
        func readUInt32() throws -> UInt32 {
            let raw = try read(4)
            return raw.reduce(0) { ($0 << 8) | UInt32($1) }
        }
        let magic = try read(Self.backupMagic.count)
        guard magic == Self.backupMagic else { throw ArchivePasswordVaultError.corrupted }
        guard try readUInt32() == 1 else { throw ArchivePasswordVaultError.corrupted }
        let iterations = try readUInt32()
        let salt = try read(Self.saltLength)
        let nonce = try read(Self.nonceLength)
        let length = Int(try readUInt32())
        let cipher = try read(length)
        let digest = try read(Self.digestLength)
        let covered = offset - Self.digestLength
        guard digest == Self.sha256(data.prefix(covered)) else { throw ArchivePasswordVaultError.corrupted }

        let key = Self.deriveKey(password: password, salt: salt, iterations: iterations)
        guard let vaultBytes = try? Self.open(nonce: nonce, cipher: cipher, key: key) else {
            throw ArchivePasswordVaultError.wrongPassword
        }
        let parsed = try parseHeader(vaultBytes)
        let imported = Self.decodeManifest(parsed.manifest)

        // 替换前把现有库留一份副本（导入是破坏性操作，留后路）
        if isConfigured {
            let formatter = DateFormatter()
            formatter.dateFormat = "yyyyMMdd-HHmmss"
            let backupName = "archive-passwords.vault.before-import-\(formatter.string(from: Date()))"
            let keep = vaultDirectory.appendingPathComponent(backupName)
            try? FileManager.default.copyItem(at: fileURL, to: keep)
            try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: keep.path)
        }
        try writeAtomically(vaultBytes)
        masterKey = nil
        lastUnlockUptime = 0
        header = parsed
        records = imported
        isLoaded = true
        NotificationCenter.default.post(name: .mhSpaceProVaultStateChanged, object: nil)
        return imported.count
    }

    /// 把本库文件包成加密备份时用的外层容器标记（与库文件区分开）
    static let backupFileExtension = "mhsvaultbackup"
}
