import Foundation
import CryptoKit
import ImageIO

/// Playback metadata has its own cache. Library previews never enter this directory.
struct PlaybackArtwork {
    private let directory: URL?
    private let limit: Int
    private let maxBytes: Int
    private var current: String?
    private(set) var image: Data?
    private(set) var playerScope: String?

    static let watchByteLimit = 1700

    // The Companion encodes one small square JPEG. Validate its dimensions
    // before decoding. A malformed image must leave the title readable.
    static func watchThumbnail(_ bytes: Data?) -> CGImage? {
        guard let bytes, (1...watchByteLimit).contains(bytes.count),
              let source = CGImageSourceCreateWithData(bytes as CFData, nil),
              CGImageSourceGetType(source) as String? == "public.jpeg",
              CGImageSourceGetCount(source) == 1,
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = properties[kCGImagePropertyPixelWidth] as? Int,
              let height = properties[kCGImagePropertyPixelHeight] as? Int,
              width == height, (16...64).contains(width) else { return nil }
        return CGImageSourceCreateImageAtIndex(source, 0, nil)
    }

    static func scope(_ player: UUID?) -> String? {
        guard let player else { return nil }
        return SHA256.hash(data: Data(("cover:" + player.uuidString).utf8))
            .prefix(16).map { String(format: "%02x", $0) }.joined()
    }

    // Cached text can predate the saved player. Never associate an unscoped
    // snapshot with whichever peripheral happens to be approved today.
    mutating func restoreOffline(_ key: String?, scope: String?, approved: UUID?) {
        guard let scope, scope == Self.scope(approved) else { select(nil); return }
        select(key, playerScope: scope)
    }

    func offlineImage(_ key: String?, approved: UUID?) -> Data? {
        guard let playerScope, playerScope == Self.scope(approved), current == key else { return nil }
        return image
    }

    init(directory: URL? = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)
            .first?.appendingPathComponent("DX340Artwork"), limit: Int = 100, maxBytes: Int = 49152) {
        precondition(limit > 0 && (1...49152).contains(maxBytes))
        self.directory = directory
        self.limit = limit
        self.maxBytes = maxBytes
    }

    private static func validKey(_ key: String) -> Bool {
        key.utf8.count == 64 && key.utf8.allSatisfy { (48...57).contains($0) || (97...102).contains($0) }
    }

    private func valid(_ bytes: Data, _ key: String) -> Bool {
        (1...maxBytes).contains(bytes.count) &&
            SHA256.hash(data: bytes).map { String(format: "%02x", $0) }.joined() == key
    }

    func needs(_ key: String) -> Bool { current == key && image == nil }

    mutating func select(_ key: String?, playerScope: String? = nil) {
        guard current != key || self.playerScope != playerScope else { return }
        current = nil
        image = nil
        self.playerScope = nil
        guard let key, Self.validKey(key) else { return }
        current = key
        self.playerScope = playerScope
        guard let directory,
              let dir = try? directory.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey]),
              dir.isDirectory == true, dir.isSymbolicLink == false else { return }
        let file = directory.appendingPathComponent(key).appendingPathExtension("jpg")
        guard let info = try? file.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey]),
              info.isRegularFile == true, info.isSymbolicLink == false,
              let size = info.fileSize, (1...maxBytes).contains(size),
              let bytes = try? Data(contentsOf: file), valid(bytes, key) else { return }
        image = bytes
    }

    mutating func receive(_ key: String, encoded: String) {
        guard needs(key), encoded.utf8.count <= ((maxBytes + 2) / 3) * 4,
              let bytes = Data(base64Encoded: encoded), valid(bytes, key) else { return }
        // A full or unavailable disk cannot invalidate playback or the connection.
        image = bytes
        guard let directory else { return }
        let fm = FileManager.default
        do {
            try fm.createDirectory(at: directory, withIntermediateDirectories: true)
            let dir = try directory.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey])
            guard dir.isDirectory == true, dir.isSymbolicLink == false else { return }
            let file = directory.appendingPathComponent(key).appendingPathExtension("jpg")
            try bytes.write(to: file, options: .atomic)
            let properties: Set<URLResourceKey> = [.isRegularFileKey, .isSymbolicLinkKey, .contentModificationDateKey]
            let files = try fm.contentsOfDirectory(at: directory, includingPropertiesForKeys: Array(properties))
            let others = files.compactMap { url -> (URL, Date)? in
                guard url.pathExtension == "jpg", url.lastPathComponent != file.lastPathComponent,
                      Self.validKey(url.deletingPathExtension().lastPathComponent),
                      let info = try? url.resourceValues(forKeys: properties),
                      info.isRegularFile == true, info.isSymbolicLink == false else { return nil }
                return (url, info.contentModificationDate ?? .distantPast)
            }
            for (url, _) in others.sorted(by: { $0.1 > $1.1 }).dropFirst(limit - 1) {
                try? fm.removeItem(at: url)
            }
        } catch { /* Memory-only until the next successful save. */ }
    }
}
