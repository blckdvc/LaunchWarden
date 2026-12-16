import SwiftUI

struct ItemTable: View {
    let items: [StartupItem]
    @Binding var selection: StartupItem.ID?
    @State private var columns: TableColumnCustomization<StartupItem> = ColumnStore.load("columns.items")

    var body: some View {
        Table(items, selection: $selection, columnCustomization: $columns) {
            TableColumn("") { item in
                StatusDot(item: item)
            }
            .width(16)
            .customizationID("status")

            TableColumn("Item") { item in
                HStack(spacing: 8) {
                    ItemIcon(item: item)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(item.displayName).fontWeight(.medium)
                        if item.displayName != item.label {
                            Text(item.label).scaledFont(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
                .padding(.vertical, 2)
            }
            .width(min: 200, ideal: 300)
            .customizationID("item")

            TableColumn("Source") { item in
                Label(item.source.title, systemImage: item.source.symbol)
            }
            .width(min: 120, ideal: 170)
            .customizationID("source")

            TableColumn("Target") { item in
                Text(item.executablePath ?? "—")
                    .scaledFont(.caption, design: .monospaced)
                    .foregroundStyle(item.isOrphan ? Color.red : Color.primary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            .customizationID("target")

            TableColumn("Signature") { item in
                SigningBadge(signing: item.signing)
            }
            .width(min: 90, ideal: 150)
            .customizationID("signature")
        }
        .contextMenu(forSelectionType: StartupItem.ID.self) { ids in
            if let id = ids.first, let item = items.first(where: { $0.id == id }) {
                ItemActionsMenu(item: item)
            }
        } primaryAction: { ids in
            if let id = ids.first, let item = items.first(where: { $0.id == id }),
               let path = item.plistURL?.path ?? item.executablePath {
                Finder.reveal(path)
            }
        }
        .onChange(of: columns) { ColumnStore.save(columns, "columns.items") }
    }
}

struct StatusDot: View {
    let item: StartupItem
    @Environment(\.uiZoom) private var zoom

    var body: some View {
        Circle()
            .fill(color)
            .frame(width: 8 * zoom, height: 8 * zoom)
            .help(item.statusText)
    }

    private var color: Color {
        if item.isOrphan { return .red }
        if item.isDisabled { return .gray }
        if item.isRunning { return .green }
        if item.isLoaded { return .blue }
        return Color.orange.opacity(0.6)
    }
}

struct SigningBadge: View {
    let signing: SigningInfo?

    var body: some View {
        if let s = signing {
            Label(s.summary, systemImage: icon(s))
                .foregroundStyle(color(s))
                .lineLimit(1)
        } else {
            Text("—").foregroundStyle(.secondary)
        }
    }

    private func icon(_ s: SigningInfo) -> String {
        if !s.isSigned { return "xmark.seal" }
        if !s.isValid { return "exclamationmark.triangle" }
        return s.isApple ? "apple.logo" : "checkmark.seal"
    }

    private func color(_ s: SigningInfo) -> Color {
        if !s.isSigned || !s.isValid { return .orange }
        return .secondary
    }
}

struct ItemActionsMenu: View {
    let item: StartupItem
    @Environment(StartupStore.self) private var store

    var body: some View {
        if let plist = item.plistURL {
            Button("Show Plist in Finder") { Finder.reveal(plist.path) }
        }
        if let exe = item.executablePath {
            Button("Show Target in Finder") { Finder.reveal(exe) }
            Button("Copy Target Path") { Finder.copy(exe) }
        }
        if let app = item.parentApp {
            Button("Show Parent App") { Finder.reveal(app.path) }
        }
        Divider()
        if store.canToggle(item) {
            if item.isDisabled {
                Button("Enable") { Task { await store.setEnabled(true, item: item) } }
            } else {
                Button("Disable") { Task { await store.setEnabled(false, item: item) } }
            }
        }
        if store.canRemove(item) {
            Button("Remove (Quarantine)…", role: .destructive) { store.pendingRemoval = item }
        }
    }
}
