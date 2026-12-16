import AppKit
import SwiftUI

/// Mémorise taille et position de la fenêtre principale (autosave AppKit).
struct WindowFrameAutosave: NSViewRepresentable {
    let name: String

    func makeNSView(context: Context) -> AutosaveView {
        let view = AutosaveView()
        view.name = name
        return view
    }

    func updateNSView(_ nsView: AutosaveView, context: Context) {}

    final class AutosaveView: NSView {
        var name = ""
        private var done = false

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            guard !done, let window else { return }
            done = true
            // Après la mise en page initiale de SwiftUI, sinon il réimpose sa taille idéale.
            DispatchQueue.main.async { [name] in
                window.setFrameUsingName(name)
                window.setFrameAutosaveName(name)
            }
        }
    }
}

/// Personnalisation des colonnes d'un tableau (largeur, ordre, visibilité), stockée dans les préférences.
enum ColumnStore {
    static func load<Row>(_ key: String) -> TableColumnCustomization<Row> {
        guard let data = UserDefaults.standard.data(forKey: key),
              let value = try? JSONDecoder().decode(TableColumnCustomization<Row>.self, from: data) else { return .init() }
        return value
    }

    static func save<Row>(_ value: TableColumnCustomization<Row>, _ key: String) {
        if let data = try? JSONEncoder().encode(value) { UserDefaults.standard.set(data, forKey: key) }
    }
}

/// Tri de la vue Processus, sauvegardé sous forme de clé + sens.
enum ProcessSort {
    static let keyName = "processSortKey"
    static let ascName = "processSortAscending"

    static func load() -> [KeyPathComparator<ProcessEntry>] {
        let d = UserDefaults.standard
        let key = d.string(forKey: keyName) ?? "cpu"
        let order: SortOrder = (d.object(forKey: ascName) as? Bool ?? false) ? .forward : .reverse
        return [comparator(key, order)]
    }

    static func save(_ order: [KeyPathComparator<ProcessEntry>]) {
        guard let first = order.first, let key = key(for: first.keyPath) else { return }
        UserDefaults.standard.set(key, forKey: keyName)
        UserDefaults.standard.set(first.order == .forward, forKey: ascName)
    }

    private static func comparator(_ key: String, _ order: SortOrder) -> KeyPathComparator<ProcessEntry> {
        switch key {
        case "name": KeyPathComparator(\ProcessEntry.name, order: order)
        case "pid": KeyPathComparator(\ProcessEntry.pid, order: order)
        case "memory": KeyPathComparator(\ProcessEntry.memoryKB, order: order)
        case "user": KeyPathComparator(\ProcessEntry.user, order: order)
        case "launchedBy": KeyPathComparator(\ProcessEntry.launchedBy, order: order)
        case "signature": KeyPathComparator(\ProcessEntry.signatureSummary, order: order)
        default: KeyPathComparator(\ProcessEntry.cpu, order: order)
        }
    }

    private static func key(for path: PartialKeyPath<ProcessEntry>) -> String? {
        switch path {
        case \ProcessEntry.name: "name"
        case \ProcessEntry.pid: "pid"
        case \ProcessEntry.cpu: "cpu"
        case \ProcessEntry.memoryKB: "memory"
        case \ProcessEntry.user: "user"
        case \ProcessEntry.launchedBy: "launchedBy"
        case \ProcessEntry.signatureSummary: "signature"
        default: nil
        }
    }
}
