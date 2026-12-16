import Foundation

/// Parse la sortie texte de `sfltool dumpbtm`.
enum BTMParser {
    static func parse(_ text: String) -> [BTMRecord] {
        var records: [BTMRecord] = []
        var current: BTMRecord?
        var uid: Int?

        func flush() {
            if let c = current { records.append(c) }
            current = nil
        }

        for raw in text.components(separatedBy: .newlines) {
            let line = raw.trimmingCharacters(in: .whitespaces)
            if line.isEmpty { continue }

            if line.hasPrefix("Records for UID") {
                flush()
                let rest = line.dropFirst("Records for UID".count).trimmingCharacters(in: .whitespaces)
                uid = Int(rest.split(separator: " ").first ?? "")
                continue
            }

            // Début d'un enregistrement : « #12: » seul sur la ligne.
            if line.hasPrefix("#"), line.hasSuffix(":"), Int(line.dropFirst().dropLast()) != nil {
                flush()
                current = BTMRecord(uid: uid)
                continue
            }

            guard current != nil, let colon = line.firstIndex(of: ":") else { continue }
            let key = line[..<colon].trimmingCharacters(in: .whitespaces)
            if key.hasPrefix("#") { continue } // identifiants embarqués/associés
            var value: String? = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
            if value == "(null)" || value?.isEmpty == true { value = nil }

            switch key {
            case "Name": current?.name = value
            case "Developer Name": current?.developer = value
            case "Team Identifier": current?.teamID = value
            case "Type": current?.type = value
            case "Disposition": current?.disposition = value
            case "Identifier": current?.identifier = value
            case "URL": current?.url = value.flatMap { URL(string: $0) }
            case "Executable Path": current?.executablePath = value
            case "Parent Identifier": current?.parentIdentifier = value
            case "Bundle Identifier": current?.bundleIdentifier = value
            default: break
            }
        }
        flush()
        return records
    }
}
