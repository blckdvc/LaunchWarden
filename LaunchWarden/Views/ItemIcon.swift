import AppKit
import SwiftUI

/// Cache partagé des icônes (NSWorkspace est coûteux sur de longues listes).
@MainActor
enum IconCache {
    private static var cache: [String: NSImage] = [:]
    private static let genericExecutable = NSWorkspace.shared.icon(for: .unixExecutable)

    /// Les binaires nus ont tous la même icône : inutile d'en générer une par fichier.
    private static func isBundleOrPlist(_ path: String) -> Bool {
        let ext = (path as NSString).pathExtension.lowercased()
        return ["app", "plist", "sh", "command", "py", "bundle", "framework", "appex", "xpc", "systemextension"].contains(ext)
    }

    static func icon(for path: String?) -> NSImage {
        let key = path ?? ""
        if let cached = cache[key] { return cached }
        let image: NSImage
        if let path, isBundleOrPlist(path),
           FileManager.default.fileExists(atPath: path) {
            image = NSWorkspace.shared.icon(forFile: path)
        } else {
            image = genericExecutable
        }
        cache[key] = image
        return image
    }
}

struct ItemIcon: View {
    let item: StartupItem
    var size: CGFloat = 24
    @Environment(\.uiZoom) private var zoom

    var body: some View {
        let size = self.size * zoom
        return Image(nsImage: IconCache.icon(for: item.iconPath))
            .resizable()
            .interpolation(.high)
            .frame(width: size, height: size)
            .opacity(item.isDisabled ? 0.45 : 1)
            .overlay(alignment: .bottomTrailing) {
                if item.isOrphan {
                    Image(systemName: "exclamationmark.circle.fill")
                        .font(.system(size: size * 0.4))
                        .foregroundStyle(.white, .red)
                }
            }
    }
}
