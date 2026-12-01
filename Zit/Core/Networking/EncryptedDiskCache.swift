import CryptoKit
import Foundation
import OSLog

actor EncryptedDiskCache {
    static let shared = EncryptedDiskCache()

    private struct Envelope: Codable {
        let etag: String?
        let storedAt: Date
        let sealedPayload: Data
    }

    private let directory: URL
    private var cachedKey: SymmetricKey?

    init() {
        let base = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSTemporaryDirectory())
        let dir = base.appendingPathComponent("com.zit.github.encrypted-http-cache", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        self.directory = dir
    }

    private func symmetricKey() async throws -> SymmetricKey {
        if let cachedKey { return cachedKey }
        let key = try await CryptoVault.loadOrCreateCacheSymmetricKey()
        cachedKey = key
        return key
    }

    func lookup(for cacheKey: String) async -> (etag: String?, data: Data)? {
        let digest = CryptoVault.sha256Hex(Data(cacheKey.utf8))
        let fileURL = directory.appendingPathComponent("\(digest).zitcache")
        guard let raw = try? Data(contentsOf: fileURL),
              let envelope = try? JSONDecoder().decode(Envelope.self, from: raw),
              let key = try? await symmetricKey() else {
            return nil
        }

        let aad = Data("zit-http-cache-v1:\(digest)".utf8)
        guard let plaintext = try? CryptoVault.openAESGCM(envelope.sealedPayload, using: key, authenticating: aad) else {
            return nil
        }
        return (envelope.etag, plaintext)
    }

    func store(data: Data, etag: String?, for cacheKey: String) async {
        let digest = CryptoVault.sha256Hex(Data(cacheKey.utf8))
        let fileURL = directory.appendingPathComponent("\(digest).zitcache")
        guard let key = try? await symmetricKey() else { return }
        let aad = Data("zit-http-cache-v1:\(digest)".utf8)
        guard let sealed = try? CryptoVault.sealAESGCM(data, using: key, authenticating: aad) else { return }

        let envelope = Envelope(etag: etag, storedAt: .now, sealedPayload: sealed)
        if let encoded = try? JSONEncoder().encode(envelope) {
            try? encoded.write(to: fileURL, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        }
    }

    func purgeAll() {
        try? FileManager.default.removeItem(at: directory)
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        AppLogger.cache.info("Purged encrypted HTTP cache.")
    }
}
