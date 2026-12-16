import Foundation

/// Un plist mis de côté par LaunchWarden, avec tout ce qu'il faut pour le remettre à l'identique.
/// Stocké en `entry.json` à côté du plist, dans son sous-dossier de quarantaine.
struct QuarantineEntry: Codable, Identifiable, Hashable, Sendable {
    var id: String            // nom du sous-dossier
    var label: String
    var displayName: String
    var fileName: String
    var originalPath: String
    var ownerID: Int
    var groupID: Int
    var permissions: Int
    var systemDomain: Bool
    var date: Date
    var executablePath: String?
    var iconPath: String?
    /// false pour les dossiers créés avant l'ajout du manifeste (restauration manuelle).
    var hasManifest = true

    static let manifestName = "entry.json"

    var folderURL: URL { StartupStore.quarantineRoot.appending(path: id) }
    var quarantinedURL: URL { folderURL.appending(path: fileName) }
    var isInUserDomain: Bool { originalPath.hasPrefix(FileManager.default.homeDirectoryForCurrentUser.path) }
    var permissionsText: String { String(permissions, radix: 8) }

    static func loadAll() -> [QuarantineEntry] {
        let fm = FileManager.default
        guard let folders = try? fm.contentsOfDirectory(at: StartupStore.quarantineRoot, includingPropertiesForKeys: nil) else { return [] }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        var result: [QuarantineEntry] = []
        for folder in folders where (try? folder.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true {
            if let data = try? Data(contentsOf: folder.appending(path: manifestName)),
               let entry = try? decoder.decode(QuarantineEntry.self, from: data) {
                result.append(entry)
                continue
            }
            // Ancien format : pas de manifeste, on liste quand même les plists présents.
            let plists = (try? fm.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil))?.filter { $0.pathExtension == "plist" } ?? []
            for plist in plists {
                let date = (try? folder.resourceValues(forKeys: [.creationDateKey]).creationDate) ?? .distantPast
                let label = plist.deletingPathExtension().lastPathComponent
                result.append(QuarantineEntry(id: folder.lastPathComponent, label: label, displayName: label,
                                              fileName: plist.lastPathComponent, originalPath: "", ownerID: 0, groupID: 0,
                                              permissions: 0o644, systemDomain: false, date: date, hasManifest: false))
            }
        }
        return result.sorted { $0.date > $1.date }
    }

    func save() throws {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try encoder.encode(self).write(to: folderURL.appending(path: Self.manifestName))
    }
}
