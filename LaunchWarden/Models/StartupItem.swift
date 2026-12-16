import Foundation

/// D'où vient un élément de démarrage.
enum ItemSource: String, Sendable, Hashable, CaseIterable {
    case userAgent          // ~/Library/LaunchAgents
    case globalAgent        // /Library/LaunchAgents
    case globalDaemon       // /Library/LaunchDaemons
    case embeddedAgent      // App.app/Contents/Library/LaunchAgents
    case embeddedDaemon     // App.app/Contents/Library/LaunchDaemons
    case embeddedLoginItem  // App.app/Contents/Library/LoginItems
    case btmOnly            // présent uniquement dans la base BTM (apps « Ouvrir à la connexion », etc.)

    var title: String {
        switch self {
        case .userAgent: String(localized: "LaunchAgent (user)")
        case .globalAgent: String(localized: "LaunchAgent (global)")
        case .globalDaemon: String(localized: "LaunchDaemon")
        case .embeddedAgent: String(localized: "Embedded agent")
        case .embeddedDaemon: String(localized: "Embedded daemon")
        case .embeddedLoginItem: String(localized: "Embedded login item")
        case .btmOnly: String(localized: "BTM database")
        }
    }

    var symbol: String {
        switch self {
        case .userAgent: "person"
        case .globalAgent: "person.2"
        case .globalDaemon: "gearshape.2"
        case .embeddedAgent: "shippingbox"
        case .embeddedDaemon: "shippingbox.fill"
        case .embeddedLoginItem: "arrow.right.square"
        case .btmOnly: "tray.full"
        }
    }

    var isSystemDomain: Bool { self == .globalDaemon || self == .embeddedDaemon }
    var isPlistBased: Bool { self == .userAgent || self == .globalAgent || self == .globalDaemon }
    var isEmbedded: Bool { self == .embeddedAgent || self == .embeddedDaemon || self == .embeddedLoginItem }
}

struct SigningInfo: Sendable, Hashable {
    var isSigned: Bool
    var isValid: Bool
    var isApple: Bool
    var teamID: String?
    var signer: String?

    var summary: String {
        if !isSigned { return String(localized: "Unsigned") }
        if !isValid { return String(localized: "Invalid signature") }
        if isApple { return "Apple" }
        if let signer { return signer.replacingOccurrences(of: "Developer ID Application: ", with: "") }
        return teamID ?? String(localized: "Signed (ad hoc)")
    }
}

/// Une entrée de la base Background Task Management (sortie de `sfltool dumpbtm`).
struct BTMRecord: Sendable, Hashable {
    var uid: Int?
    var name: String?
    var developer: String?
    var teamID: String?
    var type: String?
    var disposition: String?
    var identifier: String?
    var url: URL?
    var executablePath: String?
    var parentIdentifier: String?
    var bundleIdentifier: String?

    var isEnabled: Bool { disposition?.contains("enabled") == true }
    var isDeveloperGroup: Bool { type?.lowercased().contains("developer") == true }

    /// Les identifiants BTM sont préfixés par le type : « 16.com.foo.helper » → « com.foo.helper ».
    var strippedIdentifier: String? {
        guard let identifier else { return nil }
        if let dot = identifier.firstIndex(of: "."), Int(identifier[..<dot]) != nil {
            return String(identifier[identifier.index(after: dot)...])
        }
        return identifier
    }
}

struct StartupItem: Identifiable, Sendable, Hashable {
    var id: String
    var label: String
    var source: ItemSource
    var plistURL: URL?
    var programArguments: [String] = []
    var executablePath: String?
    var executableExists = true
    var runAtLoad = false
    var keepAlive = false
    var plistDisabled = false
    var overrideDisabled: Bool?
    var pid: Int?
    var lastExitStatus: String?
    var isLoaded = false
    var parentApp: URL?
    var signing: SigningInfo?
    var btm: BTMRecord?
    /// App (ou fichier) dont l'icône représente l'élément.
    var iconPath: String?

    var displayName: String {
        if let name = btm?.name, !name.isEmpty { return name }
        if let parentApp { return parentApp.deletingPathExtension().lastPathComponent }
        if let iconPath, iconPath.hasSuffix(".app") { return URL(filePath: iconPath).deletingPathExtension().lastPathComponent }
        return label
    }

    var isRunning: Bool { (pid ?? 0) > 0 }
    var isDisabled: Bool { overrideDisabled ?? plistDisabled }
    var isApple: Bool { signing?.isApple == true || label.hasPrefix("com.apple.") }
    var isOrphan: Bool { executablePath != nil && !executableExists }
    var needsAttention: Bool { isOrphan || signing?.isSigned == false || signing?.isValid == false }
    var domainTarget: String { source.isSystemDomain ? "system" : "gui/\(getuid())" }

    var statusText: String {
        if isOrphan { return String(localized: "Orphan: target no longer exists") }
        if isDisabled { return String(localized: "Disabled") }
        if let pid, pid > 0 { return String(localized: "Running (PID \(pid))") }
        if isLoaded { return String(localized: "Loaded, idle") }
        if btm?.isEnabled == true { return String(localized: "Enabled (BTM)") }
        return String(localized: "Not loaded")
    }

    func matches(_ query: String) -> Bool {
        [displayName, label, executablePath ?? "", plistURL?.path ?? "", btm?.developer ?? "", signing?.signer ?? ""]
            .contains { $0.localizedCaseInsensitiveContains(query) }
    }
}
