import AppKit
import Darwin

struct AppRef: Sendable { var name: String; var bundlePath: String? }
struct LaunchdRef: Sendable { var label: String; var system: Bool }

/// Cache des signatures par chemin, rempli en arrière-plan.
final class SigningCache: @unchecked Sendable {
    private var store: [String: SigningInfo?] = [:]
    private var pending: Set<String> = []
    private let lock = NSLock()

    func lookup(_ path: String) -> (known: Bool, info: SigningInfo?) {
        lock.withLock { store.index(forKey: path).map { (true, store[$0].value) } ?? (false, nil) }
    }

    /// Réserve les chemins pas encore vérifiés ni en cours, pour ne jamais lancer deux fois la même vérification.
    func claim(_ paths: [String], limit: Int) -> [String] {
        lock.withLock {
            let fresh = paths.filter { store.index(forKey: $0) == nil && !pending.contains($0) }.prefix(limit)
            pending.formUnion(fresh)
            return Array(fresh)
        }
    }

    func fill(_ paths: [String]) {
        for path in paths {
            let info = CodeSigning.inspect(path: path, validateResources: false)
            lock.withLock {
                store[path] = info
                pending.remove(path)
            }
        }
    }
}

enum ProcessSampler {
    static let signing = SigningCache()
    nonisolated(unsafe) private static var userNames: [UInt32: String] = [:]
    private static let userLock = NSLock()

    static func userName(_ uid: UInt32) -> String {
        userLock.withLock {
            if let n = userNames[uid] { return n }
            let n = getpwuid(uid).map { String(cString: $0.pointee.pw_name) } ?? String(uid)
            userNames[uid] = n
            return n
        }
    }

    static func executablePath(_ pid: Int32) -> String? {
        var buf = [CChar](repeating: 0, count: 4096)
        return proc_pidpath(pid, &buf, 4096) > 0 ? String(cString: buf) : nil
    }

    /// Liste tous les processus. `ps` (setuid root) donne CPU et mémoire de tous les processus, y compris root.
    static func sample(apps: [Int32: AppRef], launchd: [Int32: LaunchdRef]) -> (list: [ProcessEntry], unsignedPaths: [String]) {
        let me = getuid()
        let out = Shell.run("/bin/ps", ["-axww", "-o", "pid=,ppid=,uid=,%cpu=,rss=,comm="]).stdout
        var list: [ProcessEntry] = []
        var missing = Set<String>()
        for line in out.split(separator: "\n") {
            let f = line.split(separator: " ", maxSplits: 5, omittingEmptySubsequences: true)
            guard f.count >= 6, let pid = Int32(f[0]), let ppid = Int32(f[1]), let uid = UInt32(f[2]) else { continue }
            let cpu = Double(f[3].replacingOccurrences(of: ",", with: ".")) ?? 0
            let rss = Int(f[4]) ?? 0
            let comm = String(f[5]).trimmingCharacters(in: .whitespaces)
            let path = executablePath(pid) ?? comm
            let app = apps[pid]
            var name = app?.name ?? ""
            if name.isEmpty { name = URL(filePath: path).lastPathComponent }
            if name.isEmpty { name = comm }
            var icon = app?.bundlePath
            if icon == nil, let r = path.range(of: ".app/") { icon = String(path[..<r.lowerBound]) + ".app" }

            var entry = ProcessEntry(pid: pid, ppid: ppid, uid: uid, user: userName(uid), name: name, path: path,
                                     cpu: cpu, memoryKB: rss, iconPath: icon, isOwn: uid == me)
            if let ref = launchd[pid] {
                entry.launchdLabel = ref.label
                entry.launchdSystem = ref.system
            }
            if path.hasPrefix("/") {
                let cached = signing.lookup(path)
                if cached.known { entry.signing = cached.info } else { missing.insert(path) }
            }
            list.append(entry)
        }
        return (list, Array(missing))
    }

    /// PID → job launchd, pour la session et le domaine système.
    static func launchdMap() -> [Int32: LaunchdRef] {
        var map: [Int32: LaunchdRef] = [:]
        for (domain, system) in [("gui/\(getuid())", false), ("system", true)] {
            let services = Scanner.parseServices(Shell.run("/bin/launchctl", ["print", domain]).stdout)
            for (label, state) in services {
                if let pid = state.pid { map[Int32(pid)] = LaunchdRef(label: label, system: system) }
            }
        }
        return map
    }

    static func tree(_ list: [ProcessEntry], sortedBy order: [KeyPathComparator<ProcessEntry>]) -> [ProcessEntry] {
        let byParent = Dictionary(grouping: list, by: \.ppid)
        let pids = Set(list.map(\.pid))
        func build(_ p: ProcessEntry, depth: Int) -> ProcessEntry {
            var p = p
            guard depth < 64 else { return p }
            let kids = (byParent[p.pid] ?? []).filter { $0.pid != p.pid }
                .map { build($0, depth: depth + 1) }
                .sorted(using: order)
            p.children = kids.isEmpty ? nil : kids
            return p
        }
        return list.filter { $0.pid == $0.ppid || !pids.contains($0.ppid) }
            .map { build($0, depth: 0) }
            .sorted(using: order)
    }

    // MARK: - Détails d'un processus

    static func details(for p: ProcessEntry) -> ProcessDetails {
        var d = ProcessDetails()
        if p.isOwn {
            if let args = procArgs(p.pid) {
                d.arguments = args.arguments
                d.environment = args.environment
            }
            var bsd = proc_bsdinfo()
            if proc_pidinfo(p.pid, PROC_PIDTBSDINFO, 0, &bsd, Int32(MemoryLayout<proc_bsdinfo>.size)) > 0 {
                d.startedAt = Date(timeIntervalSince1970: TimeInterval(bsd.pbi_start_tvsec))
            }
            var task = proc_taskinfo()
            if proc_pidinfo(p.pid, PROC_PIDTASKINFO, 0, &task, Int32(MemoryLayout<proc_taskinfo>.size)) > 0 {
                d.threads = Int(task.pti_threadnum)
            }
            var ri = rusage_info_v4()
            let ok = withUnsafeMutablePointer(to: &ri) { ptr in
                ptr.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) { proc_pid_rusage(p.pid, RUSAGE_INFO_V4, $0) }
            }
            if ok == 0 { d.footprint = ri.ri_phys_footprint }
            d.apply(lsof: parseLsof(Shell.run("/usr/sbin/lsof", ["-nP", "-a", "-p", String(p.pid), "-F", "ftnPT"]).stdout))
        } else {
            d.limited = true
            let cmd = Shell.run("/bin/ps", ["-ww", "-o", "args=", "-p", String(p.pid)]).stdout
                .trimmingCharacters(in: .whitespacesAndNewlines)
            d.commandLine = cmd.isEmpty ? nil : cmd
            let start = Shell.run("/bin/ps", ["-o", "lstart=", "-p", String(p.pid)]).stdout
                .trimmingCharacters(in: .whitespacesAndNewlines)
            let fmt = DateFormatter()
            fmt.locale = Locale(identifier: "en_US_POSIX")
            fmt.dateFormat = "EEE MMM d HH:mm:ss yyyy"
            d.startedAt = fmt.date(from: start.replacingOccurrences(of: "  ", with: " "))
        }
        return d
    }

    /// Arguments et environnement d'un processus (KERN_PROCARGS2, uniquement pour ses propres processus).
    static func procArgs(_ pid: Int32) -> (arguments: [String], environment: [String])? {
        var mib: [Int32] = [CTL_KERN, KERN_PROCARGS2, pid]
        var size = 0
        guard sysctl(&mib, 3, nil, &size, nil, 0) == 0, size > 4 else { return nil }
        var buf = [UInt8](repeating: 0, count: size)
        guard sysctl(&mib, 3, &buf, &size, nil, 0) == 0, size > 4 else { return nil }
        let argc = Int(buf.withUnsafeBytes { $0.load(as: Int32.self) })
        var i = 4
        while i < size && buf[i] != 0 { i += 1 }   // chemin de l'exécutable
        while i < size && buf[i] == 0 { i += 1 }   // remplissage
        var strings: [String] = []
        var start = i
        while i < size {
            if buf[i] == 0 {
                if i == start {
                    if strings.count >= argc { break }
                } else {
                    strings.append(String(decoding: buf[start..<i], as: UTF8.self))
                }
                start = i + 1
            }
            i += 1
        }
        return (Array(strings.prefix(argc)), Array(strings.dropFirst(argc)))
    }

    /// Sortie `lsof -F ftnPT`.
    static func parseLsof(_ text: String) -> [OpenFile] {
        var out: [OpenFile] = []
        var cur: OpenFile?
        for line in text.split(separator: "\n") {
            guard let c = line.first else { continue }
            let v = String(line.dropFirst())
            switch c {
            case "f":
                if let x = cur { out.append(x) }
                cur = OpenFile(fd: v)
            case "t": cur?.type = v
            case "n": cur?.name = v
            case "P": cur?.proto = v
            case "T": if v.hasPrefix("ST=") { cur?.state = String(v.dropFirst(3)) }
            default: break
            }
        }
        if let x = cur { out.append(x) }
        return out
    }
}
