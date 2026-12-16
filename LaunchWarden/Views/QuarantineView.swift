import SwiftUI

struct QuarantineView: View {
    @Environment(StartupStore.self) private var store
    @State private var selection: QuarantineEntry.ID?
    @State private var pendingTrash: QuarantineEntry?
    @State private var pendingDelete: QuarantineEntry?
    @State private var confirmEmpty = false
    @State private var columns: TableColumnCustomization<QuarantineEntry> = ColumnStore.load("columns.quarantine")
    @Environment(\.uiZoom) private var zoom

    var body: some View {
        Group {
            if store.quarantine.isEmpty {
                ContentUnavailableView("Quarantine Is Empty", systemImage: "archivebox",
                                       description: Text("Items you remove are kept here, with their original location, owner and permissions, so you can restore them in one click."))
            } else {
                Table(store.quarantine, selection: $selection, columnCustomization: $columns) {
                    TableColumn("Item") { entry in
                        HStack(spacing: 8) {
                            Image(nsImage: IconCache.icon(for: entry.iconPath))
                                .resizable()
                                .frame(width: 24 * zoom, height: 24 * zoom)
                            VStack(alignment: .leading, spacing: 1) {
                                Text(entry.displayName).fontWeight(.medium)
                                Text(entry.label).scaledFont(.caption).foregroundStyle(.secondary)
                            }
                        }
                        .padding(.vertical, 2)
                    }
                    .width(min: 200, ideal: 280)
                    .customizationID("item")

                    TableColumn("Original Location") { entry in
                        Text(entry.hasManifest ? entry.originalPath : String(localized: "Unknown (older quarantine)"))
                            .scaledFont(.caption, design: .monospaced)
                            .foregroundStyle(entry.hasManifest ? Color.primary : Color.secondary)
                            .lineLimit(1)
                            .truncationMode(.middle)
                    }
                    .customizationID("original")

                    TableColumn("Owner") { entry in
                        Text(entry.hasManifest ? "\(owner(entry.ownerID)):\(group(entry.groupID)) \(entry.permissionsText)" : "—")
                            .scaledFont(.caption, design: .monospaced)
                            .foregroundStyle(.secondary)
                    }
                    .width(min: 90, ideal: 120)
                    .customizationID("owner")

                    TableColumn("Removed") { entry in
                        Text(entry.date, format: .dateTime.day().month().year().hour().minute())
                            .foregroundStyle(.secondary)
                    }
                    .width(min: 110, ideal: 140)
                    .customizationID("removed")

                    TableColumn("") { entry in
                        if entry.hasManifest {
                            Button("Restore") { Task { await store.restore(entry) } }
                        } else {
                            Menu("Restore To") { restoreToItems(entry) }
                                .menuStyle(.borderlessButton)
                                .fixedSize()
                        }
                    }
                    .width(110)
                    .customizationID("restore")
                }
                .contextMenu(forSelectionType: QuarantineEntry.ID.self) { ids in
                    if let entry = store.quarantine.first(where: { ids.contains($0.id) }) {
                        if entry.hasManifest {
                            Button("Restore") { Task { await store.restore(entry) } }
                        } else {
                            Menu("Restore To") { restoreToItems(entry) }
                        }
                        Button("Show in Finder") { Finder.reveal(entry.quarantinedURL.path) }
                        if let exe = entry.executablePath {
                            Button("Show Target in Finder") { Finder.reveal(exe) }
                        }
                        Divider()
                        Button("Move to Trash…") { pendingTrash = entry }
                        Button("Delete Permanently…", role: .destructive) { pendingDelete = entry }
                    }
                } primaryAction: { ids in
                    if let entry = store.quarantine.first(where: { ids.contains($0.id) }) {
                        Finder.reveal(entry.quarantinedURL.path)
                    }
                }
            }
        }
        .onChange(of: columns) { ColumnStore.save(columns, "columns.quarantine") }
        .safeAreaInset(edge: .bottom) {
            HStack {
                Text("Restoring puts the plist back with its original owner and permissions, re-enables it and loads it into launchd.")
                    .scaledFont(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
                Button("Open Quarantine Folder") { store.openQuarantine() }
                Button("Empty Quarantine…", role: .destructive) { confirmEmpty = true }
                    .disabled(store.quarantine.isEmpty)
            }
            .padding(10)
            .background(.bar)
        }
        .confirmationDialog("Move to Trash?",
                            isPresented: Binding(get: { pendingTrash != nil }, set: { if !$0 { pendingTrash = nil } }),
                            presenting: pendingTrash) { entry in
            Button("Move to Trash", role: .destructive) { Task { await store.trash(entry) } }
        } message: { entry in
            Text("“\(entry.label)” will no longer be restorable from LaunchWarden. You can still recover it from the Trash until you empty it.")
        }
        .confirmationDialog("Delete Permanently?",
                            isPresented: Binding(get: { pendingDelete != nil }, set: { if !$0 { pendingDelete = nil } }),
                            presenting: pendingDelete) { entry in
            Button("Delete Permanently", role: .destructive) { Task { await store.deletePermanently(entry) } }
        } message: { entry in
            Text("The plist of “\(entry.label)” will be deleted for good. This can’t be undone.")
        }
        .confirmationDialog("Empty Quarantine?", isPresented: $confirmEmpty) {
            Button("Delete \(store.quarantine.count) Items", role: .destructive) { Task { await store.emptyQuarantine() } }
        } message: {
            Text("Every quarantined plist will be deleted for good. This can’t be undone.")
        }
    }

    @ViewBuilder
    private func restoreToItems(_ entry: QuarantineEntry) -> some View {
        ForEach(StartupStore.legacyDestinations(for: entry), id: \.title) { option in
            Button(option.title) { Task { await store.restore(option.entry) } }
        }
    }

    private func owner(_ uid: Int) -> String {
        // En démonstration, l'utilisateur affiché est inventé lui aussi.
        if DemoData.isEnabled, uid == 501 { return "demo" }
        if let pw = getpwuid(uid_t(uid)) { return String(cString: pw.pointee.pw_name) }
        return String(uid)
    }

    private func group(_ gid: Int) -> String {
        if let gr = getgrgid(gid_t(gid)) { return String(cString: gr.pointee.gr_name) }
        return String(gid)
    }
}
