import Foundation

/// Un processus en cours, tel qu'affiché dans la vue Processus.
struct ProcessEntry: Identifiable, Hashable, Sendable {
    let pid: Int32
    var ppid: Int32
    var uid: UInt32
    var user: String
    var name: String
    var path: String
    var cpu: Double
    var memoryKB: Int
    var launchdLabel: String?
    var launchdSystem = false
    var signing: SigningInfo?
    var iconPath: String?
    var isOwn: Bool
    var children: [ProcessEntry]?
    /// Apparu il y a quelques secondes.
    var isNew = false
    /// Terminé il y a quelques secondes (ligne fantôme).
    var isExited = false

    var id: Int32 { pid }
    var launchedBy: String { launchdLabel ?? "" }
    var signatureSummary: String { signing?.summary ?? "" }
    var memoryBytes: Int64 { Int64(memoryKB) * 1024 }

    var isApple: Bool {
        if let signing { return signing.isApple }
        return ["/System/", "/usr/", "/sbin/", "/bin/", "/Library/Apple/"].contains { path.hasPrefix($0) }
    }

    /// Tuer ces processus ferme la session ou plante le système.
    var isCritical: Bool { pid <= 1 || ["kernel_task", "WindowServer", "loginwindow", "launchd"].contains(name) }
    var isKillable: Bool { pid > 1 && !isExited }

    var needsAttention: Bool { signing.map { !$0.isSigned || !$0.isValid } ?? false }

    func matches(_ query: String) -> Bool {
        [name, path, user, launchdLabel ?? "", signing?.signer ?? "", String(pid)]
            .contains { $0.localizedCaseInsensitiveContains(query) }
    }
}

/// Un point d'historique CPU / mémoire.
struct ProcessSample: Identifiable, Codable, Hashable, Sendable {
    var date: Date
    var cpu: Double
    var memoryKB: Int
    var id: Date { date }
    var memoryMB: Double { Double(memoryKB) / 1024 }
}

enum ProcessFilter: String, CaseIterable, Identifiable {
    case all, mine, thirdParty, launchd, unsigned
    var id: Self { self }

    var title: String {
        switch self {
        case .all: String(localized: "All Processes")
        case .mine: String(localized: "My Processes")
        case .thirdParty: String(localized: "Third-Party")
        case .launchd: String(localized: "Launchd Jobs")
        case .unsigned: String(localized: "Unsigned")
        }
    }

    func matches(_ p: ProcessEntry) -> Bool {
        switch self {
        case .all: true
        case .mine: p.isOwn
        case .thirdParty: !p.isApple
        case .launchd: p.launchdLabel != nil
        case .unsigned: p.needsAttention
        }
    }
}

/// Fichier, bibliothèque ou connexion ouverte par un processus (sortie de lsof).
struct OpenFile: Identifiable, Hashable, Sendable {
    let id = UUID()
    var fd: String
    var type = ""
    var name = ""
    var proto: String?
    var state: String?

    var isNetwork: Bool { type == "IPv4" || type == "IPv6" }
    var isLibrary: Bool { fd == "txt" }
}

struct ProcessDetails: Sendable {
    var arguments: [String] = []
    var commandLine: String?
    var environment: [String] = []
    var startedAt: Date?
    var threads: Int?
    var footprint: UInt64?
    var files: [OpenFile] = []
    var network: [OpenFile] = []
    var libraries: [OpenFile] = []
    /// true quand macOS n'a donné que le minimum (processus d'un autre utilisateur).
    var limited = false
    var loadedAsAdmin = false

    mutating func apply(lsof: [OpenFile]) {
        network = lsof.filter(\.isNetwork)
        libraries = lsof.filter(\.isLibrary)
        files = lsof.filter { !$0.isNetwork && !$0.isLibrary }
    }
}
