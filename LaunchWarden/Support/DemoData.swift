import Foundation

/// Jeu de données inventé, pour les captures d'écran du README : lancer l'app avec
/// `-demoData YES` remplace les éléments de démarrage réels du Mac par ceux-ci.
/// Aucun de ces éditeurs ni de ces fichiers n'existe ; rien n'est lu ni modifié sur le disque.
enum DemoData {
    static var isEnabled: Bool { UserDefaults.standard.bool(forKey: "demoData") }

    static let items: [StartupItem] = [
        make("com.wrenfield.sync.agent", "Wrenfield Sync", .userAgent, app: "Wrenfield Sync",
             binary: "Contents/MacOS/SyncAgent", team: "W4R9NF13LD", developer: "Wrenfield Software Ltd",
             pid: 1482, runAtLoad: true, keepAlive: true),
        make("com.wrenfield.sync.updater", "Wrenfield Sync", .userAgent, app: "Wrenfield Sync",
             binary: "Contents/Helpers/Updater", team: "W4R9NF13LD", developer: "Wrenfield Software Ltd",
             loaded: true),
        make("com.larkspur.backup.daemon", "Larkspur Backup", .globalDaemon, app: "Larkspur Backup",
             binary: "Contents/Library/backupd", team: "L8K5PR2BKP", developer: "Larkspur Labs GmbH",
             pid: 311, runAtLoad: true, keepAlive: true),
        make("com.larkspur.backup.menu", "Larkspur Backup", .globalAgent, app: "Larkspur Backup",
             binary: "Contents/MacOS/Larkspur Menu", team: "L8K5PR2BKP", developer: "Larkspur Labs GmbH",
             pid: 1507, runAtLoad: true),
        make("net.bluefinch.vpn.helper", "Bluefinch VPN", .globalDaemon, app: "Bluefinch VPN",
             binary: "Contents/Library/LaunchServices/net.bluefinch.vpn.helper", team: "B3F7NCH9VP",
             developer: "Bluefinch Networks Inc.", loaded: true, runAtLoad: true),
        make("net.bluefinch.vpn.login", "Bluefinch VPN", .embeddedLoginItem, app: "Bluefinch VPN",
             binary: "Contents/Library/LoginItems/Bluefinch Launcher.app", team: "B3F7NCH9VP",
             developer: "Bluefinch Networks Inc.", disabled: true),
        make("io.tamarisk.audio.bridge", "Tamarisk Audio Bridge", .globalDaemon, app: nil,
             binary: "/Library/Audio/Plug-Ins/HAL/TamariskBridge.driver/Contents/MacOS/bridged",
             team: "T6M2RSK8AU", developer: "Tamarisk Audio SAS", pid: 402, runAtLoad: true, keepAlive: true),
        make("io.tamarisk.audio.license", "Tamarisk License Helper", .userAgent, app: nil,
             binary: "/Library/Application Support/Tamarisk/license-helper",
             team: "T6M2RSK8AU", developer: "Tamarisk Audio SAS", loaded: true),
        make("org.oldprinter.statusmonitor", "org.oldprinter.statusmonitor", .globalAgent, app: nil,
             binary: "/Library/Printers/OldPrinter/StatusMonitor.app/Contents/MacOS/StatusMonitor",
             team: nil, developer: nil, exists: false, runAtLoad: true),
        make("local.cleanup.nightly", "local.cleanup.nightly", .userAgent, app: nil,
             binary: "/bin/sh", arguments: ["/bin/sh", "/usr/local/bin/nightly-cleanup.sh"],
             team: nil, developer: nil, signed: false, loaded: true),
        make("com.finchley.clipboard.helper", "Finchley Clipboard", .embeddedAgent, app: "Finchley Clipboard",
             binary: "Contents/Library/LaunchAgents/helper", team: "F1NC8L3YCB", developer: "Finchley Apps",
             pid: 1533, keepAlive: true),
        make("com.marrow.updater.daemon", "Marrow Updater", .globalDaemon, app: nil,
             binary: "/Library/PrivilegedHelperTools/com.marrow.updater.daemon",
             team: "M7RR0W5UPD", developer: "Marrow Systems LLC", disabled: true, runAtLoad: true),
    ]

    private static func make(_ label: String, _ name: String, _ source: ItemSource, app: String?,
                             binary: String, arguments: [String]? = nil, team: String?, developer: String?,
                             signed: Bool = true, exists: Bool = true, pid: Int? = nil, loaded: Bool = false,
                             disabled: Bool = false, runAtLoad: Bool = false, keepAlive: Bool = false) -> StartupItem {
        let appURL = app.map { URL(filePath: "/Applications/\($0).app") }
        let executable = binary.hasPrefix("/") ? binary : (appURL?.path ?? "") + "/" + binary
        var plist: URL?
        switch source {
        case .userAgent: plist = URL(filePath: "/Users/demo/Library/LaunchAgents/\(label).plist")
        case .globalAgent: plist = URL(filePath: "/Library/LaunchAgents/\(label).plist")
        case .globalDaemon: plist = URL(filePath: "/Library/LaunchDaemons/\(label).plist")
        default: plist = nil
        }
        var item = StartupItem(id: "demo." + label, label: label, source: source)
        item.plistURL = plist
        item.programArguments = arguments ?? [executable]
        item.executablePath = executable
        item.executableExists = exists
        item.runAtLoad = runAtLoad
        item.keepAlive = keepAlive
        item.plistDisabled = disabled
        item.pid = pid
        item.isLoaded = loaded || pid != nil
        item.parentApp = appURL
        item.iconPath = appURL?.path
        if exists {
            item.signing = signed
                ? SigningInfo(isSigned: true, isValid: true, isApple: false, teamID: team,
                              signer: developer.map { "Developer ID Application: \($0) (\(team ?? ""))" })
                : SigningInfo(isSigned: false, isValid: false, isApple: false)
        }
        if let developer {
            item.btm = BTMRecord(uid: 501, name: name, developer: developer, teamID: team,
                                 type: "legacy daemon", disposition: disabled ? "disabled" : "enabled, allowed",
                                 identifier: "16." + label, executablePath: executable)
        }
        return item
    }

    // MARK: - Quarantaine

    static let quarantine: [QuarantineEntry] = [
        QuarantineEntry(id: "2026-11-02T09-14-51_com.gadwall.telemetry", label: "com.gadwall.telemetry",
                        displayName: "Gadwall Telemetry", fileName: "com.gadwall.telemetry.plist",
                        originalPath: "/Library/LaunchDaemons/com.gadwall.telemetry.plist",
                        ownerID: 0, groupID: 0, permissions: 0o644, systemDomain: true,
                        date: Date(timeIntervalSinceNow: -14 * 86400),
                        executablePath: "/Library/Application Support/Gadwall/telemetryd"),
        QuarantineEntry(id: "2026-10-21T18-40-07_org.oldscanner.agent", label: "org.oldscanner.agent",
                        displayName: "org.oldscanner.agent", fileName: "org.oldscanner.agent.plist",
                        originalPath: "/Library/LaunchAgents/org.oldscanner.agent.plist",
                        ownerID: 0, groupID: 0, permissions: 0o644, systemDomain: false,
                        date: Date(timeIntervalSinceNow: -26 * 86400),
                        executablePath: "/Library/Image Capture/Devices/OldScanner.app/Contents/MacOS/agent"),
        QuarantineEntry(id: "2026-09-30T08-02-33_com.pipit.autoupdate", label: "com.pipit.autoupdate",
                        displayName: "Pipit AutoUpdate", fileName: "com.pipit.autoupdate.plist",
                        originalPath: "/Users/demo/Library/LaunchAgents/com.pipit.autoupdate.plist",
                        ownerID: 501, groupID: 20, permissions: 0o644, systemDomain: false,
                        date: Date(timeIntervalSinceNow: -47 * 86400),
                        executablePath: "/Applications/Pipit.app/Contents/Helpers/AutoUpdate"),
    ]

    // MARK: - Processus

    private static let apple = SigningInfo(isSigned: true, isValid: true, isApple: true)

    private static func vendor(_ name: String, _ team: String) -> SigningInfo {
        SigningInfo(isSigned: true, isValid: true, isApple: false, teamID: team,
                    signer: "Developer ID Application: \(name) (\(team))")
    }

    private struct Seed {
        var pid: Int32, ppid: Int32 = 1, user = "demo", name: String, path: String
        var cpu: Double, memMB: Int, label: String? = nil, system = false
        var signing: SigningInfo? = DemoData.apple, icon: String? = nil
        var isNew = false, isExited = false
    }

    private static let seeds: [Seed] = [
        Seed(pid: 0, ppid: 0, user: "root", name: "kernel_task", path: "", cpu: 2.1, memMB: 310),
        Seed(pid: 1, ppid: 0, user: "root", name: "launchd", path: "/sbin/launchd", cpu: 0.2, memMB: 24),
        Seed(pid: 96, user: "root", name: "mds", path: "/System/Library/Frameworks/CoreServices.framework/Frameworks/Metadata.framework/Support/mds",
             cpu: 0.6, memMB: 88, label: "com.apple.metadata.mds", system: true),
        Seed(pid: 148, user: "_windowserver", name: "WindowServer",
             path: "/System/Library/PrivateFrameworks/SkyLight.framework/Resources/WindowServer",
             cpu: 7.4, memMB: 640, label: "com.apple.WindowServer", system: true),
        Seed(pid: 172, user: "root", name: "loginwindow", path: "/System/Library/CoreServices/loginwindow.app/Contents/MacOS/loginwindow",
             cpu: 0.1, memMB: 61, icon: "/System/Library/CoreServices/loginwindow.app"),
        Seed(pid: 311, user: "root", name: "backupd", path: "/Applications/Larkspur Backup.app/Contents/Library/backupd",
             cpu: 11.8, memMB: 214, label: "com.larkspur.backup.daemon", system: true,
             signing: vendor("Larkspur Labs GmbH", "L8K5PR2BKP")),
        Seed(pid: 402, user: "root", name: "bridged", path: "/Library/Audio/Plug-Ins/HAL/TamariskBridge.driver/Contents/MacOS/bridged",
             cpu: 1.3, memMB: 47, label: "io.tamarisk.audio.bridge", system: true,
             signing: vendor("Tamarisk Audio SAS", "T6M2RSK8AU")),
        Seed(pid: 598, name: "Dock", path: "/System/Library/CoreServices/Dock.app/Contents/MacOS/Dock",
             cpu: 0.4, memMB: 132, label: "com.apple.Dock.agent", icon: "/System/Library/CoreServices/Dock.app"),
        Seed(pid: 610, name: "Finder", path: "/System/Library/CoreServices/Finder.app/Contents/MacOS/Finder",
             cpu: 0.9, memMB: 286, label: "com.apple.Finder", icon: "/System/Library/CoreServices/Finder.app"),
        Seed(pid: 902, name: "Safari", path: "/Applications/Safari.app/Contents/MacOS/Safari",
             cpu: 3.2, memMB: 512, icon: "/Applications/Safari.app"),
        Seed(pid: 911, ppid: 902, name: "Safari Web Content", path: "/System/Library/Frameworks/WebKit.framework/Versions/A/XPCServices/com.apple.WebKit.WebContent.xpc/Contents/MacOS/com.apple.WebKit.WebContent",
             cpu: 5.6, memMB: 734),
        Seed(pid: 912, ppid: 902, name: "Safari Networking", path: "/System/Library/Frameworks/WebKit.framework/Versions/A/XPCServices/com.apple.WebKit.Networking.xpc/Contents/MacOS/com.apple.WebKit.Networking",
             cpu: 0.7, memMB: 96),
        Seed(pid: 1466, name: "Wrenfield Sync", path: "/Applications/Wrenfield Sync.app/Contents/MacOS/Wrenfield Sync",
             cpu: 1.1, memMB: 178, signing: vendor("Wrenfield Software Ltd", "W4R9NF13LD")),
        Seed(pid: 1482, name: "SyncAgent", path: "/Applications/Wrenfield Sync.app/Contents/MacOS/SyncAgent",
             cpu: 18.5, memMB: 143, label: "com.wrenfield.sync.agent",
             signing: vendor("Wrenfield Software Ltd", "W4R9NF13LD")),
        Seed(pid: 1507, name: "Larkspur Menu", path: "/Applications/Larkspur Backup.app/Contents/MacOS/Larkspur Menu",
             cpu: 0.3, memMB: 64, label: "com.larkspur.backup.menu",
             signing: vendor("Larkspur Labs GmbH", "L8K5PR2BKP")),
        Seed(pid: 1530, name: "Finchley Clipboard", path: "/Applications/Finchley Clipboard.app/Contents/MacOS/Finchley Clipboard",
             cpu: 0.2, memMB: 71, signing: vendor("Finchley Apps", "F1NC8L3YCB")),
        Seed(pid: 1533, ppid: 1530, name: "helper", path: "/Applications/Finchley Clipboard.app/Contents/Library/LaunchAgents/helper",
             cpu: 0.1, memMB: 22, label: "com.finchley.clipboard.helper",
             signing: vendor("Finchley Apps", "F1NC8L3YCB")),
        Seed(pid: 1620, name: "Bluefinch VPN", path: "/Applications/Bluefinch VPN.app/Contents/MacOS/Bluefinch VPN",
             cpu: 2.4, memMB: 205, signing: vendor("Bluefinch Networks Inc.", "B3F7NCH9VP")),
        Seed(pid: 1624, ppid: 1620, name: "bluefinch-tunnel", path: "/Applications/Bluefinch VPN.app/Contents/Helpers/bluefinch-tunnel",
             cpu: 4.8, memMB: 58, signing: vendor("Bluefinch Networks Inc.", "B3F7NCH9VP")),
        Seed(pid: 2184, user: "root", name: "marrow-updater", path: "/Library/PrivilegedHelperTools/com.marrow.updater.daemon",
             cpu: 0, memMB: 31, label: "com.marrow.updater.daemon", system: true,
             signing: vendor("Marrow Systems LLC", "M7RR0W5UPD"), isExited: true),
        Seed(pid: 2210, name: "sh", path: "/bin/sh", cpu: 9.7, memMB: 6, label: "local.cleanup.nightly", isNew: true),
        Seed(pid: 2211, ppid: 2210, name: "nightly-cleanup", path: "/usr/local/bin/nightly-cleanup",
             cpu: 22.3, memMB: 19, signing: SigningInfo(isSigned: false, isValid: false, isApple: false), isNew: true),
    ]

    /// Les charges varient un peu d'un échantillon à l'autre, pour que tris et courbes vivent.
    private static func wobble(_ base: Double, pid: Int32, tick: Int) -> Double {
        guard base > 0 else { return 0 }
        let phase = Double(tick) * 0.45 + Double(pid % 17)
        return max(0, base * (1 + 0.35 * sin(phase) + 0.15 * sin(phase * 2.7)))
    }

    static func processes(tick: Int) -> [ProcessEntry] {
        seeds.map { s in
            var p = ProcessEntry(pid: s.pid, ppid: s.ppid, uid: s.user == "root" ? 0 : (s.user == "demo" ? 501 : 88),
                                 user: s.user, name: s.name, path: s.path,
                                 cpu: s.isExited ? 0 : wobble(s.cpu, pid: s.pid, tick: tick),
                                 memoryKB: Int(Double(s.memMB * 1024) * (1 + 0.04 * sin(Double(tick) * 0.2 + Double(s.pid % 7)))),
                                 isOwn: s.user == "demo")
            p.launchdLabel = s.label
            p.launchdSystem = s.system
            p.signing = s.signing
            p.iconPath = s.icon ?? (s.path.contains(".app/") ? String(s.path[..<s.path.range(of: ".app/")!.upperBound].dropLast()) : nil)
            p.isNew = s.isNew
            p.isExited = s.isExited
            return p
        }
    }

    /// Cinq minutes d'historique dès l'ouverture, pour que les courbes soient pleines.
    static func seedHistory(until now: Date) -> [Int32: [ProcessSample]] {
        var history: [Int32: [ProcessSample]] = [:]
        for tick in 0..<120 {
            let date = now.addingTimeInterval(Double(tick - 120) * 2)
            for p in processes(tick: tick) where !p.isExited {
                history[p.pid, default: []].append(ProcessSample(date: date, cpu: p.cpu, memoryKB: p.memoryKB))
            }
        }
        return history
    }

    static func details(for p: ProcessEntry) -> ProcessDetails {
        var d = ProcessDetails()
        d.arguments = [p.path.isEmpty ? p.name : p.path] + (p.launchdLabel != nil ? ["--background", "--label", p.launchdLabel ?? ""] : [])
        d.commandLine = d.arguments.joined(separator: " ")
        d.environment = ["HOME=/Users/demo", "USER=demo", "LANG=en_US.UTF-8", "PATH=/usr/bin:/bin:/usr/sbin:/sbin",
                         "TMPDIR=/var/folders/zz/demo/T/", "XPC_SERVICE_NAME=\(p.launchdLabel ?? "0")"]
        d.startedAt = Date(timeIntervalSinceNow: -Double(3600 * 5 + Int(p.pid) * 7))
        d.threads = 4 + Int(p.pid % 23)
        d.footprint = UInt64(p.memoryKB) * 1024
        let lib = "/usr/lib/libSystem.B.dylib"
        d.apply(lsof: [
            OpenFile(fd: "cwd", type: "DIR", name: "/"),
            OpenFile(fd: "txt", type: "REG", name: p.path.isEmpty ? "/sbin/launchd" : p.path),
            OpenFile(fd: "txt", type: "REG", name: lib),
            OpenFile(fd: "txt", type: "REG", name: "/System/Library/Frameworks/Foundation.framework/Versions/C/Foundation"),
            OpenFile(fd: "txt", type: "REG", name: "/System/Library/Frameworks/Security.framework/Versions/A/Security"),
            OpenFile(fd: "0r", type: "CHR", name: "/dev/null"),
            OpenFile(fd: "3u", type: "REG", name: "/Users/demo/Library/Application Support/\(p.name)/state.sqlite"),
            OpenFile(fd: "4u", type: "REG", name: "/Users/demo/Library/Logs/\(p.name)/current.log"),
            OpenFile(fd: "7u", type: "IPv4", name: "192.168.1.24:52114->203.0.113.18:443", proto: "TCP", state: "ESTABLISHED"),
            OpenFile(fd: "8u", type: "IPv6", name: "[::1]:49152", proto: "TCP", state: "LISTEN"),
            OpenFile(fd: "9u", type: "IPv4", name: "*:5353", proto: "UDP"),
        ])
        return d
    }
}
