import AppKit
import AVFoundation
import PDFKit
import ImageIO
import UniformTypeIdentifiers

/// 迷你预览区的一次读取结果。所有字段都在后台线程算好，界面只做展示。
struct PreviewSnapshot {
    let url: URL
    let displayName: String
    /// 类型描述，例如「图片」「视频」「压缩包」
    let kindText: String
    let sizeText: String
    let modifiedText: String
    /// 缩略图（图片、视频首帧、PDF 首页、部分类型退回系统图标）
    let thumbnail: NSImage?
    /// 关键信息，按「标签 / 值」成对展示
    let details: [(label: String, value: String)]
    /// 文本类文件的头部几行
    let textLines: [String]
    /// 读取失败或需要额外说明时的提示
    let note: String?
}

/// 预览缩略图的内存缓存：键是「路径 + 修改时间 + 目标像素」，超上限丢最旧，绝不落盘。
final class PreviewThumbnailCache {
    static let shared = PreviewThumbnailCache()

    private struct Key: Hashable {
        let path: String
        let modified: TimeInterval
        let pixels: Int
    }

    private let limit = 48
    private var storage: [Key: NSImage] = [:]
    private var order: [Key] = []

    private init() {}

    func image(for url: URL, modified: TimeInterval, pixels: Int) -> NSImage? {
        let key = Key(path: url.path, modified: modified, pixels: pixels)
        guard let image = storage[key] else { return nil }
        touch(key)
        return image
    }

    func store(_ image: NSImage, for url: URL, modified: TimeInterval, pixels: Int) {
        let key = Key(path: url.path, modified: modified, pixels: pixels)
        if storage[key] == nil {
            order.append(key)
        }
        storage[key] = image
        while order.count > limit {
            let oldest = order.removeFirst()
            storage.removeValue(forKey: oldest)
        }
    }

    private func touch(_ key: Key) {
        if let index = order.firstIndex(of: key), index != order.count - 1 {
            order.remove(at: index)
            order.append(key)
        }
    }
}

/// 单个文件的预览读取器：全部异步，切换选中项会取消上一次未完成的读取，
/// 并用代数（generation）保证只有最后一次选中的结果能落到界面上。
final class FilePreviewLoader {
    static let shared = FilePreviewLoader()

    private let lock = NSLock()
    private var generation = 0
    private var task: Task<Void, Never>?

    private init() {}

    /// 读取指定文件；传入 nil 表示清空。
    func load(url: URL?, scale: CGFloat, pixels: Int, deliver: @escaping (PreviewSnapshot?) -> Void) {
        lock.lock()
        generation += 1
        let current = generation
        task?.cancel()
        lock.unlock()

        guard let url else {
            deliver(nil)
            return
        }

        let work = Task.detached(priority: .userInitiated) { [weak self] in
            guard let self else { return }
            // 轻微防抖：快速连点时前面几次根本不必真正读盘
            try? await Task.sleep(nanoseconds: 45_000_000)
            if Task.isCancelled { return }
            let snapshot = self.build(url: url, scale: scale, pixels: pixels)
            if Task.isCancelled { return }
            await MainActor.run {
                guard self.isCurrent(current) else { return }
                deliver(snapshot)
            }
        }

        lock.lock()
        task = work
        lock.unlock()
    }

    func cancel() {
        lock.lock()
        generation += 1
        task?.cancel()
        lock.unlock()
    }

    private func isCurrent(_ value: Int) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        return generation == value
    }

    // MARK: - 读取

    private func build(url: URL, scale: CGFloat, pixels targetPixels: Int) -> PreviewSnapshot {
        let fm = FileManager.default
        let values = try? url.resourceValues(forKeys: [.isDirectoryKey, .fileSizeKey, .contentModificationDateKey])
        let modified = values?.contentModificationDate ?? Date()
        let isDirectory = values?.isDirectory ?? false
        let size = Int64(values?.fileSize ?? 0)

        let name = url.lastPathComponent.isEmpty ? url.path : url.lastPathComponent
        let sizeText = isDirectory ? "" : Self.byteText(size)
        let modifiedText = Self.dateText(modified)
        let pixels = max(64, targetPixels)

        if isDirectory {
            let count = (try? fm.contentsOfDirectory(atPath: url.path).count) ?? 0
            return PreviewSnapshot(
                url: url, displayName: name, kindText: L("文件夹"),
                sizeText: L("\(count) 个项目"), modifiedText: modifiedText,
                thumbnail: Self.icon(for: url),
                details: [(L("位置"), url.deletingLastPathComponent().path)],
                textLines: [], note: nil
            )
        }

        if let image = PreviewThumbnailCache.shared.image(for: url, modified: modified.timeIntervalSince1970, pixels: pixels) {
            let info = Self.imageInfo(url: url)
            return PreviewSnapshot(
                url: url, displayName: name, kindText: L("图像"),
                sizeText: sizeText, modifiedText: modifiedText,
                thumbnail: image, details: info, textLines: [], note: nil
            )
        }

        switch Self.category(of: url) {
        case .image:
            return imageSnapshot(url, name: name, size: sizeText, modified: modifiedText, pixels: pixels, modified: modified)
        case .video:
            return mediaSnapshot(url, name: name, size: size, sizeText: sizeText, modified: modifiedText, isVideo: true, scale: scale, pixels: pixels)
        case .audio:
            return mediaSnapshot(url, name: name, size: size, sizeText: sizeText, modified: modifiedText, isVideo: false, scale: scale, pixels: pixels)
        case .pdf:
            return pdfSnapshot(url, name: name, sizeText: sizeText, modified: modifiedText, scale: scale, pixels: pixels)
        case .archive:
            return archiveSnapshot(url, name: name, size: size, sizeText: sizeText, modified: modifiedText)
        case .text:
            return textSnapshot(url, name: name, size: size, sizeText: sizeText, modified: modifiedText)
        case .other:
            return PreviewSnapshot(
                url: url, displayName: name, kindText: Self.otherKindText(url),
                sizeText: sizeText, modifiedText: modifiedText,
                thumbnail: Self.icon(for: url),
                details: [], textLines: [], note: nil
            )
        }
    }

    // MARK: 图片

    private func imageSnapshot(_ url: URL, name: String, size: String, modified: String,
                               pixels: Int, modified date: Date) -> PreviewSnapshot {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else {
            return fallback(url: url, name: name, size: size, modified: modified,
                            kind: L("图像"), note: L("无法读取该图片"))
        }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: pixels
        ]
        var thumbnail: NSImage?
        if let cg = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) {
            thumbnail = NSImage(cgImage: cg, size: NSSize(width: cg.width, height: cg.height))
        }
        if let thumbnail {
            PreviewThumbnailCache.shared.store(thumbnail, for: url, modified: date.timeIntervalSince1970, pixels: pixels)
        }
        return PreviewSnapshot(
            url: url, displayName: name, kindText: L("图像"),
            sizeText: size, modifiedText: modified,
            thumbnail: thumbnail ?? Self.icon(for: url),
            details: Self.imageInfo(url: url), textLines: [], note: nil
        )
    }

    private static func imageInfo(url: URL) -> [(label: String, value: String)] {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any] else { return [] }
        var details: [(String, String)] = []
        let width = props[kCGImagePropertyPixelWidth] as? Int ?? 0
        let height = props[kCGImagePropertyPixelHeight] as? Int ?? 0
        if width > 0, height > 0 {
            details.append((L("尺寸"), "\(width) × \(height)"))
        }
        if let model = props[kCGImagePropertyColorModel] as? String {
            details.append((L("色彩空间"), colorModelText(model)))
        }
        if let dpi = props[kCGImagePropertyDPIWidth] as? Double, dpi > 1 {
            details.append((L("分辨率"), "\(Int(dpi.rounded())) DPI"))
        }
        if let depth = props[kCGImagePropertyDepth] as? Int, depth > 0 {
            details.append((L("位深"), L("\(depth) 位")))
        }
        return details
    }

    private static func colorModelText(_ model: String) -> String {
        switch model.uppercased() {
        case "RGB": return "RGB"
        case "CMYK": return "CMYK"
        case "GRAY": return L("灰度")
        case "LAB": return "Lab"
        default: return model
        }
    }

    // MARK: 音视频

    private func mediaSnapshot(_ url: URL, name: String, size: Int64, sizeText: String,
                               modified: String, isVideo: Bool, scale: CGFloat, pixels: Int) -> PreviewSnapshot {
        let asset = AVURLAsset(url: url)
        let semaphore = DispatchSemaphore(value: 0)
        var durationSeconds: Double = 0
        var videoSize: CGSize = .zero
        var videoCodec = ""
        var audioCodec = ""
        var dataRate: Double = 0
        var frameRate: Double = 0
        var thumbnail: NSImage?

        Task.detached(priority: .userInitiated) {
            defer { semaphore.signal() }
            guard let duration = try? await asset.load(.duration) else { return }
            durationSeconds = CMTimeGetSeconds(duration)
            let tracks = (try? await asset.load(.tracks)) ?? []
            for track in tracks {
                let type = track.mediaType
                let descriptions = (try? await track.load(.formatDescriptions)) ?? []
                let codec = descriptions.compactMap { Self.fourCC($0) }.first ?? ""
                if type == .video {
                    if let natural = try? await track.load(.naturalSize),
                       let transform = try? await track.load(.preferredTransform) {
                        let rect = CGRect(origin: .zero, size: natural).applying(transform)
                        videoSize = CGSize(width: abs(rect.width), height: abs(rect.height))
                    }
                    videoCodec = codec
                    if let rate = try? await track.load(.estimatedDataRate), rate > 0 { dataRate = Double(rate) }
                    if let fps = try? await track.load(.nominalFrameRate), fps > 0 { frameRate = Double(fps) }
                } else if type == .audio {
                    audioCodec = codec
                    if dataRate == 0, let rate = try? await track.load(.estimatedDataRate) {
                        dataRate = Double(rate)
                    }
                }
            }
            if Task.isCancelled { return }
            if isVideo, durationSeconds > 0 {
                let generator = AVAssetImageGenerator(asset: asset)
                generator.appliesPreferredTrackTransform = true
                generator.maximumSize = CGSize(width: CGFloat(pixels), height: CGFloat(pixels))
                generator.requestedTimeToleranceBefore = CMTime(seconds: 0.6, preferredTimescale: 600)
                generator.requestedTimeToleranceAfter = CMTime(seconds: 0.6, preferredTimescale: 600)
                let time = CMTime(seconds: min(1.0, durationSeconds * 0.1), preferredTimescale: 600)
                if let cg = try? await generator.image(at: time).image {
                    thumbnail = NSImage(cgImage: cg, size: NSSize(width: cg.width, height: cg.height))
                }
            }
        }
        // 最多等 6 秒，超时就先出信息，不让界面一直空着
        _ = semaphore.wait(timeout: .now() + 6)

        var details: [(String, String)] = []
        if durationSeconds > 0 {
            details.append((L("时长"), Self.durationText(durationSeconds)))
        }
        if videoSize.width > 1, videoSize.height > 1 {
            details.append((L("分辨率"), "\(Int(videoSize.width)) × \(Int(videoSize.height))"))
        }
        if frameRate > 0 {
            details.append((L("帧率"), String(format: "%.2f fps", frameRate)))
        }
        if dataRate > 0 {
            details.append((L("码率"), String(format: "%.2f Mbps", dataRate / 1_000_000)))
        } else if durationSeconds > 0 {
            details.append((L("码率"), String(format: "%.2f Mbps", Double(size) * 8 / durationSeconds / 1_000_000)))
        }
        if !videoCodec.isEmpty {
            details.append((L("视频编码"), videoCodec))
        }
        if !audioCodec.isEmpty {
            details.append((L("音频编码"), audioCodec))
        }
        return PreviewSnapshot(
            url: url, displayName: name, kindText: isVideo ? L("视频") : L("音频"),
            sizeText: sizeText, modifiedText: modified,
            thumbnail: thumbnail ?? Self.icon(for: url),
            details: details, textLines: [],
            note: durationSeconds > 0 ? nil : L("无法读取媒体信息")
        )
    }

    private static func fourCC(_ description: CMFormatDescription) -> String? {
        let code = CMFormatDescriptionGetMediaSubType(description)
        let bytes: [UInt8] = [
            UInt8((code >> 24) & 0xFF), UInt8((code >> 16) & 0xFF),
            UInt8((code >> 8) & 0xFF), UInt8(code & 0xFF)
        ]
        let raw = String(bytes: bytes, encoding: .ascii)?.trimmingCharacters(in: .whitespaces) ?? ""
        switch raw {
        case "avc1", "avc3": return "H.264"
        case "hvc1", "hev1": return "H.265"
        case "av01": return "AV1"
        case "vp09": return "VP9"
        case "ap4h": return "ProRes 4444"
        case "apcn": return "ProRes 422"
        case "mp4a": return "AAC"
        case "alac": return "ALAC"
        case "ac-3": return "AC-3"
        case "ec-3": return "E-AC-3"
        case "Opus": return "Opus"
        case "flac": return "FLAC"
        case "lpcm", "sowt": return "PCM"
        default: return raw.isEmpty ? nil : raw
        }
    }

    // MARK: PDF

    private func pdfSnapshot(_ url: URL, name: String, sizeText: String, modified: String, scale: CGFloat, pixels: Int) -> PreviewSnapshot {
        guard let document = PDFDocument(url: url) else {
            return fallback(url: url, name: name, size: sizeText, modified: modified,
                            kind: "PDF", note: L("无法读取该 PDF"))
        }
        var thumbnail: NSImage?
        if let page = document.page(at: 0) {
            let box = page.bounds(for: .cropBox)
            let target = CGSize(width: CGFloat(pixels), height: CGFloat(pixels))
            let ratio = min(target.width / max(box.width, 1), target.height / max(box.height, 1))
            let thumbSize = CGSize(width: max(1, box.width * ratio), height: max(1, box.height * ratio))
            thumbnail = page.thumbnail(of: thumbSize, for: .cropBox)
        }
        var details: [(String, String)] = [(L("页数"), L("\(document.pageCount) 页"))]
        if let first = document.page(at: 0) {
            let box = first.bounds(for: .cropBox)
            details.append((L("页面尺寸"), String(format: "%.0f × %.0f pt", box.width, box.height)))
        }
        if document.isEncrypted {
            details.append((L("加密"), L("已加密")))
        }
        if let meta = document.documentAttributes?[PDFDocumentAttribute.titleAttribute] as? String,
           !meta.trimmingCharacters(in: .whitespaces).isEmpty {
            details.append((L("标题"), meta))
        }
        return PreviewSnapshot(
            url: url, displayName: name, kindText: "PDF",
            sizeText: sizeText, modifiedText: modified,
            thumbnail: thumbnail ?? Self.icon(for: url),
            details: details, textLines: [], note: nil
        )
    }

    // MARK: 压缩包

    private func archiveSnapshot(_ url: URL, name: String, size: Int64, sizeText: String, modified: String) -> PreviewSnapshot {
        let listing = SevenZip.run(["l", "-slt", "-y", url.path])
        let output = listing.stdout
        let failed = !listing.ok || output.isEmpty

        if failed {
            let encryptedHeader = listing.stderr.contains("password") || listing.stderr.contains("Password")
            return PreviewSnapshot(
                url: url, displayName: name, kindText: L("压缩包"),
                sizeText: sizeText, modifiedText: modified,
                thumbnail: Self.icon(for: url),
                details: [(L("加密"), encryptedHeader ? L("已加密") : L("未知"))],
                textLines: [],
                note: encryptedHeader ? L("压缩包已加密，无法列出条目") : L("无法读取压缩包内容")
            )
        }

        var entries = 0
        var totalSize: Int64 = 0
        var encrypted = false
        var path = ""
        var isFolder = false
        var entrySize: Int64 = 0
        var entryEncrypted = false

        func flush() {
            guard !path.isEmpty, path != "--" else { return }
            if entryEncrypted { encrypted = true }
            if !isFolder {
                entries += 1
                totalSize += entrySize
            }
            path = ""; isFolder = false; entrySize = 0; entryEncrypted = false
        }

        for rawLine in output.split(separator: "\n") {
            let line = String(rawLine).trimmingCharacters(in: .whitespaces)
            if line.isEmpty {
                flush()
                continue
            }
            if line.hasPrefix("Path = ") {
                flush()
                path = String(line.dropFirst("Path = ".count))
            } else if line == "Folder = +" {
                isFolder = true
            } else if line.hasPrefix("Size = ") {
                entrySize = Int64(line.dropFirst("Size = ".count)) ?? 0
            } else if line == "Encrypted = +" {
                entryEncrypted = true
            }
        }
        flush()

        var details: [(String, String)] = [(L("条目数"), L("\(entries) 个"))]
        if totalSize > 0 {
            details.append((L("解压后"), Self.byteText(totalSize)))
            // 加密压缩包在无密码时拿不到真实解压体积，算出来会是几十倍的假压缩率，宁可不显示
            if size > 0 {
                let ratio = Int((Double(size) / Double(totalSize) * 100).rounded())
                if (1...100).contains(ratio) {
                    details.append((L("压缩率"), "\(ratio)%"))
                }
            }
        }
        details.append((L("加密"), encrypted ? L("已加密") : L("未加密")))

        return PreviewSnapshot(
            url: url, displayName: name, kindText: L("压缩包"),
            sizeText: sizeText, modifiedText: modified,
            thumbnail: Self.icon(for: url),
            details: details, textLines: [], note: nil
        )
    }

    // MARK: 文本

    private func textSnapshot(_ url: URL, name: String, size: Int64, sizeText: String, modified: String) -> PreviewSnapshot {
        let headLimit = 64 * 1024
        guard let handle = try? FileHandle(forReadingFrom: url) else {
            return fallback(url: url, name: name, size: sizeText, modified: modified,
                            kind: L("文本"), note: L("无法读取该文件"))
        }
        defer { try? handle.close() }
        let head = (try? handle.read(upToCount: headLimit)) ?? Data()

        let (text, encodingName) = Self.decode(head)
        let lines = text.components(separatedBy: .newlines).filter { !$0.isEmpty }
        let preview = lines.prefix(3).map { line -> String in
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            return trimmed.count > 120 ? String(trimmed.prefix(120)) + "…" : trimmed
        }

        var lineCount = lines.count
        var truncated = false
        if size > Int64(headLimit) {
            // 大文件继续按块数换行，超过 64 MB 就先给近似值，避免拖慢预览
            var counted = head.reduce(0) { $1 == 0x0A ? $0 + 1 : $0 }
            var lastByte: UInt8? = head.last
            let cap: Int64 = 64 * 1024 * 1024
            var remaining = min(size - Int64(head.count), cap - Int64(head.count))
            while remaining > 0 {
                let chunkSize = Int(min(remaining, 512 * 1024))
                guard let chunk = try? handle.read(upToCount: chunkSize), !chunk.isEmpty else { break }
                counted += chunk.reduce(0) { $1 == 0x0A ? $0 + 1 : $0 }
                lastByte = chunk.last
                remaining -= Int64(chunk.count)
            }
            // 文本以换行结尾时，末尾换行后面并没有第 N+1 行
            lineCount = (lastByte == 0x0A) ? counted : counted + 1
            truncated = size > cap
        }

        var details: [(String, String)] = [
            (L("行数"), truncated ? L("约 \(lineCount) 行") : L("\(lineCount) 行")),
            (L("编码"), encodingName)
        ]
        return PreviewSnapshot(
            url: url, displayName: name, kindText: L("文本"),
            sizeText: sizeText, modifiedText: modified,
            thumbnail: nil, details: details, textLines: preview, note: nil
        )
    }

    private static func decode(_ data: Data) -> (String, String) {
        guard !data.isEmpty else { return ("", "UTF-8") }
        if let text = String(data: data, encoding: .utf8) {
            return (text, data.starts(with: [0xEF, 0xBB, 0xBF]) ? "UTF-8 (BOM)" : "UTF-8")
        }
        if data.starts(with: [0xFF, 0xFE]), let text = String(data: data, encoding: .utf16LittleEndian) {
            return (text, "UTF-16 LE")
        }
        if data.starts(with: [0xFE, 0xFF]), let text = String(data: data, encoding: .utf16BigEndian) {
            return (text, "UTF-16 BE")
        }
        let gb = CFStringConvertEncodingToNSStringEncoding(CFStringEncoding(CFStringEncodings.GB_18030_2000.rawValue))
        if let text = String(data: data, encoding: String.Encoding(rawValue: gb)) {
            return (text, "GB18030")
        }
        if let text = String(data: data, encoding: .isoLatin1) {
            return (text, "ISO-8859-1")
        }
        return ("", L("未知"))
    }

    // MARK: 公共

    private enum Category {
        case image, video, audio, pdf, archive, text, other
    }

    private static let imageExtensions: Set<String> = [
        "png", "jpg", "jpeg", "heic", "heif", "gif", "tiff", "tif", "bmp",
        "webp", "icns", "psd", "raw", "cr2", "nef", "arw", "dng", "svg", "ico"
    ]
    private static let videoExtensions: Set<String> = [
        "mp4", "mov", "m4v", "mkv", "avi", "webm", "flv", "wmv", "mpg", "mpeg", "ts", "mts", "3gp"
    ]
    private static let audioExtensions: Set<String> = [
        "mp3", "m4a", "aac", "wav", "aiff", "flac", "ogg", "opus", "wma", "amr", "caf"
    ]
    private static let textExtensions: Set<String> = [
        "txt", "md", "markdown", "swift", "m", "mm", "h", "c", "cpp", "hpp", "js", "ts",
        "py", "rb", "go", "rs", "java", "kt", "sh", "zsh", "bash", "fish", "html", "htm",
        "css", "scss", "json", "jsonc", "yml", "yaml", "toml", "ini", "conf", "plist",
        "xml", "csv", "tsv", "log", "srt", "ass", "sql", "gitignore", "env", "entitlements", "pbxproj"
    ]

    private static func category(of url: URL) -> Category {
        let ext = url.pathExtension.lowercased()
        if SevenZip.isArchive(url) { return .archive }
        if imageExtensions.contains(ext) { return .image }
        if videoExtensions.contains(ext) { return .video }
        if audioExtensions.contains(ext) { return .audio }
        if ext == "pdf" { return .pdf }
        if textExtensions.contains(ext) { return .text }
        // 没有后缀：先当文本试一下，像二进制就退回「其他」
        if ext.isEmpty, looksLikeText(url) { return .text }
        return .other
    }

    private static func looksLikeText(_ url: URL) -> Bool {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return false }
        defer { try? handle.close() }
        guard let sample = try? handle.read(upToCount: 4096), !sample.isEmpty else { return true }
        if sample.contains(0) { return false }
        if String(data: sample, encoding: .utf8) != nil { return true }
        let gb = CFStringConvertEncodingToNSStringEncoding(CFStringEncoding(CFStringEncodings.GB_18030_2000.rawValue))
        return String(data: sample, encoding: String.Encoding(rawValue: gb)) != nil
    }

    private static func otherKindText(_ url: URL) -> String {
        let type = (try? url.resourceValues(forKeys: [.typeIdentifierKey]).typeIdentifier) ?? ""
        if let ut = UTType(type), let description = ut.localizedDescription, !description.isEmpty {
            return description
        }
        let ext = url.pathExtension
        return ext.isEmpty ? L("文件") : ext.uppercased()
    }

    private func fallback(url: URL, name: String, size: String, modified: String,
                          kind: String, note: String) -> PreviewSnapshot {
        PreviewSnapshot(
            url: url, displayName: name, kindText: kind,
            sizeText: size, modifiedText: modified,
            thumbnail: Self.icon(for: url), details: [], textLines: [], note: note
        )
    }

    private static func icon(for url: URL) -> NSImage {
        NSWorkspace.shared.icon(forFile: url.path)
    }

    static func byteText(_ bytes: Int64) -> String {
        let formatter = ByteCountFormatter()
        formatter.countStyle = .file
        formatter.allowedUnits = [.useBytes, .useKB, .useMB, .useGB]
        return formatter.string(fromByteCount: bytes)
    }

    static func dateText(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale.current
        formatter.dateStyle = .medium
        formatter.timeStyle = .short
        return formatter.string(from: date)
    }

    static func durationText(_ seconds: Double) -> String {
        let total = Int(seconds.rounded())
        let h = total / 3600
        let m = (total % 3600) / 60
        let s = total % 60
        return h > 0 ? String(format: "%d:%02d:%02d", h, m, s) : String(format: "%02d:%02d", m, s)
    }
}
