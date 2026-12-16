import AppKit
import SwiftUI

/// Échantillonne les processus toutes les 2 s tant que la vue Processus est affichée.
@MainActor
@Observable
final class ProcessMonitor {
    var processes: [ProcessEntry] = []
    var lastUpdate: Date?
    var message: String?
    /// Fige la liste (plus de re-tri) pendant qu'on sélectionne.
    var isPaused = false
    /// Historique par PID (5 min à 2 s d'intervalle), pendant que la vue est ouverte.
    @ObservationIgnored var history: [Int32: [ProcessSample]] = [:]
    static let highlightDuration: TimeInterval = 6
    static let historyLimit = 150

    @ObservationIgnored private var previous: [Int32: ProcessEntry] = [:]
    @ObservationIgnored private var firstSeen: [Int32: Date] = [:]
    @ObservationIgnored private var ghosts: [Int32: (entry: ProcessEntry, exitedAt: Date)] = [:]
    @ObservationIgnored private var hasBaseline = false

    private var loop: Task<Void, Never>?
    private var launchd: [Int32: LaunchdRef] = [:]
    private var tick = 0

    func start() {
        guard loop == nil else { return }
        // Pas de surlignage au premier échantillon ni après une pause.
        hasBaseline = false
        firstSeen = [:]
        ghosts = [:]
        loop = Task { [weak self] in
            while !Task.isCancelled {
                if self?.isPaused == false { await self?.refresh() }
                try? await Task.sleep(for: .seconds(2))
            }
        }
    }

    func stop() {
        loop?.cancel()
        loop = nil
    }

    func refresh() async {
        // Captures d'écran du README : processus inventés à la place de ceux du Mac.
        if DemoData.isEnabled {
            let now = Date()
            if history.isEmpty { history = DemoData.seedHistory(until: now) }
            tick += 1
            let list = DemoData.processes(tick: 120 + tick)
            for p in list where !p.isExited {
                var samples = history[p.pid] ?? []
                samples.append(ProcessSample(date: now, cpu: p.cpu, memoryKB: p.memoryKB))
                if samples.count > Self.historyLimit { samples.removeFirst(samples.count - Self.historyLimit) }
                history[p.pid] = samples
            }
            processes = list
            lastUpdate = now
            return
        }
        var apps: [Int32: AppRef] = [:]
        for app in NSWorkspace.shared.runningApplications {
            apps[app.processIdentifier] = AppRef(name: app.localizedName ?? "", bundlePath: app.bundleURL?.path)
        }
        let refreshLaunchd = tick % 3 == 0 || launchd.isEmpty
        tick += 1
        let currentLaunchd = launchd
        let result = await Task.detached(priority: .utility) {
            let map = refreshLaunchd ? ProcessSampler.launchdMap() : currentLaunchd
            let sample = ProcessSampler.sample(apps: apps, launchd: map)
            return (sample, map)
        }.value
        launchd = result.1
        let now = Date()
        var list = result.0.list
        let current = Dictionary(list.map { ($0.pid, $0) }, uniquingKeysWith: { a, _ in a })

        if hasBaseline {
            for p in list where previous[p.pid]?.path != p.path {
                firstSeen[p.pid] = now
                ghosts[p.pid] = nil
            }
            for (pid, old) in previous where current[pid] == nil {
                var ghost = old
                ghost.cpu = 0
                ghost.isNew = false
                ghost.isExited = true
                ghost.children = nil
                ghosts[pid] = (ghost, now)
            }
        }
        hasBaseline = true
        firstSeen = firstSeen.filter { now.timeIntervalSince($0.value) < Self.highlightDuration }
        ghosts = ghosts.filter { now.timeIntervalSince($0.value.exitedAt) < Self.highlightDuration }
        for i in list.indices where firstSeen[list[i].pid] != nil { list[i].isNew = true }
        list += ghosts.values.map(\.entry)

        for p in current.values {
            var samples = history[p.pid] ?? []
            samples.append(ProcessSample(date: now, cpu: p.cpu, memoryKB: p.memoryKB))
            if samples.count > Self.historyLimit { samples.removeFirst(samples.count - Self.historyLimit) }
            history[p.pid] = samples
        }
        history = history.filter { current[$0.key] != nil || ghosts[$0.key] != nil }

        previous = current
        processes = list
        lastUpdate = now
        let batch = ProcessSampler.signing.claim(result.0.unsignedPaths, limit: 40)
        if !batch.isEmpty {
            Task.detached(priority: .background) { ProcessSampler.signing.fill(batch) }
        }
    }

    var totalCPU: Double { processes.reduce(0) { $0 + $1.cpu } }
    var liveCount: Int { processes.filter { !$0.isExited }.count }

    func details(for p: ProcessEntry) async -> ProcessDetails {
        if DemoData.isEnabled { return DemoData.details(for: p) }
        return await Task.detached(priority: .userInitiated) { ProcessSampler.details(for: p) }.value
    }

    /// lsof en root pour un processus d'un autre utilisateur (une demande de mot de passe).
    func adminOpenFiles(for p: ProcessEntry) -> [OpenFile]? {
        if DemoData.isEnabled { return DemoData.details(for: p).files }
        let result = Privileged.run("/usr/sbin/lsof -nP -a -p \(p.pid) -F ftnPT")
        guard result.status == 0 else {
            message = String(localized: "Could not inspect the process: \(result.stderr)")
            return nil
        }
        return ProcessSampler.parseLsof(result.stdout)
    }

    /// Quitte un lot de processus. Ceux des autres utilisateurs partent en une seule commande admin (un seul mot de passe).
    func terminate(_ list: [ProcessEntry], force: Bool) async {
        // En démonstration, les PID sont inventés : ne jamais envoyer de signal.
        if DemoData.isEnabled { return }
        let targets = list.filter(\.isKillable)
        var failures: [String] = []
        for p in targets where p.isOwn {
            if !force, let app = NSRunningApplication(processIdentifier: p.pid) {
                app.terminate()
            } else if kill(p.pid, force ? SIGKILL : SIGTERM) != 0, errno != ESRCH {
                failures.append("\(p.name) (\(p.pid)): \(String(cString: strerror(errno)))")
            }
        }
        let others = targets.filter { !$0.isOwn }
        if !others.isEmpty {
            let pids = others.map { String($0.pid) }.joined(separator: " ")
            let result = Privileged.run("/bin/kill -\(force ? "KILL" : "TERM") \(pids)")
            if result.status != 0 && !result.stderr.isEmpty { failures.append(result.stderr) }
        }
        if !failures.isEmpty {
            message = String(localized: "Some processes could not be quit:\n\(failures.joined(separator: "\n"))")
        }
        try? await Task.sleep(for: .milliseconds(400))
        await refresh()
    }
}
