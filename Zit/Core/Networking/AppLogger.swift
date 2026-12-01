import Foundation
import OSLog

enum AppLogger {
    nonisolated static let subsystem = "com.zit.github"

    nonisolated static let network = Logger(subsystem: subsystem, category: "network")
    nonisolated static let graphql = Logger(subsystem: subsystem, category: "graphql")
    nonisolated static let security = Logger(subsystem: subsystem, category: "security")
    nonisolated static let smartCard = Logger(subsystem: subsystem, category: "smartcard")
    nonisolated static let cache = Logger(subsystem: subsystem, category: "cache")
    nonisolated static let ui = Logger(subsystem: subsystem, category: "ui")
    nonisolated static let arcade = Logger(subsystem: subsystem, category: "arcade")
}
