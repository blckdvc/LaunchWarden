import SwiftUI

struct ItemDetailView: View {
    let item: StartupItem
    @Environment(StartupStore.self) private var store

    var body: some View {
        Form {
            Section {
                HStack(spacing: 12) {
                    ItemIcon(item: item, size: 48)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(item.displayName).scaledFont(.title3).fontWeight(.semibold)
                        Text(item.label).scaledFont(.caption).foregroundStyle(.secondary).textSelection(.enabled)
                    }
                }
                .padding(.vertical, 4)
            }

            Section("Identity") {
                LabeledContent("Name", value: item.displayName)
                LabeledContent("Label") {
                    Text(item.label).textSelection(.enabled)
                }
                LabeledContent("Source", value: item.source.title)
                LabeledContent("Domain", value: item.domainTarget)
                LabeledContent("Status") {
                    HStack(spacing: 6) {
                        StatusDot(item: item)
                        Text(item.statusText)
                    }
                }
                if let status = item.lastExitStatus {
                    LabeledContent("Last exit code", value: status)
                }
                if item.source != .btmOnly {
                    LabeledContent("RunAtLoad", value: item.runAtLoad ? String(localized: "Yes") : String(localized: "No"))
                    LabeledContent("KeepAlive", value: item.keepAlive ? String(localized: "Yes") : String(localized: "No"))
                }
            }

            Section("Files") {
                if let plist = item.plistURL {
                    PathRow(title: "Plist", path: plist.path)
                }
                if let exe = item.executablePath {
                    PathRow(title: "Target", path: exe, missing: item.isOrphan)
                }
                if let app = item.parentApp {
                    PathRow(title: "Parent app", path: app.path)
                }
                if !item.programArguments.isEmpty {
                    LabeledContent("Arguments") {
                        Text(item.programArguments.joined(separator: " "))
                            .scaledFont(.caption, design: .monospaced)
                            .textSelection(.enabled)
                    }
                }
            }

            Section("Signature") {
                if let s = item.signing {
                    LabeledContent("Status") { SigningBadge(signing: s) }
                    if let signer = s.signer { LabeledContent("Certificate", value: signer) }
                    if let team = s.teamID { LabeledContent("Team ID", value: team) }
                } else {
                    Text("No target to check").foregroundStyle(.secondary)
                }
            }

            if let btm = item.btm {
                Section("BTM Database (System Settings)") {
                    if let developer = btm.developer { LabeledContent("Displayed developer", value: developer) }
                    if let type = btm.type { LabeledContent("Type", value: type) }
                    if let disposition = btm.disposition { LabeledContent("Disposition", value: disposition) }
                    if let identifier = btm.identifier {
                        LabeledContent("Identifier") { Text(identifier).textSelection(.enabled) }
                    }
                    if let parent = btm.parentIdentifier { LabeledContent("Parent", value: parent) }
                }
            }

            Section("Actions") {
                HStack {
                    if store.canToggle(item) {
                        Button(item.isDisabled ? String(localized: "Enable") : String(localized: "Disable")) {
                            Task { await store.setEnabled(item.isDisabled, item: item) }
                        }
                    }
                    if store.canRemove(item) {
                        Button("Remove…", role: .destructive) { store.pendingRemoval = item }
                    }
                    if let pid = item.pid, pid > 0 {
                        Button("Show Process") { store.focusProcessPID = Int32(pid) }
                    }
                    if item.source == .btmOnly || item.source.isEmbedded {
                        Button("Open Settings") { Finder.openLoginItemsSettings() }
                    }
                }
                if !store.canRemove(item) {
                    Text("This item is registered by its app, and only that app can unregister it. Uninstall the app, turn the item off in System Settings, or reset the BTM database (More menu).")
                        .scaledFont(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .formStyle(.grouped)
    }
}

struct PathRow: View {
    let title: LocalizedStringKey
    let path: String
    var missing = false

    var body: some View {
        LabeledContent(title) {
            HStack(spacing: 6) {
                Text(path)
                    .scaledFont(.caption, design: .monospaced)
                    .foregroundStyle(missing ? Color.red : Color.primary)
                    .textSelection(.enabled)
                    .lineLimit(3)
                    .truncationMode(.middle)
                Button {
                    Finder.reveal(path)
                } label: {
                    Image(systemName: "magnifyingglass.circle")
                }
                .buttonStyle(.borderless)
                .help("Show in Finder")
                Button {
                    Finder.copy(path)
                } label: {
                    Image(systemName: "doc.on.doc")
                }
                .buttonStyle(.borderless)
                .help("Copy Path")
            }
        }
    }
}
