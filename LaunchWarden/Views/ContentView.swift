import SwiftUI

enum SidebarFilter: String, CaseIterable, Identifiable, Hashable {
    case all, running, session, system, embedded, btm, attention, processes, quarantine

    var id: Self { self }

    var title: String {
        switch self {
        case .all: String(localized: "All")
        case .running: String(localized: "Running")
        case .session: String(localized: "Agents (session)")
        case .system: String(localized: "Daemons (system)")
        case .embedded: String(localized: "Embedded in apps")
        case .btm: String(localized: "Known to BTM")
        case .attention: String(localized: "Needs review")
        case .quarantine: String(localized: "Quarantine")
        case .processes: String(localized: "Processes")
        }
    }

    var symbol: String {
        switch self {
        case .all: "list.bullet"
        case .running: "play.circle"
        case .session: "person.crop.circle"
        case .system: "gearshape.2"
        case .embedded: "shippingbox"
        case .btm: "tray.full"
        case .attention: "exclamationmark.triangle"
        case .quarantine: "archivebox"
        case .processes: "cpu"
        }
    }

    func matches(_ item: StartupItem) -> Bool {
        switch self {
        case .all: true
        case .running: item.isRunning
        case .session: !item.source.isSystemDomain
        case .system: item.source.isSystemDomain
        case .embedded: item.source.isEmbedded
        case .btm: item.btm != nil
        case .attention: item.needsAttention
        case .quarantine, .processes: false
        }
    }
}

struct ContentView: View {
    @Environment(StartupStore.self) private var store
    @Environment(ProcessMonitor.self) private var monitor
    @AppStorage("sidebarSelection") private var filterRaw = SidebarFilter.all.rawValue
    private var filter: SidebarFilter? {
        get { SidebarFilter(rawValue: filterRaw) ?? .all }
        nonmutating set { filterRaw = (newValue ?? .all).rawValue }
    }
    private var filterBinding: Binding<SidebarFilter?> {
        Binding(get: { SidebarFilter(rawValue: filterRaw) ?? .all }, set: { filterRaw = ($0 ?? .all).rawValue })
    }
    @State private var selection: StartupItem.ID?
    @State private var search = ""
    @AppStorage("showInspector") private var showInspector = true
    @State private var confirmReset = false

    private var baseItems: [StartupItem] {
        store.items.filter { store.showApple || !$0.isApple }
    }

    private var visibleItems: [StartupItem] {
        baseItems.filter { item in
            (filter ?? .all).matches(item) && (search.isEmpty || item.matches(search))
        }
    }

    var body: some View {
        @Bindable var store = store

        NavigationSplitView {
            List(selection: filterBinding) {
                Section {
                    ForEach(SidebarFilter.allCases.filter { $0 != .quarantine && $0 != .processes }) { f in
                        Label(f.title, systemImage: f.symbol)
                            .badge(baseItems.filter(f.matches).count)
                            .tag(f)
                    }
                }
                Section("Activity") {
                    Label(SidebarFilter.processes.title, systemImage: SidebarFilter.processes.symbol)
                        .badge(monitor.processes.count)
                        .tag(SidebarFilter.processes)
                }
                Section("LaunchWarden") {
                    Label(SidebarFilter.quarantine.title, systemImage: SidebarFilter.quarantine.symbol)
                        .badge(store.quarantine.count)
                        .tag(SidebarFilter.quarantine)
                }
            }
            .navigationSplitViewColumnWidth(min: 190, ideal: 220)
        } detail: {
            if filter == .quarantine {
                QuarantineView()
            } else if filter == .processes {
                ProcessesView(search: search, showInspector: $showInspector)
            } else {
                itemsDetail
            }
        }
        .searchable(text: $search, prompt: "Name, label, path, developer…")
        .navigationTitle("LaunchWarden")
        .navigationSubtitle(store.btmLoaded ? String(localized: "\(store.items.count) items · BTM loaded") : String(localized: "\(store.items.count) items · BTM not loaded"))
        .toolbar { toolbarContent }
        .task { await store.refresh() }
        .onChange(of: store.showUnregisteredEmbedded) {
            Task { await store.refresh() }
        }
        .modifier(StoreDialogs(confirmReset: $confirmReset))
        .onChange(of: store.focusItemID) {
            if let id = store.focusItemID {
                filter = .all
                search = ""
                selection = id
                store.focusItemID = nil
            }
        }
        .onChange(of: store.focusProcessPID) {
            if store.focusProcessPID != nil {
                search = ""
                filter = .processes
            }
        }
    }

    private var itemsDetail: some View {
            ItemTable(items: visibleItems, selection: $selection)
                .overlay {
                    if store.items.isEmpty && store.isScanning {
                        ProgressView("Scanning…")
                    }
                }
                .inspector(isPresented: $showInspector) {
                    Group {
                        if let item = store.items.first(where: { $0.id == selection }) {
                            ItemDetailView(item: item)
                        } else {
                            ContentUnavailableView("No Selection", systemImage: "sidebar.right",
                                                   description: Text("Select an item to see its target and available actions."))
                        }
                    }
                    .inspectorColumnWidth(min: 320, ideal: 400)
                }
    }

    @ToolbarContentBuilder
    private var toolbarContent: some ToolbarContent {
        @Bindable var store = store
        ToolbarItemGroup {
                Toggle(isOn: $store.showApple) {
                    Label("Apple Items", systemImage: "apple.logo")
                }
                .help("Also show items signed by Apple")

                Button {
                    Task { await store.loadBTM() }
                } label: {
                    Label("Read BTM Database", systemImage: store.btmLoaded ? "lock.open.fill" : "lock.open")
                }
                .help("Reads the Background Task Management database (requires an administrator password)")

                Button {
                    Task { await store.refresh() }
                } label: {
                    Label("Refresh", systemImage: "arrow.clockwise")
                }
                .disabled(store.isScanning)

                Menu {
                    Toggle("Include Unregistered Embedded Items", isOn: $store.showUnregisteredEmbedded)
                    Divider()
                    Button("Open Login Items Settings") { Finder.openLoginItemsSettings() }
                    Button("Open Quarantine Folder") { store.openQuarantine() }
                    Divider()
                    Button("Reset BTM Database…", role: .destructive) { confirmReset = true }
                } label: {
                    Label("More", systemImage: "ellipsis.circle")
                }

                Button {
                    showInspector.toggle()
                } label: {
                    Label("Inspector", systemImage: "sidebar.right")
                }
            }
    }
}

/// Alertes et confirmations partagées par toutes les vues.
struct StoreDialogs: ViewModifier {
    @Environment(StartupStore.self) private var store
    @Binding var confirmReset: Bool

    func body(content: Content) -> some View {
        @Bindable var store = store
        content
            .alert("LaunchWarden",
               isPresented: Binding(get: { store.message != nil }, set: { if !$0 { store.message = nil } })) {
            Button("OK") {}
        } message: {
            Text(store.message ?? "")
        }
            .confirmationDialog("Move to Quarantine?",
                            isPresented: Binding(get: { store.pendingRemoval != nil }, set: { if !$0 { store.pendingRemoval = nil } }),
                            presenting: store.pendingRemoval) { item in
            Button("Stop and Move to Quarantine", role: .destructive) {
                Task { await store.remove(item) }
            }
        } message: { item in
            Text("The job “\(item.label)” will be stopped and its plist moved to LaunchWarden’s quarantine folder. You can restore it at any time from the Quarantine section.")
        }
            .confirmationDialog("Reset BTM Database?", isPresented: $confirmReset) {
            Button("Reset", role: .destructive) { Task { await store.resetBTM() } }
        } message: {
            Text("All background item approvals will be erased. Apps will register their items again after a restart, and macOS will ask for approval again.")
        }
    }
}
