import Foundation

func shQuote(_ s: String) -> String {
    "'" + s.replacingOccurrences(of: "'", with: "'\\''") + "'"
}

enum Shell {
    struct Result: Sendable {
        let status: Int32
        let stdout: String
        let stderr: String
    }

    /// Lance un exécutable et attend sa fin (stdout et stderr lus en parallèle pour éviter tout blocage).
    static func run(_ path: String, _ args: [String]) -> Result {
        let process = Process()
        process.executableURL = URL(filePath: path)
        process.arguments = args
        let out = Pipe(), err = Pipe()
        process.standardOutput = out
        process.standardError = err
        do { try process.run() } catch {
            return Result(status: -1, stdout: "", stderr: error.localizedDescription)
        }
        var errData = Data()
        let group = DispatchGroup()
        group.enter()
        DispatchQueue.global().async {
            errData = err.fileHandleForReading.readDataToEndOfFile()
            group.leave()
        }
        let outData = out.fileHandleForReading.readDataToEndOfFile()
        group.wait()
        process.waitUntilExit()
        return Result(status: process.terminationStatus,
                      stdout: String(decoding: outData, as: UTF8.self),
                      stderr: String(decoding: errData, as: UTF8.self))
    }

    static func zsh(_ command: String) -> Result { run("/bin/zsh", ["-c", command]) }
}

/// Exécution root via la boîte de dialogue d'administration standard.
/// Provisoire : à remplacer par un helper privilégié (SMAppService.daemon + XPC).
enum Privileged {
    @MainActor
    static func run(_ command: String) -> Shell.Result {
        let escaped = command
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
        let source = "do shell script \"\(escaped)\" with administrator privileges without altering line endings"
        var error: NSDictionary?
        let output = NSAppleScript(source: source)?.executeAndReturnError(&error)
        if let error {
            let code = (error[NSAppleScript.errorNumber] as? Int) ?? 1
            let message = (error[NSAppleScript.errorMessage] as? String) ?? String(localized: "Unknown error")
            return Shell.Result(status: Int32(code), stdout: "", stderr: message)
        }
        return Shell.Result(status: 0, stdout: output?.stringValue ?? "", stderr: "")
    }
}
