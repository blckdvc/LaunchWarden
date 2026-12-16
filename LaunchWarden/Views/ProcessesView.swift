import Charts
import SwiftUI

struct KillRequest: Identifiable {
    let processes: [ProcessEntry]
    let force: Bool
    var id: String { processes.map { String($0.pid) }.joined(separator: ",") + "-\(force)" }

    init(processes: [ProcessEntry], force: Bool) {
        self.processes = processes.filter(\.isKillable)
        self.force = force
    }

    var single: ProcessEntry? { processes.count == 1 ? processes[0] : nil }
    var needsAdmin: Bool { processes.contains { !$0.isOwn } }
    var critical: [ProcessEntry] { processes.filter(\.isCritical) }
    var names: String {
        let shown = processes.prefix(6).map { "\($0.name) (\($0.pid))" }.joined(separator: ", ")
        return processes.count > 6 ? shown + String(localized: " and \(processes.count - 6) more") : shown
    }
}

struct ProcessesView: View {
    @Environment(ProcessMonitor.self) private var monitor
    @Environment(StartupStore.self) private var store
    @Environment(\.uiZoom) private var zoom
    let search: String
    @Binding var showInspector: Bool

    @State private var selection: Set<Int32> = []
    @State private var sortOrder = ProcessSort.load()
    @State private var columns: TableColumnCustomization<ProcessEntry> = ColumnStore.load("columns.processes")
    @AppStorage("processFilter") private var filterRaw = ProcessFilter.all.rawValue
    @AppStorage("processTree") private var treeMode = false
    @AppStorage("processRegex") private var useRegex = false
    @State private var killRequest: KillRequest?

    private var filter: ProcessFilter { ProcessFilter(rawValue: filterRaw) ?? .all }
    private var isTree: Bool { treeMode && filter == .all && search.isEmpty }

    /// nil si la recherche n'est pas une regex ou si elle est invalide.
    private var regex: NSRegularExpression? {
        guard useRegex, !search.isEmpty else { return nil }
        return try? NSRegularExpression(pattern: search, options: [.caseInsensitive])
    }

    private var regexIsInvalid: Bool { useRegex && !search.isEmpty && regex == nil }

    private func matchesSearch(_ p: ProcessEntry) -> Bool {
        if search.isEmpty { return true }
        guard useRegex else { return p.matches(search) }
        guard let regex else { return true }
        return [p.name, p.path, p.user, p.launchdLabel ?? "", p.signing?.signer ?? "", String(p.pid)].contains {
            regex.firstMatch(in: $0, range: NSRange($0.startIndex..., in: $0)) != nil
        }
    }

    private var flatRows: [ProcessEntry] {
        monitor.processes
            .filter { filter.matches($0) && matchesSearch($0) }
            .sorted(using: sortOrder)
    }

    private var selectedProcesses: [ProcessEntry] { monitor.processes.filter { selection.contains($0.pid) } }
    private var selectedProcess: ProcessEntry? { selection.count == 1 ? selectedProcesses.first : nil }

    var body: some View {
        Group {
            if isTree {
                Table(ProcessSampler.tree(monitor.processes, sortedBy: sortOrder), children: \.children,
                      selection: $selection, sortOrder: $sortOrder, columnCustomization: $columns) { columnContent }
            } else {
                Table(flatRows, selection: $selection, sortOrder: $sortOrder, columnCustomization: $columns) { columnContent }
            }
        }
        .contextMenu(forSelectionType: Int32.self) { ids in
            let list = monitor.processes.filter { ids.contains($0.pid) }
            if list.count == 1, let p = list.first {
                ProcessActionsMenu(process: p, killRequest: $killRequest)
            } else if list.count > 1 {
                Button("Copy PIDs") { Finder.copy(list.map { String($0.pid) }.joined(separator: " ")) }
                Divider()
                Button("Quit \(list.count) Processes…") { killRequest = KillRequest(processes: list, force: false) }
                Button("Force Quit \(list.count) Processes…", role: .destructive) { killRequest = KillRequest(processes: list, force: true) }
            }
        } primaryAction: { ids in
            if let pid = ids.first, let p = monitor.processes.first(where: { $0.pid == pid }) {
                Finder.reveal(p.path)
            }
        }
        .overlay {
            if monitor.processes.isEmpty { ProgressView("Scanning…") }
        }
        .safeAreaInset(edge: .bottom) { statusBar }
        .inspector(isPresented: $showInspector) {
            Group {
                if let p = selectedProcess {
                    ProcessDetailView(process: p, killRequest: $killRequest)
                } else if selectedProcesses.count > 1 {
                    MultiProcessView(processes: selectedProcesses, killRequest: $killRequest)
                } else {
                    ContentUnavailableView("No Selection", systemImage: "cpu",
                                           description: Text("Select a process to see what launched it, its files and its connections."))
                }
            }
            .inspectorColumnWidth(min: 340, ideal: 420)
        }
        .toolbar {
            ToolbarItem(placement: .principal) {
                Picker("Filter", selection: $filterRaw) {
                    ForEach(ProcessFilter.allCases) { Text($0.title).tag($0.rawValue) }
                }
                .pickerStyle(.segmented)
                .fixedSize()
            }
            ToolbarItem {
                Button {
                    WindowPicker.shared.start { pid in
                        if let pid { store.focusProcessPID = pid }
                    }
                } label: {
                    Label("Find Process by Window", systemImage: "scope")
                }
                .help("Click any window on screen to select the process that owns it (⌥⌘P)")
            }
            ToolbarItem {
                Button {
                    monitor.isPaused.toggle()
                } label: {
                    Label(monitor.isPaused ? "Resume Updates" : "Pause Updates",
                          systemImage: monitor.isPaused ? "play.fill" : "pause.fill")
                }
                .keyboardShortcut("p", modifiers: [.command, .shift])
                .help("Freeze the list so rows stop moving while you select (⇧⌘P)")
            }
            ToolbarItem {
                Toggle(isOn: $useRegex) {
                    Label("Regular Expression", systemImage: "asterisk")
                }
                .help("Treat the search as a regular expression, e.g. Helper|Agent$")
            }
            ToolbarItem {
                Menu {
                    Section("Selected Process") {
                        Button("Export as CSV…") { exportSelected(.csv) }
                        Button("Export as JSON…") { exportSelected(.json) }
                    }
                    .disabled(selectedProcess == nil)
                    Section("All Processes") {
                        Button("Export as CSV…") { exportAll(.csv) }
                        Button("Export as JSON…") { exportAll(.json) }
                    }
                } label: {
                    Label("Export History", systemImage: "square.and.arrow.up")
                }
                .help("Export the CPU and memory history collected since this view was opened")
            }
            ToolbarItem {
                Toggle(isOn: $treeMode) {
                    Label("Process Tree", systemImage: "list.bullet.indent")
                }
                .help("Show processes as a parent/child tree (All Processes, no search)")
            }
        }
        .onAppear { monitor.isPaused = false; monitor.start() }
        .onChange(of: sortOrder) { ProcessSort.save(sortOrder) }
        .onChange(of: columns) { ColumnStore.save(columns, "columns.processes") }
        .onDisappear { monitor.stop() }
        .onChange(of: store.focusProcessPID, initial: true) {
            if let pid = store.focusProcessPID {
                filterRaw = ProcessFilter.all.rawValue
                selection = [pid]
                store.focusProcessPID = nil
            }
        }
        .confirmationDialog(killTitle,
                            isPresented: Binding(get: { killRequest != nil }, set: { if !$0 { killRequest = nil } }),
                            presenting: killRequest) { req in
            Button(req.force ? "Force Quit" : "Quit", role: .destructive) {
                Task { await monitor.terminate(req.processes, force: req.force) }
            }
        } message: { req in
            Text(killMessage(req))
        }
        .alert("LaunchWarden",
               isPresented: Binding(get: { monitor.message != nil }, set: { if !$0 { monitor.message = nil } })) {
            Button("OK") {}
        } message: {
            Text(monitor.message ?? "")
        }
    }

    @TableColumnBuilder<ProcessEntry, KeyPathComparator<ProcessEntry>>
    private var columnContent: some TableColumnContent<ProcessEntry, KeyPathComparator<ProcessEntry>> {
        TableColumn("Process", value: \.name) { p in
            HStack(spacing: 6) {
                Image(nsImage: IconCache.icon(for: p.iconPath ?? p.path))
                    .resizable()
                    .frame(width: 18 * zoom, height: 18 * zoom)
                    .opacity(p.isExited ? 0.4 : 1)
                Text(p.name)
                    .lineLimit(1)
                    .strikethrough(p.isExited)
                    .foregroundStyle(p.isExited ? Color.red : (p.isNew ? Color.green : Color.primary))
                if p.isNew { StateTag(text: "NEW", color: .green) }
                if p.isExited { StateTag(text: "EXITED", color: .red) }
            }
        }
        .width(min: 180, ideal: 240)
        .customizationID("name")

        TableColumn("PID", value: \.pid) { p in
            Text(String(p.pid)).monospacedDigit().foregroundStyle(.secondary)
        }
        .width(min: 50, ideal: 60)
        .customizationID("pid")

        TableColumn("% CPU", value: \.cpu) { p in
            Text(p.cpu, format: .number.precision(.fractionLength(1))).monospacedDigit()
        }
        .width(min: 55, ideal: 65)
        .customizationID("cpu")

        TableColumn("Memory", value: \.memoryKB) { p in
            Text(p.memoryBytes, format: .byteCount(style: .memory)).monospacedDigit()
        }
        .width(min: 70, ideal: 85)
        .customizationID("memory")

        TableColumn("User", value: \.user) { p in
            Text(p.user).foregroundStyle(p.isOwn ? Color.primary : Color.secondary)
        }
        .width(min: 60, ideal: 80)
        .customizationID("user")

        TableColumn("Launched By", value: \.launchedBy) { p in
            if let label = p.launchdLabel {
                Label(label, systemImage: p.launchdSystem ? "gearshape.2" : "person")
                    .lineLimit(1).truncationMode(.middle)
            } else {
                Text("—").foregroundStyle(.secondary)
            }
        }
        .width(min: 120, ideal: 200)
        .customizationID("launchedBy")

        TableColumn("Signature", value: \.signatureSummary) { p in
            SigningBadge(signing: p.signing)
        }
        .width(min: 90, ideal: 150)
        .customizationID("signature")
    }

    private var statusBar: some View {
        HStack(spacing: 12) {
            Text("\(monitor.liveCount) processes")
            Text("CPU \(monitor.totalCPU, format: .number.precision(.fractionLength(0)))%")
            if isTree == false && treeMode {
                Text("Tree view needs All Processes and no search").foregroundStyle(.orange)
            }
            if monitor.isPaused {
                Label("Paused", systemImage: "pause.fill").foregroundStyle(.orange)
            }
            if regexIsInvalid {
                Text("Invalid regular expression").foregroundStyle(.orange)
            }
            Spacer()
            Text("Updated every 2 s · full details for other users’ processes need an administrator password")
                .foregroundStyle(.secondary)
        }
        .scaledFont(.caption)
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .background(.bar)
    }
}

extension ProcessesView {
    private var killTitle: String {
        guard let req = killRequest else { return "" }
        if let p = req.single {
            return req.force ? String(localized: "Force Quit “\(p.name)”?") : String(localized: "Quit “\(p.name)”?")
        }
        return req.force ? String(localized: "Force Quit \(req.processes.count) Processes?")
                         : String(localized: "Quit \(req.processes.count) Processes?")
    }

    private func killMessage(_ req: KillRequest) -> String {
        var lines: [String] = []
        if req.single == nil { lines.append(req.names) }
        lines.append(req.force ? String(localized: "Force quitting stops processes immediately: unsaved changes are lost.")
                               : String(localized: "Processes are asked to quit: unsaved changes may be lost."))
        if req.needsAdmin {
            lines.append(String(localized: "Some of them belong to other users: you’ll be asked for an administrator password once. Processes kept alive by launchd will restart."))
        }
        if !req.critical.isEmpty {
            lines.append(String(localized: "Warning: this includes \(req.critical.map(\.name).joined(separator: ", ")). Quitting it will log you out or freeze the Mac."))
        }
        return lines.joined(separator: "\n\n")
    }

    private func exportSelected(_ format: HistoryExporter.Format) {
        guard let p = selectedProcess else { return }
        HistoryExporter.export([p], history: monitor.history, format: format, suggestedName: "\(p.name)-\(p.pid)")
    }

    private func exportAll(_ format: HistoryExporter.Format) {
        let live = monitor.processes.filter { !$0.isExited }
        HistoryExporter.export(live, history: monitor.history, format: format,
                               suggestedName: "LaunchWarden-processes-\(Date().formatted(.iso8601.year().month().day()))")
    }
}

/// Petite étiquette NOUVEAU / TERMINÉ.
struct StateTag: View {
    let text: LocalizedStringKey
    let color: Color
    @Environment(\.uiZoom) private var zoom

    var body: some View {
        Text(text)
            .font(.system(size: 9 * zoom, weight: .bold))
            .padding(.horizontal, 5)
            .padding(.vertical, 1)
            .background(color.opacity(0.18), in: Capsule())
            .foregroundStyle(color)
    }
}

struct ProcessActionsMenu: View {
    let process: ProcessEntry
    @Binding var killRequest: KillRequest?
    @Environment(StartupStore.self) private var store

    var body: some View {
        Button("Show in Finder") { Finder.reveal(process.path) }
        Button("Copy Path") { Finder.copy(process.path) }
        Button("Copy PID") { Finder.copy(String(process.pid)) }
        if let item = store.items.first(where: { $0.label == process.launchdLabel }) {
            Divider()
            Button("Show in Startup Items") { store.focusItemID = item.id }
        }
        Divider()
        Button("Quit…") { killRequest = KillRequest(processes: [process], force: false) }
            .disabled(!process.isKillable)
        Button("Force Quit…", role: .destructive) { killRequest = KillRequest(processes: [process], force: true) }
            .disabled(!process.isKillable)
    }
}

struct ProcessDetailView: View {
    let process: ProcessEntry
    @Binding var killRequest: KillRequest?
    @Environment(ProcessMonitor.self) private var monitor
    @Environment(StartupStore.self) private var store
    @State private var details: ProcessDetails?
    @State private var loading = false

    private var parent: ProcessEntry? { monitor.processes.first { $0.pid == process.ppid } }
    private var startupItem: StartupItem? {
        guard let label = process.launchdLabel else { return nil }
        return store.items.first { $0.label == label }
    }

    var body: some View {
        Form {
            Section {
                HStack(spacing: 12) {
                    Image(nsImage: IconCache.icon(for: process.iconPath ?? process.path))
                        .resizable().frame(width: 48, height: 48)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(process.name).scaledFont(.title3).fontWeight(.semibold)
                        Text("PID \(Int(process.pid)) · \(process.user)").scaledFont(.caption).foregroundStyle(.secondary)
                    }
                }
                .padding(.vertical, 4)
            }

            Section("Activity") {
                LabeledContent("% CPU") { Text(process.cpu, format: .number.precision(.fractionLength(1))) }
                LabeledContent("Memory (resident)") { Text(process.memoryBytes, format: .byteCount(style: .memory)) }
                if let fp = details?.footprint {
                    LabeledContent("Memory (footprint)") { Text(Int64(fp), format: .byteCount(style: .memory)) }
                }
                if let threads = details?.threads { LabeledContent("Threads", value: String(threads)) }
                if let started = details?.startedAt {
                    LabeledContent("Started") { Text(started, format: .dateTime.day().month().hour().minute().second()) }
                }
            }

            Section("History") {
                let samples = monitor.history[process.pid] ?? []
                if samples.count >= 2 {
                    Chart(samples) { s in
                        AreaMark(x: .value("Time", s.date), y: .value("% CPU", s.cpu))
                            .foregroundStyle(.blue.opacity(0.15))
                            .interpolationMethod(.monotone)
                        LineMark(x: .value("Time", s.date), y: .value("% CPU", s.cpu))
                            .foregroundStyle(.blue)
                            .interpolationMethod(.monotone)
                    }
                    .chartYAxisLabel("% CPU")
                    .chartXAxis { AxisMarks(values: .automatic(desiredCount: 4)) { AxisGridLine(); AxisValueLabel(format: .dateTime.hour().minute()) } }
                    .frame(height: 110)

                    Chart(samples) { s in
                        AreaMark(x: .value("Time", s.date), y: .value("MB", s.memoryMB))
                            .foregroundStyle(.purple.opacity(0.15))
                            .interpolationMethod(.monotone)
                        LineMark(x: .value("Time", s.date), y: .value("MB", s.memoryMB))
                            .foregroundStyle(.purple)
                            .interpolationMethod(.monotone)
                    }
                    .chartYAxisLabel("MB")
                    .chartXAxis { AxisMarks(values: .automatic(desiredCount: 4)) { AxisGridLine(); AxisValueLabel(format: .dateTime.hour().minute()) } }
                    .frame(height: 110)

                    HStack {
                        let peak = samples.map(\.cpu).max() ?? 0
                        let peakMem = samples.map(\.memoryKB).max() ?? 0
                        Text("Peak \(peak, format: .number.precision(.fractionLength(1)))% · \(Int64(peakMem) * 1024, format: .byteCount(style: .memory))")
                            .scaledFont(.caption).foregroundStyle(.secondary)
                        Spacer()
                        Button("CSV…") {
                            HistoryExporter.export([process], history: monitor.history, format: .csv, suggestedName: "\(process.name)-\(process.pid)")
                        }
                        Button("JSON…") {
                            HistoryExporter.export([process], history: monitor.history, format: .json, suggestedName: "\(process.name)-\(process.pid)")
                        }
                    }
                } else {
                    Text("Collecting samples…").scaledFont(.caption).foregroundStyle(.secondary)
                }
            }

            Section("Origin") {
                if let label = process.launchdLabel {
                    LabeledContent("Launchd job") { Text(label).textSelection(.enabled) }
                    LabeledContent("Domain", value: process.launchdSystem ? "system" : "gui/\(getuid())")
                    if let item = startupItem {
                        if let plist = item.plistURL { PathRow(title: "Plist", path: plist.path) }
                        Button("Show in Startup Items") { store.focusItemID = item.id }
                    }
                } else {
                    LabeledContent("Launchd job") { Text("Not a launchd job").foregroundStyle(.secondary) }
                }
                if let parent {
                    LabeledContent("Parent") {
                        Text("\(parent.name) (PID \(Int(parent.pid)))")
                    }
                }
                PathRow(title: "Executable", path: process.path)
                if let icon = process.iconPath, icon != process.path { PathRow(title: "App", path: icon) }
            }

            Section("Signature") {
                if let s = process.signing {
                    LabeledContent("Status") { SigningBadge(signing: s) }
                    if let signer = s.signer { LabeledContent("Certificate", value: signer) }
                    if let team = s.teamID { LabeledContent("Team ID", value: team) }
                } else {
                    Text("Checking…").foregroundStyle(.secondary)
                }
            }

            if let d = details {
                if !d.arguments.isEmpty || d.commandLine != nil {
                    Section("Arguments") {
                        Text(d.commandLine ?? d.arguments.joined(separator: " "))
                            .scaledFont(.caption, design: .monospaced)
                            .textSelection(.enabled)
                    }
                }
                if d.limited && !d.loadedAsAdmin {
                    Section {
                        Text("macOS only shares open files, connections and environment of processes you own. Inspect this process as administrator to see its files and connections.")
                            .scaledFont(.caption).foregroundStyle(.secondary)
                        Button("Inspect as Administrator…") {
                            if let files = monitor.adminOpenFiles(for: process) {
                                details?.apply(lsof: files)
                                details?.loadedAsAdmin = true
                            }
                        }
                    }
                }
                if !d.network.isEmpty {
                    Section("Network (\(d.network.count))") {
                        ForEach(d.network) { f in
                            VStack(alignment: .leading, spacing: 1) {
                                Text(f.name).scaledFont(.caption, design: .monospaced).textSelection(.enabled)
                                Text([f.proto, f.state].compactMap { $0 }.joined(separator: " · "))
                                    .scaledFont(.caption).foregroundStyle(.secondary)
                            }
                        }
                    }
                }
                if !d.files.isEmpty {
                    Section("Open Files (\(d.files.count))") {
                        DisclosureGroup("Show") {
                            ForEach(d.files) { f in
                                HStack(alignment: .firstTextBaseline) {
                                    Text(f.fd).scaledFont(.caption, design: .monospaced).foregroundStyle(.secondary).frame(width: 40, alignment: .leading)
                                    Text(f.name).scaledFont(.caption, design: .monospaced).textSelection(.enabled).lineLimit(2).truncationMode(.middle)
                                }
                            }
                        }
                    }
                }
                if !d.libraries.isEmpty {
                    Section("Loaded Code (\(d.libraries.count))") {
                        DisclosureGroup("Show") {
                            ForEach(d.libraries) { f in
                                Text(f.name).scaledFont(.caption, design: .monospaced).textSelection(.enabled).lineLimit(1).truncationMode(.middle)
                            }
                        }
                    }
                }
                if !d.environment.isEmpty {
                    Section("Environment (\(d.environment.count))") {
                        DisclosureGroup("Show") {
                            ForEach(Array(d.environment.enumerated()), id: \.offset) { _, v in
                                Text(v).scaledFont(.caption, design: .monospaced).textSelection(.enabled).lineLimit(2)
                            }
                        }
                    }
                }
            } else if loading {
                Section { ProgressView() }
            }

            Section("Actions") {
                HStack {
                    Button("Show in Finder") { Finder.reveal(process.path) }
                    Button("Quit…") { killRequest = KillRequest(processes: [process], force: false) }
                        .disabled(!process.isKillable)
                    Button("Force Quit…", role: .destructive) { killRequest = KillRequest(processes: [process], force: true) }
                        .disabled(!process.isKillable)
                }
            }
        }
        .formStyle(.grouped)
        .task(id: process.pid) {
            details = nil
            loading = true
            details = await monitor.details(for: process)
            loading = false
        }
    }
}

/// Panneau de droite quand plusieurs processus sont sélectionnés.
struct MultiProcessView: View {
    let processes: [ProcessEntry]
    @Binding var killRequest: KillRequest?

    var body: some View {
        Form {
            Section {
                VStack(alignment: .leading, spacing: 4) {
                    Text("\(processes.count) processes selected").scaledFont(.title3).fontWeight(.semibold)
                    Text("CPU \(processes.reduce(0) { $0 + $1.cpu }, format: .number.precision(.fractionLength(1)))% · \(processes.reduce(Int64(0)) { $0 + $1.memoryBytes }, format: .byteCount(style: .memory))")
                        .scaledFont(.caption).foregroundStyle(.secondary)
                }
                .padding(.vertical, 4)
            }
            Section("Selection") {
                ForEach(processes) { p in
                    HStack(spacing: 8) {
                        Image(nsImage: IconCache.icon(for: p.iconPath ?? p.path)).resizable().frame(width: 18, height: 18)
                        Text(p.name).lineLimit(1)
                        Spacer()
                        Text(String(p.pid)).monospacedDigit().foregroundStyle(.secondary)
                        Text(p.user).foregroundStyle(.secondary)
                    }
                }
            }
            Section("Actions") {
                HStack {
                    Button("Quit All…") { killRequest = KillRequest(processes: processes, force: false) }
                    Button("Force Quit All…", role: .destructive) { killRequest = KillRequest(processes: processes, force: true) }
                }
                if processes.contains(where: { !$0.isOwn }) {
                    Text("Processes of other users are quit with a single administrator password prompt.")
                        .scaledFont(.caption).foregroundStyle(.secondary)
                }
            }
        }
        .formStyle(.grouped)
    }
}
