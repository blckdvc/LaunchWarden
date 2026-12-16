import AppKit
import Security

/// Agrège toutes les sources : plists launchd, éléments embarqués dans les apps,
/// base BTM, puis croise avec l'état réel de launchd.
enum Scanner {
    private static let interpreters: Set<String> = [
        "/bin/sh", "/bin/bash", "/bin/zsh", "/usr/bin/env", "/usr/bin/python3", "/usr/bin/perl",
        "/usr/bin/ruby", "/usr/bin/osascript", "/bin/launchctl", "/usr/bin/open",
    ]

    static func scanAll(btmRecords: [BTMRecord], includeUnregisteredEmbedded: Bool) -> [StartupItem] {
        let fm = FileManager.default
        var items: [StartupItem] = []
        items += plistItems(in: fm.homeDirectoryForCurrentUser.appending(path: "Library/LaunchAgents"), source: .userAgent)
        items += plistItems(in: URL(filePath: "/Library/LaunchAgents"), source: .globalAgent)
        items += plistItems(in: URL(filePath: "/Library/LaunchDaemons"), source: .globalDaemon)
        items += embeddedItems()

        mergeBTM(btmRecords, into: &items)
        applyLaunchdState(to: &items)

        items = items.filter { item in
            !item.source.isEmbedded || includeUnregisteredEmbedded
                || item.btm != nil || item.isLoaded || item.overrideDisabled != nil
        }

        var signingCache: [String: SigningInfo?] = [:]
        for i in items.indices {
            if items[i].parentApp == nil, let exe = items[i].executablePath, let r = exe.range(of: ".app/") {
                items[i].parentApp = URL(filePath: String(exe[..<r.upperBound]))
            }
            guard let exe = items[i].executablePath else { continue }
            items[i].executableExists = fm.fileExists(atPath: exe)
            if let cached = signingCache[exe] {
                items[i].signing = cached
            } else {
                let info = CodeSigning.inspect(path: exe)
                signingCache[exe] = info
                items[i].signing = info
            }
        }

        resolveIcons(&items)

        return items.sorted { $0.displayName.localizedCaseInsensitiveCompare($1.displayName) == .orderedAscending }
    }

    // MARK: - Plists launchd

    static func plistItems(in dir: URL, source: ItemSource, parentApp: URL? = nil) -> [StartupItem] {
        guard let files = try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil) else { return [] }
        return files.filter { $0.pathExtension == "plist" }.map { parsePlist($0, source: source, parentApp: parentApp) }
    }

    static func parsePlist(_ url: URL, source: ItemSource, parentApp: URL?) -> StartupItem {
        let dict = (try? Data(contentsOf: url)).flatMap {
            try? PropertyListSerialization.propertyList(from: $0, format: nil) as? [String: Any]
        } ?? [:]

        let label = dict["Label"] as? String ?? url.deletingPathExtension().lastPathComponent
        var item = StartupItem(id: "plist:" + url.path, label: label, source: source)
        item.plistURL = url
        item.parentApp = parentApp

        let args = dict["ProgramArguments"] as? [String] ?? []
        item.programArguments = args
        var exe = dict["Program"] as? String ?? resolveTarget(args)
        if exe == nil, let bundleProgram = dict["BundleProgram"] as? String, let parentApp {
            exe = parentApp.appending(path: bundleProgram).path
        }
        item.executablePath = exe
        item.runAtLoad = dict["RunAtLoad"] as? Bool ?? false
        if let keepAlive = dict["KeepAlive"] as? Bool {
            item.keepAlive = keepAlive
        } else {
            item.keepAlive = dict["KeepAlive"] is [String: Any]
        }
        item.plistDisabled = dict["Disabled"] as? Bool ?? false
        return item
    }

    /// Pour `/bin/sh /chemin/script.sh`, la vraie cible est le script, pas le shell.
    static func resolveTarget(_ args: [String]) -> String? {
        guard let first = args.first else { return nil }
        guard interpreters.contains(first) else { return first }
        return args.dropFirst().first { $0.hasPrefix("/") && FileManager.default.fileExists(atPath: $0) } ?? first
    }

    // MARK: - Éléments embarqués dans les apps

    static func installedApps() -> [URL] {
        let fm = FileManager.default
        var apps: [URL] = []
        for root in [URL(filePath: "/Applications"), fm.homeDirectoryForCurrentUser.appending(path: "Applications")] {
            guard let entries = try? fm.contentsOfDirectory(at: root, includingPropertiesForKeys: [.isDirectoryKey]) else { continue }
            for entry in entries {
                if entry.pathExtension == "app" {
                    apps.append(entry)
                } else if (try? entry.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true,
                          let sub = try? fm.contentsOfDirectory(at: entry, includingPropertiesForKeys: nil) {
                    apps += sub.filter { $0.pathExtension == "app" }
                }
            }
        }

        return apps
    }

    static func embeddedItems() -> [StartupItem] {
        let fm = FileManager.default
        var items: [StartupItem] = []
        for app in installedApps() {
            let lib = app.appending(path: "Contents/Library")
            items += plistItems(in: lib.appending(path: "LaunchAgents"), source: .embeddedAgent, parentApp: app)
            items += plistItems(in: lib.appending(path: "LaunchDaemons"), source: .embeddedDaemon, parentApp: app)
            if let helpers = try? fm.contentsOfDirectory(at: lib.appending(path: "LoginItems"), includingPropertiesForKeys: nil) {
                for helper in helpers where helper.pathExtension == "app" {
                    let bundle = Bundle(url: helper)
                    var item = StartupItem(id: "login:" + helper.path,
                                           label: bundle?.bundleIdentifier ?? helper.deletingPathExtension().lastPathComponent,
                                           source: .embeddedLoginItem)
                    item.executablePath = bundle?.executableURL?.path ?? helper.path
                    item.parentApp = app
                    items.append(item)
                }
            }
        }
        return items
    }

    // MARK: - Base BTM

    static func mergeBTM(_ records: [BTMRecord], into items: inout [StartupItem]) {
        var indexByPlist: [String: Int] = [:]
        for (i, item) in items.enumerated() {
            if let p = item.plistURL?.path { indexByPlist[p] = i }
        }

        for record in records where !record.isDeveloperGroup {
            if let url = record.url, url.isFileURL, url.pathExtension == "plist", let i = indexByPlist[url.path] {
                items[i].btm = record
                continue
            }
            if let exe = record.executablePath, let i = items.firstIndex(where: { $0.executablePath == exe }) {
                items[i].btm = record
                continue
            }
            if let ident = record.strippedIdentifier, let i = items.firstIndex(where: { $0.label == ident }) {
                items[i].btm = record
                continue
            }

            let ident = record.strippedIdentifier ?? record.name ?? "inconnu"
            var item = StartupItem(id: "btm:" + (record.identifier ?? record.url?.absoluteString ?? ident),
                                   label: ident, source: .btmOnly)
            if let url = record.url, url.isFileURL {
                if url.pathExtension == "app" { item.parentApp = url }
                item.executablePath = record.executablePath ?? url.path
            } else {
                item.executablePath = record.executablePath
            }
            item.btm = record
            items.append(item)
        }
    }

    // MARK: - État réel launchd

    struct ServiceState {
        var pid: Int?
        var status: String?
    }

    static func applyLaunchdState(to items: inout [StartupItem]) {
        let uid = getuid()
        let userServices = parseServices(Shell.run("/bin/launchctl", ["print", "gui/\(uid)"]).stdout)
        let systemServices = parseServices(Shell.run("/bin/launchctl", ["print", "system"]).stdout)
        let userDisabled = parseDisabled(Shell.run("/bin/launchctl", ["print-disabled", "gui/\(uid)"]).stdout)
        let systemDisabled = parseDisabled(Shell.run("/bin/launchctl", ["print-disabled", "system"]).stdout)

        for i in items.indices {
            let system = items[i].source.isSystemDomain
            let services = system ? systemServices : userServices
            let disabled = system ? systemDisabled : userDisabled
            let label = items[i].label
            if let state = services[label] {
                items[i].isLoaded = true
                items[i].pid = state.pid
                items[i].lastExitStatus = state.status
            }
            items[i].overrideDisabled = disabled[label]
        }
    }

    /// Bloc « services = { PID STATUS LABEL } » de `launchctl print <domaine>`.
    static func parseServices(_ text: String) -> [String: ServiceState] {
        var result: [String: ServiceState] = [:]
        var inBlock = false
        for raw in text.components(separatedBy: .newlines) {
            let line = raw.trimmingCharacters(in: .whitespaces)
            if !inBlock {
                if line == "services = {" { inBlock = true }
                continue
            }
            if line == "}" { break }
            let parts = line.split(whereSeparator: { $0 == " " || $0 == "\t" })
            guard parts.count >= 3 else { continue }
            let pid = Int(parts[0]).flatMap { $0 > 0 ? $0 : nil }
            let status = parts[1] == "-" ? nil : String(parts[1])
            let label = parts[2...].joined(separator: " ")
            result[label] = ServiceState(pid: pid, status: status)
        }
        return result
    }

    /// Sortie de `launchctl print-disabled` : « "label" => disabled|enabled|true|false ».
    static func parseDisabled(_ text: String) -> [String: Bool] {
        var result: [String: Bool] = [:]
        for raw in text.components(separatedBy: .newlines) {
            guard let arrow = raw.range(of: "=>") else { continue }
            let key = raw[..<arrow.lowerBound]
                .trimmingCharacters(in: .whitespaces)
                .trimmingCharacters(in: CharacterSet(charactersIn: "\""))
            let value = raw[arrow.upperBound...].trimmingCharacters(in: .whitespaces)
            result[key] = (value == "disabled" || value == "true")
        }
        return result
    }

    // MARK: - Icônes

    /// Associe chaque élément à une app pour afficher son icône, comme Réglages Système.
    static func resolveIcons(_ items: inout [StartupItem]) {
        let workspace = NSWorkspace.shared
        var teamIndex: [String: [(bundleID: String, url: URL)]]?

        func appFor(bundleID: String?) -> URL? {
            guard let bundleID, !bundleID.isEmpty else { return nil }
            return workspace.urlForApplication(withBundleIdentifier: bundleID)
        }

        for i in items.indices {
            let item = items[i]
            if let app = item.parentApp {
                items[i].iconPath = app.path
                continue
            }
            if let url = appFor(bundleID: item.btm?.bundleIdentifier)
                ?? appFor(bundleID: item.btm?.parentIdentifier)
                ?? appFor(bundleID: item.label) {
                items[i].iconPath = url.path
                continue
            }
            if let team = item.signing?.teamID ?? item.btm?.teamID, !(item.signing?.isApple ?? false) {
                if teamIndex == nil { teamIndex = buildTeamIndex() }
                if let candidates = teamIndex?[team], !candidates.isEmpty {
                    let best = candidates.max { commonPrefix($0.bundleID, item.label) < commonPrefix($1.bundleID, item.label) }
                    items[i].iconPath = best?.url.path
                    continue
                }
            }
            items[i].iconPath = item.executablePath
        }
    }

    private static func commonPrefix(_ a: String, _ b: String) -> Int {
        zip(a.lowercased().split(separator: "."), b.lowercased().split(separator: ".")).prefix { $0 == $1 }.count
    }

    /// Team ID → apps installées signées par cette équipe.
    private static func buildTeamIndex() -> [String: [(bundleID: String, url: URL)]] {
        var index: [String: [(bundleID: String, url: URL)]] = [:]
        for app in installedApps() {
            var staticCode: SecStaticCode?
            guard SecStaticCodeCreateWithPath(app as CFURL, [], &staticCode) == errSecSuccess, let code = staticCode else { continue }
            var infoRef: CFDictionary?
            SecCodeCopySigningInformation(code, SecCSFlags(rawValue: UInt32(kSecCSSigningInformation)), &infoRef)
            guard let info = infoRef as? [String: Any],
                  let team = info[kSecCodeInfoTeamIdentifier as String] as? String else { continue }
            let bundleID = Bundle(url: app)?.bundleIdentifier ?? ""
            index[team, default: []].append((bundleID, app))
        }
        return index
    }
}
