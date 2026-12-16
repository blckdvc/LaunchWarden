import AppKit
import UniformTypeIdentifiers

/// Export de l'historique CPU / mémoire en CSV ou JSON.
@MainActor
enum HistoryExporter {
    enum Format { case csv, json }

    static func export(_ processes: [ProcessEntry], history: [Int32: [ProcessSample]], format: Format, suggestedName: String) {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = suggestedName + (format == .csv ? ".csv" : ".json")
        panel.allowedContentTypes = [format == .csv ? .commaSeparatedText : .json]
        panel.canCreateDirectories = true
        guard panel.runModal() == .OK, let url = panel.url else { return }
        let data = format == .csv ? csv(processes, history: history) : json(processes, history: history)
        do {
            try data.write(to: url)
        } catch {
            NSAlert(error: error).runModal()
        }
    }

    private static let iso = ISO8601DateFormatter()

    private static func csv(_ processes: [ProcessEntry], history: [Int32: [ProcessSample]]) -> Data {
        func field(_ s: String) -> String {
            s.contains(where: { ",\"\n".contains($0) }) ? "\"" + s.replacingOccurrences(of: "\"", with: "\"\"") + "\"" : s
        }
        var out = "timestamp,pid,name,user,launchd_label,cpu_percent,memory_bytes,path\n"
        for p in processes {
            for s in history[p.pid] ?? [] {
                out += [iso.string(from: s.date), String(p.pid), field(p.name), field(p.user), field(p.launchdLabel ?? ""),
                        String(format: "%.1f", s.cpu), String(Int64(s.memoryKB) * 1024), field(p.path)].joined(separator: ",") + "\n"
            }
        }
        return Data(out.utf8)
    }

    private static func json(_ processes: [ProcessEntry], history: [Int32: [ProcessSample]]) -> Data {
        let payload: [[String: Any]] = processes.compactMap { p in
            guard let samples = history[p.pid], !samples.isEmpty else { return nil }
            return [
                "pid": Int(p.pid), "name": p.name, "path": p.path, "user": p.user,
                "launchd_label": p.launchdLabel ?? NSNull(),
                "samples": samples.map { ["timestamp": iso.string(from: $0.date), "cpu_percent": $0.cpu,
                                          "memory_bytes": Int64($0.memoryKB) * 1024] },
            ]
        }
        let root: [String: Any] = ["exported_at": iso.string(from: Date()), "interval_seconds": 2, "processes": payload]
        return (try? JSONSerialization.data(withJSONObject: root, options: [.prettyPrinted, .sortedKeys])) ?? Data()
    }
}
