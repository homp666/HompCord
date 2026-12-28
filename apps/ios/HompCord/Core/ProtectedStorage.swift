import Foundation

/// Creates app data/cache/staging directories protected with iOS Data Protection
/// (`NSFileProtectionComplete` when locked).
enum ProtectedStorage {
    static let dataDirectory: URL = {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        let url = base.appendingPathComponent("HompCord", isDirectory: true)
        prepare(url)
        return url
    }()

    static let cacheDirectory: URL = {
        let base = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        let url = base.appendingPathComponent("HompCord", isDirectory: true)
        prepare(url)
        return url
    }()

    static let uploadsDirectory: URL = {
        let url = cacheDirectory.appendingPathComponent("pending_uploads", isDirectory: true)
        prepare(url)
        return url
    }()

    private static func prepare(_ url: URL) {
        let fm = FileManager.default
        if !fm.fileExists(atPath: url.path) {
            try? fm.createDirectory(at: url, withIntermediateDirectories: true, attributes: [
                .protectionKey: FileProtectionType.complete
            ])
        } else {
            try? fm.setAttributes([.protectionKey: FileProtectionType.complete], ofItemAtPath: url.path)
        }
    }

    static func stageUpload(data: Data, filename: String) throws -> URL {
        prepare(uploadsDirectory)
        let safe = filename
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "\\", with: "_")
            .replacingOccurrences(of: "..", with: "_")
        let dest = uploadsDirectory.appendingPathComponent("\(UUID().uuidString)-\(safe)")
        try data.write(to: dest, options: [.atomic, .completeFileProtection])
        return dest
    }

    static func clearStagedUploads() {
        try? FileManager.default.removeItem(at: uploadsDirectory)
        prepare(uploadsDirectory)
    }

    static func clearCache() {
        try? FileManager.default.removeItem(at: cacheDirectory)
        prepare(cacheDirectory)
    }
}
