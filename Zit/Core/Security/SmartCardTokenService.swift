import CryptoTokenKit
import Foundation
import OSLog
import Security

struct HardwareTokenSummary: Sendable, Identifiable, Equatable {
    var id: String { tokenID }
    let tokenID: String
    let slotName: String?
    let hasSigningCertificate: Bool
}

enum SmartCardInspectorError: Error, LocalizedError, Sendable {
    case slotManagerUnavailable
    case nfcNotSupported
    case tokenRemoved
    case apduFailed(UInt16)
    case sessionUnavailable(String)

    var errorDescription: String? {
        switch self {
        case .slotManagerUnavailable:
            "Smart card services are unavailable on this device or lack hardware reader access."
        case .nfcNotSupported:
            "NFC contactless smart card reading is unavailable in this environment."
        case .tokenRemoved:
            "The hardware security token is no longer inserted."
        case .apduFailed(let sw):
            String(format: "Smart card APDU command failed with status word 0x%04X.", sw)
        case .sessionUnavailable(let reason):
            "Smart card session could not open: \(reason)"
        }
    }
}

@Observable
final class SmartCardTokenService {
    private(set) var connectedTokens: [HardwareTokenSummary] = []
    private(set) var slotNames: [String] = []
    private(set) var isNFCSupportedOnDevice: Bool = false
    private(set) var lastStatusMessage: String = "Monitoring hardware PIV & CryptoTokenKit slots"

    private var tokenWatcher: TKTokenWatcher?

    init() {
        startMonitoring()
    }

    func startMonitoring() {
        let watcher = TKTokenWatcher()
        self.tokenWatcher = watcher

        refreshSnapshot(from: watcher)

        watcher.setInsertionHandler { [weak self] insertedTokenID in
            Task { @MainActor [weak self] in
                guard let self else { return }
                AppLogger.smartCard.info("Hardware token inserted: \(insertedTokenID, privacy: .private(mask: .hash))")
                self.refreshSnapshot(from: watcher)
                self.registerRemovalHandler(for: insertedTokenID, watcher: watcher)
            }
        }

        for tokenID in watcher.tokenIDs {
            registerRemovalHandler(for: tokenID, watcher: watcher)
        }
    }

    private func registerRemovalHandler(for tokenID: String, watcher: TKTokenWatcher) {
        watcher.addRemovalHandler({ [weak self] removedID in
            Task { @MainActor [weak self] in
                guard let self else { return }
                AppLogger.smartCard.info("Hardware token removed: \(removedID, privacy: .private(mask: .hash))")
                self.refreshSnapshot(from: watcher)
            }
        }, forTokenID: tokenID)
    }

    func refreshSnapshot(from watcher: TKTokenWatcher? = nil) {
        let activeWatcher = watcher ?? TKTokenWatcher()
        let ids = activeWatcher.tokenIDs

        if let manager = TKSmartCardSlotManager.default {
            slotNames = manager.slotNames
            if #available(iOS 26.0, *) {
                isNFCSupportedOnDevice = manager.isNFCSupported()
            } else {
                isNFCSupportedOnDevice = false
            }
        } else {
            slotNames = []
            isNFCSupportedOnDevice = false
        }

        connectedTokens = ids.map { id in
            let info = activeWatcher.tokenInfo(forTokenID: id)
            return HardwareTokenSummary(
                tokenID: id,
                slotName: info?.slotName,
                hasSigningCertificate: Self.hasCertificateInKeychain(tokenID: id)
            )
        }

        if connectedTokens.isEmpty {
            #if targetEnvironment(simulator)
            lastStatusMessage = "Simulator: No physical USB-C / NFC PIV smart card attached"
            #else
            lastStatusMessage = "Ready — insert USB-C YubiKey/PIV card or tap Scan NFC Card"
            #endif
        } else {
            lastStatusMessage = "\(connectedTokens.count) hardware security token(s) active"
        }
    }

    @available(iOS 26.0, *)
    func scanContactlessPIVCard() async throws -> String {
        guard let slotManager = TKSmartCardSlotManager.default else {
            throw SmartCardInspectorError.slotManagerUnavailable
        }
        guard slotManager.isNFCSupported() else {
            throw SmartCardInspectorError.nfcNotSupported
        }

        return try await withCheckedThrowingContinuation { continuation in
            slotManager.createNFCSlot(message: "Hold PIV Smart Card or YubiKey near the top of iPhone") { session, error in
                guard let session else {
                    let msg = error?.localizedDescription ?? "Canceled"
                    continuation.resume(throwing: SmartCardInspectorError.sessionUnavailable(msg))
                    return
                }
                defer { session.end() }

                guard let slotName = session.slotName,
                      let slot = slotManager.slotNamed(slotName),
                      let card = slot.makeSmartCard() else {
                    continuation.resume(throwing: SmartCardInspectorError.sessionUnavailable("No valid smart card in NFC slot"))
                    return
                }

                // NIST PIV Application Identifier (A0 00 00 03 08 00 00 10 00)
                let pivAID = Data([0xA0, 0x00, 0x00, 0x03, 0x08, 0x00, 0x00, 0x10, 0x00])
                do {
                    try card.withSession {
                        let (sw, response) = try card.send(ins: 0xA4, p1: 0x04, p2: 0x00, data: pivAID, le: 256)
                        guard sw == 0x9000 else {
                            throw SmartCardInspectorError.apduFailed(sw)
                        }
                        let hex = response.map { String(format: "%02X", $0) }.joined()
                        continuation.resume(returning: "PIV AID Selected (\(hex.prefix(24)))")
                    }
                } catch {
                    continuation.resume(throwing: error)
                }
            }
        }
    }

    nonisolated private static func hasCertificateInKeychain(tokenID: String) -> Bool {
        let watcher = TKTokenWatcher()
        guard watcher.tokenIDs.contains(tokenID) else { return false }

        let query: [String: Any] = [
            kSecClass as String: kSecClassCertificate,
            kSecAttrTokenID as String: tokenID,
            kSecMatchLimit as String: kSecMatchLimitOne,
            kSecReturnAttributes as String: true,
        ]
        var result: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        return status == errSecSuccess
    }
}
