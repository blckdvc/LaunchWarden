import AppKit
import CryptoKit
import SwiftUI

/// Description de la dernière version, publiée dans le dépôt GitHub (update.json).
struct UpdateInfo: Codable, Sendable {
    var version: String
    var build: Int
    var url: URL
    var sha256: String
    var notes: String?
}

/// Mises à jour : vérifie update.json, télécharge le DMG, contrôle SHA-256 et signature, remplace l'app et relance.
@MainActor
@Observable
final class Updater {
    enum Phase: Equatable {
        case idle, checking, available, upToDate, downloading, installing
        case failed(String)
    }

    static let feedURL = URL(string: "https://raw.githubusercontent.com/blckdvc/LaunchWarden/main/update.json")!
    static let autoKey = "autoUpdateCheck"
    static let lastCheckKey = "lastUpdateCheck"

    var phase: Phase = .idle
    var info: UpdateInfo?
    var showSheet = false

    var currentVersion: String { Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "?" }
    var currentBuild: Int { Int(Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "0") ?? 0 }

    /// Au lancement : au plus une vérification silencieuse par jour.
    func checkOnLaunchIfNeeded() {
        let defaults = UserDefaults.standard
        guard defaults.object(forKey: Self.autoKey) as? Bool ?? true else { return }
        let last = defaults.object(forKey: Self.lastCheckKey) as? Date ?? .distantPast
        guard Date().timeIntervalSince(last) > 20 * 3600 else { return }
        Task { await check(userInitiated: false) }
    }

    func check(userInitiated: Bool) async {
        guard phase != .checking, phase != .downloading, phase != .installing else { return }
        phase = .checking
        if userInitiated { showSheet = true }
        do {
            var request = URLRequest(url: Self.feedURL, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 20)
            request.setValue("LaunchWarden/\(currentVersion)", forHTTPHeaderField: "User-Agent")
            let (data, response) = try await URLSession.shared.data(for: request)
            guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
            let latest = try JSONDecoder().decode(UpdateInfo.self, from: data)
            UserDefaults.standard.set(Date(), forKey: Self.lastCheckKey)
            if latest.build > currentBuild {
                info = latest
                phase = .available
                showSheet = true
            } else {
                phase = userInitiated ? .upToDate : .idle
            }
        } catch {
            phase = userInitiated ? .failed(error.localizedDescription) : .idle
        }
    }

    func installAndRelaunch() async {
        guard let info else { return }
        phase = .downloading
        let fm = FileManager.default
        let work = fm.temporaryDirectory.appending(path: "LaunchWarden-update-\(UUID().uuidString)")
        do {
            try fm.createDirectory(at: work, withIntermediateDirectories: true)
            let (downloaded, response) = try await URLSession.shared.download(from: info.url)
            guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw UpdateError.download }
            let dmg = work.appending(path: "LaunchWarden.dmg")
            try fm.moveItem(at: downloaded, to: dmg)

            let digest = SHA256.hash(data: try Data(contentsOf: dmg, options: .mappedIfSafe))
                .map { String(format: "%02x", $0) }.joined()
            guard digest == info.sha256.lowercased() else { throw UpdateError.checksum }

            phase = .installing
            let staged = try await Task.detached { try Self.stage(dmg: dmg, in: work, expectedVersion: info.version) }.value

            let target = Bundle.main.bundleURL
            let replace = "/bin/rm -rf \(shQuote(target.path)) && /usr/bin/ditto \(shQuote(staged.path)) \(shQuote(target.path)) && /usr/bin/xattr -cr \(shQuote(target.path))"
            let parentWritable = fm.isWritableFile(atPath: target.deletingLastPathComponent().path) && fm.isWritableFile(atPath: target.path)
            let result = parentWritable ? Shell.zsh(replace) : Privileged.run(replace)
            guard result.status == 0 else { throw UpdateError.replace(result.stderr) }

            // Relance une fois l'app actuelle quittée.
            let relaunch = Process()
            relaunch.executableURL = URL(filePath: "/bin/sh")
            relaunch.arguments = ["-c", "while /bin/kill -0 \(getpid()) 2>/dev/null; do sleep 0.3; done; /usr/bin/open \(shQuote(target.path)); /bin/rm -rf \(shQuote(work.path))"]
            try relaunch.run()
            // Fermer la feuille d'abord : une feuille ouverte peut bloquer la fermeture de l'app.
            showSheet = false
            try? await Task.sleep(for: .milliseconds(400))
            NSApp.terminate(nil)
            // Filet de sécurité : si l'app ne s'est pas fermée, on sort quand même (le script relance la nouvelle version).
            DispatchQueue.main.asyncAfter(deadline: .now() + 3) { exit(0) }
        } catch {
            try? fm.removeItem(at: work)
            phase = .failed((error as? UpdateError)?.message ?? error.localizedDescription)
        }
    }

    /// Monte le DMG, vérifie l'app (identifiant, version, signature) et la copie hors du DMG.
    nonisolated private static func stage(dmg: URL, in work: URL, expectedVersion: String) throws -> URL {
        let mount = work.appending(path: "mnt")
        let attach = Shell.run("/usr/bin/hdiutil", ["attach", dmg.path, "-nobrowse", "-readonly", "-noautoopen", "-mountpoint", mount.path])
        guard attach.status == 0 else { throw UpdateError.mount(attach.stderr) }
        defer { _ = Shell.run("/usr/bin/hdiutil", ["detach", mount.path, "-force"]) }

        let newApp = mount.appending(path: "LaunchWarden.app")
        guard let bundle = Bundle(url: newApp),
              bundle.bundleIdentifier == Bundle.main.bundleIdentifier,
              bundle.infoDictionary?["CFBundleShortVersionString"] as? String == expectedVersion else { throw UpdateError.invalidApp }
        let staged = work.appending(path: "LaunchWarden.app")
        let copy = Shell.run("/usr/bin/ditto", [newApp.path, staged.path])
        guard copy.status == 0 else { throw UpdateError.mount(copy.stderr) }
        let verify = Shell.run("/usr/bin/codesign", ["--verify", "--deep", "--strict", staged.path])
        guard verify.status == 0 else { throw UpdateError.signature(verify.stderr) }
        return staged
    }

    enum UpdateError: Error {
        case download, checksum, invalidApp
        case mount(String), signature(String), replace(String)

        var message: String {
            switch self {
            case .download: String(localized: "The download failed.")
            case .checksum: String(localized: "The downloaded file doesn’t match the published checksum. Nothing was installed.")
            case .invalidApp: String(localized: "The disk image doesn’t contain the expected version of LaunchWarden. Nothing was installed.")
            case .mount(let e): String(localized: "Could not open the disk image: \(e)")
            case .signature(let e): String(localized: "The new version’s code signature is invalid: \(e)")
            case .replace(let e): String(localized: "Could not replace the app: \(e)")
            }
        }
    }
}

struct UpdateSheet: View {
    @Environment(Updater.self) private var updater
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 14) {
                Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 56, height: 56)
                VStack(alignment: .leading, spacing: 3) {
                    Text(title).font(.headline)
                    Text("Installed version: \(updater.currentVersion)").font(.callout).foregroundStyle(.secondary)
                }
            }

            switch updater.phase {
            case .checking:
                ProgressView("Checking for updates…").controlSize(.small)
            case .available:
                if let notes = updater.info?.notes, !notes.isEmpty {
                    ScrollView {
                        Text(notes).font(.callout).frame(maxWidth: .infinity, alignment: .leading).textSelection(.enabled)
                    }
                    .frame(maxHeight: 160)
                }
            case .downloading:
                ProgressView("Downloading…").controlSize(.small)
            case .installing:
                ProgressView("Installing…").controlSize(.small)
            case .upToDate:
                Text("You’re running the latest version.").font(.callout)
            case .failed(let message):
                Text(message).font(.callout).foregroundStyle(.red).textSelection(.enabled)
            case .idle:
                EmptyView()
            }

            HStack {
                Spacer()
                if updater.phase == .available {
                    Button("Later") { dismiss() }
                        .keyboardShortcut(.cancelAction)
                    Button("Install and Relaunch") { Task { await updater.installAndRelaunch() } }
                        .keyboardShortcut(.defaultAction)
                } else if updater.phase != .downloading && updater.phase != .installing {
                    Button("OK") { dismiss() }
                        .keyboardShortcut(.defaultAction)
                }
            }
        }
        .padding(20)
        .frame(width: 420)
        .interactiveDismissDisabled(updater.phase == .downloading || updater.phase == .installing)
    }

    private var title: String {
        if updater.phase == .available, let v = updater.info?.version {
            return String(localized: "LaunchWarden \(v) is available")
        }
        return String(localized: "Software Update")
    }
}

/// Menu LaunchWarden : vérifier maintenant, et vérification automatique.
struct UpdateCommands: Commands {
    let updater: Updater
    let store: StartupStore
    @AppStorage(Updater.autoKey) private var automatic = true

    var body: some Commands {
        CommandGroup(after: .appInfo) {
            Button("Check for Updates…") { Task { await updater.check(userInitiated: true) } }
            Toggle("Check for Updates Automatically", isOn: $automatic)
        }
        CommandGroup(after: .toolbar) {
            Button("Find Process by Window…") {
                WindowPicker.shared.start { pid in
                    if let pid { store.focusProcessPID = pid }
                }
            }
            .keyboardShortcut("p", modifiers: [.command, .option])
        }
    }
}
