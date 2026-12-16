import SwiftUI

@MainActor
@Observable
final class StartupStore {
    var items: [StartupItem] = []
    var isScanning = false
    var btmRecords: [BTMRecord] = []
    var btmLoaded = false
    var showApple = UserDefaults.standard.bool(forKey: "showApple") {
        didSet { UserDefaults.standard.set(showApple, forKey: "showApple") }
    }
    var showUnregisteredEmbedded = UserDefaults.standard.bool(forKey: "showUnregisteredEmbedded") {
        didSet { UserDefaults.standard.set(showUnregisteredEmbedded, forKey: "showUnregisteredEmbedded") }
    }
    var message: String?
    var pendingRemoval: StartupItem?
    var quarantine: [QuarantineEntry] = []
    /// Navigation croisée entre les vues Éléments et Processus.
    var focusItemID: String?
    var focusProcessPID: Int32?

    /// Vrai si l'utilisateur peut écrire dans la quarantaine (dossier et tout son contenu direct).
    nonisolated static func quarantineIsWritable() -> Bool {
        let fm = FileManager.default
        let root = quarantineRoot.path
        guard fm.isWritableFile(atPath: root) else { return false }
        let children = (try? fm.contentsOfDirectory(atPath: root)) ?? []
        return children.allSatisfy { fm.isWritableFile(atPath: root + "/" + $0) }
    }

    nonisolated static var quarantineRoot: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appending(path: "LaunchWarden/Quarantine")
    }

    // MARK: - Analyse

    func refresh() async {
        // Captures d'écran du README : données inventées à la place du contenu du Mac.
        if DemoData.isEnabled {
            items = DemoData.items
            quarantine = DemoData.quarantine
            btmLoaded = true
            return
        }
        guard !isScanning else { return }
        isScanning = true
        let records = btmRecords
        let includeEmbedded = showUnregisteredEmbedded
        let result = await Task.detached(priority: .userInitiated) {
            Scanner.scanAll(btmRecords: records, includeUnregisteredEmbedded: includeEmbedded)
        }.value
        items = result
        quarantine = QuarantineEntry.loadAll()
        isScanning = false
    }

    /// `sfltool dumpbtm` exige root : une demande d'admin s'affiche.
    func loadBTM() async {
        // En démonstration, les éléments sont inventés : aucune action réelle.
        if DemoData.isEnabled { return }
        let result = Privileged.run("/usr/bin/sfltool dumpbtm")
        guard result.status == 0 else {
            message = String(localized: "Could not read the BTM database: \(result.stderr)")
            return
        }
        let all = BTMParser.parse(result.stdout)
        let uid = Int(getuid())
        let mine = all.filter { $0.uid == nil || $0.uid == uid }
        btmRecords = mine.isEmpty ? all : mine
        btmLoaded = true
        await refresh()
    }

    // MARK: - Actions

    func canToggle(_ item: StartupItem) -> Bool { item.source != .btmOnly }
    func canRemove(_ item: StartupItem) -> Bool { item.source.isPlistBased }

    func setEnabled(_ enabled: Bool, item: StartupItem) async {
        // En démonstration, les éléments sont inventés : aucune action réelle.
        if DemoData.isEnabled { return }
        let target = "\(item.domainTarget)/\(item.label)"
        let command: String
        if enabled {
            let start: String
            if item.source.isPlistBased, let plist = item.plistURL {
                start = "/bin/launchctl bootstrap \(item.domainTarget) \(shQuote(plist.path))"
            } else {
                start = "/bin/launchctl kickstart \(shQuote(target))"
            }
            command = "/bin/launchctl enable \(shQuote(target)) && (\(start) 2>/dev/null || true)"
        } else {
            command = "/bin/launchctl disable \(shQuote(target)) && (/bin/launchctl bootout \(shQuote(target)) 2>/dev/null || true)"
        }
        report(execute(command, privileged: item.source.isSystemDomain))
        await refresh()
    }

    /// Arrête le job et déplace son plist en quarantaine (jamais de suppression définitive).
    func remove(_ item: StartupItem) async {
        // En démonstration, les éléments sont inventés : aucune action réelle.
        if DemoData.isEnabled { return }
        guard canRemove(item), let plist = item.plistURL else { return }
        let now = Date()
        let stamp = now.formatted(.iso8601.year().month().day().time(includingFractionalSeconds: false))
            .replacingOccurrences(of: ":", with: "-")
        let folderName = "\(stamp)_\(item.label.replacingOccurrences(of: "/", with: "_"))"
        let destination = Self.quarantineRoot.appending(path: folderName).path
        let attrs = (try? FileManager.default.attributesOfItem(atPath: plist.path)) ?? [:]
        let entry = QuarantineEntry(
            id: folderName, label: item.label, displayName: item.displayName,
            fileName: plist.lastPathComponent, originalPath: plist.path,
            ownerID: (attrs[.ownerAccountID] as? NSNumber)?.intValue ?? Int(getuid()),
            groupID: (attrs[.groupOwnerAccountID] as? NSNumber)?.intValue ?? 0,
            permissions: (attrs[.posixPermissions] as? NSNumber)?.intValue ?? 0o644,
            systemDomain: item.source.isSystemDomain, date: now,
            executablePath: item.executablePath, iconPath: item.iconPath)
        // Le dossier racine doit appartenir à l'utilisateur (sinon mkdir -p en root le créerait en root).
        try? FileManager.default.createDirectory(at: Self.quarantineRoot, withIntermediateDirectories: true)
        let target = "\(item.domainTarget)/\(item.label)"
        // Un dossier de quarantaine créé en root par une ancienne version bloque les suppressions sans admin :
        // dans ce cas on passe en admin, et on rend tout le dossier LaunchWarden à l'utilisateur.
        let support = Self.quarantineRoot.deletingLastPathComponent().path
        let quarantineWritable = Self.quarantineIsWritable()
        let privileged = item.source != .userAgent || !quarantineWritable
        var steps = [
            "(/bin/launchctl bootout \(shQuote(target)) 2>/dev/null || true)",
            "/bin/mkdir -p \(shQuote(destination))",
            "/bin/mv \(shQuote(plist.path)) \(shQuote(destination + "/"))",
        ]
        steps.append(privileged
            ? "/usr/sbin/chown -R \(getuid()):\(getgid()) \(shQuote(support))"
            : "/usr/sbin/chown -R \(getuid()) \(shQuote(destination))")
        let result = execute(steps.joined(separator: " && "), privileged: privileged)
        if result.status == 0 {
            do { try entry.save() } catch {
                message = String(localized: "The item was moved, but its restore information could not be saved: \(error.localizedDescription)")
            }
        } else {
            report(result)
        }
        await refresh()
    }

    /// Remet le plist à son emplacement, avec propriétaire et permissions d'origine, puis le recharge.
    /// Emplacements possibles pour une ancienne entrée sans manifeste.
    nonisolated static func legacyDestinations(for entry: QuarantineEntry) -> [(title: String, entry: QuarantineEntry)] {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        let uid = Int(getuid()), staff = 20
        func make(_ dir: String, owner: Int, group: Int, system: Bool) -> QuarantineEntry {
            var e = entry
            e.originalPath = dir + "/" + entry.fileName
            e.ownerID = owner; e.groupID = group; e.permissions = 0o644
            e.systemDomain = system; e.hasManifest = true
            return e
        }
        return [
            ("/Library/LaunchDaemons", make("/Library/LaunchDaemons", owner: 0, group: 0, system: true)),
            ("/Library/LaunchAgents", make("/Library/LaunchAgents", owner: 0, group: 0, system: false)),
            ("~/Library/LaunchAgents", make(home + "/Library/LaunchAgents", owner: uid, group: staff, system: false)),
        ]
    }

    func restore(_ entry: QuarantineEntry) async {
        // En démonstration, les éléments sont inventés : aucune action réelle.
        if DemoData.isEnabled { return }
        guard repairQuarantineOwnership() else { await refresh(); return }
        guard entry.hasManifest, !entry.originalPath.isEmpty else { return }
        if FileManager.default.fileExists(atPath: entry.originalPath) {
            message = String(localized: "A file already exists at \(entry.originalPath). Remove it first, then try again.")
            return
        }
        let domain = entry.systemDomain ? "system" : "gui/\(getuid())"
        let dst = shQuote(entry.originalPath)
        let command = [
            "/bin/mv \(shQuote(entry.quarantinedURL.path)) \(dst)",
            "/usr/sbin/chown \(entry.ownerID):\(entry.groupID) \(dst)",
            "/bin/chmod \(entry.permissionsText) \(dst)",
            "(/bin/launchctl enable \(shQuote(domain + "/" + entry.label)) 2>/dev/null || true)",
            "(/bin/launchctl bootstrap \(domain) \(dst) 2>/dev/null || true)",
        ].joined(separator: " && ")
        let result = execute(command, privileged: !entry.isInUserDomain)
        if result.status == 0 {
            try? FileManager.default.removeItem(at: entry.folderURL.appending(path: QuarantineEntry.manifestName))
            try? FileManager.default.removeItem(at: entry.folderURL)
        } else {
            report(result)
        }
        await refresh()
    }

    /// Rend la quarantaine à l'utilisateur si une ancienne version l'a laissée à root (une demande de mot de passe).
    /// Renvoie false si la réparation a échoué ou a été annulée.
    @discardableResult
    func repairQuarantineOwnership() -> Bool {
        if Self.quarantineIsWritable() { return true }
        let support = Self.quarantineRoot.deletingLastPathComponent().path
        let result = Privileged.run("/usr/sbin/chown -R \(getuid()):\(getgid()) \(shQuote(support))")
        if result.status != 0 { report(result); return false }
        return true
    }

    /// Supprime définitivement un élément de la quarantaine.
    func deletePermanently(_ entry: QuarantineEntry) async {
        // En démonstration, les éléments sont inventés : aucune action réelle.
        if DemoData.isEnabled { return }
        guard repairQuarantineOwnership() else { await refresh(); return }
        do { try FileManager.default.removeItem(at: entry.folderURL) } catch { message = error.localizedDescription }
        await refresh()
    }

    /// Supprime définitivement tout le contenu de la quarantaine.
    func emptyQuarantine() async {
        // En démonstration, les éléments sont inventés : aucune action réelle.
        if DemoData.isEnabled { return }
        guard repairQuarantineOwnership() else { await refresh(); return }
        let fm = FileManager.default
        for url in (try? fm.contentsOfDirectory(at: Self.quarantineRoot, includingPropertiesForKeys: nil)) ?? [] {
            do { try fm.removeItem(at: url) } catch { message = error.localizedDescription }
        }
        await refresh()
    }

    /// Envoie l'élément mis de côté à la Corbeille (récupérable depuis le Finder).
    func trash(_ entry: QuarantineEntry) async {
        // En démonstration, les éléments sont inventés : aucune action réelle.
        if DemoData.isEnabled { return }
        guard repairQuarantineOwnership() else { await refresh(); return }
        do {
            try FileManager.default.trashItem(at: entry.folderURL, resultingItemURL: nil)
        } catch {
            message = error.localizedDescription
        }
        await refresh()
    }

    func resetBTM() async {
        // En démonstration, les éléments sont inventés : aucune action réelle.
        if DemoData.isEnabled { return }
        let result = Privileged.run("/usr/bin/sfltool resetbtm")
        if result.status == 0 {
            message = String(localized: "BTM database reset. Restart your Mac so apps can register their items again.")
            btmRecords = []
            btmLoaded = false
        } else {
            report(result)
        }
        await refresh()
    }

    func openQuarantine() {
        // En démonstration, les éléments sont inventés : aucune action réelle.
        if DemoData.isEnabled { return }
        try? FileManager.default.createDirectory(at: Self.quarantineRoot, withIntermediateDirectories: true)
        Finder.open(Self.quarantineRoot)
    }

    private func execute(_ command: String, privileged: Bool) -> Shell.Result {
        privileged ? Privileged.run(command) : Shell.zsh(command)
    }

    private func report(_ result: Shell.Result) {
        guard result.status != 0 else { return }
        let detail = result.stderr.isEmpty ? result.stdout : result.stderr
        message = String(localized: "Failed (\(Int(result.status))): \(detail)")
    }
}
